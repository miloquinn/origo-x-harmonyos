import { SourceStore } from '../../core/sources/SourceStore';
import { BookSource, SourceSummary, SourceSelection, SourcePage, SourceExploreKind, SourceExploreKindsData,
  SourceExploreControl, SourceExploreRequest, SourceExploreActionResult } from '../../core/sources/SourceModels';
import { SourceApi } from '../../core/sources/SourceApi';
import { SourceHealth, SourceHealthPolicy, SourceHealthRecord, SourceHealthStage } from '../../core/sources/SourceHealth';
import { SourceHealthStore } from '../../core/sources/SourceHealthStore';

@ObservedV2
export class DiscoverViewModel {
  @Trace store: SourceStore = SourceStore.shared;
  @Trace mode: string = 'search';
  @Trace query: string = '';
  @Trace sourceKey: string = '';
  @Trace results: SourceSelection[] = [];
  @Trace errors: string[] = [];
  @Trace loading: boolean = false;
  @Trace searched: boolean = false;
  @Trace hasMore: boolean = false;
  @Trace exploreSourceKey: string = '';
  @Trace exploreSource: BookSource | undefined = undefined;
  @Trace kinds: SourceExploreKind[] = [];
  @Trace kindIndex: number = -1;
  @Trace kindsLoading: boolean = false;
  @Trace kindsError: string = '';
  @Trace hints: string = '';
  @Trace controls: SourceExploreControl[] = [];
  @Trace controlBusyId: string = '';
  @Trace controlError: string = '';
  @Trace controlNotice: string = '';
  private pages: Map<string, number> = new Map();
  private explorePage: number = 0;
  private exploreLoginAt: number = -1;
  private revision: number = 0;
  private api: SourceApi = new SourceApi();
  private controlApi: SourceApi | undefined = undefined;

  /**
   * Sources ordered by observed health so working ones appear first. Ordering only:
   * every enabled source stays present and selectable.
   */
  get searchableSources(): SourceSummary[] {
    const enabled = this.store.enabled.filter((source: SourceSummary) => source.hasSearch);
    return SourceHealthPolicy.sort(enabled, (source: SourceSummary): string => source.key,
      (key: string): SourceHealthRecord => SourceHealthStore.shared.get(key), Date.now());
  }
  get exploreSources(): SourceSummary[] {
    const enabled = this.store.enabled.filter((source: SourceSummary) => source.hasExplore);
    return SourceHealthPolicy.sort(enabled, (source: SourceSummary): string => source.key,
      (key: string): SourceHealthRecord => SourceHealthStore.shared.get(key), Date.now());
  }
  get selectedKind(): SourceExploreKind | undefined { return this.kinds[this.kindIndex]; }

  get hasKindGroups(): boolean { return this.kinds.some((kind: SourceExploreKind) => !!kind.groupId); }
  get kindGroupIds(): string[] { return Array.from(new Set(this.kinds.map((kind: SourceExploreKind) => kind.groupId))); }
  get kindGroupIndex(): number { return this.kindGroupIds.indexOf(this.selectedKind?.groupId ?? ''); }
  get visibleKinds(): SourceExploreKind[] {
    if (!this.hasKindGroups) { return this.kinds; }
    const groupId = this.selectedKind?.groupId ?? this.kindGroupIds[0];
    return this.kinds.filter((kind: SourceExploreKind) => kind.groupId === groupId);
  }
  get visibleKindIndex(): number { return this.selectedKind ? this.visibleKinds.indexOf(this.selectedKind) : 0; }
  kindGroupTitle(id: string): string {
    return this.kinds.find((kind: SourceExploreKind) => kind.groupId === id)?.group || this.exploreSource?.name ||
      this.exploreSources.find((source: SourceSummary) => source.key === this.exploreSourceKey)?.name || '分类';
  }
  selectKindGroup(index: number): void {
    const id = this.kindGroupIds[index];
    if (id === undefined) { return; }
    const kindIndex = this.kinds.findIndex((kind: SourceExploreKind) => kind.groupId === id);
    if (this.selectedKind?.groupId !== id) { this.selectKind(kindIndex); }
  }

  /** Invalidate in-flight work and visible list state; selection inputs stay untouched. */
  private invalidate(): void {
    this.revision++; this.api.cancel();
    this.results = []; this.errors = []; this.loading = false; this.searched = false; this.hasMore = false;
    this.pages.clear(); this.explorePage = 0;
  }
  reset(query: string = this.query): void {
    this.invalidate(); this.query = query;
  }
  dispose(): void {
    this.invalidate(); this.controlApi?.cancel(); this.controlApi = undefined;
  }

  switchMode(mode: string): void {
    if (this.mode === mode) { return; }
    this.mode = mode;
    this.invalidate();
    if (mode === 'search') { return; }
    if (!this.exploreSourceKey && this.exploreSources.length > 0) {
      this.selectExploreSource(this.exploreSources[0].key);
    } else if (this.exploreSourceKey && this.kinds.length === 0 && !this.kindsLoading && !this.kindsError) {
      void this.loadKinds();
    } else if (this.selectedKind) {
      void this.explore();
    }
  }

