import { common } from '@kit.AbilityKit';
import { BookSource, SourceManifestData, SourceSummary } from './SourceModels';

export interface SourceOrder { key: string; order: number; }

/** Persistence boundary for book sources; callers never issue SQL or see RDB rows. */
export interface SourceRepository {
  initialize(): Promise<void>;
  migrateFromPreferences(context: common.Context, name: string): Promise<void>;
  summaries(): Promise<SourceSummary[]>;
  find(key: string): Promise<BookSource | undefined>;
  savedBooks(): Promise<Record<string, string>>;
  upsert(sources: BookSource[]): Promise<void>;
  setEnabledMany(keys: string[], enabled: boolean): Promise<void>;
  setOrders(orders: SourceOrder[]): Promise<void>;
  noteLogin(key: string, at: number): Promise<void>;
  clearLogin(key: string): Promise<void>;
  removeMany(keys: string[]): Promise<void>;
  saveBook(selectionKey: string, sourceKey: string, bookId: string): Promise<void>;
}

interface LegacySourceRecord {
  kind?: string;
  definition?: string;
  manifestUrl?: string;
  id?: string;
  name?: string;
  description?: string;
  apiBaseUrl?: string;
  capabilities?: Object;
  catalogPageSize?: number;
  enabled?: boolean;
}

export interface LegacySourceSnapshot {
  sources: BookSource[];
  savedBooks: Record<string, string>;
  skipped: number;
}

function legacyBookMap(value: string): Record<string, string> {
  let decoded: Object;
  try { decoded = JSON.parse(value) as Object; }
  catch (_) { throw new Error('旧书库记录无法读取'); }
  if (!decoded || typeof decoded !== 'object' || Array.isArray(decoded)) { throw new Error('旧书库记录格式有误'); }
  const source = decoded as Record<string, Object>;
  const saved: Record<string, string> = {};
  for (const key of Object.keys(source)) {
    if (key.length < 2400 && typeof source[key] === 'string' && /^[a-f0-9]{64}$/i.test(source[key] as string)) {
      saved[key] = source[key] as string;
    }
  }
  return saved;
}

function legacySource(record: Object): BookSource {
  const value = record as LegacySourceRecord;
  if (value.kind === 'legado') {
    if (typeof value.definition !== 'string') { throw new Error('旧书源信息不完整'); }
    return BookSource.legado(value.definition, value.enabled !== false,
      typeof value.manifestUrl === 'string' && /^https?:\/\//i.test(value.manifestUrl) ? value.manifestUrl : '');
  }
  const manifest: SourceManifestData = {
    protocol: 'open-reading-source', protocolVersion: '1.5',
    id: typeof value.id === 'string' ? value.id : '',
    name: typeof value.name === 'string' ? value.name : '',
    description: typeof value.description === 'string' ? value.description : '',
    apiBaseUrl: typeof value.apiBaseUrl === 'string' ? value.apiBaseUrl : '',
    capabilities: Array.isArray(value.capabilities) ? (value.capabilities as string[]).filter((item: string) => typeof item === 'string') : [],
    maxCatalogPageSize: typeof value.catalogPageSize === 'number' ? value.catalogPageSize : undefined
  };
  return new BookSource(manifest, typeof value.manifestUrl === 'string' ? value.manifestUrl : '', value.enabled !== false);
}

/** Pure parser for the one-time Preferences snapshot; no legacy data is rewritten or deleted. */
export function parseLegacySnapshot(sourcesRaw: string, savedRaw: string): LegacySourceSnapshot {
  let decoded: Object;
  try { decoded = JSON.parse(sourcesRaw) as Object; }
  catch (_) { throw new Error('旧书源数据无法读取'); }
  if (!Array.isArray(decoded) || decoded.length > 64) { throw new Error('旧书源数据格式有误'); }
  const sources: BookSource[] = [];
  let skipped = 0;
  for (const record of decoded as Object[]) {
    try {
      const source = legacySource(record);
      if (!sources.some((item: BookSource) => item.key === source.key)) { sources.push(source); }
      else { skipped++; }
    } catch (_) { skipped++; }
  }
  return { sources, savedBooks: legacyBookMap(savedRaw), skipped };
}

export function sourceKeyForSelection(selectionKey: string, sources: BookSource[]): string {
  let match = '';
  for (const source of sources) {
    if (selectionKey.startsWith(`${source.key}|`) && source.key.length > match.length) { match = source.key; }
  }
  return match;
}
