// Full-corpus offline contract scan.
// Runs every unique source through the shipped interpreter against a fixed stub
// response and reports the outcome distribution. Read-only, prints only counts and
// stable reason labels: never source names, URLs, headers, cookies or rule text.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');
const matrix = require('./build-compatibility-matrix.cjs');
const { engineSources } = require('./engine-scripts.cjs');
const corpusReport = require('./corpus-report.cjs');

const ENGINE = path.resolve(__dirname, '../entry/src/main/resources/rawfile');
const ACTIONS = ['search', 'exploreKinds', 'detail', 'catalog', 'content'];
const DEFAULT_ACTION = 'search';

function argument(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : fallback;
}

function engine() {
  // Loaded from the shared manifest: a hardcoded list here silently skipped the CSS and
  // JSON modules once, which made every JSON rule look like an empty result.
  const context = vm.createContext({ URL, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer });
  for (const script of engineSources()) {
    vm.runInContext(script.source, context, { filename: script.path });
  }
  return context;
}

function stubBook() {
  return { name: 'contract', title: 'contract', author: 'contract', bookUrl: 'https://contract.invalid/book',
    url: 'https://contract.invalid/book', intro: 'contract', coverUrl: '', tocUrl: 'https://contract.invalid/toc',
    lastChapter: 'contract', id: 1 };
}

function stubBody() {
  const book = stubBook();
  // The stub must not assume one field naming convention: real sources use both
  // `name` and `title` for the same concept, so both are present.
  return JSON.stringify({
    code: 0, message: 'ok', data: [book], list: [book], books: [book], items: [book], result: [book],
    title: 'contract', name: 'contract', author: 'contract', url: 'https://contract.invalid/book',
    chapters: [{ title: 'contract', name: 'contract', url: 'https://contract.invalid/chapter' }],
    content: 'contract'
  });
}

function contract(context, definition, action) {
  const payload = {
    definition, action,
    input: { key: 'contract', page: 1, androidId: '0123456789abcdef', userAgent: 'OrigoX Contract',
      actionTimestamp: 1, book: stubBook(),
      chapter: { title: 'contract', url: 'https://contract.invalid/chapter', index: 0 } },
    state: {}, completed: []
  };
  for (let round = 0; round < 64; round++) {
    let envelope;
    try { envelope = JSON.parse(context.LegadoRuntime.run(payload)); }
    catch (error) { return corpusReport.reasonOf(error.message); }
    // The app resolves envelopes in this exact order: pending first, then error, then
    // value. `value` is null on every pending round, so checking value first would mark
    // almost every source as passed without ever running its rules.
    if (envelope.pending) {
      if (envelope.pending.op !== 'request') { return `needs:${envelope.pending.op}`; }
      payload.completed.push({ op: 'request', args: envelope.pending.args,
        value: { body: stubBody(), status: 200,
          headers: { 'content-type': 'application/json; charset=utf-8' } } });
      continue;
    }
    if (envelope.error) { return corpusReport.reasonOf(envelope.error); }
    return corpusReport.classifyOutput(action, envelope.value);
  }
  return 'bridge-limit';
}

function main() {
  const corpus = argument('--corpus');
  if (!corpus) { throw new Error('Usage: node scripts/compatibility-scan.cjs --corpus <file.json> [--action search]'); }
  const action = argument('--action', DEFAULT_ACTION);
  if (!ACTIONS.includes(action)) { throw new Error(`Unknown action ${action}; expected one of ${ACTIONS.join(', ')}`); }
  const raw = fs.readFileSync(corpus);
  const records = matrix.decode(raw);
  if (records.length === 0) { throw new Error('Corpus contains no readable source records'); }

  const context = engine();
  const seen = new Set();
  const outcomes = {};
  const levels = { C1: 0, C2: 0, C3: 0, C4: 0, C5: 0 };
  const byLevel = {};
  let scanned = 0;
  for (const record of records) {
    if (!record || typeof record.bookSourceUrl !== 'string' || !record.bookSourceUrl.trim()) { continue; }
    if (seen.has(record.bookSourceUrl)) { continue; }
    seen.add(record.bookSourceUrl);
    scanned++;
    const meta = matrix.classify(record);
    levels[meta.level] = (levels[meta.level] || 0) + 1;
    let definition;
    try { definition = JSON.parse(JSON.stringify(record)); }
    catch (_) { outcomes['invalid:unserializable'] = (outcomes['invalid:unserializable'] || 0) + 1; continue; }
    const result = contract(context, definition, action);
    outcomes[result] = (outcomes[result] || 0) + 1;
    const bucket = byLevel[meta.level] || (byLevel[meta.level] = {});
    bucket[result] = (bucket[result] || 0) + 1;
  }

  // A reason that only says the host lacks a capability is NOT a source failure, and it is
  // not a pass either. The plan requires per-level reporting, never one global "rate".
  const perLevel = {};
  for (const [level, counts] of Object.entries(byLevel)) {
    const total = Object.values(counts).reduce((sum, value) => sum + value, 0);
    const env = corpusReport.ENVIRONMENT_ONLY.reduce((sum, reason) => sum + (counts[reason] || 0), 0);
    perLevel[level] = { total, ok: counts.ok || 0, environmentBlocked: env, other: total - env - (counts.ok || 0) };
  }

  const result = {
    schema: 2,
    host: 'node-no-dom',
    note: 'Node has no DOMParser: HTML/CSS/XPath rules are environmentBlocked, not failures. ' +
      'ok means real output (books/chapters/content), not merely a returned value.',
    corpus: { sha256: crypto.createHash('sha256').update(raw).digest('hex'), bytes: raw.length, records: records.length },
    action,
    scanned,
    levels,
    ...corpusReport.summarize(outcomes, scanned, perLevel),
    outcomes: Object.entries(outcomes).sort((a, b) => b[1] - a[1])
      .map(([reason, count]) => ({ reason, count, share: Number((count / scanned * 100).toFixed(2)) }))
  };
  console.log(JSON.stringify(result, null, 2));
}

if (require.main === module) {
  try { main(); }
  catch (error) { console.error(`Compatibility scan failed: ${error.message}`); process.exitCode = 1; }
}
module.exports = { contract };
