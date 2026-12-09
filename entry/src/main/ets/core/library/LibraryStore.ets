import { common } from '@kit.AbilityKit';
import { fileIo as fs, fileUri, hash } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import { Palette, ReaderType } from '../theme/Tokens';
import { BookItem, ShelfMediaType } from './BookItem';
import { TextDocument } from './TextDocument';
import { ReadingWorker, ReadingTextSnapshot } from './ReadingWorker';
import { ReaderMode, readerMode } from './ReaderMode';
import { ReaderLayout } from './ReaderLayout';
import { EpubStore } from './EpubStore';
import { EpubPublication } from './EpubDocument';
import { ReadingBookmark } from './ReadingBookmark';
import { LibrarySnapshot } from '../backup/BackupManifest';
import { CoverStore } from './CoverStore';
import { LocalFiles } from '../files/LocalFiles';

export class ImportResult {
  readonly book: BookItem;
  readonly duplicate: boolean;
  readonly warning: string;
  constructor(book: BookItem, duplicate: boolean, warning: string = '') { this.book = book; this.duplicate = duplicate; this.warning = warning; }
}

/** Shared local library service. Source URIs are copied while picker authorization is valid. */
@ObservedV2
export class LibraryStore {
  private static instance: LibraryStore | undefined = undefined;
  static get shared(): LibraryStore {
    if (!LibraryStore.instance) {
      LibraryStore.instance = new LibraryStore();
    }
    return LibraryStore.instance;
  }
  static readonly maxFileBytes: number = 20 * 1024 * 1024;
  @Trace books: BookItem[] = [];
  @Trace bookmarks: ReadingBookmark[] = [];
  @Trace error: string = '';
  @Trace warning: string = '';
  @Trace ready: boolean = false;
  @Trace fontSize: number = ReaderType.defaultSize;
  @Trace turnMode: ReaderMode = ReaderMode.Scroll;
  @Trace readerLayout: ReaderLayout = new ReaderLayout();
  private directory: string = '';
  private prefs: preferences.Preferences | undefined = undefined;
  private writeQueue: Promise<void> = Promise.resolve();

  async initialize(context: common.Context, storageName: string = 'local_library_v1'): Promise<void> {
    try {
      if (!/^[a-z0-9_]+$/i.test(storageName)) { throw new Error('书库初始化失败'); }
      this.directory = `${context.filesDir}/${storageName === 'local_library_v1' ? 'books' : storageName}`;
      if (!fs.accessSync(this.directory)) {
        await fs.mkdir(this.directory);
      }
      this.prefs = await preferences.getPreferences(context, { name: storageName });
      const stored = await this.prefs.getAll() as Record<string, preferences.ValueType>;
      const books: BookItem[] = [];
      for (const key of Object.keys(stored)) {
        if (key.startsWith('book_') && typeof stored[key] === 'string') {
          try {
            const book = JSON.parse(stored[key] as string) as BookItem;
            if (!/^[a-f0-9]{64}$/i.test(book.id) || key !== `book_${book.id}` ||
              (book.fileName !== `${book.id}.txt` && book.fileName !== `${book.id}.epub` && book.fileName !== `${book.id}.pdf`) ||
              typeof book.title !== 'string' || !Number.isFinite(book.characterCount) || book.characterCount <= 0 ||
              !Number.isFinite(book.readOffset) || !Number.isFinite(book.importedAt)) { throw new Error('invalid book'); }
            const offset = Math.max(0, Math.min(book.characterCount, book.readOffset));
            let original = this.localCover(book.coverPath);
            const custom = this.localCover(book.customCoverPath);
            // Restore an EPUB's embedded cover if the private image cache was lost.
            if (!original && book.fileName.endsWith('.epub') && fs.accessSync(`${this.directory}/${book.fileName}`)) {
              try { original = (await EpubStore.openFile(`${this.directory}/${book.fileName}`,
                `${this.directory}/${book.id}-assets`)).cover; } catch (_) { /* The book remains visible for reimport. */ }
            }
            books.push(new BookItem(book.title, typeof book.author === 'string' ? book.author : '未知作者',
              book.progress >= 1 ? 1 : offset / book.characterCount, Palette.blueTop, Palette.blueBottom,
              book.id, book.fileName, book.encoding, book.characterCount, offset, book.importedAt,
              Number.isFinite(book.lastReadAt) ? book.lastReadAt : 0, original, custom,
              // Shelf organization came later: records without it load as unplaced, ungrouped local ebooks.
              Number.isFinite(book.sortOrder) ? Math.max(0, book.sortOrder) : 0,
              typeof book.folderId === 'string' ? book.folderId : '', typeof book.mediaType === 'string' ? book.mediaType : ''));
          } catch (_) {
            this.warning = '部分书籍信息异常，其他书籍仍可正常阅读';
          }
        }
      }
      this.books = books.sort((a: BookItem, b: BookItem) => a.sortOrder - b.sortOrder || b.importedAt - a.importedAt);
      try { this.bookmarks = ReadingBookmark.restore(String(stored['bookmarks'] ?? '[]')); }
      catch (_) { this.warning = '书签信息异常，书籍和阅读进度仍可正常使用'; }
      const savedFont: number = Number(await this.prefs.get('reader_font_size', ReaderType.defaultSize));
      this.fontSize = Number.isFinite(savedFont) ? Math.max(ReaderType.min, Math.min(ReaderType.max, savedFont)) : ReaderType.defaultSize;
      this.turnMode = readerMode(String(await this.prefs.get('reader_turn_mode', ReaderMode.Scroll)));
      this.readerLayout = ReaderLayout.restore(String(await this.prefs.get('reader_layout', '{}')));
      this.error = '';
      this.ready = true;
    } catch (_error) {
      this.error = '书库加载失败，请重启应用后重试';
    }
  }

