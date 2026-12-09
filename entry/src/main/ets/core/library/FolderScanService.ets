import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo as fs, fileShare, ListFileOptions, picker } from '@kit.CoreFileKit';
import { ImportResult, LibraryStore } from './LibraryStore';

/** A folder the reader authorized. `seen` maps a file's "size:mtime" to the book it became. */
export class AuthorizedFolder {
  readonly uri: string;
  readonly name: string;
  readonly addedAt: number;
  readonly seen: Record<string, string>;

  constructor(uri: string, name: string, addedAt: number, seen: Record<string, string> = {}) {
    this.uri = uri;
    this.name = name;
    this.addedAt = addedAt;
    this.seen = seen;
  }
}

/** One book file found under an authorized folder. */
export class ScannedFile {
  readonly uri: string;
  readonly path: string;
  /** "size:mtime", or '' when the file could not be measured and so is never remembered. */
  readonly key: string;

  constructor(uri: string, path: string, key: string) {
    this.uri = uri;
    this.path = path;
    this.key = key;
  }
}

/** What one scan did. */
export class ScanReport {
  added: number = 0;
  duplicates: number = 0;
  unchanged: number = 0;
  failed: number = 0;
  message: string = '';

  /** One toast line, in the order a reader meets the outcomes. */
  summary(): string {
    const parts: string[] = [];
    const skipped: number = this.duplicates + this.unchanged;
    if (this.added > 0) { parts.push(`新增 ${this.added} 本`); }
    if (skipped > 0) { parts.push(`${skipped} 本已在书库`); }
    if (this.failed > 0) { parts.push(`${this.failed} 个文件导入失败`); }
    return parts.length > 0 ? parts.join(' · ') : '该文件夹中没有找到 TXT、EPUB 或 PDF 书籍';
  }
}

/**
 * Folders the reader authorized for import.
 *
 * Access rests on the system folder picker and a persisted read grant, so no storage permission is asked for.
 * A scan imports what the folder gained since the last one; books are copied by `LibraryStore.importFile`,
 * which already discards a file whose content is on the shelf.
 */
@ObservedV2
export class FolderScanService {
  static readonly maxFiles: number = 2000;
  private static instance: FolderScanService | undefined = undefined;
  static get shared(): FolderScanService {
    if (!FolderScanService.instance) {
      FolderScanService.instance = new FolderScanService();
    }
    return FolderScanService.instance;
  }
  @Trace folders: AuthorizedFolder[] = [];
  @Trace ready: boolean = false;
  @Trace error: string = '';
  @Trace scanning: boolean = false;
  @Trace done: number = 0;
  @Trace total: number = 0;
  /** Folders the system no longer lets the app read. */
  @Trace lostUris: string[] = [];
  private prefs: preferences.Preferences | undefined = undefined;
  private stopRequested: boolean = false;

  /** Reads the saved folders once and asks for their grants again; a grant only lasts while the app runs. */
  async load(context?: common.Context): Promise<void> {
    if (!this.ready) {
      try {
        if (!context) { throw new Error('no context'); }
        this.prefs = await preferences.getPreferences(context, { name: 'shelf_folders_v1' });
        this.folders = FolderScanService.restore(String(await this.prefs.get('folders', '[]')));
        this.error = '';
        this.ready = true;
      } catch (_) {
        this.prefs = undefined;
        this.error = '已添加的文件夹加载失败，请重启应用后重试';
      }
    }
    await this.reactivate();
  }

  static restore(text: string): AuthorizedFolder[] {
    const folders: AuthorizedFolder[] = [];
    let parsed: AuthorizedFolder[] = [];
    try { parsed = JSON.parse(text) as AuthorizedFolder[]; } catch (_) { return folders; }
    if (!Array.isArray(parsed)) { return folders; }
    for (const item of parsed) {
      if (typeof item?.uri !== 'string' || !/^file:\/\//.test(item.uri) || typeof item.name !== 'string' ||
        !Number.isFinite(item.addedAt)) { continue; }
      const seen: Record<string, string> = {};
      const saved: Record<string, string> = typeof item.seen === 'object' && item.seen ? item.seen : {};
      for (const key of Object.keys(saved)) {
        if (typeof saved[key] === 'string') { seen[key] = saved[key]; }
      }
      folders.push(new AuthorizedFolder(item.uri, item.name, item.addedAt, seen));
    }
    return folders;
  }

