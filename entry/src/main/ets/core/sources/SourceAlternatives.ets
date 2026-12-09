import { SourceStore } from './SourceStore';
import { SourceSummary, SourceSelection, SourcePage, SourceChapter } from './SourceModels';
import { SourceApi } from './SourceApi';

/** One candidate replacement found in another source. */
export class SourceAlternative {
  readonly selection: SourceSelection;
  readonly sourceName: string;
  readonly exactTitle: boolean;
  readonly authorMatches: boolean;
  constructor(selection: SourceSelection, sourceName: string, exactTitle: boolean,
    authorMatches: boolean = false) {
    this.selection = selection;
    this.sourceName = sourceName;
    this.exactTitle = exactTitle;
    this.authorMatches = authorMatches;
  }
  get key(): string { return this.selection.key; }
}

/** A candidate that has been proven readable before the user migrates to it. */
export class SourceAlternativeCheck {
  readonly alternative: SourceAlternative;
  readonly chapters: number;
  readonly elapsedMs: number;
  readonly firstChapterTitle: string;
  readonly catalog: SourceChapter[];
  constructor(alternative: SourceAlternative, chapters: number, elapsedMs: number,
    firstChapterTitle: string, catalog: SourceChapter[] = []) {
    this.alternative = alternative;
    this.chapters = chapters;
    this.elapsedMs = elapsedMs;
    this.firstChapterTitle = firstChapterTitle;
    this.catalog = catalog;
  }
  get readable(): boolean { return this.chapters > 0; }
}

export class SourceAlternativeError extends Error {
  readonly alternative: SourceAlternative;
  constructor(alternative: SourceAlternative, message: string) {
    super(message);
    this.alternative = alternative;
  }
}

/** Bounded work: a replacement search must never fan out across every enabled source. */
const MAX_ALTERNATIVE_SOURCES: number = 8;
/** A book found far down a result page is usually a different edition, not the same book. */
const MAX_RESULTS_PER_SOURCE: number = 20;

function normalizeTitle(value: string): string {
  return value.trim()
    .replace(/[\s\u3000]+/g, '')
    .replace(/[（(【\[][^）)】\]]{0,40}[）)】\]]/g, '')
    .replace(/[·・:：\-—_.,，。！!？?《》"'"'']/g, '')
    .toLowerCase();
}

function parseChineseInt(raw: string): number {
  const digits: Record<string, number> = {
    '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9
  };
  const units: Record<string, number> = { '十': 10, '百': 100, '千': 1000, '万': 10000 };
  let total = 0;
  let section = 0;
  let num = 0;
  for (const ch of raw) {
    if (digits[ch] !== undefined) { num = digits[ch]; }
    else if (units[ch] !== undefined) {
      const unit = units[ch];
      if (unit === 10000) { total += (section + num) * unit; section = 0; }
      else { section += (num === 0 && unit === 10 ? 1 : num) * unit; }
      num = 0;
    } else { return -1; }
  }
  return total + section + num;
}

function extractChapterNumber(title: string): number {
  const arabic = title.match(/(?:第\s*(\d{1,6})\s*[章回节卷篇话]|^\s*(\d{1,6})[\s.、:：\-—])/);
  if (arabic) {
    const val = Number(arabic[1] || arabic[2]);
    if (Number.isSafeInteger(val) && val > 0) { return val; }
  }
  const chinese = title.match(/第\s*([零〇一二两三四五六七八九十百千万]{1,12})\s*[章回节卷篇话]/);
  if (chinese) {
    const val = parseChineseInt(chinese[1]);
    if (val > 0) { return val; }
  }
  return -1;
}

/**
 * Finds the same book in other sources.
 *
 * Why this lives in core: "which other source has this book" is a source-domain question
 * with its own dedupe/ranking rules. Putting it in a page would duplicate the logic and
 * force every future caller (reader fallback, shelf update) to re-implement it.
 *
 * Ranking is deliberately simple and explainable: exact normalized title first, then a
 * title that contains the query, then anything else. Author agreement promotes a match.
 */
export class SourceAlternatives {
  private readonly store: SourceStore;
  private readonly api: SourceApi;
  constructor(store: SourceStore = SourceStore.shared, api?: SourceApi) {
    this.store = store;
    this.api = api ?? new SourceApi();
  }

