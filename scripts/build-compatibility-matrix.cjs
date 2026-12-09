// Samples a Legado corpus into a compatibility matrix.
// Read-only. Emits only per-sample hashes, bucket/feature counts and offline contract
// results: never source names, URLs, headers, cookies, rule text or account fields.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');
const { engineSources } = require('./engine-scripts.cjs');
const corpusReport = require('./corpus-report.cjs');

const SCRIPT = path.resolve(__dirname, '..');
const ENGINE = path.join(SCRIPT, 'entry/src/main/resources/rawfile');
const RULES = ['ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent', 'ruleReview'];

function argument(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : fallback;
}

function sha256(bytes) {
  return crypto.createHash('sha256').update(bytes).digest('hex');
}

function decode(raw) {
  const text = raw.toString('utf8').replace(/^\uFEFF/, '').trim();
  let parsed;
  try { parsed = JSON.parse(text); }
  catch (_) { return []; }
  if (Array.isArray(parsed)) { return parsed; }
  if (parsed && typeof parsed === 'object') {
    for (const key of ['bookSources', 'sources', 'data', 'bookSourceList']) {
      if (Array.isArray(parsed[key])) { return parsed[key]; }
    }
    if (typeof parsed.bookSourceUrl === 'string') { return [parsed]; }
  }
  return [];
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function present(value) {
  if (typeof value === 'string') { return value.trim().length > 0; }
  if (Array.isArray(value)) { return value.length > 0; }
  if (isObject(value)) { return Object.values(value).some(present); }
  return value !== null && value !== undefined && value !== false;
}

function ruleText(source) {
  const parts = [];
  for (const key of ['searchUrl', 'exploreUrl', 'mainJs', 'jsLib', 'loginUrl', 'loginUi', 'loginCheckJs', 'coverDecodeJs', 'contentBatch']) {
    if (typeof source[key] === 'string') { parts.push(source[key]); }
  }
  for (const rule of RULES) {
    if (isObject(source[rule])) {
      for (const value of Object.values(source[rule])) { if (typeof value === 'string') { parts.push(value); } }
    }
  }
  return parts.join('\n');
}

/**
 * Compatibility levels follow docs/legado3-harmonyos-plan.md §4.3:
 * C1 declarative text, C2 scripted text, C3 interactive text, C4 media/files, C5 advanced protocol.
 * These are capability levels, not a difficulty score. A source that needs a visible
 * browser belongs to C3 even if its search rule is otherwise declarative.
 */
function classify(source) {
  const text = ruleText(source);
  const login = present(source.loginUi) || present(source.loginUrl) || present(source.loginCheckJs);
  const browser = /\bwebView\b|\bwebJs\b|\bbodyJs\b|showBrowser|startBrowserAwait|showReadingBrowser/i.test(text);
  const scripted = /<js>|@js:/i.test(text) || /\bjava\./i.test(text) || present(source.jsLib) || present(source.mainJs);
  const type = typeof source.bookSourceType === 'number' ? source.bookSourceType : 0;
  let level = 'C1';
  if (type !== 0) { level = 'C4'; }
  else if (present(source.ruleReview) || present(source.mainJs) || present(source.contentBatch)) { level = 'C5'; }
  else if (browser) { level = 'C3'; }
  else if (login || scripted) { level = 'C2'; }
  return { level, type, login, scripted, browser };
}

function features(source) {
  const text = ruleText(source);
  return {
    js: /<js>|@js:/i.test(text),
    template: /\{\{/.test(text),
    put: /@put:/i.test(text),
    get: /@get:/i.test(text),
    all: /@all\b/i.test(text),
    ownText: /@ownText\b/i.test(text),
    textNodes: /@textNodes\b/i.test(text),
    xpath: /@xpath:/i.test(text) || /(^|\n)\s*\/\//.test(text),
    jsonPath: /\$\.[A-Za-z_@[]|\$\[/.test(text),
    regexReplace: /##/.test(text),
    java: /\bjava\./i.test(text),
    webView: /\bwebView\b/i.test(text)
  };
}

/** Loads the shipped interpreter exactly as the app does, without native bridges. */
function engine() {
  // Shared manifest, so a new engine module cannot be missed by this host either.
  const context = vm.createContext({ URL, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer, console: undefined });
  for (const script of engineSources()) {
    vm.runInContext(script.source, context, { filename: script.path });
  }
  return context;
}

/**
 * Offline contract: run each rule action against a deterministic stub response so the
 * rule pipeline is exercised end to end without touching the network. The stub is
 * fixed per op, which means a failure is attributable to the rules, not the fixture.
 * A source that still needs more host data than the stub provides stops at a declared
 * stage instead of collapsing into a vague "unusable".
 */
function offlineContract(context, definition) {
  const actions = ['search', 'exploreKinds', 'detail', 'catalog', 'content'];
  const outcome = {};
  for (const action of actions) {
    const payload = {
      definition,
      action,
      input: { key: 'contract', page: 1, androidId: '0123456789abcdef', userAgent: 'OrigoX Contract',
        actionTimestamp: 1, book: { name: 'contract', bookUrl: 'https://contract.invalid/book' },
        chapter: { title: 'contract', url: 'https://contract.invalid/chapter', index: 0 } },
      state: {}, completed: []
    };
    outcome[action] = runContractAction(context, payload);
  }
  return outcome;
}

/** A stub response is stable, small and structurally valid for JSON and HTML rules. */
function stubBody() {
  const book = { name: 'contract', author: 'contract', bookUrl: 'https://contract.invalid/book',
    intro: 'contract', coverUrl: '', tocUrl: 'https://contract.invalid/toc', lastChapter: 'contract' };
  return JSON.stringify({
    code: 0, message: 'ok',
    data: [book], list: [book], books: [book], items: [book], result: [book],
    chapters: [{ title: 'contract', url: 'https://contract.invalid/chapter' }],
    content: 'contract'
  });
}

function runContractAction(context, payload) {
  for (let round = 0; round < 64; round++) {
    let envelope;
    try { envelope = JSON.parse(context.LegadoRuntime.run(payload)); }
    catch (error) { return `throw:${corpusReport.reasonOf(error.message)}`; }
    if (envelope.pending) {
      const call = envelope.pending;
      if (call.op !== 'request') { return `needs-host:${call.op}`; }
      payload.completed.push({ op: 'request', args: call.args,
        value: { body: stubBody(), status: 200, headers: { 'content-type': 'application/json; charset=utf-8' } } });
      continue;
    }
    if (envelope.error) { return `error:${corpusReport.reasonOf(envelope.error)}`; }
    // Same judgement as the scan: a returned value must contain usable output.
    return corpusReport.classifyOutput(payload.action, envelope.value);
  }
  return 'bridge-limit';
}

function main() {
  const corpus = argument('--corpus');
  if (!corpus) { throw new Error('Usage: node scripts/build-compatibility-matrix.cjs --corpus <file.json> [--size 30] [--seed 7]'); }
  const size = Number(argument('--size', '30'));
  const seed = Number(argument('--seed', '7'));
  const raw = fs.readFileSync(corpus);
  const records = decode(raw);
  if (records.length === 0) { throw new Error('Corpus contains no readable source records'); }

  // Deterministic stratified sampling: proportional across levels, and the same
  // corpus + seed always yields the same matrix, so rows are reproducible.
  const byUrl = new Map();
  for (const record of records) {
    if (!isObject(record) || typeof record.bookSourceUrl !== 'string' || !record.bookSourceUrl.trim()) { continue; }
    if (!byUrl.has(record.bookSourceUrl)) { byUrl.set(record.bookSourceUrl, record); }
  }
  const unique = [...byUrl.values()].sort((a, b) => sha256(a.bookSourceUrl).localeCompare(sha256(b.bookSourceUrl)));
  const levelOrder = ['C1', 'C2', 'C3', 'C4'];
  const buckets = levelOrder.map(level => unique.filter(record => classify(record).level === level));
  const distribution = {};
  levelOrder.forEach((level, index) => { distribution[level] = buckets[index].length; });

  // Largest-remainder allocation keeps every represented level in the sample.
  const quota = buckets.map(bucket => Math.floor((bucket.length / unique.length) * size));
  let allocated = quota.reduce((sum, value) => sum + value, 0);
  const remainders = buckets.map((bucket, index) => ({ index, rest: (bucket.length / unique.length) * size - quota[index] }))
    .sort((a, b) => b.rest - a.rest);
  for (const entry of remainders) {
    if (allocated >= size) { break; }
    if (buckets[entry.index].length > quota[entry.index]) { quota[entry.index]++; allocated++; }
  }
  // Guarantee at least one row per non-empty level when the budget allows it.
  for (let index = 0; index < buckets.length && allocated < size; index++) {
    if (buckets[index].length > 0 && quota[index] === 0) { quota[index] = 1; allocated++; }
  }
  const sampled = [];
  for (let index = 0; index < buckets.length; index++) {
    for (const record of buckets[index].slice(0, quota[index])) { sampled.push(record); }
  }

  const context = engine();
  const rows = sampled.map((record, index) => {
    const meta = classify(record);
    const flags = features(record);
    const definition = JSON.parse(JSON.stringify(record));
    const contract = offlineContract(context, definition);
    return {
      sample: sha256(record.bookSourceUrl).slice(0, 12),
      index,
      level: meta.level,
      type: meta.type,
      login: meta.login,
      scripted: meta.scripted,
      features: Object.keys(flags).filter(key => flags[key]),
      contract,
      fingerprint: sha256(JSON.stringify(record)).slice(0, 16)
    };
  });

  const report = {
    schema: 1,
    corpus: { sha256: sha256(raw), bytes: raw.length, records: records.length, uniqueUrls: unique.length },
    sampling: { size, seed, sampled: sampled.length },
    distribution: levelOrder.reduce((out, level) => {
      out[level] = unique.filter(record => classify(record).level === level).length; return out;
    }, {}),
    rows
  };
  console.log(JSON.stringify(report, null, 2));
}

if (require.main === module) {
  try { main(); }
  catch (error) { console.error(`Matrix build failed: ${error.message}`); process.exitCode = 1; }
}
module.exports = { decode, classify, features };
