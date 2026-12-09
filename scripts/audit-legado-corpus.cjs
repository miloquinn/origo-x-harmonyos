// Read-only static census of Legado source files. Aggregates only counts and hashes:
// never prints source names, URLs, headers, cookies, rule text or account fields.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');

const MAX_FILE_BYTES = 64 * 1024 * 1024;
const FIELDS = [
  'bookSourceUrl', 'bookSourceName', 'bookSourceType', 'bookSourceGroup', 'bookSourceComment',
  'enabled', 'enabledExplore', 'header', 'jsLib', 'loginUrl', 'loginUi', 'loginCheckJs',
  'coverDecodeJs', 'variableComment', 'concurrentRate', 'exploreUrl', 'exploreScreen', 'searchUrl',
  'bookUrlPattern', 'ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent',
  'ruleReview', 'mainJs', 'eventListener', 'customButton'
];
const RULES = ['ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent', 'ruleReview'];
const FEATURES = {
  js: /<js>|@js:/i,
  template: /\{\{/,
  put: /@put:/i,
  get: /@get:/i,
  chainAnd: /&&/,
  chainOr: /\|\|/,
  modulo: /%%/,
  jsonPath: /\$\.[A-Za-z_@[]|\$\[/,
  regexReplace: /##/,
  all: /@all\b/i,
  ownText: /@owntext\b/i,
  textNodes: /@textNodes\b/i,
  webView: /\bwebView\b/i,
  webJs: /\bwebJs\b/i,
  bodyJs: /\bbodyJs\b/i,
  dataUri: /\bdata:/i,
  java: /\bjava\./,
  deviceId: /\bdeviceID\b/i,
  onPress: /\bonPress\b/i,
  onClick: /\bonClick\b/i,
  commentTag: /<comment/i,
};
const XPATH_LINE = /(^|\n)\s*(?:\/\/[A-Za-z*@[]|\/(?:html|body|div|span|p|a|ul|ol|li|table|tr|td|h[1-6]|main|article|section|meta|img)\b)/i;
const TYPES = ['text', 'audio', 'image', 'file', 'video'];

function walk(target, out) {
  const stat = fs.statSync(target);
  if (stat.isFile()) {
    if (target.toLowerCase().endsWith('.json')) out.push(target);
    return;
  }
  if (!stat.isDirectory()) return;
  for (const entry of fs.readdirSync(target, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    if (entry.name.startsWith('.')) continue;
    walk(path.join(target, entry.name), out);
  }
}

function sourceList(parsed) {
  if (Array.isArray(parsed)) return { list: parsed, wrapper: 'array' };
  if (parsed && typeof parsed === 'object') {
    for (const key of ['bookSources', 'sources', 'data']) {
      if (Array.isArray(parsed[key])) return { list: parsed[key], wrapper: key };
    }
    if (typeof parsed.bookSourceUrl === 'string') return { list: [parsed], wrapper: 'single' };
  }
  return { list: [], wrapper: 'unknown' };
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function nonEmpty(value) {
  if (typeof value === 'string') return value.trim().length > 0;
  if (Array.isArray(value)) return value.length > 0;
  if (isObject(value)) return Object.values(value).some(nonEmpty);
  return value !== null && value !== undefined && value !== false;
}

function ruleStrings(source) {
  const parts = [];
  for (const key of ['searchUrl', 'exploreUrl', 'mainJs', 'jsLib', 'loginUrl', 'loginUi', 'loginCheckJs', 'coverDecodeJs']) {
    if (typeof source[key] === 'string') parts.push(source[key]);
  }
  for (const rule of RULES) {
    if (isObject(source[rule])) {
      for (const value of Object.values(source[rule])) if (typeof value === 'string') parts.push(value);
    }
  }
  for (const key of ['eventListener', 'customButton']) {
    if (Array.isArray(source[key])) {
      for (const item of source[key]) if (isObject(item)) for (const value of Object.values(item)) if (typeof value === 'string') parts.push(value);
    }
  }
  return parts;
}

function hasXPath(parts) {
  return parts.some(part => /@xpath:/i.test(part) || XPATH_LINE.test(part));
}

function bucket(type, source, parts) {
  if (type !== 'text') return 'media';
  if (nonEmpty(source.loginUi) || nonEmpty(source.loginUrl) || nonEmpty(source.loginCheckJs) ||
    FEATURES.webView.test(parts.join('\n'))) return 'login';
  if (FEATURES.js.test(parts.join('\n')) || FEATURES.java.test(parts.join('\n')) ||
    nonEmpty(source.jsLib) || nonEmpty(source.mainJs)) return 'scripted';
  return 'declarative';
}

function emptyReport() {
  const fields = {};
  for (const field of FIELDS) fields[field] = 0;
  const rules = {};
  for (const rule of RULES) rules[rule] = 0;
  const features = { xpath: 0 };
  for (const feature of Object.keys(FEATURES)) features[feature] = 0;
  return {
    schema: 1,
    files: 0,
    fileBytes: 0,
    fileErrors: 0,
    records: 0,
    sources: 0,
    invalidRecords: 0,
    duplicateUrls: 0,
    enabled: 0,
    disabled: 0,
    exploreEnabled: 0,
    grouped: 0,
    ungrouped: 0,
    types: { text: 0, audio: 0, image: 0, file: 0, video: 0, unknown: 0 },
    buckets: { declarative: 0, scripted: 0, login: 0, media: 0 },
    fields,
    rules,
    features,
    login: { loginUrl: 0, loginUi: 0, loginCheckJs: 0 },
    advanced: { ruleReview: 0, mainJs: 0, contentBatch: 0 },
    filesDetail: []
  };
}

function scan(files, maxBytes) {
  const report = emptyReport();
  const urls = new Set();
  for (const file of files) {
    let bytes;
    let digest;
    let detail = { sha256: '', bytes: 0, records: 0, sources: 0, invalidRecords: 0 };
    try {
      const stat = fs.statSync(file);
      if (stat.size > maxBytes) throw new Error('oversized');
      bytes = fs.readFileSync(file);
      digest = crypto.createHash('sha256').update(bytes).digest('hex');
      detail.sha256 = digest;
      detail.bytes = bytes.length;
      report.fileBytes += bytes.length;
      const parsed = JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/, ''));
      const { list } = sourceList(parsed);
      detail.records = list.length;
      report.records += list.length;
      for (const item of list) {
        if (!isObject(item) || typeof item.bookSourceUrl !== 'string' || !item.bookSourceUrl.trim()) {
          detail.invalidRecords++;
          report.invalidRecords++;
          continue;
        }
        detail.sources++;
        report.sources++;
        const url = item.bookSourceUrl.trim();
        if (urls.has(url)) report.duplicateUrls++;
        else urls.add(url);
        if (item.enabled === false) report.disabled++;
        else report.enabled++;
        if (item.enabledExplore === true) report.exploreEnabled++;
        if (typeof item.bookSourceGroup === 'string' && item.bookSourceGroup.trim()) report.grouped++;
        else report.ungrouped++;
        for (const field of FIELDS) if (nonEmpty(item[field])) report.fields[field]++;
        for (const rule of RULES) if (nonEmpty(item[rule])) report.rules[rule]++;
        for (const field of ['loginUrl', 'loginUi', 'loginCheckJs']) if (nonEmpty(item[field])) report.login[field]++;
        for (const field of ['ruleReview', 'mainJs']) {
          if (nonEmpty(item[field])) report.advanced[field]++;
        }
        if (nonEmpty(item.ruleContent) && isObject(item.ruleContent) &&
          (nonEmpty(item.ruleContent.contentBatch) || nonEmpty(item.ruleContent.maxBatchSize))) report.advanced.contentBatch++;
        const parts = ruleStrings(item);
        const text = parts.join('\n');
        for (const [feature, pattern] of Object.entries(FEATURES)) {
          if (pattern.test(text)) report.features[feature]++;
        }
        if (hasXPath(parts)) report.features.xpath++;
        const numeric = Number(item.bookSourceType || 0);
        const type = Number.isInteger(numeric) && numeric >= 0 && numeric < TYPES.length ? TYPES[numeric] : 'unknown';
        report.types[type]++;
        report.buckets[bucket(type, item, parts)]++;
      }
      report.files++;
    } catch (error) {
      report.fileErrors++;
      detail.sha256 = digest || crypto.createHash('sha256').update(String(error.message)).digest('hex');
      if (bytes) detail.bytes = bytes.length;
    }
    report.filesDetail.push(detail);
  }
  return report;
}

function summary(report) {
  const lines = [
    `files: ${report.files} (${report.fileErrors} unreadable), bytes: ${report.fileBytes}`,
    `records: ${report.records}, valid sources: ${report.sources}, invalid: ${report.invalidRecords}, duplicate URLs: ${report.duplicateUrls}`,
    `enabled: ${report.enabled}, disabled: ${report.disabled}, explore: ${report.exploreEnabled}`,
    `types: ${Object.entries(report.types).map(([key, value]) => `${key}=${value}`).join(' ')}`,
    `buckets: ${Object.entries(report.buckets).map(([key, value]) => `${key}=${value}`).join(' ')}`,
    `non-empty rules: ${Object.entries(report.rules).map(([key, value]) => `${key}=${value}`).join(' ')}`,
    `login: loginUrl=${report.login.loginUrl} loginUi=${report.login.loginUi} loginCheckJs=${report.login.loginCheckJs}`,
    `advanced: ruleReview=${report.advanced.ruleReview} mainJs=${report.advanced.mainJs} contentBatch=${report.advanced.contentBatch}`,
    `features: ${Object.entries(report.features).filter(([, value]) => value).map(([key, value]) => `${key}=${value}`).join(' ') || 'none'}`,
    `groups: grouped=${report.grouped} ungrouped=${report.ungrouped}`
  ];
  return lines.join('\n');
}

function main(argv) {
  if (argv.includes('--help') || argv.includes('-h')) {
    console.log('Usage: node scripts/audit-legado-corpus.cjs <file-or-dir>... [--json] [--max-file-mb N]');
    console.log('Prints aggregate counts and file hashes only; never source names, URLs, headers or rule text.');
    return;
  }
  const maxIndex = argv.indexOf('--max-file-mb');
  const maxBytes = (maxIndex >= 0 ? Number(argv[maxIndex + 1]) : 64) * 1024 * 1024;
  if (!Number.isFinite(maxBytes) || maxBytes <= 0) throw new Error('--max-file-mb must be positive');
  const inputs = argv.filter((value, index) => !value.startsWith('--') && (index === 0 || argv[index - 1] !== '--max-file-mb'));
  if (!inputs.length) throw new Error('Usage: node scripts/audit-legado-corpus.cjs <file-or-dir>... [--json]');
  const files = [];
  for (const input of inputs) walk(path.resolve(input), files);
  const unique = [...new Set(files)].sort();
  if (!unique.length) throw new Error('No JSON files found in the supplied paths');
  const report = scan(unique, maxBytes);
  if (argv.includes('--json')) console.log(JSON.stringify(report, null, 2));
  else console.log(summary(report));
}

if (require.main === module) main(process.argv.slice(2));
module.exports = { scan, summary, sourceList, bucket };
