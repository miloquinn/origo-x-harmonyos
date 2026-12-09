import { TextDocument } from './TextDocument';

export class TextMatch {
  readonly offset: number;
  readonly chapter: string;
  readonly before: string;
  readonly match: string;
  readonly after: string;
  constructor(offset: number, chapter: string, before: string, match: string, after: string) {
    this.offset = offset; this.chapter = chapter; this.before = before; this.match = match; this.after = after;
  }
}

/** Search continuous chunks too, so a match crossing a bounded Text node is still found. */
export class TextSearch {
  static async find(document: TextDocument, query: string, cancelled: () => boolean = () => false): Promise<TextMatch[]> {
    const keyword = query.trim();
    if (!keyword || keyword.length > 100) { return []; }
    const pattern = new RegExp(keyword.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'giu');
    const matches: TextMatch[] = [];
    let chapterIndex: number = 0;
    for (let index: number = 0; index < document.paragraphs.length; index++) {
      if (cancelled()) { return []; }
      while (chapterIndex + 1 < document.chapters.length && document.chapters[chapterIndex + 1].paragraphIndex <= index) {
        chapterIndex++;
      }
      const paragraph = document.paragraphs[index];
      if (paragraph.image) { continue; }
      let text = paragraph.text;
      let end = index;
      while (end + 1 < document.paragraphs.length &&
        document.paragraphs[end + 1].offset === document.paragraphs[end].offset + document.paragraphs[end].text.length &&
        !document.paragraphs[end + 1].image && text.length < paragraph.text.length + keyword.length + 40) {
        text += document.paragraphs[++end].text;
      }
      pattern.lastIndex = 0;
      let found = pattern.exec(text);
      while (found && found.index < paragraph.text.length) {
        const cursor = found.index;
        const length = found[0].length;
        matches.push(new TextMatch(paragraph.offset + cursor, document.chapters[chapterIndex]?.title ?? '正文',
          text.slice(Math.max(0, cursor - 24), cursor), text.slice(cursor, cursor + length),
          text.slice(cursor + length, cursor + length + 48)));
        if (matches.length >= 200) { return matches; }
        found = pattern.exec(text);
      }
      if (index % 128 === 0) { await new Promise<void>((resolve) => setTimeout(resolve, 0)); }
    }
    return matches;
  }
}
