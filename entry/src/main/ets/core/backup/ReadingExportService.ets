import { BookItem } from '../library/BookItem';
import { ReadingBookmark } from '../library/ReadingBookmark';
import { ReadingNote, ReadingNoteCatalog, ReadingNoteRecord } from '../reading/ReadingNoteModels';

export interface ExportReadingSummary {
  totalSeconds: number;
  totalPages: number;
  streakDays: number;
}

export interface ExportBookEntry {
  id: string;
  title: string;
  author: string;
  format: string;
  progressPercent: number;
  mediaType: string;
}

export interface ExportBookmarkEntry {
  bookId: string;
  chapter: string;
  excerpt: string;
  offset: number;
  createdAt: number;
}

export interface ReadingDataExportPayload {
  version: number;
  app: string;
  exportedAt: string;
  summary: ExportReadingSummary;
  books: ExportBookEntry[];
  bookmarks: ExportBookmarkEntry[];
  notes: ReadingNoteRecord[];
}

export function formatBookFormat(fileName: string): string {
  const lower = fileName.toLowerCase();
  if (lower.endsWith('.epub')) { return 'EPUB'; }
  if (lower.endsWith('.pdf')) { return 'PDF'; }
  return 'TXT';
}

export function formatDurationMinutes(seconds: number): string {
  const safe = Number.isFinite(seconds) && seconds > 0 ? Math.floor(seconds) : 0;
  const hours = Math.floor(safe / 3600);
  const mins = Math.floor((safe % 3600) / 60);
  if (hours > 0) { return `${hours} 小时 ${mins} 分钟`; }
  return `${mins} 分钟`;
}

export class ReadingExportService {
  static buildPayload(
    books: BookItem[],
    bookmarks: ReadingBookmark[],
    notes: ReadingNote[],
    summary: ExportReadingSummary,
    exportedAt: string = new Date().toISOString()
  ): ReadingDataExportPayload {
    const bookEntries: ExportBookEntry[] = books.map((book: BookItem): ExportBookEntry => ({
      id: book.id,
      title: book.title,
      author: book.author,
      format: formatBookFormat(book.fileName),
      progressPercent: Math.round(Math.max(0, Math.min(1, book.progress)) * 100),
      mediaType: book.mediaType
    }));
    const bookmarkEntries: ExportBookmarkEntry[] = bookmarks.map((item: ReadingBookmark): ExportBookmarkEntry => ({
      bookId: item.bookId,
      chapter: item.chapter,
      excerpt: item.excerpt,
      offset: item.offset,
      createdAt: item.createdAt
    }));
    const sortedNotes = ReadingNoteCatalog.filter(notes).map((item: ReadingNote) => item.toRecord());
    return {
      version: 1,
      app: '元知鸿蒙版',
      exportedAt,
      summary,
      books: bookEntries,
      bookmarks: bookmarkEntries,
      notes: sortedNotes
    };
  }

  static buildJson(
    books: BookItem[],
    bookmarks: ReadingBookmark[],
    notes: ReadingNote[],
    summary: ExportReadingSummary,
    exportedAt: string = new Date().toISOString()
  ): string {
    return JSON.stringify(ReadingExportService.buildPayload(books, bookmarks, notes, summary, exportedAt), null, 2);
  }

  static buildMarkdown(
    books: BookItem[],
    bookmarks: ReadingBookmark[],
    notes: ReadingNote[],
    summary: ExportReadingSummary,
    exportedAt: string = new Date().toISOString()
  ): string {
    const lines: string[] = [
      '# 元知阅读数据导出',
      '',
      `- 导出时间：${exportedAt}`,
      `- 累计阅读时长：${formatDurationMinutes(summary.totalSeconds)}`,
      `- 累计翻页数：${Math.max(0, Math.floor(summary.totalPages))} 页`,
      `- 连续阅读天数：${Math.max(0, Math.floor(summary.streakDays))} 天`,
      `- 书库藏书：${books.length} 本 · 书签：${bookmarks.length} 个 · 笔记：${notes.length} 条`,
      ''
    ];

    lines.push('## 书库清单', '');
    if (books.length === 0) {
      lines.push('（暂无书籍）', '');
    } else {
      for (const book of books) {
        const pct = Math.round(Math.max(0, Math.min(1, book.progress)) * 100);
        lines.push(`- **${book.title}**（${book.author} · ${formatBookFormat(book.fileName)} · 进度 ${pct}%）`);
      }
      lines.push('');
    }

    if (bookmarks.length > 0) {
      const titles = new Map<string, string>();
      for (const book of books) { titles.set(book.id, book.title); }
      lines.push('## 书签记录', '');
      for (const item of bookmarks) {
        const name = titles.get(item.bookId) || '未知书籍';
        lines.push(`- **${name}** · ${item.chapter}：${item.excerpt || '（无摘录）'}`);
      }
      lines.push('');
    }

    if (notes.length > 0) {
      lines.push('## 划线与笔记', '');
      const notesMd = ReadingNoteCatalog.toMarkdown(notes, '划线与笔记').split('\n').slice(2).join('\n');
      lines.push(notesMd.trim(), '');
    }

    return lines.join('\n').trim() + '\n';
  }
}
