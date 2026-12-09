// Real-DOM offline contract scan.
//
// Node has no DOMParser, so most Legado sources cannot be evaluated there at all.
// This runner loads the SAME engine scripts into headless Chrome and runs every unique
// source against a fixed HTML/JSON stub. No network access is needed: all "requests" are
// answered locally by the page itself.
//
// Output is aggregate only: counts, levels and stable reason labels.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const crypto = require('node:crypto');
const { spawn } = require('node:child_process');
const matrix = require('./build-compatibility-matrix.cjs');
const { engineSources, RAWFILE } = require('./engine-scripts.cjs');
const corpusReport = require('./corpus-report.cjs');

const CHROME_CANDIDATES = [
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/Applications/Chromium.app/Contents/MacOS/Chromium',
  '/usr/bin/chromium', '/usr/bin/chromium-browser', '/usr/bin/google-chrome'
];

function argument(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : fallback;
}

function findChrome() {
  for (const candidate of [argument('--chrome'), ...CHROME_CANDIDATES]) {
    if (candidate && fs.existsSync(candidate)) { return candidate; }
  }
  return undefined;
}

/** Fixed JSON stub: both `name` and `title` appear because real sources use either. */
const STUB_JSON = JSON.stringify({
  code: 0, message: 'ok',
  data: [{ name: 'contract', title: 'contract', author: 'contract',
    bookUrl: 'https://contract.invalid/book', url: 'https://contract.invalid/book',
    intro: 'contract', coverUrl: '', tocUrl: 'https://contract.invalid/toc', lastChapter: 'contract', id: 1 }],
  chapters: [{ title: 'contract', name: 'contract', url: 'https://contract.invalid/chapter', id: 1 }],
  content: 'contract'
});

/**
 * Fixed HTML stub covering the class/id names that the corpus actually selects on.
 * Measured: without these the run reports 85% "empty" that says nothing about the engine.
 */
const STUB_HTML = (() => {
  const names = ('grid bookbox sitembox novelslist2 content p10 list-item novelslistss result-item txt-list ' +
    'wrapper nr item list result-list alistbox hot_sale search-list maininfo col-md-4 cover box_con main ' +
    'bookdetail searchresult l block c_row line panel-body list_article bookcase_list book-list sitebox ' +
    'clearfix fk result category-div body-content lastest search_box book-img-text book bk info layout ' +
    'article box recommend listbox librarylist book_textList2 book-li neirong toplist novel-list search_list ' +
    'search_contain common-bookele searchcon book-list-wrap list-group-item oneboolt ul_b_list itemBox ' +
    'searchTopic bookcon flex hism list_a bd left searchlist s2 s4 title name author cover_img bookname novelname')
    .split(' ');
  const blocks = names.map(name =>
    `<div class="${name}" id="${name}"><ul><li><a class="${name}" href="/book/1">contract</a></li></ul></div>`);
  blocks.push('<ul class="slist txt-list novelslist2 novel-list"><li><a class="name" href="/book/1">' +
    '<img class="cover" src="/c.jpg"/>contract</a><span class="author">contract</span>' +
    '<i class="s2">contract</i><i class="s4">contract</i></li></ul>');
  blocks.push('<table class="grid"><tr class="grid"><td class="grid">' +
    '<a class="grid" href="/book/1">contract</a></td></tr></table>');
  blocks.push('<article class="book item result-item"><a class="name" href="/book/1">contract</a>' +
    '<i class="author">contract</i></article>');
  return `<!doctype html><html><body>\n${blocks.join('\n')}\n</body></html>`;
})();

/**
 * The page body. Vocabulary and output classification are injected from
 * scripts/corpus-report.cjs so this runner cannot drift from the Node runners.
 */