  find(id: string): BookItem | undefined {
    return this.books.find((book: BookItem) => book.id.toLowerCase() === id.toLowerCase());
  }

  private localCover(path: string): string {
    return typeof path === 'string' && path.startsWith(`file://${this.directory}/`) &&
      !path.slice(`file://${this.directory}/`.length).split('/').includes('..') && fs.accessSync(path.slice(7)) ? path : '';
  }

  async setCover(id: string, uri: string): Promise<void> {
    await this.storeCover(id, await CoverStore.read(uri), true);
  }

  async setCoverBytes(id: string, bytes: ArrayBuffer, custom: boolean = true): Promise<void> {
    await this.storeCover(id, await CoverStore.normalize(bytes), custom);
  }

  private async storeCover(id: string, bytes: ArrayBuffer, custom: boolean): Promise<void> {
    await this.transaction(async () => {
      const book = this.find(id);
      if (!book || !this.ready) { throw new Error('这本书已不在书库中'); }
      const path = `${this.directory}/${book.id}-cover-${Date.now()}-${Math.random().toString(36).slice(2)}.jpg`;
      const updated = custom ? book.withCovers(book.coverPath, `file://${path}`) : book.withCovers(`file://${path}`);
      try {
        await LocalFiles.write(path, bytes);
        await this.commit(new Map<string, preferences.ValueType>([[`book_${book.id}`, JSON.stringify(updated)]]));
      } catch (error) {
        if (fs.accessSync(path)) { await fs.unlink(path); }
        throw new Error((error as Error).message || '封面保存失败，请重试');
      }
      this.books = this.books.map((item: BookItem) => item.id === book.id ? updated : item);
      await this.cleanCover(custom ? book.customCoverPath : book.coverPath);
    });
  }

  private async cleanCover(uri: string): Promise<void> {
    // Embedded EPUB assets are shared with the reader and stay until the book is removed.
    const path = this.localCover(uri);
    if (path && /^\w{64}-cover-[\w-]+\.jpg$/.test(path.slice(`file://${this.directory}/`.length))) {
      try { await fs.unlink(path.slice(7)); } catch (_) { /* Unreferenced cover can be cleaned on removal. */ }
    }
  }

