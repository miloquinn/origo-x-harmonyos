/** Bookmarks use normalized UTF-16 offsets, shared by scrolling and pagination. */
export class ReadingBookmark {
  readonly bookId: string;
  readonly offset: number;
  readonly chapter: string;
  readonly excerpt: string;
  readonly createdAt: number;
  /** Optional Sync V3 record UID preserved across round-trips (e.g. Flutter UUIDv4 bookmarks). */
  readonly syncUid: string;
  constructor(bookId: string, offset: number, chapter: string, excerpt: string,
    createdAt: number = Date.now(), syncUid: string = '') {
    this.bookId = bookId; this.offset = Math.max(0, Math.floor(offset));
    this.chapter = chapter.slice(0, 200); this.excerpt = excerpt.slice(0, 160);
    this.createdAt = Math.max(0, Math.floor(createdAt));
    this.syncUid = typeof syncUid === 'string' ? syncUid.trim().slice(0, 128) : '';
  }
  get key(): string { return `${this.bookId}:${this.offset}`; }

  static restore(raw: string): ReadingBookmark[] {
    const values = JSON.parse(raw) as ReadingBookmark[];
    if (!Array.isArray(values) || values.length > 10000) { throw new Error('书签记录无法读取'); }
    const seen = new Set<string>();
    const result: ReadingBookmark[] = [];
    for (const value of values) {
      if (!value || !/^[a-f0-9]{64}$/i.test(value.bookId) || !Number.isFinite(value.offset) || value.offset < 0 ||
        typeof value.chapter !== 'string' || typeof value.excerpt !== 'string' || !Number.isFinite(value.createdAt)) { continue; }
      const bookmark = new ReadingBookmark(
        value.bookId,
        value.offset,
        value.chapter,
        value.excerpt,
        value.createdAt,
        typeof value.syncUid === 'string' ? value.syncUid : ''
      );
      if (!seen.has(bookmark.key)) { result.push(bookmark); seen.add(bookmark.key); }
    }
    return result;
  }
}