  /** Opens the system folder picker and keeps read access to the chosen folder across restarts. */
  async authorize(context: common.Context): Promise<AuthorizedFolder | undefined> {
    let uris: string[] = [];
    try {
      uris = await new picker.DocumentViewPicker(context).select({
        maxSelectNumber: 1, selectMode: picker.DocumentSelectMode.FOLDER
      });
    } catch (_) {
      throw new Error('无法打开文件夹列表，可改用手动选择书籍文件导入');
    }
    if (uris.length === 0) { return undefined; }
    const uri: string = uris[0].replace(/\/+$/, '');
    try {
      const policy: fileShare.PolicyInfo = { uri: uri, operationMode: fileShare.OperationMode.READ_MODE };
      await fileShare.persistPermission([policy]);
    } catch (_) {
      throw new Error('文件夹权限保存失败，请重新选择，或手动选择书籍文件导入');
    }
    const known: AuthorizedFolder | undefined = this.folders.find((folder: AuthorizedFolder) => folder.uri === uri);
    if (known) {
      this.lostUris = this.lostUris.filter((lost: string) => lost !== uri);
      return known;
    }
    const folder: AuthorizedFolder = new AuthorizedFolder(uri, FolderScanService.displayName(uri), Date.now());
    await this.commit([...this.folders, folder]);
    return folder;
  }

  /** Forgets a folder. Its books stay on the shelf; dropping the grant is a courtesy that may fail. */
  async forget(uri: string): Promise<void> {
    if (!this.folders.some((folder: AuthorizedFolder) => folder.uri === uri)) { return; }
    await this.commit(this.folders.filter((folder: AuthorizedFolder) => folder.uri !== uri));
    this.lostUris = this.lostUris.filter((lost: string) => lost !== uri);
    try {
      const policy: fileShare.PolicyInfo = { uri: uri, operationMode: fileShare.OperationMode.READ_MODE };
      await fileShare.revokePermission([policy]);
    } catch (_) { /* The system drops the grant when the record is gone or the app is uninstalled. */ }
  }

  /** Resolves with the outcome, also when stopped early or when the folder can no longer be read. */
  async scan(folder: AuthorizedFolder, library: LibraryStore): Promise<ScanReport> {
    const report: ScanReport = new ScanReport();
    this.stopRequested = false;
    this.scanning = true;
    this.done = 0;
    this.total = 0;
    try {
      if (!library.ready) { report.message = '书库正在加载，请稍后再试'; return report; }
      let files: ScannedFile[] = [];
      try { files = await this.read(folder, report); }
      catch (error) { report.message = (error as Error).message; return report; }
      const work: ScannedFile[] = FolderScanService.pending(files, folder, library);
      report.unchanged = files.length - work.length;
      this.total = work.length;
      const seen: Record<string, string> = {};
      for (const key of Object.keys(folder.seen)) { seen[key] = folder.seen[key]; }
      for (const file of work) {
        if (this.stopRequested) { break; }
        await this.importOne(file, library, seen, report);
        this.done++;
      }
      // Books that could not be remembered are only checked again next time: the shelf discards duplicates.
      try { await this.remember(folder, seen); }
      catch (error) { report.message = (error as Error).message; }
    } finally {
      this.scanning = false;
      this.stopRequested = false;
    }
    return report;
  }

  /** Lists and measures the folder. One the system no longer opens is remembered as lost until it opens again. */
  private async read(folder: AuthorizedFolder, report: ScanReport): Promise<ScannedFile[]> {
    let paths: string[] = [];
    try { paths = await this.listing(folder); }
    catch (_) {
      if (!this.lostUris.includes(folder.uri)) { this.lostUris = [...this.lostUris, folder.uri]; }
      throw new Error('无法读取该文件夹，访问权限可能已失效，请重新选择或手动导入书籍');
    }
    this.lostUris = this.lostUris.filter((lost: string) => lost !== folder.uri);
    return this.measure(folder, FolderScanService.bookPaths(paths), report);
  }

  private async remember(folder: AuthorizedFolder, seen: Record<string, string>): Promise<void> {
    if (JSON.stringify(seen) === JSON.stringify(folder.seen)) { return; }
    await this.commit(this.folders.map((item: AuthorizedFolder) =>
      item.uri === folder.uri ? new AuthorizedFolder(item.uri, item.name, item.addedAt, seen) : item));
  }