  selectExploreSource(key: string): void {
    this.invalidate();
    this.controlApi?.cancel(); this.controlApi = undefined;
    this.exploreSourceKey = key; this.exploreSource = undefined;
    this.exploreLoginAt = this.exploreSources.find((source: SourceSummary) => source.key === key)?.lastLoginAt ?? -1;
    this.kinds = []; this.kindIndex = -1; this.kindsLoading = false; this.kindsError = ''; this.hints = '';
    this.controls = []; this.controlBusyId = ''; this.controlError = ''; this.controlNotice = '';
    if (key) { void this.loadKinds(); }
  }

  /** Reload the current source's explore categories; keeps the selection untouched. */
  refreshExplore(): void {
    if (!this.exploreSourceKey) { return; }
    const key = this.exploreSourceKey;
    this.selectExploreSource(key);
  }

  /** Keep explore state valid after the source list changes behind this page. */
  syncExploreSources(): void {
    const active = this.exploreSources.find((source: SourceSummary) => source.key === this.exploreSourceKey);
    if (!active) {
      const key = this.mode === 'explore' ? (this.exploreSources[0]?.key ?? '') : '';
      if (key !== this.exploreSourceKey) { this.selectExploreSource(key); }
      return;
    }
    const loginChanged = this.exploreLoginAt >= 0 && active.lastLoginAt !== this.exploreLoginAt;
    this.exploreLoginAt = active.lastLoginAt;
    if (loginChanged) { this.refreshExplore(); return; }
    if (this.mode === 'explore' && this.exploreSourceKey && this.kinds.length === 0 && !this.kindsLoading && !this.kindsError) {
      void this.loadKinds();
    }
  }

  async loadKinds(): Promise<void> {
    const key = this.exploreSourceKey;
    if (!key || this.kindsLoading) { return; }
    const revision = this.revision;
    this.api = new SourceApi();
    this.kindsLoading = true; this.kindsError = ''; this.hints = ''; this.controls = [];
    this.controlError = ''; this.controlNotice = '';
    try {
      const source = await this.store.source(key);
      if (this.revision !== revision) { return; }
      this.exploreSource = source;
      const data: SourceExploreKindsData = await this.api.exploreKinds(source);
      if (this.revision !== revision) { return; }
      this.kinds = data.kinds;
      this.controls = data.controls;
      this.hints = data.messages.join('　');
      this.kindsLoading = false;
      if (data.kinds.length > 0) { this.selectKind(0); }
    } catch (error) {
      if (this.revision === revision) {
        this.kindsLoading = false;
        this.kindsError = (error as Error).message || '分类加载失败，请重试';
      }
    }
  }

  selectKind(index: number): void {
    if (this.kindsLoading || index < 0 || index >= this.kinds.length || index === this.kindIndex) { return; }
    this.kindIndex = index;
    this.invalidate();
    void this.explore();
  }

  /** Merges a rebuilt catalog without discarding a still-valid visible category. */
  private acceptKinds(next: SourceExploreKind[]): void {
    const current = this.selectedKind;
    const keep = current ? next.findIndex((kind: SourceExploreKind) =>
      kind.title === current.title && kind.url === current.url) : -1;
    this.kinds = next;
    if (next.length === 0) { this.kindIndex = -1; this.invalidate(); return; }
    if (keep >= 0) { this.kindIndex = keep; return; }
    this.kindIndex = 0;
    this.invalidate();
    void this.explore();
  }

  private openScriptKind(title: string, url: string): void {
    const name = (title.trim() || this.exploreSource?.name || '来源推荐').slice(0, 200);
    let index = this.kinds.findIndex((kind: SourceExploreKind) => kind.url === url);
    if (index < 0) {
      this.kinds = [...this.kinds, new SourceExploreKind(name, url, '来源推荐', 'script-request')];
      index = this.kinds.length - 1;
    }
    this.selectKind(index);
  }

  private handleExploreRequests(requests: SourceExploreRequest[]): void {
    if (requests.some((request: SourceExploreRequest) => request.kind === 'refresh') &&
      this.selectedKind && !this.loading) {
      void this.explore();
    }
    const request = requests.find((item: SourceExploreRequest) =>
      item.kind === 'search' || item.kind === 'open');
    if (!request) { return; }
    if (request.kind === 'search') {
      this.switchMode('search');
      this.query = request.value;
      void this.search();
      return;
    }
    if (request.mode.trim().toLowerCase() === 'explore' && request.value.trim()) {
      this.openScriptKind(request.title, request.value.trim());
    }
  }

