import { BookSource, SourceManifestData, httpUrl, manifestUrl } from './SourceModels';

const maximumImportChars: number = 64 * 1024 * 1024;
const maximumRecords: number = 10000;
const maximumSourceUrls: number = 100;
const maximumRecordChars: number = 2 * 1024 * 1024;
const maximumIssues: number = 20;
const batchSize: number = 100;

interface SourceSpan { start: number; end: number; }
interface SourceMember extends SourceSpan { key: string; }
export interface SourceImportPlan {
  kind: string;
  single: boolean;
  start: number;
  end: number;
  count: number;
  urls: string[];
}
export interface SourceImportParseResult {
  accepted: number;
  duplicates: number;
  rejected: number;
  issues: string[];
  urls: string[];
}

/** Scans top-level JSON values without materializing the whole file. */
export class SourceImportParser {
  static plan(raw: string, allowUrls: boolean = true): SourceImportPlan {
    if (!raw || raw.length > maximumImportChars) { throw new Error('书源文件为空或过大，无法导入'); }
    const start = SourceImportParser.firstValue(raw);
    if (start < 0) { throw new Error('书源文件为空'); }
    if (raw[start] === '[') {
      const end = SourceImportParser.containerEnd(raw, start);
      SourceImportParser.checkTail(raw, end);
      const count = SourceImportParser.count(raw, start, end);
      SourceImportParser.checkCount(count);
      return { kind: 'records', single: false, start: start, end: end, count: count, urls: [] };
    }
    if (raw[start] !== '{') { throw new Error('书源格式有误，无法识别'); }
    const end = SourceImportParser.containerEnd(raw, start);
    SourceImportParser.checkTail(raw, end);
    return SourceImportParser.objectPlan(raw, start, end, allowUrls);
  }
  private static objectPlan(raw: string, start: number, end: number, allowUrls: boolean): SourceImportPlan {
    const members: SourceMember[] = [];
    SourceImportParser.forEachTopLevel(raw, start, end, (span: SourceSpan) => {
      members.push(SourceImportParser.member(raw, span));
    });
    let wrapperStart = -1;
    let wrapperEnd = -1;
    let urlStart = -1;
    let urlEnd = -1;
    for (const member of members) {
      if (member.key === 'sourceUrls' || member.key === 'urls') {
        urlStart = member.start; urlEnd = member.end;
      } else if (wrapperStart < 0 && raw[member.start] === '[' &&
        (member.key === 'bookSourceList' || member.key === 'sources' || member.key === 'data')) {
        wrapperStart = member.start; wrapperEnd = member.end;
      }
    }
    if (urlStart >= 0) {
      if (!allowUrls) { throw new Error('该文件仅包含书源链接，请改用「从网址导入」'); }
      const urls = SourceImportParser.parseUrls(raw.slice(urlStart, urlEnd + 1));
      return { kind: 'urls', single: false, start: urlStart, end: urlEnd, count: urls.length, urls: urls };
    }
    if (wrapperStart >= 0) {
      const count = SourceImportParser.count(raw, wrapperStart, wrapperEnd);
      SourceImportParser.checkCount(count);
      return { kind: 'records', single: false, start: wrapperStart, end: wrapperEnd, count: count, urls: [] };
    }
    return { kind: 'records', single: true, start: start, end: end, count: 1, urls: [] };
  }
  private static parseUrls(text: string): string[] {
    let decoded: Object;
    try { decoded = JSON.parse(text) as Object; }
    catch (_) { throw new Error('书源格式有误，无法识别'); }
    if (!Array.isArray(decoded) || decoded.length === 0 || decoded.length > maximumSourceUrls) {
      throw new Error(`书源链接数量需在 1 至 ${maximumSourceUrls} 个之间`);
    }
    const urls: string[] = [];
    for (const item of decoded as Object[]) {
      if (typeof item !== 'string' || !item.trim()) { throw new Error('书源链接列表包含无效地址'); }
      const value = httpUrl(item.trim());
      if (!urls.includes(value)) { urls.push(value); }
    }
    return urls;
  }
  static async parse(raw: string, plan: SourceImportPlan, location: string,
    onBatch: (sources: BookSource[]) => Promise<void>): Promise<SourceImportParseResult> {
    const result: SourceImportParseResult = { accepted: 0, duplicates: 0, rejected: 0, issues: [], urls: plan.urls };
    if (plan.kind === 'urls') { return result; }
    const seen = new Set<string>();
    let batch: BookSource[] = [];
    const accept = async (source: BookSource): Promise<void> => {
      if (seen.has(source.key)) { result.duplicates++; return; }
      seen.add(source.key); result.accepted++; batch.push(source);
      if (batch.length >= batchSize) { const filled = batch; batch = []; await onBatch(filled); }
    };
    if (plan.single) {
      const record = SourceImportParser.decode(raw, plan.start, plan.end + 1);
      await accept(SourceImportParser.toSource(record, raw.slice(plan.start, plan.end + 1), location));
    } else {
      let index = 0;
      const spans = SourceImportParser.spans(raw, plan.start, plan.end);
      for (const span of spans) {
        index++;
        let source: BookSource | undefined = undefined;
        try {
          const record = SourceImportParser.decode(raw, span.start, span.end);
          source = SourceImportParser.toSource(record, JSON.stringify(record), location);
        } catch (error) {
          result.rejected++;
          if (result.issues.length < maximumIssues) {
            result.issues.push(`第 ${index} 条：${(error as Error).message || '无法读取'}`);
          }
        }
        if (source) { await accept(source); }
      }
    }
    if (batch.length > 0) { await onBatch(batch); }
    return result;
  }
  private static decode(raw: string, start: number, end: number): Object {
    if (end - start > maximumRecordChars) { throw new Error('单条书源内容过大，无法导入'); }
    let decoded: Object;
    try { decoded = JSON.parse(raw.slice(start, end)) as Object; }
    catch (_) { throw new Error('格式有误'); }
    if (!decoded || typeof decoded !== 'object' || Array.isArray(decoded)) { throw new Error('格式有误'); }
    return decoded;
  }
  private static toSource(record: Object, definition: string, location: string): BookSource {
    try {
      if ((record as Record<string, Object>).protocol === 'open-reading-source') {
        const manifest = record as SourceManifestData;
        const manifestLocation = /^https?:\/\//i.test(location) ? location : manifestUrl(manifest.apiBaseUrl);
        return new BookSource(manifest, manifestLocation);
      }
      return BookSource.legado(definition, undefined, location);
    } catch (error) { throw new Error((error as Error).message || '格式有误'); }
  }
  private static count(raw: string, start: number, end: number): number {
    let count = 0;
    SourceImportParser.forEachTopLevel(raw, start, end, (_span: SourceSpan) => { count++; });
    return count;
  }
  private static checkCount(count: number): void {
    if (count === 0) { throw new Error('书源列表为空'); }
    if (count > maximumRecords) { throw new Error(`一次最多导入 ${maximumRecords} 个书源，当前文件包含 ${count} 个`); }
  }
  private static firstValue(raw: string): number {
    for (let index = 0; index < raw.length; index++) {
      const code = raw.charCodeAt(index);
      if (code !== 32 && code !== 9 && code !== 10 && code !== 13 && code !== 0xFEFF) { return index; }
    }
    return -1;
  }
  private static checkTail(raw: string, end: number): void {
    for (let index = end + 1; index < raw.length; index++) {
      const code = raw.charCodeAt(index);
      if (code !== 32 && code !== 9 && code !== 10 && code !== 13) { throw new Error('书源格式有误，无法识别'); }
    }
  }
  private static stringEnd(raw: string, quote: number): number {
    for (let index = quote + 1; index < raw.length; index++) {
      const code = raw.charCodeAt(index);
      if (code === 92) { index++; continue; }
      if (code === 34) { return index; }
      if (code < 32) { throw new Error('书源格式有误，无法识别'); }
    }
    throw new Error('书源文件不完整，请重新获取');
  }
  private static containerEnd(raw: string, start: number): number {
    const stack: string[] = [];
    for (let index = start; index < raw.length; index++) {
      const value = raw[index];
      if (value === '"') { index = SourceImportParser.stringEnd(raw, index); continue; }
      if (value === '[' || value === '{') {
        stack.push(value === '[' ? ']' : '}');
        if (stack.length > 64) { throw new Error('书源格式有误，无法识别'); }
        continue;
      }
      if (value !== ']' && value !== '}') { continue; }
      if (stack.pop() !== value) { throw new Error('书源文件不完整，请重新获取'); }
      if (stack.length === 0) { return index; }
    }
    throw new Error('书源文件不完整，请重新获取');
  }
  private static spans(raw: string, start: number, end: number): SourceSpan[] {
    const spans: SourceSpan[] = [];
    SourceImportParser.forEachTopLevel(raw, start, end, (span: SourceSpan) => { spans.push(span); });
    return spans;
  }
  private static forEachTopLevel(raw: string, start: number, end: number, visit: (span: SourceSpan) => void): void {
    let element = -1;
    let depth = 0;
    for (let index = start + 1; index < end; index++) {
      const value = raw[index];
      if (value === '"') {
        if (element < 0) { element = index; }
        index = SourceImportParser.stringEnd(raw, index); continue;
      }
      if (value === '[' || value === '{') { if (element < 0) { element = index; } depth++; continue; }
      if (value === ']' || value === '}') { depth--; continue; }
      if (value === ',' && depth === 0) {
        if (element >= 0) { visit(SourceImportParser.trimSpan(raw, element, index)); }
        element = -1; continue;
      }
      if (element < 0 && value !== ' ' && value !== '\t' && value !== '\n' && value !== '\r') { element = index; }
    }
    if (element >= 0) { visit(SourceImportParser.trimSpan(raw, element, end)); }
  }
  private static trimSpan(raw: string, start: number, end: number): SourceSpan {
    let first = start;
    let last = end;
    while (first < last && /\s/.test(raw[first])) { first++; }
    while (last > first && /\s/.test(raw[last - 1])) { last--; }
    return { start: first, end: last };
  }
  private static member(raw: string, span: SourceSpan): SourceMember {
    if (raw[span.start] !== '"') { throw new Error('书源格式有误，无法识别'); }
    const keyEnd = SourceImportParser.stringEnd(raw, span.start) + 1;
    let colon = keyEnd;
    while (colon < span.end && /\s/.test(raw[colon])) { colon++; }
    if (raw[colon] !== ':') { throw new Error('书源格式有误，无法识别'); }
    let start = colon + 1;
    while (start < span.end && /\s/.test(raw[start])) { start++; }
    const key = JSON.parse(raw.slice(span.start, keyEnd)) as string;
    return { key: key, start: start, end: span.end - 1 };
  }
}