  /** Asks the running scan to stop after the file it is importing. */
  requestStop(): void {
    this.stopRequested = true;
  }

  isLost(uri: string): boolean {
    return this.lostUris.includes(uri);
  }

  /** Keeps the books of a listing and hides nothing else from the reader: dot entries and other formats are skipped. */
  static bookPaths(paths: string[]): string[] {
    return paths.filter((path: string) => /\.(txt|epub|pdf)$/i.test(path) && !/(^|\/)\./.test(path))
      .slice(0, FolderScanService.maxFiles);
  }

  /** The picker's grant covers the whole folder tree, so a joined URI opens the file directly. */
  static fileUri(folderUri: string, path: string): string {
    const encoded: string = path.split('/').filter((part: string) => !!part)
      .map((part: string) => encodeURIComponent(part)).join('/');
    return `${folderUri.replace(/\/+$/, '')}/${encoded}`;
  }

  /** Work a scan still has: files never seen, and seen ones whose book has left the shelf. */
  static pending(files: ScannedFile[], folder: AuthorizedFolder, library: LibraryStore): ScannedFile[] {
    return files.filter((file: ScannedFile) => {
      const bookId: string | undefined = folder.seen[file.key];
      return !file.key || !bookId || !library.find(bookId);
    });
  }

  static displayName(uri: string): string {
    const raw: string = uri.slice(uri.lastIndexOf('/') + 1);
    try { return decodeURIComponent(raw) || '已选文件夹'; } catch (_) { return raw || '已选文件夹'; }
  }

  private async reactivate(): Promise<void> {
    for (const folder of this.folders) {
      try {
        const policy: fileShare.PolicyInfo = { uri: folder.uri, operationMode: fileShare.OperationMode.READ_MODE };
        await fileShare.activatePermission([policy]);
        this.lostUris = this.lostUris.filter((lost: string) => lost !== folder.uri);
      } catch (_) {
        if (!this.lostUris.includes(folder.uri)) { this.lostUris = [...this.lostUris, folder.uri]; }
      }
    }
  }

  private async commit(folders: AuthorizedFolder[]): Promise<void> {
    if (!this.prefs) { throw new Error('文件夹记录正在加载，请稍后再试'); }
    try {
      await this.prefs.put('folders', JSON.stringify(folders));
      await this.prefs.flush();
    } catch (_) {
      throw new Error('文件夹记录保存失败，请检查设备存储空间后重试');
    }
    this.folders = folders;
  }

  /** Lists the folder tree. A provider that refuses the URI may still answer through a handle it opened. */
  private async listing(folder: AuthorizedFolder): Promise<string[]> {
    const options: ListFileOptions = { recursion: true };
    try {
      return await fs.listFile(folder.uri, options);
    } catch (_) {
      const handle: fs.File = await fs.open(folder.uri, fs.OpenMode.READ_ONLY);
      try { return await fs.listFile(handle.name, options); } finally { await fs.close(handle); }
    }
  }

  /** Opens each candidate once: a directory with a book's suffix is skipped, a file gets its "size:mtime". */
  private async measure(folder: AuthorizedFolder, paths: string[], report: ScanReport): Promise<ScannedFile[]> {
    const files: ScannedFile[] = [];
    for (const path of paths) {
      if (this.stopRequested) { break; }
      try {
        const uri: string = FolderScanService.fileUri(folder.uri, path);
        const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
        try {
          const stat: fs.Stat = await fs.stat(file.fd);
          if (!stat.isDirectory()) { files.push(new ScannedFile(uri, path, `${stat.size}:${stat.mtime}`)); }
        } finally { await fs.close(file); }
      } catch (_) { report.failed++; }
    }
    return files;
  }

  private async importOne(file: ScannedFile, library: LibraryStore, seen: Record<string, string>,
    report: ScanReport): Promise<void> {
    try {
      const result: ImportResult = await library.importFile(file.uri);
      if (result.duplicate) { report.duplicates++; } else { report.added++; }
      if (file.key) { seen[file.key] = result.book.id; }
    } catch (error) {
      report.failed++;
      report.message = report.message || (error as Error).message || '文件导入失败';
    }
  }
}
