import { common } from '@kit.AbilityKit';
import { fileIo as fs, hash } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { LocalFiles } from '../files/LocalFiles';
import { LibraryStore } from '../library/LibraryStore';
import { EpubZip } from '../library/EpubZip';
import { CoverStore } from '../library/CoverStore';
import { ReadingBookmark } from '../library/ReadingBookmark';
import { ReadingStore } from '../reading/ReadingStore';
import { ReadingLedger } from '../reading/ReadingLedger';
import { ReadingNote } from '../reading/ReadingNoteModels';
import { ReadingNoteStore } from '../reading/ReadingNoteStore';
import { BackupManifest, BackupValidation } from './BackupManifest';

export class RestoreResult {
  readonly added: number;
  readonly duplicates: number;
  readonly notesAdded: number;
  constructor(added: number, duplicates: number, notesAdded: number = 0) {
    this.added = added; this.duplicates = duplicates; this.notesAdded = notesAdded;
  }
}

/** ZIP contents are inspected and copied by allowlisted basename; no untrusted archive path is extracted. */
export class LibraryBackup {
  static readonly maximum: number = 200 * 1024 * 1024;
  static async create(context: common.Context, library: LibraryStore = LibraryStore.shared,
    reading: ReadingStore = ReadingStore.shared, notes: ReadingNoteStore = ReadingNoteStore.shared): Promise<string> {
    const directory = `${context.cacheDir}/origo-backup-${Date.now()}-${Math.random().toString(36).slice(2)}`;
    const archive = `${directory}.zip`;
    await fs.mkdir(directory);
    try {
      await reading.flush();
      if (!notes.ready) { await notes.initialize(context); }
      const snapshot = await library.backupBooks(directory);
      const manifest: BackupManifest = { format: 'origo-harmony-library', version: 2, createdAt: Date.now(),
        books: snapshot.books, bookmarks: snapshot.bookmarks, reading: reading.records,
        notes: notes.notes.map((item: ReadingNote) => item.toRecord()) };
      await LocalFiles.write(`${directory}/manifest.json`, LocalFiles.encode(JSON.stringify(manifest)));
      const options: zlib.Options = {};
      await zlib.compressFile(directory, archive, options);
      return archive;
    } catch (error) {
      if (fs.accessSync(archive)) { await fs.unlink(archive); }
      throw new Error((error as Error).message || '备份未完成，请检查剩余空间');
    } finally { if (fs.accessSync(directory)) { await fs.rmdir(directory); } }
  }
  static async restore(context: common.Context, bytes: ArrayBuffer, library: LibraryStore = LibraryStore.shared,
    reading: ReadingStore = ReadingStore.shared, notes: ReadingNoteStore = ReadingNoteStore.shared): Promise<RestoreResult> {
    if (bytes.byteLength > LibraryBackup.maximum) { throw new Error('备份超过 200 MB'); }
    const zip = new EpubZip(bytes, LibraryStore.maxFileBytes, LibraryBackup.maximum);
    const manifestNames = Array.from(zip.entries.keys()).filter((name: string) => name === 'manifest.json' || /\/manifest\.json$/.test(name));
    if (manifestNames.length !== 1) { throw new Error('无法识别该备份文件'); }
    const manifestName = manifestNames[0];
    const root = manifestName.slice(0, -'manifest.json'.length);
    const manifest = BackupValidation.parse(await zip.text(manifestName));
    const bookmarks = ReadingBookmark.restore(JSON.stringify(manifest.bookmarks));
    const records = ReadingLedger.restore(JSON.stringify(manifest.reading));
    const allowed = new Set([manifestName, ...manifest.books.map((book) => `${root}${book.fileName}`)]);
    if (manifest.version === 2) {
      for (const book of manifest.books) {
        if (book.coverPath) { allowed.add(`${root}${book.coverPath}`); }
        if (book.customCoverPath) { allowed.add(`${root}${book.customCoverPath}`); }
      }
    }
    for (const entry of zip.entries.keys()) {
      if (!entry.endsWith('/') && !allowed.has(entry)) { throw new Error('备份包含不支持的文件'); }
    }
    const directory = `${context.cacheDir}/origo-restore-${Date.now()}-${Math.random().toString(36).slice(2)}`;
    await fs.mkdir(directory);
    try {
      // Validate every file and digest before changing any shelf metadata.
      const covers = new Map<string, ArrayBuffer>();
      for (const book of manifest.books) {
        const path = `${directory}/${book.fileName}`;
        await LocalFiles.write(path, await zip.read(`${root}${book.fileName}`));
        if ((await hash.hash(path, 'sha256')).toLowerCase() !== book.id) { throw new Error(`《${book.title}》的备份文件已损坏`); }
        if (manifest.version === 2) {
          for (const cover of [book.coverPath, book.customCoverPath]) {
            if (cover) { covers.set(cover, await CoverStore.normalize(await zip.read(`${root}${cover}`))); }
          }
        }
      }
      let added = 0;
      let duplicates = 0;
      for (const saved of manifest.books) {
        const result = await library.importFile(`file://${directory}/${saved.fileName}`, saved.title, saved.author);
        if (result.duplicate) { duplicates++; }
        else {
          await library.restoreBookMetadata(result.book.id, saved);
          if (saved.coverPath && covers.has(saved.coverPath)) { await library.setCoverBytes(result.book.id, covers.get(saved.coverPath)!, false); }
          if (saved.customCoverPath && covers.has(saved.customCoverPath)) { await library.setCoverBytes(result.book.id, covers.get(saved.customCoverPath)!); }
          added++;
        }
      }
      for (const bookmark of bookmarks) {
        const book = library.find(bookmark.bookId);
        if (book && bookmark.offset <= book.characterCount && !library.bookmarks.some((item: ReadingBookmark) => item.key === bookmark.key)) {
          await library.addBookmark(bookmark);
        }
      }
      await reading.merge(records);
      let notesAdded = 0;
      if (manifest.notes && manifest.notes.length > 0) {
        if (!notes.ready) { await notes.initialize(context); }
        notesAdded = await notes.mergeRecords(manifest.notes);
      }
      return new RestoreResult(added, duplicates, notesAdded);
    } finally { if (fs.accessSync(directory)) { await fs.rmdir(directory); } }
  }
}
