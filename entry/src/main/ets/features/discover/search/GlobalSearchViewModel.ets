import { BookItem } from '../../../core/library/BookItem';
import { LibraryStore } from '../../../core/library/LibraryStore';
import { SourceApi } from '../../../core/sources/SourceApi';
import { SourceHealth, SourceHealthPolicy, SourceHealthRecord, SourceHealthStage } from '../../../core/sources/SourceHealth';
import { SourceHealthStore } from '../../../core/sources/SourceHealthStore';
import { SourcePage, SourceSelection, SourceSummary } from '../../../core/sources/SourceModels';
import { SourceStore } from '../../../core/sources/SourceStore';
import {
  matchingBookIndices,
  matchingSelectionIndices,
  recentBookIndices,
  SearchBookCandidate,
  SearchSelectionCandidate
} from './GlobalSearchLogic';

@ObservedV2
export class GlobalSearchViewModel {
  @Trace query: string = '';
  @Trace exactMode: boolean = false;
  @Trace scope: string = 'all';
  @Trace searching: boolean = false;
  @Trace searched: boolean = false;
  @Trace totalSources: number = 0;
  @Trace completedSources: number = 0;
  @Trace rawSourceResults: SourceSelection[] = [];
  @Trace errors: string[] = [];

  readonly library: LibraryStore = LibraryStore.shared;
  readonly store: SourceStore = SourceStore.shared;
  private revision: number = 0;
  private api: SourceApi = new SourceApi();

  get searchableSources(): SourceSummary[] {
    const enabled = this.store.enabled.filter((source: SourceSummary) => source.hasSearch);
    return SourceHealthPolicy.sort(
      enabled,
      (source: SourceSummary): string => source.key,
      (key: string): SourceHealthRecord => SourceHealthStore.shared.get(key),
      Date.now()
    );
  }

  shelfResults(): BookItem[] {
    if (!this.query.trim()) { return []; }
    const candidates: SearchBookCandidate[] = this.library.books.map((b: BookItem): SearchBookCandidate => ({
      id: b.id, title: b.title, author: b.author, lastReadAt: b.lastReadAt
    }));
    const indices = matchingBookIndices(candidates, this.query, this.exactMode);
    return indices.map((idx: number) => this.library.books[idx]);
  }

  sourceResults(): SourceSelection[] {
    if (!this.exactMode) { return this.rawSourceResults; }
    const candidates: SearchSelectionCandidate[] = this.rawSourceResults.map(
      (s: SourceSelection): SearchSelectionCandidate => ({
        key: s.key, title: s.book.title, author: s.book.author
      })
    );
    const indices = matchingSelectionIndices(candidates, this.query, true);
    return indices.map((idx: number) => this.rawSourceResults[idx]);
  }

  fuzzySourceCount(): number {
    return this.rawSourceResults.length;
  }

  fuzzyShelfCount(): number {
    if (!this.query.trim()) { return 0; }
    const candidates: SearchBookCandidate[] = this.library.books.map((b: BookItem): SearchBookCandidate => ({
      id: b.id, title: b.title, author: b.author, lastReadAt: b.lastReadAt
    }));
    return matchingBookIndices(candidates, this.query, false).length;
  }

  recentBooks(): BookItem[] {
    const candidates: SearchBookCandidate[] = this.library.books.map((b: BookItem): SearchBookCandidate => ({
      id: b.id, title: b.title, author: b.author, lastReadAt: b.lastReadAt
    }));
    return recentBookIndices(candidates, 5).map((idx: number) => this.library.books[idx]);
  }

  updateQuery(value: string): void {
    this.query = value;
    if (!value.trim()) {
      this.stopSearch();
      this.searched = false;
      this.rawSourceResults = [];
      this.errors = [];
    }
  }

  stopSearch(): void {
    this.revision++;
    this.api.cancel();
    this.searching = false;
  }

  dispose(): void {
    this.stopSearch();
  }

  async startSearch(): Promise<void> {
    const q = this.query.trim();
    if (!q) { return; }
    const sources = this.searchableSources;
    this.revision++;
    const token = this.revision;
    this.api.cancel();
    this.api = new SourceApi();
    this.rawSourceResults = [];
    this.errors = [];
    this.searched = true;
    this.completedSources = 0;
    this.totalSources = sources.length;

    if (sources.length === 0) {
      this.searching = false;
      return;
    }
    this.searching = true;
    await Promise.all(sources.map(async (summary: SourceSummary): Promise<void> => {
      try {
        const source = await this.store.source(summary.key);
        const page: SourcePage = await this.api.search(source, q, 1);
        SourceHealthStore.shared.record(
          summary.key,
          page.books.length > 0 ? SourceHealth.healthy : SourceHealth.empty,
          SourceHealthStage.search,
          page.books.length > 0 ? 'ok' : 'empty:books'
        ).catch((): void => {});
        if (token !== this.revision) { return; }
        const existing = new Set<string>(this.rawSourceResults.map((item: SourceSelection) => item.key));
        const additions = page.books.filter((item: SourceSelection) => !existing.has(item.key));
        if (additions.length > 0) {
          this.rawSourceResults = [...this.rawSourceResults, ...additions];
        }
      } catch (error) {
        SourceHealthStore.shared.record(
          summary.key,
          SourceHealthPolicy.fromError((error as Error).message),
          SourceHealthStage.search,
          ''
        ).catch((): void => {});
        if (token === this.revision) {
          this.errors = [...this.errors, `${summary.name}：${(error as Error).message || '连接失败'}`];
        }
      } finally {
        if (token === this.revision) {
          this.completedSources += 1;
        }
      }
    }));
    if (token === this.revision) {
      this.searching = false;
    }
  }
}
