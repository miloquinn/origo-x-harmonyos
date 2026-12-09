export type ReadingNoteType = 'highlight' | 'underline' | 'note';

export interface NoteColorOption {
  id: string;
  label: string;
  hex: string;
}

export interface ReadingNoteRecord {
  id: string;
  bookId: string;
  bookTitle: string;
  chapter: string;
  excerpt: string;
  note: string;
  type: ReadingNoteType;
  color: string;
  offset: number;
  createdAt: number;
  updatedAt: number;
}

export interface ReadingNoteStats {
  total: number;
  highlights: number;
  underlines: number;
  notes: number;
  books: number;
}

export interface ReadingNoteExportPayload {
  version: number;
  exportedAt: string;
  count: number;
  notes: ReadingNoteRecord[];
}

export const NOTE_COLOR_PRESETS: NoteColorOption[] = [
  { id: 'amber', label: '暖黄', hex: '#F6D365' },
  { id: 'mint', label: '薄荷', hex: '#8FD3A8' },
  { id: 'sky', label: '晴蓝', hex: '#8CC5F8' },
  { id: 'rose', label: '浅粉', hex: '#F5A9B8' },
  { id: 'lavender', label: '薰衣草', hex: '#C3A6F5' }
];

export const DEFAULT_NOTE_COLOR: string = '#F6D365';
export const MAX_READING_NOTES: number = 2000;

export function normalizeNoteType(value: string): ReadingNoteType {
  if (value === 'underline') { return 'underline'; }
  if (value === 'note') { return 'note'; }
  return 'highlight';
}

export function noteTypeLabel(type: ReadingNoteType): string {
  if (type === 'underline') { return '下划线'; }
  if (type === 'note') { return '笔记'; }
  return '高亮';
}

