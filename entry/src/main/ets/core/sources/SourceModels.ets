import { url, util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { parseLoginControls, SourceLoginControl } from './SourceLoginRules';

export interface SourceManifestData {
  protocol: string;
  protocolVersion: string;
  id: string;
  name: string;
  description?: string;
  apiBaseUrl: string;
  capabilities: string[];
  maxCatalogPageSize?: number;
}

/** Reader 3.0 source fields used by the native model. Unknown fields stay in the raw definition. */
interface LegadoSourceData {
  bookSourceName?: string;
  bookSourceUrl?: string;
  bookSourceComment?: string;
  bookSourceGroup?: string;
  bookSourceType?: number;
  customOrder?: number;
  enabled?: boolean;
  enabledExplore?: boolean;
  header?: string;
  jsLib?: string;
  searchUrl?: string;
  exploreUrl?: string;
  ruleSearch?: Object;
  ruleExplore?: Object;
  ruleBookInfo?: Object;
  ruleToc?: Object;
  ruleContent?: Object;
  ruleReview?: Object;
  loginUi?: Object;
  loginUrl?: string;
  loginCheckJs?: string;
  coverDecodeJs?: string;
  variableComment?: string;
  exploreScreen?: string;
  concurrentRate?: string;
  bookUrlPattern?: string;
  mainJs?: string;
  eventListener?: boolean;
  customButton?: boolean;
}

/** Book source types use Reader's stable numbering; only text has a native reading pipeline today. */
const legadoTextType: number = 0;
const legadoMaximumGroups: number = 20;

function legadoSourceType(value: Object | undefined): number {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0 && value <= 4 ? value : legadoTextType;
}
function legadoGroups(value: Object | undefined): string[] {
  if (typeof value !== 'string') { return []; }
  const groups: string[] = [];
  for (const part of value.split(/[,;，；]/)) {
    const group = part.trim().slice(0, 50);
    if (group && !groups.includes(group) && groups.length < legadoMaximumGroups) { groups.push(group); }
  }
  return groups;
}
function ruleObject(value: Object | undefined): boolean {
  return !!value && typeof value === 'object' && !Array.isArray(value);
}

export function httpUrl(value: string): string {
  const parsed = new url.URL(value);
  if ((parsed.protocol !== 'https:' && parsed.protocol !== 'http:') || !parsed.hostname || parsed.username || parsed.password) {
    throw new Error('请输入有效的书源网址');
  }
  return parsed.href;
}
export function manifestUrl(value: string): string {
  const input = value.trim();
  const parsed = new url.URL(httpUrl(/^[a-z]+:\/\//i.test(input) ? input : `https://${input}`));
  return /\.json$/i.test(parsed.pathname) ? parsed.href : `${parsed.origin}/.well-known/open-reading-source.json`;
}
export function wireId(value: string): string {
  if (typeof value !== 'string' || !/^[a-z0-9._~-]{1,200}$/i.test(value)) { throw new Error('书籍或章节信息有误'); }
  return value;
}

/** Stable, bounded identifiers for opaque Legado URLs and data payloads. */
export function sourceId(value: string): string {
  const digest = cryptoFramework.createMd('SHA256');
  digest.updateSync({ data: new util.TextEncoder().encodeInto(value) });
  return Array.from(digest.digestSync().data).map((byte: number) => byte.toString(16).padStart(2, '0')).join('');
}

export class BookSource {
  readonly kind: string;
  readonly definition: string;
  readonly manifestUrl: string;
  readonly id: string;
  readonly name: string;
  readonly description: string;
  readonly apiBaseUrl: string;
  readonly capabilities: string[];
  readonly catalogPageSize: number;
  readonly enabled: boolean;
  readonly loginControls: SourceLoginControl[];
  readonly loginRequiresBrowser: boolean;
  readonly loginDeclared: boolean;
  readonly loginUrl: string;
  readonly hasExplore: boolean;
  readonly hasSearch: boolean;
  readonly exploreEnabled: boolean;
  readonly canRead: boolean;
  readonly sourceType: number;
  readonly groups: string[];
  readonly customOrder: number;
  private static validateLegado(legado: LegadoSourceData): void {
    const rules: (Object | undefined)[] = [legado.ruleSearch, legado.ruleExplore, legado.ruleBookInfo,
      legado.ruleToc, legado.ruleContent, legado.ruleReview];
    for (const rule of rules) {
      if (rule !== undefined && rule !== null && !ruleObject(rule)) { throw new Error('书源格式有误'); }
    }
  }
  private static manifestBase(orsp: SourceManifestData): url.URL {
    if (!orsp || orsp.protocol !== 'open-reading-source' || !/^1\.\d+$/.test(orsp.protocolVersion) ||
      typeof orsp.name !== 'string' || !orsp.name.trim() || orsp.name.length > 200 ||
      typeof orsp.id !== 'string' || !/^[a-z0-9][a-z0-9._-]{1,198}[a-z0-9]$/i.test(orsp.id) ||
      !Array.isArray(orsp.capabilities) ||
      !['search', 'detail', 'catalog', 'content'].every((capability: string) => orsp.capabilities.includes(capability))) {
      throw new Error('该地址不是有效的书源');
    }
    const base = new url.URL(httpUrl(orsp.apiBaseUrl));
    if (base.search || base.hash || !base.pathname.endsWith('/')) { throw new Error('书源地址格式不正确'); }
    return base;
  }
  constructor(manifest: SourceManifestData | LegadoSourceData, location: string, enabled: boolean = true, definition: string = '') {
    if (definition) {
      const legado = manifest as LegadoSourceData;
      const name = typeof legado.bookSourceName === 'string' ? legado.bookSourceName.trim() : '';
      const sourceUrl = typeof legado.bookSourceUrl === 'string' ? legado.bookSourceUrl.trim() : '';
      if (!name || name.length > 200 || !sourceUrl || sourceUrl.length > 4096) {
        throw new Error('书源缺少名称或地址');
      }
      BookSource.validateLegado(legado);
      const capabilities: string[] = [];
      if (typeof legado.searchUrl === 'string' && legado.searchUrl.trim()) { capabilities.push('search'); }
      if (ruleObject(legado.ruleBookInfo)) { capabilities.push('detail'); }
      if (ruleObject(legado.ruleToc)) { capabilities.push('catalog'); }
      if (ruleObject(legado.ruleContent)) { capabilities.push('content'); }
      this.kind = 'legado'; this.definition = definition;
      this.id = sourceId(sourceUrl); this.name = name;
      this.description = typeof legado.bookSourceComment === 'string' ? legado.bookSourceComment.slice(0, 1000) : '';
      this.apiBaseUrl = ''; this.capabilities = capabilities; this.catalogPageSize = 100;
      this.enabled = enabled;
      this.loginUrl = typeof legado.loginUrl === 'string' && /^https?:\/\//i.test(legado.loginUrl.trim()) ?
        legado.loginUrl.trim().slice(0, 4096) : '';
      this.loginRequiresBrowser = this.loginUrl.length > 0;
      this.loginControls = parseLoginControls(legado.loginUi);
      const loginUiDeclared = typeof legado.loginUi === 'string' ? legado.loginUi.trim().length > 0 :
        Array.isArray(legado.loginUi) && legado.loginUi.length > 0;
      this.loginDeclared = this.loginRequiresBrowser || loginUiDeclared ||
        (typeof legado.loginUrl === 'string' && legado.loginUrl.trim().length > 0);
      this.sourceType = legadoSourceType(legado.bookSourceType);
      this.groups = legadoGroups(legado.bookSourceGroup);
      this.customOrder = typeof legado.customOrder === 'number' && Number.isSafeInteger(legado.customOrder) ? legado.customOrder : 0;
      this.hasSearch = capabilities.includes('search');
      this.exploreEnabled = legado.enabledExplore !== false;
      this.hasExplore = this.exploreEnabled && typeof legado.exploreUrl === 'string' && legado.exploreUrl.trim().length > 0;
      this.canRead = this.sourceType === legadoTextType && ruleObject(legado.ruleToc) && ruleObject(legado.ruleContent);
      this.manifestUrl = location && /^https?:\/\//i.test(location) ? httpUrl(location) : `legado:${this.id}`;
      return;
    }
    const orsp = manifest as SourceManifestData;
    const base = BookSource.manifestBase(orsp);
    this.kind = 'orsp'; this.definition = '';
    this.manifestUrl = httpUrl(location); this.id = orsp.id; this.name = orsp.name.trim();
    this.description = typeof orsp.description === 'string' ? orsp.description.slice(0, 1000) : '';
    this.apiBaseUrl = base.href; this.capabilities = orsp.capabilities.filter((value: string) => typeof value === 'string');
    this.catalogPageSize = Number.isInteger(orsp.maxCatalogPageSize) && (orsp.maxCatalogPageSize ?? 0) > 0 ?
      Math.min(1000, orsp.maxCatalogPageSize ?? 100) : 100;
    this.enabled = enabled; this.loginControls = []; this.loginRequiresBrowser = false;
    this.loginDeclared = false; this.loginUrl = '';
    this.hasSearch = true; this.exploreEnabled = false; this.hasExplore = false;
    this.canRead = true; this.sourceType = legadoTextType; this.groups = []; this.customOrder = 0;
  }
  static legado(definition: string, enabled?: boolean, location: string = ''): BookSource {
    let parsed: LegadoSourceData;
    try { parsed = JSON.parse(definition.replace(/^\uFEFF/, '')) as LegadoSourceData; }
    catch (_) { throw new Error('书源格式有误，无法识别'); }
    if (!parsed || Array.isArray(parsed) || typeof parsed !== 'object') { throw new Error('书源格式有误，无法识别'); }
    return new BookSource(parsed, location, enabled === undefined ? parsed.enabled !== false : enabled, definition);
  }
  get key(): string {
    return this.kind === 'legado' ? `legado|${this.id}` : `${new url.URL(this.manifestUrl).origin}|${this.id}`;
  }
  get manifest(): SourceManifestData | undefined {
    if (this.kind !== 'orsp') { return undefined; }
    return { protocol: 'open-reading-source', protocolVersion: '1.5', id: this.id,
      name: this.name, description: this.description, apiBaseUrl: this.apiBaseUrl,
      capabilities: this.capabilities, maxCatalogPageSize: this.catalogPageSize };
  }
  withEnabled(enabled: boolean): BookSource {
    if (this.kind === 'legado') { return BookSource.legado(this.definition, enabled, this.manifestUrl.startsWith('http') ? this.manifestUrl : ''); }
    const manifest = this.manifest;
    if (!manifest) { throw new Error('书源信息无法读取'); }
    return new BookSource(manifest, this.manifestUrl, enabled);
  }
}

/** Lightweight management row; the full definition stays in RDB until a source is used. */
export class SourceSummary {
  readonly key: string;
  readonly kind: string;
  readonly name: string;
  readonly description: string;
  readonly groups: string[];
  readonly sourceType: number;
  readonly customOrder: number;
  readonly enabled: boolean;
  readonly manifestUrl: string;
  readonly capabilities: string[];
  readonly loginControlCount: number;
  readonly loginRequiresBrowser: boolean;
  readonly updatedAt: number;
  readonly lastLoginAt: number;
  constructor(key: string, kind: string, name: string, description: string, groups: string[],
    sourceType: number, customOrder: number, enabled: boolean, manifestUrl: string, capabilities: string[],
    loginControlCount: number, loginRequiresBrowser: boolean, updatedAt: number, lastLoginAt: number) {
    this.key = key; this.kind = kind; this.name = name; this.description = description;
    this.groups = groups; this.sourceType = sourceType; this.customOrder = customOrder;
    this.enabled = enabled; this.manifestUrl = manifestUrl; this.capabilities = capabilities;
    this.loginControlCount = loginControlCount; this.loginRequiresBrowser = loginRequiresBrowser;
    this.updatedAt = updatedAt; this.lastLoginAt = lastLoginAt;
  }
  static of(source: BookSource, updatedAt: number, lastLoginAt: number = 0): SourceSummary {
    const capabilities = [...source.capabilities];
    if (source.hasExplore) { capabilities.push('explore'); }
    return new SourceSummary(source.key, source.kind, source.name, source.description.slice(0, 300), [...source.groups],
      source.sourceType, source.customOrder, source.enabled, source.manifestUrl, capabilities,
      source.loginControls.length > 0 ? source.loginControls.length : (source.loginDeclared ? 1 : 0),
      source.loginRequiresBrowser, updatedAt, lastLoginAt);
  }
  get hasSearch(): boolean { return this.capabilities.includes('search'); }
  get hasExplore(): boolean { return this.capabilities.includes('explore'); }
  get canRead(): boolean { return this.sourceType === 0 && this.capabilities.includes('catalog') &&
    this.capabilities.includes('content'); }
  withEnabled(enabled: boolean): SourceSummary {
    return new SourceSummary(this.key, this.kind, this.name, this.description, this.groups, this.sourceType,
      this.customOrder, enabled, this.manifestUrl, this.capabilities, this.loginControlCount,
      this.loginRequiresBrowser, this.updatedAt, this.lastLoginAt);
  }
  withOrder(customOrder: number): SourceSummary {
    return new SourceSummary(this.key, this.kind, this.name, this.description, this.groups, this.sourceType,
      customOrder, this.enabled, this.manifestUrl, this.capabilities, this.loginControlCount,
      this.loginRequiresBrowser, this.updatedAt, this.lastLoginAt);
  }
  withLogin(lastLoginAt: number): SourceSummary {
    return new SourceSummary(this.key, this.kind, this.name, this.description, this.groups, this.sourceType,
      this.customOrder, this.enabled, this.manifestUrl, this.capabilities, this.loginControlCount,
      this.loginRequiresBrowser, this.updatedAt, lastLoginAt);
  }
}

export interface SourceBookData {
  id: string;
  title: string;
  author?: string;
  description?: string;
  coverUrl?: string;
  metadata?: string;
}
export class SourceBook {
  readonly id: string;
  readonly title: string;
  readonly author: string;
  readonly description: string;
  readonly coverUrl: string;
  readonly metadata: string;
  constructor(data: SourceBookData, base: string = '') {
    this.id = wireId(data.id);
    if (typeof data.title !== 'string' || !data.title.trim() || data.title.length > 1000) { throw new Error('书源返回了无效书名'); }
    this.title = data.title.trim(); this.author = typeof data.author === 'string' ? data.author.slice(0, 200) : '未知作者';
    this.description = typeof data.description === 'string' ? data.description.slice(0, 10000) : '';
    this.metadata = typeof data.metadata === 'string' && data.metadata.length <= 1024 * 1024 ? data.metadata : '';
    this.coverUrl = '';
    if (typeof data.coverUrl === 'string' && data.coverUrl) {
      try { this.coverUrl = httpUrl(base ? new url.URL(data.coverUrl, base).href : data.coverUrl); } catch (_) { /* Optional cover. */ }
    }
  }
}
export class SourceSelection {
  readonly source: BookSource;
  readonly book: SourceBook;
  constructor(source: BookSource, book: SourceBook) { this.source = source; this.book = book; }
  get key(): string { return `${this.source.key}|${this.book.id}`; }
}
/** Route payload for online reading; -1 resumes the last saved chapter. */
export class SourceReaderTarget {
  private readonly selected: SourceSelection;
  private readonly start: number;
  private readonly known: SourceChapter[];
  constructor(selection: SourceSelection, chapterIndex: number = -1, catalog: SourceChapter[] = []) {
    this.selected = selection;
    this.start = Number.isSafeInteger(chapterIndex) && chapterIndex >= 0 ? chapterIndex : -1;
    this.known = catalog;
  }
  get selection(): SourceSelection { return this.selected; }
  get chapterIndex(): number { return this.start; }
  /** A catalog already loaded by the detail page avoids a duplicate network request. */
  get catalog(): SourceChapter[] { return this.known; }
}
/** Route payload for source replacement, carrying the current chapter for progress preservation. */
export class SourceChangeTarget {
  readonly selection: SourceSelection;
  readonly chapterIndex: number;
  readonly chapterTitle: string;
  constructor(selection: SourceSelection, chapterIndex: number = -1, chapterTitle: string = '') {
    this.selection = selection;
    this.chapterIndex = Number.isSafeInteger(chapterIndex) && chapterIndex >= 0 ? chapterIndex : -1;
    this.chapterTitle = chapterTitle.trim();
  }
}
export interface SourceChapter { id: string; title: string; order: number; metadata?: string; bookMetadata?: string;
  isVolume?: boolean; isVip?: boolean; isPay?: boolean; }
export interface SourcePageData { items: SourceBookData[]; hasMore: boolean; page?: number; }
export class SourcePage {
  readonly books: SourceSelection[];
  readonly hasMore: boolean;
  readonly hints: string[];
  constructor(books: SourceSelection[], hasMore: boolean, hints: string[] = []) {
    this.books = books; this.hasMore = hasMore; this.hints = hints;
  }
}
/** One Legado explore (发现) category: an opaque display title plus the request rule URL. */
export class SourceExploreKind {
  readonly title: string;
  readonly url: string;
  readonly group: string;
  readonly groupId: string;
  constructor(title: string, url: string, group: string = '', groupId: string = '') {
    this.title = title; this.url = url; this.group = group; this.groupId = groupId;
  }
}
export class SourceExploreOption {
  readonly label: string;
  readonly value: string;
  constructor(label: string, value: string) { this.label = label; this.value = value; }
}
/** A source-declared discovery control; actions are evaluated inside the source sandbox. */
export class SourceExploreControl {
  readonly id: string;
  readonly title: string;
  readonly type: string;
  readonly options: SourceExploreOption[];
  readonly value: string;
  readonly action: string;
  constructor(id: string, title: string, type: string, options: SourceExploreOption[] = [],
    value: string = '', action: string = '') {
    this.id = id; this.title = title; this.type = type; this.options = options;
    this.value = value; this.action = action;
  }
  get canExecute(): boolean { return this.action.trim().length > 0; }
}
export interface SourceExploreKindsData {
  kinds: SourceExploreKind[];
  controls: SourceExploreControl[];
  messages: string[];
}
export interface SourceExploreRequest {
  kind: string;
  value: string;
  mode: string;
  title: string;
}
export interface SourceExploreActionResult {
  kinds: SourceExploreKind[];
  controls: SourceExploreControl[];
  messages: string[];
  requests: SourceExploreRequest[];
}
export interface SourceCatalogData { items: SourceChapter[]; hasMore: boolean; page?: number; }
export interface SourceContent { bookId: string; chapterId: string; content: string; contentType: string; }