  /**
   * Searches other enabled sources for the same title.
   * @param current the selection being replaced; its own source is skipped.
   * @param limit maximum candidates returned after ranking.
   */
  async find(current: SourceSelection, limit: number = 8): Promise<SourceAlternative[]> {
    const title = current.book.title;
    const author = current.book.author;
    const normalized = normalizeTitle(title);
    if (!normalized) { return []; }

    const sources: SourceSummary[] = this.store.enabled
      .filter((source: SourceSummary) => source.hasSearch && source.key !== current.source.key)
      .slice(0, MAX_ALTERNATIVE_SOURCES);
    if (sources.length === 0) { return []; }

    const found: SourceAlternative[] = [];
    const seen: Set<string> = new Set();
    await Promise.all(sources.map(async (summary: SourceSummary): Promise<void> => {
      try {
        const source = await this.store.source(summary.key);
        const page: SourcePage = await this.api.search(source, title, 1);
        const books = page.books.slice(0, MAX_RESULTS_PER_SOURCE);
        for (const selection of books) {
          const candidate = normalizeTitle(selection.book.title);
          if (!candidate) { continue; }
          // Strict matching, driven by real observations: many sources ignore the query and
          // return homepage entries ("三体" -> "九星霸体诀"), and sequels share the prefix
          // ("三体" -> "三体文明"). normalizeTitle already strips bracket suffixes, so a
          // plain equality check covers editions like "三体（全集）" without accepting
          // different works. Anything more permissive produced wrong books in practice.
          const sameAuthor = !!author.trim() && selection.book.author.trim() === author.trim();
          if (candidate !== normalized) { continue; }
          const key = candidate + '|' + selection.book.author.trim();
          if (seen.has(key)) { continue; }
          seen.add(key);
          found.push(new SourceAlternative(selection, summary.name, sameAuthor, sameAuthor));
        }
      } catch (_) {
        // A failing source must not hide results from the others.
      }
    }));

    return found
      .sort((first: SourceAlternative, second: SourceAlternative) =>
        Number(second.exactTitle) - Number(first.exactTitle))
      .slice(0, limit);
  }

  /**
   * Proves a candidate is actually readable before the user commits to it.
   *
   * The Flutter version does the same: a migration that lands in another dead source is
   * worse than no migration at all. Only the catalog is fetched, never a chapter body,
   * so the cost is one request.
   */
  async verify(alternative: SourceAlternative): Promise<SourceAlternativeCheck> {
    const started = Date.now();
    const chapters: SourceChapter[] = await this.api.catalog(alternative.selection);
    // SourceChapter carries an opaque stable id, not a URL; a chapter is usable when it
    // has an id and a title. Volumes are structural rows, not readable chapters.
    const usable: SourceChapter[] = chapters.filter((chapter: SourceChapter) =>
      !!chapter.id && !chapter.isVolume && !!chapter.title.trim());
    if (usable.length === 0) {
      throw new SourceAlternativeError(alternative, '该书源暂时无法读取目录');
    }
    return new SourceAlternativeCheck(alternative, usable.length, Date.now() - started,
      usable[0].title, usable);
  }

  /** Aligns the current reading chapter to the verified target catalog without losing progress. */
  static matchChapterIndex(catalog: SourceChapter[], currentTitle: string, currentIndex: number): number {
    if (catalog.length === 0) { return 0; }
    const normalized = normalizeTitle(currentTitle);
    if (normalized) {
      const exact = catalog.findIndex((chapter: SourceChapter) => normalizeTitle(chapter.title) === normalized);
      if (exact >= 0) { return exact; }
      const targetNumber = extractChapterNumber(currentTitle);
      if (targetNumber > 0) {
        const byNumber = catalog.findIndex((chapter: SourceChapter) => extractChapterNumber(chapter.title) === targetNumber);
        if (byNumber >= 0) { return byNumber; }
      }
    }
    if (currentIndex >= 0) {
      return Math.min(currentIndex, catalog.length - 1);
    }
    return 0;
  }

  /** Releases in-flight requests; call when the caller leaves the page. */
  cancel(): void { this.api.cancel(); }
}