  async resetCover(id: string): Promise<void> {
    await this.transaction(async () => {
      const book = this.find(id);
      if (!book) { return; }
      const updated = book.withCovers(book.coverPath, '');
      await this.commit(new Map<string, preferences.ValueType>([[`book_${id}`, JSON.stringify(updated)]]));
      this.books = this.books.map((item: BookItem) => item.id === id ? updated : item);
      await this.cleanCover(book.customCoverPath);
    });
  }

  private async readBytes(path: string): Promise<ArrayBuffer> {
    const file: fs.File = await fs.open(path, fs.OpenMode.READ_ONLY);
    try {
      const size: number = (await fs.stat(file.fd)).size;
      if (size > LibraryStore.maxFileBytes) {
        throw new Error('这本书超过 20 MB，请先拆分后再导入');
      }
      if (size <= 0) {
        throw new Error('文件为空，请重新选择');
      }
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      const chunkBytes: number = Math.min(size, 256 * 1024);
      const scratch: ArrayBuffer = new ArrayBuffer(chunkBytes);
      const target: Uint8Array = new Uint8Array(buffer);
      let offset: number = 0;
      while (offset < size) {
        const requestLength: number = Math.min(chunkBytes, size - offset);
        const count: number = await fs.read(file.fd, scratch, { offset, length: requestLength });
        if (count <= 0) {
          throw new Error('文件读取失败，请重新导入');
        }
        target.set(new Uint8Array(scratch, 0, count), offset);
        offset += count;
      }
      return buffer;
    } finally {
      await fs.close(file);
    }
  }

