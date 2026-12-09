/** Shelf media classes. `source` is a book saved offline from a book source. */
export type ShelfMediaType = 'ebook' | 'source' | 'comic' | 'audio';

/** Shared, immutable book metadata. Sample records have no local file. */
export class BookItem {
  readonly title: string;
  readonly author: string;
  readonly progress: number;
  readonly coverTop: string;
  readonly coverBottom: string;
  readonly id: string;
  readonly fileName: string;
  readonly encoding: string;
  readonly characterCount: number;
  readonly readOffset: number;
  readonly importedAt: number;
  readonly lastReadAt: number;
  readonly coverPath: string;
  readonly customCoverPath: string;
  /** Position in the manual shelf order; 0 is an unplaced book, shown before every arranged one. */
  readonly sortOrder: number;
  /** Shelf group id, or '' while the book sits in no group. */
  readonly folderId: string;
  readonly mediaType: ShelfMediaType;

  constructor(title: string, author: string, progress: number, coverTop: string, coverBottom: string,
    id: string = '', fileName: string = '', encoding: string = '', characterCount: number = 0,
    readOffset: number = 0, importedAt: number = 0, lastReadAt: number = 0, coverPath: string = '',
    customCoverPath: string = '', sortOrder: number = 0, folderId: string = '', mediaType: string = '') {
    this.title = title;
    this.author = author;
    this.progress = progress;
    this.coverTop = coverTop;
    this.coverBottom = coverBottom;
    this.id = id || `sample:${title}`;
    this.fileName = fileName;
    this.encoding = encoding;
    this.characterCount = characterCount;
    this.readOffset = readOffset;
    this.importedAt = importedAt;
    this.lastReadAt = lastReadAt;
    this.coverPath = coverPath;
    this.customCoverPath = customCoverPath;
    this.sortOrder = Number.isFinite(sortOrder) ? Math.max(0, Math.floor(sortOrder)) : 0;
    this.folderId = typeof folderId === 'string' ? folderId.slice(0, 64) : '';
    this.mediaType = BookItem.media(mediaType, fileName);
  }

  /** A stored class wins when it is one of the four; otherwise a local TXT / EPUB / PDF file is an ebook. */
  static media(value: string, fileName: string): ShelfMediaType {
    if (value === 'ebook') { return 'ebook'; }
    if (value === 'source') { return 'source'; }
    if (value === 'comic') { return 'comic'; }
    if (value === 'audio') { return 'audio'; }
    return /\.(txt|epub|pdf)$/i.test(fileName) ? 'ebook' : 'source';
  }

  isPdf(): boolean {
    return /\.pdf$/i.test(this.fileName);
  }

  withPosition(offset: number, finished: boolean): BookItem {
    const position = Math.max(0, Math.min(offset, this.characterCount));
    return new BookItem(this.title, this.author,
      finished ? 1 : position / Math.max(1, this.characterCount), this.coverTop, this.coverBottom,
      this.id, this.fileName, this.encoding, this.characterCount, position, this.importedAt, Date.now(), this.coverPath,
      this.customCoverPath, this.sortOrder, this.folderId, this.mediaType);
  }

  withMetadata(title: string, author: string, completed: boolean = this.progress >= 1): BookItem {
    return new BookItem(title.trim() || this.title, author.trim() || '未知作者',
      completed ? 1 : Math.min(0.999, this.readOffset / Math.max(1, this.characterCount)), this.coverTop, this.coverBottom,
      this.id, this.fileName, this.encoding, this.characterCount, this.readOffset, this.importedAt, this.lastReadAt,
      this.coverPath, this.customCoverPath, this.sortOrder, this.folderId, this.mediaType);
  }

  withCovers(original: string, custom: string = this.customCoverPath): BookItem {
    return new BookItem(this.title, this.author, this.progress, this.coverTop, this.coverBottom,
      this.id, this.fileName, this.encoding, this.characterCount, this.readOffset, this.importedAt, this.lastReadAt,
      original, custom, this.sortOrder, this.folderId, this.mediaType);
  }

  /** Shelf organization changes no reading state. */
  withShelf(sortOrder: number = this.sortOrder, folderId: string = this.folderId,
    mediaType: string = this.mediaType): BookItem {
    return new BookItem(this.title, this.author, this.progress, this.coverTop, this.coverBottom,
      this.id, this.fileName, this.encoding, this.characterCount, this.readOffset, this.importedAt, this.lastReadAt,
      this.coverPath, this.customCoverPath, sortOrder, folderId, mediaType);
  }
}
