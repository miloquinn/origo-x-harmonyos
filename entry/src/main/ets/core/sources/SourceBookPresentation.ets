import { SourceBook } from './SourceModels';

/** Fields a source may embed in its intro; labels remain data, not app copy. */
export enum SourceDetailField {
  source = 'source',
  originalTitle = 'originalTitle',
  alternateTitle = 'alternateTitle',
  author = 'author',
  tags = 'tags',
  characters = 'characters',
  startedAt = 'startedAt',
  updatedAt = 'updatedAt',
  readers = 'readers',
  availability = 'availability',
  status = 'status',
  wordCount = 'wordCount',
  recommendedVoice = 'recommendedVoice',
  availableVoices = 'availableVoices',
  copyright = 'copyright',
  synopsis = 'synopsis',
}

const labelLine: RegExp = /^([^:：\n]{1,40})[:：]\s*(.*)$/;
const decoration: RegExp = /^[\s\u200B\u200E\u200F\u202A-\u202E\u2066-\u2069\u2600-\u27BF\uD800-\uDFFF\uFE00-\uFE0F]+/;
const labelShape: RegExp = /^[A-Za-z\u3400-\u9FFF][A-Za-z\u3400-\u9FFF\s]{0,24}$/;
const templateNoise: RegExp = /^(?:\{\{["\s\n\r+\u200B\u200E]*\}\}|"\s*\+\s*")$/;
const copyrightLine: RegExp = /^(?:本书(?:的)?(?:数字)?版权|版权(?:信息|声明)?|©)/;
const audienceCount: RegExp = /^([\d,]+)\s*(?:人(?:在读|阅读)?|readers?)?$/i;

const strongFields: SourceDetailField[] = [
  SourceDetailField.source,
  SourceDetailField.availability,
  SourceDetailField.wordCount,
  SourceDetailField.copyright,
  SourceDetailField.synopsis,
  SourceDetailField.recommendedVoice,
  SourceDetailField.availableVoices,
];
const multilineFields: SourceDetailField[] = [
  SourceDetailField.synopsis,
  SourceDetailField.copyright,
  SourceDetailField.tags,
  SourceDetailField.characters,
  SourceDetailField.availableVoices,
];

const fieldLabels: Map<string, SourceDetailField> = new Map<string, SourceDetailField>();
fieldLabels.set('源站', SourceDetailField.source);
fieldLabels.set('内容平台', SourceDetailField.source);
fieldLabels.set('来源平台', SourceDetailField.source);
fieldLabels.set('平台', SourceDetailField.source);
fieldLabels.set('来源', SourceDetailField.source);
fieldLabels.set('source', SourceDetailField.source);
fieldLabels.set('platform', SourceDetailField.source);
fieldLabels.set('源名', SourceDetailField.originalTitle);
fieldLabels.set('原名', SourceDetailField.originalTitle);
fieldLabels.set('原书名', SourceDetailField.originalTitle);
fieldLabels.set('original title', SourceDetailField.originalTitle);
fieldLabels.set('别名', SourceDetailField.alternateTitle);
fieldLabels.set('又名', SourceDetailField.alternateTitle);
fieldLabels.set('alternate title', SourceDetailField.alternateTitle);
fieldLabels.set('alias', SourceDetailField.alternateTitle);
fieldLabels.set('作者', SourceDetailField.author);
fieldLabels.set('author', SourceDetailField.author);
fieldLabels.set('标签', SourceDetailField.tags);
fieldLabels.set('分类', SourceDetailField.tags);
fieldLabels.set('题材', SourceDetailField.tags);
fieldLabels.set('tags', SourceDetailField.tags);
fieldLabels.set('genres', SourceDetailField.tags);
fieldLabels.set('主角', SourceDetailField.characters);
fieldLabels.set('角色', SourceDetailField.characters);
fieldLabels.set('人物', SourceDetailField.characters);
fieldLabels.set('characters', SourceDetailField.characters);
fieldLabels.set('开坑', SourceDetailField.startedAt);
fieldLabels.set('开始连载', SourceDetailField.startedAt);
fieldLabels.set('首次发布', SourceDetailField.startedAt);
fieldLabels.set('创建时间', SourceDetailField.startedAt);
fieldLabels.set('发布日期', SourceDetailField.startedAt);
fieldLabels.set('first published', SourceDetailField.startedAt);
fieldLabels.set('更新', SourceDetailField.updatedAt);
fieldLabels.set('更新时间', SourceDetailField.updatedAt);
fieldLabels.set('最后更新', SourceDetailField.updatedAt);
fieldLabels.set('last updated', SourceDetailField.updatedAt);
fieldLabels.set('updated', SourceDetailField.updatedAt);
fieldLabels.set('在线', SourceDetailField.readers);
fieldLabels.set('在读', SourceDetailField.readers);
fieldLabels.set('在读人数', SourceDetailField.readers);
fieldLabels.set('阅读人数', SourceDetailField.readers);
fieldLabels.set('readers', SourceDetailField.readers);
fieldLabels.set('书籍状态', SourceDetailField.availability);
fieldLabels.set('可用状态', SourceDetailField.availability);
fieldLabels.set('资源状态', SourceDetailField.availability);
fieldLabels.set('availability', SourceDetailField.availability);
fieldLabels.set('状态', SourceDetailField.status);
fieldLabels.set('连载状态', SourceDetailField.status);
fieldLabels.set('status', SourceDetailField.status);
fieldLabels.set('字数', SourceDetailField.wordCount);
fieldLabels.set('总字数', SourceDetailField.wordCount);
fieldLabels.set('篇幅', SourceDetailField.wordCount);
fieldLabels.set('word count', SourceDetailField.wordCount);
fieldLabels.set('推荐音色', SourceDetailField.recommendedVoice);
fieldLabels.set('推荐声音', SourceDetailField.recommendedVoice);
fieldLabels.set('recommended voice', SourceDetailField.recommendedVoice);
fieldLabels.set('可用音色', SourceDetailField.availableVoices);
fieldLabels.set('可用声音', SourceDetailField.availableVoices);
fieldLabels.set('available voices', SourceDetailField.availableVoices);
fieldLabels.set('版权', SourceDetailField.copyright);
fieldLabels.set('版权信息', SourceDetailField.copyright);
fieldLabels.set('版权声明', SourceDetailField.copyright);
fieldLabels.set('copyright', SourceDetailField.copyright);
fieldLabels.set('简介', SourceDetailField.synopsis);
fieldLabels.set('内容简介', SourceDetailField.synopsis);
fieldLabels.set('作品简介', SourceDetailField.synopsis);
fieldLabels.set('故事简介', SourceDetailField.synopsis);
fieldLabels.set('剧情简介', SourceDetailField.synopsis);
fieldLabels.set('介绍', SourceDetailField.synopsis);
fieldLabels.set('synopsis', SourceDetailField.synopsis);
fieldLabels.set('description', SourceDetailField.synopsis);

class DetailBlock {
  private sourceField: SourceDetailField | undefined;
  private isLabeled: boolean;
  private isNoise: boolean;
  private initial: string;
  private contentLines: string[] = [];
  constructor(field: SourceDetailField | undefined, labeled: boolean = false, noise: boolean = false, initialValue: string = '') {
    this.sourceField = field;
    this.isLabeled = labeled;
    this.isNoise = noise;
    this.initial = initialValue;
  }
  get field(): SourceDetailField | undefined { return this.sourceField; }
  get labeled(): boolean { return this.isLabeled; }
  get noise(): boolean { return this.isNoise; }
  get lastLine(): string { return this.contentLines.length > 0 ? this.contentLines[this.contentLines.length - 1] : ''; }
  get text(): string { return this.contentLines.join('\n').trim(); }
  get value(): string {
    const rest: string = this.contentLines.length > 1 ? this.contentLines.slice(1).join('\n') : '';
    return `${this.initial}\n${rest}`.trim();
  }
  pushLine(line: string): void { this.contentLines.push(line); }
}

class DetailProjection {
  private fieldValues: Map<SourceDetailField, string> = new Map<SourceDetailField, string>();
  private extraTexts: string[] = [];
  private proseTexts: string[] = [];
  get fields(): Map<SourceDetailField, string> { return this.fieldValues; }
  get extras(): string[] { return this.extraTexts; }
  get prose(): string[] { return this.proseTexts; }
}

/** A lossless display projection: raw source text is never rewritten. */
export class SourceBookPresentation {
  private readonly synopsisText: string;
  private readonly supplementText: string;
  private readonly originalText: string;
  private readonly fields: Map<SourceDetailField, string>;

  constructor(book: SourceBook) {
    const original = normalizeSourceIntro(book.description);
    const blocks = parseDetailBlocks(original);
    const structured = hasStructure(blocks);
    const projection = structured ? projectBlocks(blocks, book) : new DetailProjection();
    const rawSynopsis = projection.fields.get(SourceDetailField.synopsis)?.trim() ?? '';
    const prose = projection.prose.join('\n\n').trim();
    this.fields = projection.fields;
    this.originalText = original;
    this.synopsisText = structured ? (rawSynopsis || prose) : original;
    this.supplementText = structured ? (rawSynopsis ? [...projection.prose, ...projection.extras] : projection.extras).join('\n\n').trim() : '';
    this.fields.delete(SourceDetailField.synopsis);
  }

  get synopsis(): string { return this.synopsisText; }
  get supplement(): string { return this.supplementText; }
  get original(): string { return this.originalText; }
  value(field: SourceDetailField): string { return this.fields.get(field) ?? ''; }

  /** Formats reader counts the same way the Flutter detail page presents them. */
  static readers(raw: string): string {
    const match = audienceCount.exec(raw.trim());
    if (match === null) { return raw; }
    const value = Number.parseInt(match[1].replace(/,/g, ''), 10);
    if (!Number.isFinite(value)) { return raw; }
    if (value >= 10000) { return `${(value / 10000).toFixed(value % 10000 === 0 ? 0 : 1)}万`; }
    return `${value}`.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  }
}

function hasStructure(blocks: DetailBlock[]): boolean {
  const kinds = new Set<SourceDetailField>();
  for (const block of blocks) { if (block.field !== undefined) { kinds.add(block.field); } }
  return kinds.size >= 2 || strongFields.some((field: SourceDetailField) => kinds.has(field));
}

/** Single pass for values and for text that cannot be shown inline. */
function projectBlocks(blocks: DetailBlock[], book: SourceBook): DetailProjection {
  const projection = new DetailProjection();
  for (const block of blocks) {
    if (block.noise) { continue; }
    if (block.field === undefined) {
      if (block.text.trim()) { (block.labeled ? projection.extras : projection.prose).push(block.text); }
      continue;
    }
    const value = block.value.trim();
    const voice = block.field === SourceDetailField.recommendedVoice || block.field === SourceDetailField.availableVoices;
    const existing = projection.fields.get(block.field);
    if (!value || voice || (existing !== undefined && existing !== value)) {
      projection.extras.push(block.text);
      continue;
    }
    projection.fields.set(block.field, value);
  }
  const parsedAuthor = projection.fields.get(SourceDetailField.author);
  if (book.author.trim() && parsedAuthor !== undefined && parsedAuthor !== book.author) {
    const authorBlock = blocks.find((block: DetailBlock) => block.field === SourceDetailField.author);
    if (authorBlock) { projection.extras.push(authorBlock.text); }
  }
  return projection;
}

function startsIndependentBlock(current: DetailBlock | undefined, line: string): boolean {
  if (current === undefined || current.noise) { return true; }
  if (line.trim() === '' && current.field !== undefined &&
    current.field !== SourceDetailField.synopsis && current.field !== SourceDetailField.copyright) { return true; }
  return current.field !== undefined && !multilineFields.includes(current.field) && current.value.trim() !== '';
}

/** Groups intro lines into labelled sections; ambiguous prose stays with the synopsis. */
function parseDetailBlocks(original: string): DetailBlock[] {
  const blocks: DetailBlock[] = [];
  let current: DetailBlock | undefined = undefined;
  for (const line of original.split('\n')) {
    const match = labelLine.exec(line);
    const clean = line.replace(decoration, '').trim();
    const copyright = match === null && copyrightLine.test(clean);
    const key = match === null ? '' : match[1].replace(decoration, '').trim().toLowerCase();
    const field = copyright ? SourceDetailField.copyright : fieldLabels.get(key);
    let labeled = match !== null && labelShape.test(key);
    if (field === undefined && current?.field === SourceDetailField.synopsis && current.lastLine.trim() !== '' &&
      clean === line.trim()) { labeled = false; }
    if (field !== undefined || labeled) {
      current = new DetailBlock(field, labeled, false, copyright ? clean : (match?.[2] ?? ''));
      blocks.push(current);
    } else if (templateNoise.test(line.trim())) {
      current = new DetailBlock(undefined, false, true);
      blocks.push(current);
    } else if (startsIndependentBlock(current, line)) {
      current = new DetailBlock(undefined);
      blocks.push(current);
    }
    current?.pushLine(line);
  }
  return blocks;
}

function decodeUnicodeEscapes(value: string): string {
  return value.replace(/\\u([0-9a-fA-F]{4})/g, (match: string, digits: string): string => {
    const code = Number.parseInt(digits, 16);
    return Number.isFinite(code) ? String.fromCharCode(code) : match;
  });
}

const entityPattern: RegExp = /&(#[0-9]{1,10}|#x[0-9a-fA-F]{1,8}|[A-Za-z][A-Za-z0-9]{0,31});/g;

function namedEntities(): Map<string, string> {
  const table: Map<string, string> = new Map<string, string>();
  const entries: string[] = ['amp|&', 'lt|<', 'gt|>', 'quot|"', 'apos|\'', 'nbsp| ', 'copy|©', 'reg|®',
    'trade|™', 'hellip|…', 'mdash|—', 'ndash|–', 'lsquo|‘', 'rsquo|’', 'ldquo|“', 'rdquo|”',
    'laquo|«', 'raquo|»', 'bull|•', 'middot|·', 'times|×', 'divide|÷', 'deg|°', 'plusmn|±',
    'frac12|½', 'frac14|¼', 'frac34|¾', 'sect|§', 'para|¶', 'dagger|†', 'permil|‰', 'shy|\u00AD',
    'emsp|\u2003', 'ensp|\u2002', 'thinsp|\u2009', 'zwnj|\u200C', 'zwj|\u200D', 'lrm|\u200E', 'rlm|\u200F',
    'larr|←', 'rarr|→', 'harr|↔', 'spades|♠', 'clubs|♣', 'hearts|♥', 'diams|♦'];
  for (const entry of entries) {
    const separator = entry.indexOf('|');
    table.set(entry.slice(0, separator), entry.slice(separator + 1));
  }
  return table;
}
const entityTable: Map<string, string> = namedEntities();

function decodeEntity(body: string): string | undefined {
  if (!body.startsWith('#')) { return entityTable.get(body.toLowerCase()); }
  const hexadecimal: boolean = body.length > 1 && (body[1] === 'x' || body[1] === 'X');
  const code = Number.parseInt(hexadecimal ? body.slice(2) : body.slice(1), hexadecimal ? 16 : 10);
  if (!Number.isFinite(code) || code <= 0 || code > 0x10FFFF) { return ''; }
  if (code >= 0xD800 && code <= 0xDFFF) { return ''; }
  return String.fromCodePoint(code);
}

/** One pass cannot resolve nested escaping such as `&amp;lt;br&amp;gt;`. */
function decodeEntities(value: string): string {
  return value.replace(entityPattern, (match: string, body: string): string => decodeEntity(body) ?? match);
}

function expandEntities(value: string): string {
  let text: string = value;
  for (let pass = 0; pass < 2; pass++) {
    const decoded = decodeEntities(text);
    if (decoded === text) { break; }
    text = decoded;
  }
  return text;
}

/** Source line breaks keep their meaning; only real markup names count as tags. */
function normalizeMarkup(value: string): string {
  return value
    .replace(/\\r\\n|\\n|\\r/g, '\n')
    .replace(/\t/g, ' ')
    .replace(/<\s*br\s*\/?\s*>/gi, '\n')
    .replace(/<\/\s*(?:p|div|li|tr|h[1-6])\s*>/gi, '\n')
    .replace(/<\s*li(?:\s[^>]*)?>/gi, '• ')
    .replace(/<\/?[A-Za-z][^<>]*>/g, '')
    .replace(/<!--[\s\S]*?-->/g, '');
}

/** Display-only normalization of source HTML, escapes and invisible characters. */
export function normalizeSourceIntro(value: string): string {
  if (!value.trim()) { return ''; }
  const unescaped: string = decodeUnicodeEscapes(value).replace(/\\\//g, '/');
  const text: string = normalizeMarkup(expandEntities(unescaped))
    .replace(/\u00a0/g, ' ').replace(/[\u200B\uFEFF]/g, '')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '')
    .replace(/[ \t\f\v]+/g, ' ');
  const lines = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n').map((line: string) => line.trim());
  return lines.join('\n').replace(/\n{3,}/g, '\n\n').trim();
}
