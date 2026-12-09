import { SourceExploreKind, SourceExploreControl, SourceExploreOption, SourceExploreRequest } from './SourceModels';

export interface LegadoExploreKindData { title?: Object; url?: Object; type?: Object; }
export interface LegadoExploreControlData { id?: Object; title?: Object; type?: Object; chars?: Object;
  default?: Object; value?: Object; action?: Object; }
export interface LegadoExploreRequestData { kind?: Object; value?: Object; mode?: Object; title?: Object; }
export interface ExploreCatalog { kinds: SourceExploreKind[]; controls: SourceExploreControl[]; }

function exploreString(value: Object | undefined, maximum: number): string {
  if (typeof value === 'string') { return value.slice(0, maximum); }
  if (typeof value === 'number' && Number.isFinite(value)) { return `${value}`.slice(0, maximum); }
  return '';
}

function exploreControlType(value: Object | undefined): string {
  const type = typeof value === 'string' ? value.trim().toLowerCase() : '';
  if (type === 'text') { return 'input'; }
  return type === 'select' || type === 'input' || type === 'button' ? type : '';
}

/** Source toast messages are auxiliary hints; malformed ones never fail the list request. */
export function parseSourceMessages(value: Object | undefined): string[] {
  if (!Array.isArray(value)) { return []; }
  const messages: string[] = [];
  for (const item of value as Object[]) {
    if (typeof item !== 'string') { continue; }
    const text = item.trim();
    if (text) { messages.push(text.slice(0, 1000)); }
    if (messages.length >= 8) { break; }
  }
  return messages;
}

/** Source-declared form controls are display data; their actions stay inside the sandbox. */
export function parseExploreControls(raw: LegadoExploreControlData[] | undefined): SourceExploreControl[] {
  if (!Array.isArray(raw)) { return []; }
  const controls: SourceExploreControl[] = [];
  const occurrences = new Map<string, number>();
  for (const item of raw as LegadoExploreControlData[]) {
    if (controls.length >= 100) { break; }
    if (!item || typeof item !== 'object' || Array.isArray(item)) { continue; }
    const type = exploreControlType(item.type);
    const title = exploreString(item.title, 200).trim();
    if (!type || !title) { continue; }
    const key = `${type}\n${title}`;
    const occurrence = occurrences.get(key) ?? 0;
    occurrences.set(key, occurrence + 1);
    const declaredId = exploreString(item.id, 200).trim();
    const options: SourceExploreOption[] = [];
    if (Array.isArray(item.chars)) {
      for (const option of item.chars as Object[]) {
        if (typeof option !== 'string' || option.length > 500) { continue; }
        options.push(new SourceExploreOption(option, option));
        if (options.length >= 500) { break; }
      }
    }
    const action = exploreString(item.action, 64 * 1024);
    const value = exploreString(item.value, 4096) || exploreString(item.default, 4096);
    controls.push(new SourceExploreControl(declaredId || `${type}:${title}:${occurrence}`, title, type,
      options, value, action));
  }
  return controls;
}

export function parseExploreCatalog(rawKinds: LegadoExploreKindData[] | undefined,
  rawControls: LegadoExploreControlData[] | undefined): ExploreCatalog {
  if (!Array.isArray(rawKinds) || rawKinds.length > 2000) {
    throw new Error('书源返回的分类有误');
  }
  const kinds: SourceExploreKind[] = [];
  const seen = new Set<string>();
  let group = '';
  let groupId = '';
  let section = 0;
  for (const item of rawKinds) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) { continue; }
    const title = typeof item.title === 'string' ? item.title.trim().slice(0, 200) : '';
    const target = typeof item.url === 'string' ? item.url.trim() : '';
    const type = typeof item.type === 'string' ? item.type.trim().toLowerCase() : '';
    if (!title) { continue; }
    if (type === 'title' || (!type && (item.url === undefined || item.url === null || item.url === ''))) {
      // A source-declared heading groups the following links; ornament-only separators do not.
      const label = title.replace(/^[\s°º。.:：·・•*＊☆★✦✧\-_=…｡ﾟ･\u2010-\u2015\u23af\u2500-\u257f]+|[\s°º。.:：·・•*＊☆★✦✧\-_=…｡ﾟ･\u2010-\u2015\u23af\u2500-\u257f]+$/g, '').trim();
      if (label) { group = label; groupId = `section-${++section}`; }
      continue;
    }
    if ((type && type !== 'url') || !target || target.length > 4096) { continue; }
    const key = `${title}\n${target}`;
    if (seen.has(key)) { continue; }
    seen.add(key);
    kinds.push(new SourceExploreKind(title, target, group, groupId));
  }
  if (kinds.length > 500) { throw new Error('该书源分类过多，暂不支持全部加载'); }
  return { kinds, controls: parseExploreControls(rawControls) };
}

export function parseExploreRequests(raw: LegadoExploreRequestData[] | undefined): SourceExploreRequest[] {
  if (!Array.isArray(raw)) { return []; }
  const requests: SourceExploreRequest[] = [];
  const seen = new Set<string>();
  for (const item of raw as LegadoExploreRequestData[]) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) { continue; }
    const kind = typeof item.kind === 'string' ? item.kind.trim().toLowerCase() : '';
    if (kind !== 'refresh' && kind !== 'search' && kind !== 'open') { continue; }
    const value = exploreString(item.value, 4096);
    if (kind === 'search' && !value) { continue; }
    const mode = exploreString(item.mode, 32);
    const title = exploreString(item.title, 200);
    const key = `${kind}\n${mode}\n${value}\n${title}`;
    if (seen.has(key)) { continue; }
    seen.add(key);
    requests.push({ kind, value, mode, title });
    if (requests.length >= 8) { break; }
  }
  return requests;
}

export function sanitizeExploreValues(values: Record<string, string>): Record<string, string> {
  const safe: Record<string, string> = {};
  let count = 0;
  for (const key of Object.keys(values)) {
    if (count++ >= 100) { break; }
    if (key.length > 200) { continue; }
    safe[key] = typeof values[key] === 'string' ? values[key].slice(0, 4096) : '';
  }
  return safe;
}