const PAGE = `<!doctype html><meta charset="utf-8"><pre id="out"></pre>
__ENGINE_TAGS__
<script>
const REASONS = __REASONS__;
const classifyValue = __CLASSIFY__;
const STUB_JSON = ${JSON.stringify(STUB_JSON)};
const STUB_HTML = ${JSON.stringify(STUB_HTML)};

function reasonOf(message) {
  const line = String(message || '').trim().split('\\n')[0];
  const lower = line.toLowerCase();
  for (const pair of REASONS) { if (lower.includes(pair[0])) return pair[1]; }
  let hash = 0;
  for (let i = 0; i < line.length; i++) { hash = (hash * 31 + line.charCodeAt(i)) >>> 0; }
  return 'unknown:' + hash.toString(16).slice(0, 8);
}

function runWith(definition, action, stubBody) {
  const payload = { definition, action,
    input: { key: 'contract', page: 1, androidId: '0123456789abcdef', userAgent: 'OrigoX Contract',
      actionTimestamp: 1,
      book: { name: 'contract', bookUrl: 'https://contract.invalid/book' },
      chapter: { title: 'contract', url: 'https://contract.invalid/chapter', index: 0 } },
    state: {}, completed: [] };
  for (let round = 0; round < 64; round++) {
    let envelope;
    try { envelope = JSON.parse(LegadoRuntime.run(payload)); }
    catch (error) { return reasonOf(error.message); }
    // Same resolution order as the native host: pending, then error, then value.
    if (envelope.pending) {
      if (envelope.pending.op !== 'request') { return 'needs:' + envelope.pending.op; }
      payload.completed.push({ op: 'request', args: envelope.pending.args,
        value: { body: stubBody, status: 200,
          headers: { 'content-type': 'application/json; charset=utf-8' } } });
      continue;
    }
    if (envelope.error) { return reasonOf(envelope.error); }
    return classifyValue(action, envelope.value);
  }
  return 'bridge-limit';
}

/** Script rules decide their own body type, so try the declared shape then the other. */
function contract(definition, action, primaryStub) {
  const secondary = primaryStub === STUB_HTML ? STUB_JSON : STUB_HTML;
  const first = runWith(definition, action, primaryStub);
  const second = runWith(definition, action, secondary);
  const rank = value => value === 'ok' ? 3 : (value.startsWith('empty') || value === 'no-books' ? 2 : 1);
  return rank(second) > rank(first) ? second : first;
}

async function main() {
  const batch = await fetch('/batch').then(response => response.json());
  const rows = [];
  for (const item of batch.sources) {
    const definition = JSON.parse(item.definition);
    const primary = item.stub === 'html' ? STUB_HTML : STUB_JSON;
    rows.push({ id: item.id, level: item.level, result: contract(definition, batch.action, primary) });
  }
  document.getElementById('out').textContent = JSON.stringify(rows);
}
main().catch(error => {
  document.getElementById('out').textContent = JSON.stringify({ fatal: String(error) });
});
</script>`;

/** JSONPath rules must receive JSON and CSS/XPath rules must receive HTML. */
function stubKind(record) {
  const listRule = String((record.ruleSearch || {}).bookList || '');
  const scripted = /^\s*[+-]?@js:|<js>/i.test(listRule);
  const jsonShaped = /^\s*[+-]?@json:/i.test(listRule) || /^\s*[+-]?\$/.test(listRule);
  return scripted || !jsonShaped ? 'html' : 'json';
}

function startServer(sources, action) {
  return new Promise(resolve => {
    const server = http.createServer((request, response) => {
      const target = new URL(request.url, 'http://127.0.0.1');
      if (target.pathname === '/batch') {
        response.setHeader('content-type', 'application/json; charset=utf-8');
        response.end(JSON.stringify({ action, sources }));
        return;
      }
      if (target.pathname.startsWith('/engine/')) {
        const relative = target.pathname.slice('/engine/'.length);
        if (!engineSources().some(script => script.relative === relative)) {
          response.writeHead(404); response.end(); return;
        }
        response.setHeader('content-type', 'application/javascript; charset=utf-8');
        response.end(fs.readFileSync(path.join(RAWFILE, relative)));
        return;
      }
      const tags = engineSources().map(script => `<script src="/engine/${script.relative}"></script>`).join('\n');
      response.setHeader('content-type', 'text/html; charset=utf-8');
      response.end(PAGE
        .replace('__ENGINE_TAGS__', tags)
        .replace('__REASONS__', JSON.stringify(corpusReport.REASONS))
        .replace('__CLASSIFY__', String(corpusReport.classifyOutput)));
    });
    server.listen(0, '127.0.0.1', () => resolve({ server, port: server.address().port }));
  });
}

