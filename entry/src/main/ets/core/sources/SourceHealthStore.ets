import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { SourceHealth, SourceHealthRecord, SourceHealthStage } from './SourceHealth';

interface StoredHealth {
  state?: string;
  stage?: string;
  at?: number;
  reason?: string;
}

const MAX_RECORDS: number = 20000;
const MAX_KEY_LENGTH: number = 2400;

function validState(value: string): SourceHealth {
  if (value === SourceHealth.healthy) { return SourceHealth.healthy; }
  if (value === SourceHealth.empty) { return SourceHealth.empty; }
  if (value === SourceHealth.unreachable) { return SourceHealth.unreachable; }
  if (value === SourceHealth.unsupported) { return SourceHealth.unsupported; }
  return SourceHealth.unknown;
}

function validStage(value: string): SourceHealthStage {
  if (value === SourceHealthStage.search) { return SourceHealthStage.search; }
  if (value === SourceHealthStage.catalog) { return SourceHealthStage.catalog; }
  if (value === SourceHealthStage.content) { return SourceHealthStage.content; }
  return SourceHealthStage.none;
}

/**
 * Health observation store.
 *
 * Deliberately separate from the source database: health is a disposable cache of
 * observations, not part of a source's definition. Keeping it out of `book_sources`
 * means a corrupt or stale health record can never damage the source list, and no
 * schema migration is needed to add or drop it.
 *
 * Writes are serialized and in-memory state is published only after a successful flush,
 * matching the rule the rest of the app follows.
 */
@ObservedV2
export class SourceHealthStore {
  private static instance: SourceHealthStore | undefined = undefined;
  static get shared(): SourceHealthStore {
    if (!SourceHealthStore.instance) { SourceHealthStore.instance = new SourceHealthStore(); }
    return SourceHealthStore.instance;
  }
  @Trace private records: Map<string, SourceHealthRecord> = new Map();
  private prefs: preferences.Preferences | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();

  async initialize(context: common.Context, name: string = 'source_health_v1'): Promise<void> {
    try {
      this.prefs = await preferences.getPreferences(context, { name });
      const raw = String(await this.prefs.get('health', '{}'));
      if (raw.length > 8 * 1024 * 1024) { throw new Error('health snapshot too large'); }
      const parsed = JSON.parse(raw) as Record<string, StoredHealth>;
      const next: Map<string, SourceHealthRecord> = new Map();
      for (const key of Object.keys(parsed)) {
        if (key.length === 0 || key.length > MAX_KEY_LENGTH) { continue; }
        const entry = parsed[key];
        if (!entry || typeof entry !== 'object') { continue; }
        const at = typeof entry.at === 'number' && Number.isFinite(entry.at) && entry.at >= 0 ? entry.at : 0;
        next.set(key, new SourceHealthRecord(validState(String(entry.state || '')),
          validStage(String(entry.stage || '')), at, String(entry.reason || '').slice(0, 200)));
        if (next.size >= MAX_RECORDS) { break; }
      }
      this.records = next;
    } catch (_) {
      // Health is advisory: a broken snapshot must never block source usage.
      this.records = new Map();
    }
  }

  get(key: string): SourceHealthRecord {
    return this.records.get(key) ?? SourceHealthRecord.unknown();
  }

  /** Snapshot for sorting; callers must not mutate it. */
  all(): Map<string, SourceHealthRecord> { return this.records; }

  record(key: string, state: SourceHealth, stage: SourceHealthStage, reason: string = '',
    at: number = Date.now()): Promise<void> {
    if (!key || key.length > MAX_KEY_LENGTH) { return Promise.resolve(); }
    const pending = this.queue.then(async (): Promise<void> => {
      const next: Map<string, SourceHealthRecord> = new Map(this.records);
      next.set(key, new SourceHealthRecord(state, stage, at, reason.slice(0, 200)));
      if (next.size > MAX_RECORDS) {
        // Drop the oldest observations first; health is a cache, not a ledger.
        const ordered: [string, SourceHealthRecord][] = Array.from(next.entries())
        .sort((first: [string, SourceHealthRecord], second: [string, SourceHealthRecord]): number =>
          first[1].checkedAt - second[1].checkedAt);
        for (let index = 0; index < ordered.length - MAX_RECORDS; index++) { next.delete(ordered[index][0]); }
      }
      await this.flush(next);
      this.records = next;
    });
    this.queue = pending.then((): void => {}, (): void => {});
    return pending;
  }

  forget(key: string): Promise<void> {
    const pending = this.queue.then(async (): Promise<void> => {
      if (!this.records.has(key)) { return; }
      const next: Map<string, SourceHealthRecord> = new Map(this.records);
      next.delete(key);
      await this.flush(next);
      this.records = next;
    });
    this.queue = pending.then((): void => {}, (): void => {});
    return pending;
  }

  forgetMany(keys: string[]): Promise<void> {
    const pending = this.queue.then(async (): Promise<void> => {
      if (keys.length === 0) { return; }
      const next: Map<string, SourceHealthRecord> = new Map(this.records);
      let changed = false;
      for (const key of keys) { if (next.delete(key)) { changed = true; } }
      if (!changed) { return; }
      await this.flush(next);
      this.records = next;
    });
    this.queue = pending.then((): void => {}, (): void => {});
    return pending;
  }

  private async flush(next: Map<string, SourceHealthRecord>): Promise<void> {
    if (!this.prefs) { throw new Error('书源状态未就绪'); }
    const snapshot: Record<string, StoredHealth> = {};
    // ArkTS rejects destructuring declarations, so iterate entries explicitly.
    next.forEach((record: SourceHealthRecord, key: string): void => {
      snapshot[key] = { state: record.state, stage: record.stage, at: record.checkedAt, reason: record.reason };
    });
    await this.prefs.put('health', JSON.stringify(snapshot));
    await this.prefs.flush();
  }
}