  /** Executes a source-declared option action; login navigation stays with the page. */
  async runExploreControl(control: SourceExploreControl, value: string,
    values: Record<string, string>): Promise<SourceExploreRequest[]> {
    const source = this.exploreSource;
    if (!source || this.controlBusyId || !control.canExecute) { return []; }
    const actionValues: Record<string, string> = {};
    for (const current of this.controls) { actionValues[current.title] = current.value; }
    for (const key of Object.keys(values)) {
      if (actionValues[key] !== undefined) { actionValues[key] = values[key]; }
    }
    actionValues[control.title] = value;
    const api = new SourceApi();
    this.controlApi?.cancel(); this.controlApi = api;
    this.controlBusyId = control.id; this.controlError = ''; this.controlNotice = '';
    try {
      const result: SourceExploreActionResult = await api.exploreAction(source, control, value, actionValues);
      if (this.controlApi !== api) { return []; }
      this.controlApi = undefined;
      this.controls = result.controls;
      this.controlNotice = result.messages.join('\n');
      if (this.exploreSourceKey === source.key) {
        this.acceptKinds(result.kinds);
        this.handleExploreRequests(result.requests);
      }
      return result.requests;
    } catch (error) {
      if (this.controlApi === api) {
        this.controlError = (error as Error).message || '书源选项操作失败，请重试';
      }
      return [];
    } finally {
      if (this.controlApi === api) { this.controlApi = undefined; }
      this.controlBusyId = '';
    }
  }

  async explore(more: boolean = false): Promise<void> {
    const key = this.exploreSourceKey;
    const kind = this.selectedKind;
    if (!key || !kind || this.loading) { return; }
    if (!more) { this.invalidate(); }
    const revision = this.revision;
    this.api = new SourceApi(); this.loading = true; this.errors = []; this.searched = true;
    const page = more && this.explorePage > 0 ? this.explorePage : 1;
    try {
      const source = this.exploreSource?.key === key ? this.exploreSource : await this.store.source(key);
      this.exploreSource = source;
      const result: SourcePage = await this.api.explore(source, kind, page);
      if (this.revision !== revision) { return; }
      const keys = new Set(this.results.map((item: SourceSelection) => item.key));
      this.results = [...this.results, ...result.books.filter((item: SourceSelection) => !keys.has(item.key))];
      if (result.hints.length > 0) { this.hints = result.hints.join('　'); }
      this.explorePage = result.hasMore && result.books.length > 0 ? page + 1 : 0;
      this.hasMore = this.explorePage > 0;
    } catch (error) {
      if (this.revision === revision) {
        this.errors = [...this.errors, (error as Error).message || '连接失败，请重试'];
      }
    } finally {
      if (this.revision === revision) { this.loading = false; }
    }
  }

  async search(more: boolean = false): Promise<void> {
    if (this.loading || !this.query.trim()) { return; }
    const sources = this.store.enabled.filter((source: SourceSummary) => source.hasSearch &&
      (!this.sourceKey || source.key === this.sourceKey));
    if (sources.length === 0) { this.errors = ['当前没有支持搜索的书源']; return; }
    if (!more) { this.invalidate(); for (const source of sources) { this.pages.set(source.key, 1); } }
    const revision = this.revision;
    this.api = new SourceApi(); this.loading = true; this.errors = []; this.searched = true;
    const pending = sources.filter((source: SourceSummary) => this.pages.has(source.key));
    await Promise.all(pending.map(async (summary: SourceSummary): Promise<void> => {
      try {
        const page = this.pages.get(summary.key) ?? 1;
        const source = await this.store.source(summary.key);
        const result: SourcePage = await this.api.search(source, this.query, page);
        // Health is recorded regardless of UI revision: the observation is a fact about
        // the source, not about whether its results are still wanted on screen.
        this.noteHealth(summary.key, result.books.length > 0 ? SourceHealth.healthy : SourceHealth.empty,
          SourceHealthStage.search, result.books.length > 0 ? 'ok' : 'empty:books');
        if (this.revision !== revision) { return; }
        const keys = new Set(this.results.map((item: SourceSelection) => item.key));
        this.results = [...this.results, ...result.books.filter((item: SourceSelection) => !keys.has(item.key))];
        if (result.books.length === 0 && result.hints.length > 0) {
          this.errors = [...this.errors, `${summary.name}：${result.hints.join(' ')}`];
        }
        if (result.hasMore && result.books.length > 0) { this.pages.set(summary.key, page + 1); }
        else { this.pages.delete(summary.key); }
      } catch (error) {
        this.noteHealth(summary.key, SourceHealthPolicy.fromError((error as Error).message),
          SourceHealthStage.search, '');
        if (this.revision === revision) { this.errors = [...this.errors, `${summary.name}：${(error as Error).message || '连接失败，请重试'}`]; }
      }
    }));
    if (this.revision === revision) { this.hasMore = this.pages.size > 0; this.loading = false; }
  }

  /** Fire-and-forget: a health write failure must never break a search. */
  private noteHealth(key: string, state: SourceHealth, stage: SourceHealthStage, reason: string): void {
    SourceHealthStore.shared.record(key, state, stage, reason).catch((): void => {});
  }

  loadMore(): void {
    if (this.mode === 'explore') { void this.explore(this.explorePage > 0); }
    else { void this.search(this.pages.size > 0); }
  }
}
