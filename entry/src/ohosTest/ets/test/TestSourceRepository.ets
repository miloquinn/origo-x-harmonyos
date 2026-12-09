import { common } from '@kit.AbilityKit';
import { BookSource, SourceSummary } from '../../../main/ets/core/sources/SourceModels';
import { SourceOrder, SourceRepository } from '../../../main/ets/core/sources/SourceRepository';

export class TestSourceRepository implements SourceRepository {
  private sources: Map<string, BookSource> = new Map();
  async initialize(): Promise<void> {}
  async migrateFromPreferences(_context: common.Context, _name: string): Promise<void> {}
  async summaries(): Promise<SourceSummary[]> {
    return Array.from(this.sources.values()).map((source: BookSource) => SourceSummary.of(source, 0));
  }
  async find(key: string): Promise<BookSource | undefined> { return this.sources.get(key); }
  async savedBooks(): Promise<Record<string, string>> { return {}; }
  async upsert(sources: BookSource[]): Promise<void> {
    for (const source of sources) { this.sources.set(source.key, source); }
  }
  async setEnabledMany(keys: string[], enabled: boolean): Promise<void> {
    for (const key of keys) {
      const source = this.sources.get(key);
      if (source) { this.sources.set(key, source.withEnabled(enabled)); }
    }
  }
  async setOrders(_orders: SourceOrder[]): Promise<void> { throw new Error('Not used by this test'); }
  async noteLogin(_key: string, _at: number): Promise<void> { throw new Error('Not used by this test'); }
  async clearLogin(_key: string): Promise<void> { throw new Error('Not used by this test'); }
  async removeMany(keys: string[]): Promise<void> { for (const key of keys) { this.sources.delete(key); } }
  async saveBook(_selectionKey: string, _sourceKey: string, _bookId: string): Promise<void> {
    throw new Error('Not used by this test');
  }
}