export function normalizeNoteColor(value: string): string {
  const trimmed = value.trim();
  if (/^#[0-9A-Fa-f]{6}$/.test(trimmed)) { return trimmed.toUpperCase(); }
  if (/^[0-9A-Fa-f]{6}$/.test(trimmed)) { return `#${trimmed.toUpperCase()}`; }
  return DEFAULT_NOTE_COLOR;
}

export class ReadingNote {
  readonly id: string;
  readonly bookId: string;
  readonly bookTitle: string;
  readonly chapter: string;
  readonly excerpt: string;
  readonly note: string;
  readonly type: ReadingNoteType;
  readonly color: string;
  readonly offset: number;
  readonly createdAt: number;
  readonly updatedAt: number;

  constructor(
    id: string,
    bookId: string,
    bookTitle: string,
    chapter: string,
    excerpt: string,
    note: string,
    type: ReadingNoteType = 'highlight',
    color: string = DEFAULT_NOTE_COLOR,
    offset: number = 0,
    createdAt: number = Date.now(),
    updatedAt: number = createdAt
  ) {
    this.id = id.trim() || `note-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    this.bookId = bookId.trim();
    this.bookTitle = bookTitle.trim() || '未命名书籍';
    this.chapter = chapter.trim() || '正文';
    this.excerpt = excerpt.trim().slice(0, 600);
    this.note = note.trim().slice(0, 2000);
    this.type = normalizeNoteType(type);
    this.color = normalizeNoteColor(color);
    this.offset = Number.isFinite(offset) ? Math.max(0, Math.floor(offset)) : 0;
    this.createdAt = Number.isFinite(createdAt) && createdAt > 0 ? Math.floor(createdAt) : Date.now();
    this.updatedAt = Number.isFinite(updatedAt) && updatedAt > 0 ? Math.floor(updatedAt) : this.createdAt;
  }

  withEdit(note: string, type: ReadingNoteType = this.type, color: string = this.color, updatedAt: number = Date.now()): ReadingNote {
    return new ReadingNote(
      this.id,
      this.bookId,
      this.bookTitle,
      this.chapter,
      this.excerpt,
      note,
      type,
      color,
      this.offset,
      this.createdAt,
      updatedAt
    );
  }

  toRecord(): ReadingNoteRecord {
    return {
      id: this.id,
      bookId: this.bookId,
      bookTitle: this.bookTitle,
      chapter: this.chapter,
      excerpt: this.excerpt,
      note: this.note,
      type: this.type,
      color: this.color,
      offset: this.offset,
      createdAt: this.createdAt,
      updatedAt: this.updatedAt
    };
  }

  static fromRecord(raw: Partial<ReadingNoteRecord> | undefined): ReadingNote | undefined {
    if (!raw || typeof raw.bookId !== 'string' || !raw.bookId.trim()) { return undefined; }
    const excerpt = typeof raw.excerpt === 'string' ? raw.excerpt.trim() : '';
    const note = typeof raw.note === 'string' ? raw.note.trim() : '';
    if (!excerpt && !note) { return undefined; }
    return new ReadingNote(
      typeof raw.id === 'string' ? raw.id : '',
      raw.bookId,
      typeof raw.bookTitle === 'string' ? raw.bookTitle : '未命名书籍',
      typeof raw.chapter === 'string' ? raw.chapter : '正文',
      excerpt,
      note,
      normalizeNoteType(typeof raw.type === 'string' ? raw.type : 'highlight'),
      typeof raw.color === 'string' ? raw.color : DEFAULT_NOTE_COLOR,
      typeof raw.offset === 'number' ? raw.offset : 0,
      typeof raw.createdAt === 'number' ? raw.createdAt : Date.now(),
      typeof raw.updatedAt === 'number' ? raw.updatedAt : Date.now()
    );
  }
}

export class ReadingNoteCatalog {
  static filter(
    notes: ReadingNote[],
    query: string = '',
    typeFilter: string = 'all',
    bookId: string = ''
  ): ReadingNote[] {
    const keyword = query.trim().toLowerCase();
    const targetBook = bookId.trim();
    const filtered: ReadingNote[] = [];
    for (const item of notes) {
      if (targetBook && item.bookId !== targetBook) { continue; }
      if (typeFilter !== 'all' && item.type !== typeFilter) { continue; }
      if (keyword) {
        const hay = `${item.bookTitle}\n${item.chapter}\n${item.excerpt}\n${item.note}`.toLowerCase();
        if (!hay.includes(keyword)) { continue; }
      }
      filtered.push(item);
    }
    filtered.sort((a: ReadingNote, b: ReadingNote) => b.updatedAt - a.updatedAt);
    return filtered;
  }

  static stats(notes: ReadingNote[]): ReadingNoteStats {
    let highlights = 0;
    let underlines = 0;
    let noteCount = 0;
    const bookIds = new Set<string>();
    for (const item of notes) {
      bookIds.add(item.bookId);
      if (item.type === 'underline') {
        underlines++;
      } else if (item.type === 'note') {
        noteCount++;
      } else {
        highlights++;
      }
    }
    return {
      total: notes.length,
      highlights,
      underlines,
      notes: noteCount,
      books: bookIds.size
    };
  }

  static formatDate(timestamp: number): string {
    const date = new Date(timestamp);
    const y = date.getFullYear();
    const m = `${date.getMonth() + 1}`.padStart(2, '0');
    const d = `${date.getDate()}`.padStart(2, '0');
    const hh = `${date.getHours()}`.padStart(2, '0');
    const mm = `${date.getMinutes()}`.padStart(2, '0');
    return `${y}-${m}-${d} ${hh}:${mm}`;
  }

  static toMarkdown(notes: ReadingNote[], heading: string = '元知阅读笔记'): string {
    const sorted = ReadingNoteCatalog.filter(notes);
    const lines: string[] = [`# ${heading}`, ''];
    const summary = ReadingNoteCatalog.stats(sorted);
    lines.push(`> 共 ${summary.books} 本书，${summary.total} 条记录（高亮 ${summary.highlights} · 下划线 ${summary.underlines} · 笔记 ${summary.notes}）。`);
    lines.push('');
    let currentBook = '';
    for (const item of sorted) {
      if (item.bookTitle !== currentBook) {
        currentBook = item.bookTitle;
        lines.push(`## ${currentBook}`, '');
      }
      lines.push(`### [${noteTypeLabel(item.type)}] ${item.chapter}`);
      lines.push('');
      if (item.excerpt) {
        lines.push(`> ${item.excerpt.replace(/\r?\n/g, '\n> ')}`);
        lines.push('');
      }
      if (item.note) {
        lines.push(item.note);
        lines.push('');
      }
      lines.push(`- 记录时间：${ReadingNoteCatalog.formatDate(item.updatedAt)}`);
      lines.push('');
    }
    return lines.join('\n').trim() + '\n';
  }

  static toJsonExport(notes: ReadingNote[], exportedAt: string = new Date().toISOString()): string {
    const sorted = ReadingNoteCatalog.filter(notes);
    const payload: ReadingNoteExportPayload = {
      version: 1,
      exportedAt,
      count: sorted.length,
      notes: sorted.map((item: ReadingNote) => item.toRecord())
    };
    return JSON.stringify(payload, null, 2);
  }
}