async function main() {
  const corpus = argument('--corpus');
  if (!corpus) {
    throw new Error('Usage: node scripts/compatibility-dom-scan.cjs --corpus <file.json> [--action search] [--limit N]');
  }
  const action = argument('--action', 'search');
  const limit = Number(argument('--limit', '0'));
  const chrome = findChrome();
  if (!chrome) { throw new Error('No Chrome/Chromium found; pass --chrome <path>'); }

  const raw = fs.readFileSync(corpus);
  const records = matrix.decode(raw);
  const seen = new Set();
  const sources = [];
  for (const record of records) {
    if (!record || typeof record.bookSourceUrl !== 'string' || !record.bookSourceUrl.trim()) { continue; }
    if (seen.has(record.bookSourceUrl)) { continue; }
    seen.add(record.bookSourceUrl);
    sources.push({ id: sources.length, level: matrix.classify(record).level,
      stub: stubKind(record), definition: JSON.stringify(record) });
    if (limit > 0 && sources.length >= limit) { break; }
  }
  if (sources.length === 0) { throw new Error('No sources to scan'); }

  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'origo-dom-scan-'));
  const { server, port } = await startServer(sources, action);
  const browser = spawn(chrome, [
    '--headless=new', '--no-sandbox', '--disable-gpu', '--disable-background-networking',
    '--disable-extensions', '--no-first-run', '--disable-dev-shm-usage',
    `--user-data-dir=${path.join(temporary, 'profile')}`,
    '--virtual-time-budget=600000',
    '--dump-dom', `http://127.0.0.1:${port}/`
  ], { stdio: ['ignore', 'pipe', 'pipe'] });

  let stdout = '';
  let stderr = '';
  browser.stdout.on('data', chunk => { stdout += chunk.toString(); });
  browser.stderr.on('data', chunk => { stderr += chunk.toString(); });
  const timeout = setTimeout(() => browser.kill('SIGKILL'), Number(argument('--timeout', '900000')));
  const exitCode = await new Promise(resolve => browser.on('close', resolve));
  clearTimeout(timeout);
  server.close();
  fs.rmSync(temporary, { recursive: true, force: true });

  const rows = corpusReport.decodePre(stdout);
  if (!rows || rows.fatal) {
    console.error(JSON.stringify({ error: 'DOM scan did not produce a report', exitCode,
      detail: rows && rows.fatal, stderr: stderr.slice(-2000), stdoutTail: stdout.slice(-2000) }));
    process.exitCode = 1;
    return;
  }

  const outcomes = {};
  const byLevel = {};
  for (const row of rows) {
    outcomes[row.result] = (outcomes[row.result] || 0) + 1;
    const bucket = byLevel[row.level] || (byLevel[row.level] = {});
    bucket[row.result] = (bucket[row.result] || 0) + 1;
  }
  const perLevel = {};
  for (const [level, counts] of Object.entries(byLevel)) {
    const total = Object.values(counts).reduce((sum, value) => sum + value, 0);
    perLevel[level] = { total, ok: counts.ok || 0 };
  }
  const summary = {
    schema: 2,
    host: 'chrome-dom',
    corpus: { sha256: crypto.createHash('sha256').update(raw).digest('hex'), bytes: raw.length, records: records.length },
    action,
    scanned: rows.length,
    levels: Object.fromEntries(Object.entries(perLevel).map(([level, value]) => [level, value.total])),
    ...corpusReport.summarize(outcomes, rows.length, perLevel),
    outcomes: Object.entries(outcomes).sort((a, b) => b[1] - a[1])
      .map(([reason, count]) => ({ reason, count, share: Number((count / rows.length * 100).toFixed(2)) }))
  };
  console.log(JSON.stringify(summary, null, 2));
}

if (require.main === module) {
  main().catch(error => { console.error(`DOM scan failed: ${error.message}`); process.exitCode = 1; });
}
