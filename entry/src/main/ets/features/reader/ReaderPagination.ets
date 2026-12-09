import { TextDocument } from '../../core/library/TextDocument';
import { ReaderType, Spacing } from '../../core/theme/Tokens';

export type ReaderMeasure = (text: string, heading: boolean, indent?: boolean) => number;

export class ReaderFragment {
  readonly text: string;
  readonly offset: number;
  readonly paragraphIndex: number;
  readonly heading: boolean;
  readonly top: number;
  readonly bottom: number;
  readonly height: number;
  readonly image: string;
  readonly firstLine: boolean;
  constructor(text: string, offset: number, paragraphIndex: number,
    heading: boolean, top: number, bottom: number, height: number, image: string = '',
    firstLine: boolean = true) {
    this.text = text; this.offset = offset; this.paragraphIndex = paragraphIndex;
    this.heading = heading; this.top = top; this.bottom = bottom; this.height = height;
    this.image = image; this.firstLine = firstLine;
  }
}

export class ReaderLeaf {
  readonly chapterIndex: number;
  readonly pageIndex: number;
  readonly fragments: ReaderFragment[];
  constructor(chapterIndex: number, pageIndex: number, fragments: ReaderFragment[]) {
    this.chapterIndex = chapterIndex; this.pageIndex = pageIndex; this.fragments = fragments;
  }
  get offset(): number { return this.fragments[0].offset; }
  get endOffset(): number {
    const last = this.fragments[this.fragments.length - 1];
    return last.offset + last.text.length;
  }
  get lastParagraph(): number { return this.fragments[this.fragments.length - 1].paragraphIndex; }
}

/** Native text metrics determine page breaks. Only nearby chapters are retained. */
export class ReaderPagination {
  private cache: Map<number, ReaderLeaf[]> = new Map();
  private active: boolean = true;
  private document: TextDocument;
  private height: number;
  private measure: ReaderMeasure;
  private paragraphGap: number;
  constructor(document: TextDocument, height: number, measure: ReaderMeasure, paragraphGap: number = ReaderType.paragraphGap) {
    this.document = document; this.height = height; this.measure = measure; this.paragraphGap = paragraphGap;
  }

  dispose(): void { this.active = false; this.cache.clear(); }

  async locate(offset: number): Promise<ReaderLeaf> {
    const paragraph = this.document.paragraphAt(offset);
    let chapter: number = 0;
    for (let index: number = 1; index < this.document.chapters.length; index++) {
      if (this.document.chapters[index].paragraphIndex > paragraph) { break; }
      chapter = index;
    }
    const pages = await this.chapter(chapter);
    let index: number = 0;
    while (index + 1 < pages.length && pages[index + 1].offset <= offset) { index++; }
    return pages[index];
  }

  async neighbour(page: ReaderLeaf, direction: number): Promise<ReaderLeaf | undefined> {
    const pages = await this.chapter(page.chapterIndex);
    const index = page.pageIndex + direction;
    if (index >= 0 && index < pages.length) { return pages[index]; }
    const chapter = page.chapterIndex + direction;
    if (chapter < 0 || chapter >= this.document.chapters.length) { return undefined; }
    const adjacent = await this.chapter(chapter);
    return direction > 0 ? adjacent[0] : adjacent[adjacent.length - 1];
  }

  async count(chapter: number): Promise<number> { return (await this.chapter(chapter)).length; }

  private async chapter(index: number): Promise<ReaderLeaf[]> {
    if (!this.active) { throw new Error('页面加载已取消'); }
    const cached = this.cache.get(index);
    if (cached) {
      this.cache.delete(index);
      this.cache.set(index, cached);
      return cached;
    }
    const start = this.document.chapters[index].paragraphIndex;
    const end = this.document.chapters[index + 1]?.paragraphIndex ?? this.document.paragraphs.length;
    const pages: ReaderLeaf[] = [];
    let fragments: ReaderFragment[] = [];
    let used: number = 0;
    let work: number = 0;
    for (let paragraph: number = start; paragraph < end; paragraph++) {
      const source = this.document.paragraphs[paragraph];
      if (source.image) {
        const imageHeight = Math.min(ReaderType.imageHeight, this.height);
        const gap = fragments.length > 0 ? this.paragraphGap : 0;
        if (used + gap + imageHeight > this.height && fragments.length > 0) {
          pages.push(new ReaderLeaf(index, pages.length, fragments));
          fragments = [];
          used = 0;
        }
        used += (fragments.length > 0 ? this.paragraphGap : 0) + imageHeight;
        fragments.push(new ReaderFragment(source.text, source.offset, paragraph, false, 0, 0, imageHeight, source.image));
        continue;
      }
      // Bisect code points rather than UTF-16 units, preserving surrogate pairs at every page break.
      const points: string[] = Array.from(source.text);
      let cursor: number = 0;
      let offset: number = source.offset;
      while (cursor < points.length) {
        if (!this.active) { throw new Error('页面加载已取消'); }
        const heading = source.heading && cursor === 0;
        const firstLine = !source.heading && cursor === 0;
        const top = heading ? Spacing.xl : 0;
        const bottom = heading ? Spacing.md : 0;
        const gap = fragments.length > 0 ? this.paragraphGap : 0;
        const available = this.height - used - gap - top - bottom;
        let low: number = 0;
        let high: number = points.length - cursor;
        while (low < high) {
          const middle = Math.ceil((low + high) / 2);
          const measured = this.measure(points.slice(cursor, cursor + middle).join(''), heading, firstLine);
          if (measured <= available) { low = middle; } else { high = middle - 1; }
        }
        if (low === 0) {
          if (fragments.length === 0) { throw new Error('当前窗口太小，请扩大窗口或减小字号'); }
          pages.push(new ReaderLeaf(index, pages.length, fragments));
          fragments = [];
          used = 0;
          continue;
        }
        const text = points.slice(cursor, cursor + low).join('');
        const height = this.measure(text, heading, firstLine);
        fragments.push(new ReaderFragment(text, offset, paragraph, heading, top, bottom, height, '', firstLine));
        used += gap + top + bottom + height;
        cursor += low;
        offset += text.length;
        if (cursor < points.length) {
          pages.push(new ReaderLeaf(index, pages.length, fragments));
          fragments = [];
          used = 0;
        }
        // Long chapters yield to the UI and can be cancelled by resize, navigation or a font change.
        if (++work % 64 === 0) { await new Promise<void>((resolve) => setTimeout(resolve, 0)); }
      }
    }
    if (fragments.length > 0) { pages.push(new ReaderLeaf(index, pages.length, fragments)); }
    if (!this.active) { throw new Error('页面加载已取消'); }
    this.cache.set(index, pages);
    if (this.cache.size > 5) {
      const oldest = Array.from(this.cache.keys())[0];
      if (oldest !== undefined) { this.cache.delete(oldest); }
    }
    return pages;
  }
}
