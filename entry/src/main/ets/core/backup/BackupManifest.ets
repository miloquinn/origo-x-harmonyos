import { BookItem } from '../library/BookItem';
import { ReadingBookmark } from '../library/ReadingBookmark';
import { ReadingDay } from '../reading/ReadingLedger';
import { ReadingNoteRecord } from '../reading/ReadingNoteModels';

export class LibrarySnapshot {
  readonly books: BookItem[];
  readonly bookmarks: ReadingBookmark[];
  constructor(books: BookItem[], bookmarks: ReadingBookmark[]) { this.books = books; this.bookmarks = bookmarks; }
}
export interface BackupManifest {
  format: string;
  version: number;
  createdAt: number;
  books: BookItem[];
  bookmarks: ReadingBookmark[];
  reading: ReadingDay[];
  notes?: ReadingNoteRecord[];
}
export class BackupValidation {
  static parse(raw: string): BackupManifest {
    const value = JSON.parse(raw) as BackupManifest;
    if (!value || value.format !== 'origo-harmony-library' || ![1, 2].includes(value.version) || !Array.isArray(value.books) ||
      value.books.length > 2000 || !Array.isArray(value.bookmarks) || !Array.isArray(value.reading) ||
      (value.notes !== undefined && !Array.isArray(value.notes))) {
      throw new Error('请选择元知鸿蒙版导出的书库备份');
    }
    const ids = new Set<string>();
    for (const book of value.books) {
      if (!book || !/^[a-f0-9]{64}$/.test(book.id) || ids.has(book.id) ||
        (book.fileName !== `${book.id}.txt` && book.fileName !== `${book.id}.epub` && book.fileName !== `${book.id}.pdf`) ||
        typeof book.title !== 'string' || !book.title.trim() || typeof book.author !== 'string' ||
        !Number.isFinite(book.readOffset) || book.readOffset < 0 || !Number.isFinite(book.characterCount) || book.characterCount < 1) {
        throw new Error('备份中的书籍记录损坏');
      }
      if (value.version === 2 && ((book.coverPath && book.coverPath !== `${book.id}.source-cover.jpg`) ||
        (book.customCoverPath && book.customCoverPath !== `${book.id}.cover.jpg`) ||
        (book.coverPath && book.fileName.endsWith('.epub')))) { throw new Error('备份中的封面记录损坏'); }
      ids.add(book.id);
    }
    return value;
  }
}
