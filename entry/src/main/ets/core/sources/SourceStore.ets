import { common } from '@kit.AbilityKit';
import { BookSource, SourceSummary } from './SourceModels';
import { SourceOrder, SourceRepository } from './SourceRepository';
import { RdbSourceRepository } from './RdbSourceRepository';
import { LegadoRuntime } from './LegadoRuntime';

export interface SourceImportSummary { added: number; updated: number; duplicates: number; }

@ObservedV2
export class SourceStore {
  private static instance: SourceStore | undefined = undefined;
  private static readonly maximumSources: number = 10000;
  private static readonly definitionCacheSize: number = 8;
  static get shared(): SourceStore { if (!SourceStore.instance) { SourceStore.instance = new SourceStore(); } return SourceStore.instance; }
  @Trace sources: SourceSummary[] = [];
  @Trace error: string = '';
  @Trace savedBooks: Record<string, string> = {};
  private repository: SourceRepository | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();
  private definitions: Map<string, BookSource> = new Map();
  constructor(repository?: SourceRepository) { this.repository = repository; }
  async initialize(context: common.Context, name: string = 'book_sources_v1'): Promise<void> {
    try {
      const repository = this.repository ?? new RdbSourceRepository(context);
      await repository.initialize();
      if (!this.repository) {
        await repository.migrateFromPreferences(context, name);
        this.repository = repository;
      }
      this.sources = await repository.summaries();
      this.savedBooks = await repository.savedBooks();
      this.definitions.clear();
      this.error = '';
    } catch (_) {
      this.error = '书源列表暂时无法读取，请重启后重试';
      throw new Error(this.error);
    }
  }
  @Computed get enabled(): SourceSummary[] { return this.sources.filter((source: SourceSummary) => source.enabled); }
  private repo(): SourceRepository {
    if (!this.repository) { throw new Error('书源数据尚未就绪'); }
    return this.repository;
  }
  private enqueue<T>(operation: () => Promise<T>): Promise<T> {
    const pending: Promise<T> = this.queue.then(operation);
    this.queue = pending.then((): void => {}, (): void => {});
    return pending;
  }
  private sorted(sources: SourceSummary[]): SourceSummary[] {
    return [...sources].sort((a: SourceSummary, b: SourceSummary) =>
      a.customOrder !== b.customOrder ? a.customOrder - b.customOrder : (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
  }
  private rememberDefinition(source: BookSource): void {
    this.definitions.delete(source.key); this.definitions.set(source.key, source);
    if (this.definitions.size > SourceStore.definitionCacheSize) {
      this.definitions.delete(this.definitions.keys().next().value as string);
    }
  }
  async source(key: string): Promise<BookSource> {
    const cached = this.definitions.get(key);
    if (cached) { this.rememberDefinition(cached); return cached; }
    const source = await this.repo().find(key);
    if (!source) { throw new Error('这个书源已经不存在'); }
    this.rememberDefinition(source);
    return source;
  }
  summary(key: string): SourceSummary | undefined {
    return this.sources.find((source: SourceSummary) => source.key === key);
  }
  add(source: BookSource): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      if (this.sources.some((item: SourceSummary) => item.key === source.key)) { throw new Error('这个书源已经添加'); }
      if (this.sources.length >= SourceStore.maximumSources) {
        throw new Error(`最多保存 ${SourceStore.maximumSources} 个书源，请先移除不使用的书源`);
      }
      await this.repo().upsert([source]);
      this.sources = this.sorted([...this.sources, SourceSummary.of(source, Date.now())]);
      this.rememberDefinition(source);
    });
  }
  addMany(imported: BookSource[]): Promise<SourceImportSummary> {
    return this.enqueue(async (): Promise<SourceImportSummary> => {
      const summary: SourceImportSummary = { added: 0, updated: 0, duplicates: 0 };
      const incoming: BookSource[] = [];
      const incomingIndex: Map<string, number> = new Map();
      for (const source of imported) {
        const duplicate = incomingIndex.get(source.key);
        if (duplicate !== undefined) { incoming[duplicate] = source; summary.duplicates++; }
        else { incomingIndex.set(source.key, incoming.length); incoming.push(source); }
      }
      const next: SourceSummary[] = [...this.sources];
      const nextIndex: Map<string, number> = new Map();
      for (let index = 0; index < next.length; index++) { nextIndex.set(next[index].key, index); }
      const changed: BookSource[] = [];
      const now = Date.now();
      for (const source of incoming) {
        const index = nextIndex.get(source.key);
        if (index !== undefined) {
          const existing = next[index];
          const merged = source.withEnabled(existing.enabled);
          next[index] = SourceSummary.of(merged, now, existing.lastLoginAt);
          changed.push(merged); summary.updated++;
        } else {
          nextIndex.set(source.key, next.length);
          next.push(SourceSummary.of(source, now));
          changed.push(source); summary.added++;
        }
      }
      if (next.length > SourceStore.maximumSources) {
        throw new Error(`超出书源保存上限（最多 ${SourceStore.maximumSources} 个），请先移除部分书源或分批导入`);
      }
      await this.repo().upsert(changed);
      for (const source of changed) { this.definitions.delete(source.key); }
      this.sources = this.sorted(next);
      return summary;
    });
  }
  enable(key: string, enabled: boolean): Promise<void> { return this.enableMany([key], enabled); }
  enableMany(keys: string[], enabled: boolean): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const existing = keys.filter((key: string) => this.sources.some((item: SourceSummary) => item.key === key));
      if (existing.length === 0) { return; }
      await this.repo().setEnabledMany(existing, enabled);
      this.sources = this.sources.map((source: SourceSummary) =>
        existing.includes(source.key) ? source.withEnabled(enabled) : source);
    });
  }
  move(key: string, offset: number): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const index = this.sources.findIndex((source: SourceSummary) => source.key === key);
      const target = index + offset;
      if (index < 0 || target < 0 || target >= this.sources.length) { return; }
      const ordered = [...this.sources];
      const orders: SourceOrder[] = [];
      if (ordered[index].customOrder === ordered[target].customOrder) {
        for (let position = 0; position < ordered.length; position++) {
          ordered[position] = ordered[position].withOrder((position + 1) * 10);
          orders.push({ key: ordered[position].key, order: ordered[position].customOrder });
        }
      } else {
        const first = ordered[index].withOrder(ordered[target].customOrder);
        const second = ordered[target].withOrder(ordered[index].customOrder);
        ordered[index] = second; ordered[target] = first;
        orders.push({ key: first.key, order: first.customOrder }, { key: second.key, order: second.customOrder });
      }
      await this.repo().setOrders(orders);
      this.sources = this.sorted(ordered);
    });
  }
  noteLogin(key: string): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const at = Date.now();
      await this.repo().noteLogin(key, at);
      this.sources = this.sources.map((source: SourceSummary) => source.key === key ? source.withLogin(at) : source);
    });
  }
  clearLogin(key: string): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const summary = this.sources.find((source: SourceSummary) => source.key === key);
      if (!summary || summary.kind !== 'legado') { return; }
      const source = await this.repo().find(key);
      if (source) { await LegadoRuntime.shared.clearLogin(source.definition); }
      try { await this.repo().clearLogin(key); }
      finally { this.sources = this.sources.map((item: SourceSummary) => item.key === key ? item.withLogin(0) : item); }
    });
  }
  remove(key: string): Promise<void> { return this.removeMany([key]); }
  removeMany(keys: string[]): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const selected = this.sources.filter((source: SourceSummary) => keys.includes(source.key));
      if (selected.length === 0) { return; }
      for (const summary of selected) {
        if (summary.kind !== 'legado') { continue; }
        const source = await this.repo().find(summary.key);
        if (source) { await LegadoRuntime.shared.forget(source.definition); }
      }
      await this.repo().removeMany(selected.map((source: SourceSummary) => source.key));
      this.sources = this.sources.filter((source: SourceSummary) => !keys.includes(source.key));
      for (const key of keys) { this.definitions.delete(key); }
      const saved: Record<string, string> = {};
      for (const existing of Object.keys(this.savedBooks)) {
        if (!keys.some((key: string) => existing.startsWith(`${key}|`))) { saved[existing] = this.savedBooks[existing]; }
      }
      this.savedBooks = saved;
    });
  }
  remember(selectionKey: string, sourceKey: string, bookId: string): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const saved: Record<string, string> = {};
      for (const existing of Object.keys(this.savedBooks)) { saved[existing] = this.savedBooks[existing]; }
      saved[selectionKey] = bookId;
      await this.repo().saveBook(selectionKey, sourceKey, bookId);
      this.savedBooks = saved;
    });
  }
}