  /** `mediaType` lets a source save file its book under the offline shelf class; imports are ebooks. */
  async importFile(uri: string, title: string = '', author: string = '',
    mediaType: ShelfMediaType = 'ebook'): Promise<ImportResult> {
    if (!this.ready || !this.prefs) {
      throw new Error('书库正在加载，请稍后再试');
    }
    let name: string = new fileUri.FileUri(uri).name;
    try {
      name = decodeURIComponent(name);
    } catch (_error) {
      // Some document providers already return a decoded display name.
    }
    if (!/\.(txt|epub|pdf)$/i.test(name)) {
      throw new Error('请选择 TXT、EPUB 或 PDF 格式的书籍');
    }
    const bytes: ArrayBuffer = await this.readBytes(uri);
    const epub: boolean = /\.epub$/i.test(name);
    const pdf: boolean = /\.pdf$/i.test(name);
    if (pdf) {
      const header = new Uint8Array(bytes, 0, Math.min(5, bytes.byteLength));
      if (header.length < 5 || header[0] !== 0x25 || header[1] !== 0x50 || header[2] !== 0x44 || header[3] !== 0x46 || header[4] !== 0x2D) {
        throw new Error('无法识别这份 PDF 文件');
      }
    }
    const temporary: string = `${this.directory}/import-${Date.now()}-${Math.random().toString(36).slice(2)}.tmp`;
    let keepPath: string = temporary;
    let assetPath: string = '';
    try {
      const file: fs.File = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        let written: number = 0;
        while (written < bytes.byteLength) {
          const chunk: ArrayBuffer = bytes.slice(written);
          const count: number = await fs.write(file.fd, chunk);
          if (count <= 0) {
            throw new Error('文件保存失败，请检查设备存储空间');
          }
          written += count;
        }
        await fs.fsync(file.fd);
      } finally {
        await fs.close(file);
      }
      const id: string = (await hash.hash(temporary, 'sha256')).toLowerCase();
      const existing: BookItem | undefined = this.find(id);
      if (existing && fs.accessSync(`${this.directory}/${existing.fileName}`)) {
        return new ImportResult(existing, true);
      }
      let publication: EpubPublication | undefined = undefined;
      let decoded: ReadingTextSnapshot | undefined = undefined;
      if (epub) {
        assetPath = `${this.directory}/${id}-assets`;
        if (fs.accessSync(assetPath)) { await fs.rmdir(assetPath); }
        publication = await EpubStore.openFile(temporary, assetPath);
      } else if (!pdf) { decoded = await ReadingWorker.inspectFile(temporary); }
      const fileName: string = `${id}.${epub ? 'epub' : (pdf ? 'pdf' : 'txt')}`;
      const destination: string = `${this.directory}/${fileName}`;
      // A prior interrupted import may have left this private file without metadata.
      if (fs.accessSync(destination)) {
        await fs.unlink(destination);
      }
      await fs.rename(temporary, destination);
      keepPath = destination;
      const imported = new BookItem(title || publication?.title || name.replace(/\.(txt|epub|pdf)$/i, ''), author || publication?.author || '未知作者', 0,
        Palette.blueTop, Palette.blueBottom, id, fileName, decoded?.encoding ?? (pdf ? 'pdf' : 'epub'),
        pdf ? 1 : (publication?.characterCount ?? decoded?.characterCount ?? 0), 0, Date.now(), 0, publication?.cover ?? '', '', 0, '', mediaType);
      // Replacing a lost file keeps the book's place and group; only a source save reclassifies it.
      const book = existing ? new BookItem(existing.title, existing.author, existing.progress, existing.coverTop, existing.coverBottom,
        existing.id, fileName, imported.encoding, imported.characterCount, existing.readOffset,
        existing.importedAt, existing.lastReadAt, publication?.cover ?? existing.coverPath, existing.customCoverPath,
        existing.sortOrder, existing.folderId, mediaType === 'source' ? 'source' : existing.mediaType) : imported;
      await this.saveBook(book);
      this.books = [book, ...this.books.filter((item: BookItem) => item.id !== id)];
      keepPath = '';
      assetPath = '';
      return new ImportResult(book, false);
    } finally {
      if (keepPath && fs.accessSync(keepPath)) {
        await fs.unlink(keepPath);
      }
      if (assetPath && fs.accessSync(assetPath)) { await fs.rmdir(assetPath); }
    }
  }

  bookFilePath(id: string): string {
    const book: BookItem | undefined = this.find(id);
    if (!book || !this.directory) { return ''; }
    const path = `${this.directory}/${book.fileName}`;
    return fs.accessSync(path) ? path : '';
  }

  async savePdfProgress(id: string, pageIndex: number, totalPages: number, finished: boolean): Promise<void> {
    const book = this.find(id);
    if (!book || !this.prefs) { return; }
    const safeTotal = Math.max(1, Math.floor(totalPages));
    const safePage = Math.max(0, Math.min(safeTotal - 1, Math.floor(pageIndex)));
    const progress = finished ? 1 : (safePage + 1) / safeTotal;
    const updated = new BookItem(
      book.title, book.author, progress, book.coverTop, book.coverBottom,
      book.id, book.fileName, book.encoding, safeTotal, safePage,
      book.importedAt, Date.now(), book.coverPath, book.customCoverPath,
      book.sortOrder, book.folderId, book.mediaType
    );
    await this.saveBook(updated);
    this.books = this.books.map((item: BookItem) => item.id === id ? updated : item);
  }

  async readBook(id: string): Promise<TextDocument> {
    const book: BookItem | undefined = this.find(id);
    if (!book) {
      throw new Error('找不到这本书，请返回书库');
    }
    const path = `${this.directory}/${book.fileName}`;
    if (!fs.accessSync(path)) { throw new Error('这本书的文件已丢失，请返回书库重新导入'); }
    if (book.fileName.endsWith('.epub')) {
      return (await EpubStore.openFile(path, `${this.directory}/${book.id}-assets`)).document;
    }
    return ReadingWorker.openFile(path);
  }

  async exportBook(id: string, uri: string): Promise<void> {
    const book = this.find(id);
    if (!book) { throw new Error('这本书已不在书库中'); }
    const bytes = await this.readBytes(`${this.directory}/${book.fileName}`);
    const file = await fs.open(uri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      let offset = 0;
      while (offset < bytes.byteLength) {
        const count = await fs.write(file.fd, bytes.slice(offset));
        if (count <= 0) { throw new Error('文件导出失败，请重试'); }
        offset += count;
      }
      await fs.fsync(file.fd);
    } finally { await fs.close(file); }
  }

  async backupBooks(directory: string): Promise<LibrarySnapshot> {
    let snapshot = new LibrarySnapshot([], []);
    await this.transaction(async () => {
      if (!this.ready) { throw new Error('书库正在加载，请稍后再试'); }
      if (this.books.length > 2000) { throw new Error('当前一次最多备份 2000 本书'); }
      let size = 0;
      const books: BookItem[] = [];
      for (const book of this.books) {
        const source = `${this.directory}/${book.fileName}`;
        if (!fs.accessSync(source)) { throw new Error(`「${book.title}」的文件已丢失，请先重新导入`); }
        size += (await fs.stat(source)).size;
        if (size > 180 * 1024 * 1024) { throw new Error('书库体积超过 180 MB，暂不支持整库备份，请逐本导出'); }
        await fs.copyFile(source, `${directory}/${book.fileName}`);
        let original = '';
        let custom = '';
        for (const kind of ['original', 'custom']) {
          const uri = kind === 'original' && book.fileName.endsWith('.txt') ? book.coverPath : kind === 'custom' ? book.customCoverPath : '';
          if (!uri) { continue; }
          const cover = this.localCover(uri);
          if (!cover) { throw new Error(`「${book.title}」的封面已丢失，请先更换或恢复原封面`); }
          const name = `${book.id}${kind === 'original' ? '.source-cover' : '.cover'}.jpg`;
          size += (await fs.stat(cover.slice(7))).size;
          if (size > 180 * 1024 * 1024) { throw new Error('书库体积超过 180 MB，暂不支持整库备份，请逐本导出'); }
          await fs.copyFile(cover.slice(7), `${directory}/${name}`);
          if (kind === 'original') { original = name; } else { custom = name; }
        }
        books.push(book.withCovers(original, custom));
      }
      snapshot = new LibrarySnapshot(books, this.bookmarks.slice());
    });
    return snapshot;
  }

  async restoreBookMetadata(id: string, saved: BookItem): Promise<void> {
    await this.updateBook(id, (book: BookItem) => new BookItem(saved.title, saved.author,
      saved.progress >= 1 ? 1 : Math.max(0, Math.min(saved.readOffset, book.characterCount)) / book.characterCount,
      book.coverTop, book.coverBottom, book.id, book.fileName, book.encoding, book.characterCount,
      Math.max(0, Math.min(saved.readOffset, book.characterCount)), Number.isFinite(saved.importedAt) ? saved.importedAt : book.importedAt,
      Number.isFinite(saved.lastReadAt) ? saved.lastReadAt : 0, book.coverPath, book.customCoverPath,
      // The arranged position travels with a backup. Groups live outside the snapshot, so membership stays local.
      Number.isFinite(saved.sortOrder) ? Math.max(0, saved.sortOrder) : book.sortOrder, book.folderId, book.mediaType));
  }

  private enqueue(key: string, value: preferences.ValueType): Promise<void> {
    return this.transaction(async () => {
      await this.commit(new Map<string, preferences.ValueType>([[key, value]]));
    });
  }

  /** Preferences writes first change a process cache. Roll that cache back when a flush fails. */
  private async commit(values: Map<string, preferences.ValueType>, removed: string[] = []): Promise<void> {
    if (!this.prefs) { throw new Error('书库正在加载，请稍后再试'); }
    const previous = new Map<string, preferences.ValueType>();
    const missing = new Set<string>();
    const keys = [...Array.from(values.keys()), ...removed];
    for (const key of keys) {
      if (await this.prefs.has(key)) { previous.set(key, await this.prefs.get(key, '')); }
      else { missing.add(key); }
    }
    try {
      for (const key of values.keys()) { await this.prefs.put(key, values.get(key)!); }
      for (const key of removed) { await this.prefs.delete(key); }
      await this.prefs.flush();
    } catch (_) {
      try {
        for (const key of previous.keys()) { await this.prefs.put(key, previous.get(key)!); }
        for (const key of missing) { await this.prefs.delete(key); }
        await this.prefs.flush();
      } catch (_) { /* Keep the last committed visible state; a later write can retry persistence. */ }
      throw new Error('保存失败，请检查设备存储空间后重试');
    }
  }

  private transaction(action: () => Promise<void>): Promise<void> {
    const pending = this.writeQueue.then(action);
    this.writeQueue = pending.catch(() => {});
    return pending;
  }

  private saveBook(book: BookItem): Promise<void> {
    return this.enqueue(`book_${book.id}`, JSON.stringify(book));
  }

  async savePosition(id: string, offset: number, finished: boolean): Promise<void> {
    await this.updateBook(id, (book: BookItem) => book.withPosition(offset, finished));
  }

  async applySyncedPosition(id: string, offset: number, finished: boolean, lastReadAt: number): Promise<void> {
    await this.updateBook(id, (book: BookItem) => {
      const bound = Math.max(1, book.characterCount);
      const pos = book.isPdf() ?
        Math.max(0, Math.min(bound - 1, Math.floor(offset))) :
        Math.max(0, Math.min(bound, Math.floor(offset)));
      const prog = finished ? 1 : (book.isPdf() ? (pos + 1) / bound : pos / bound);
      const stamp = Number.isFinite(lastReadAt) && lastReadAt > 0 ? Math.floor(lastReadAt) : Date.now();
      return new BookItem(book.title, book.author, prog, book.coverTop, book.coverBottom,
        book.id, book.fileName, book.encoding, book.characterCount, pos, book.importedAt, stamp,
        book.coverPath, book.customCoverPath, book.sortOrder, book.folderId, book.mediaType);
    });
  }

  async applySyncedMembership(id: string, folderId: string, sortOrder: number, lastReadAt: number): Promise<void> {
    await this.updateBook(id, (book: BookItem) => new BookItem(
      book.title, book.author, book.progress, book.coverTop, book.coverBottom,
      book.id, book.fileName, book.encoding, book.characterCount, book.readOffset,
      book.importedAt, Math.max(book.lastReadAt, Number.isFinite(lastReadAt) ? Math.floor(lastReadAt) : 0),
      book.coverPath, book.customCoverPath,
      Number.isFinite(sortOrder) ? Math.max(0, Math.floor(sortOrder)) : book.sortOrder,
      typeof folderId === 'string' ? folderId.slice(0, 64) : '', book.mediaType
    ));
  }

  async saveInitialPosition(id: string, offset: number): Promise<void> {
    await this.updateBook(id, (book: BookItem) =>
      book.readOffset === 0 && book.lastReadAt === 0 && book.progress === 0 ? book.withPosition(offset, false) : book);
  }

  private updateBook(id: string, transform: (book: BookItem) => BookItem): Promise<void> {
    return this.transaction(async () => {
      const book = this.find(id);
      if (!book || !this.prefs) { return; }
      const updated = transform(book);
      await this.commit(new Map<string, preferences.ValueType>([[`book_${book.id}`, JSON.stringify(updated)]]));
      this.books = this.books.map((item: BookItem) => item.id === book.id ? updated : item);
    });
  }

  async editBook(id: string, title: string, author: string): Promise<void> {
    if (!title.trim() || title.length > 200 || author.length > 200) { throw new Error('书名不能为空，书名和作者最多 200 字'); }
    await this.updateBook(id, (book: BookItem) => book.withMetadata(title, author));
  }

  async setCompleted(id: string, completed: boolean): Promise<void> {
    await this.updateBook(id, (book: BookItem) => book.withMetadata(book.title, book.author, completed));
  }

  async removeBook(id: string): Promise<void> {
    await this.transaction(async () => {
      const book = this.find(id);
      if (!book || !this.prefs) { return; }
      const bookmarks = this.bookmarks.filter((bookmark: ReadingBookmark) => bookmark.bookId !== id);
      await this.commit(new Map<string, preferences.ValueType>([['bookmarks', JSON.stringify(bookmarks)]]), [`book_${book.id}`]);
      this.books = this.books.filter((item: BookItem) => item.id !== id);
      this.bookmarks = bookmarks;
      // The metadata commit owns removal; an interrupted cleanup only leaves an unreferenced private file.
      const path = `${this.directory}/${book.fileName}`;
      const assets = `${this.directory}/${book.id}-assets`;
      try { if (fs.accessSync(path)) { await fs.unlink(path); } if (fs.accessSync(assets)) { await fs.rmdir(assets); } }
      catch (_) { /* Ignore leftover cache cleanup errors. */ }
      await this.cleanCover(book.coverPath);
      await this.cleanCover(book.customCoverPath);
    });
  }

  /** Batch removal shares the per-book path, so files, covers and bookmarks are cleaned alike. */
  async removeBooks(ids: string[]): Promise<void> {
    for (const id of ids) { await this.removeBook(id); }
  }

  /** Shelf organization rewrites only the books a transform changes, in one commit. */
  async arrange(transform: (book: BookItem) => BookItem): Promise<void> {
    await this.transaction(async () => {
      const books: BookItem[] = this.books.map(transform);
      const values: Map<string, preferences.ValueType> = new Map<string, preferences.ValueType>();
      for (let index = 0; index < books.length; index++) {
        if (books[index] !== this.books[index]) { values.set(`book_${books[index].id}`, JSON.stringify(books[index])); }
      }
      if (values.size === 0) { return; }
      await this.commit(values);
      this.books = books;
    });
  }

  /** Books saved from a book source form the offline shelf class; records older than the field are healed here. */
  async markSourceBooks(ids: string[]): Promise<void> {
    const saved: Set<string> = new Set<string>(ids);
    await this.arrange((book: BookItem) => saved.has(book.id) && book.mediaType !== 'source'
      ? book.withShelf(book.sortOrder, book.folderId, 'source') : book);
  }

  bookmarksFor(id: string): ReadingBookmark[] {
    return this.bookmarks.filter((bookmark: ReadingBookmark) => bookmark.bookId === id)
      .sort((a: ReadingBookmark, b: ReadingBookmark) => a.offset - b.offset);
  }

  async addBookmark(bookmark: ReadingBookmark): Promise<void> {
    await this.transaction(async () => {
      const book = this.find(bookmark.bookId);
      if (!book || !this.prefs) { throw new Error('这本书已不在书库中'); }
      if (bookmark.offset > book.characterCount || this.bookmarks.length >= 10000) { throw new Error('无法添加更多书签'); }
      const bookmarks = [...this.bookmarks.filter((item: ReadingBookmark) => item.key !== bookmark.key), bookmark];
      await this.commit(new Map<string, preferences.ValueType>([['bookmarks', JSON.stringify(bookmarks)]]));
      this.bookmarks = bookmarks;
    });
  }

  async removeBookmark(key: string): Promise<void> {
    await this.transaction(async () => {
      if (!this.prefs) { throw new Error('书签正在加载，请稍后再试'); }
      const bookmarks = this.bookmarks.filter((bookmark: ReadingBookmark) => bookmark.key !== key);
      await this.commit(new Map<string, preferences.ValueType>([['bookmarks', JSON.stringify(bookmarks)]]));
      this.bookmarks = bookmarks;
    });
  }

  async saveFontSize(size: number): Promise<void> {
    await this.enqueue('reader_font_size', size);
    this.fontSize = size;
  }

  async saveReaderMode(mode: ReaderMode): Promise<void> {
    await this.enqueue('reader_turn_mode', mode);
    this.turnMode = mode;
  }

  async saveReaderLayout(layout: ReaderLayout): Promise<void> {
    await this.enqueue('reader_layout', layout.serialize());
  }
}
