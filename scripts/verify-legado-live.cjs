// Live link verification: search -> detail -> catalog -> content against real sites.
//
// Why this exists: offline contracts only prove that rules can produce data from a fixed
// fixture. They say nothing about whether a site still works. This runner executes the
// same engine scripts inside headless Chrome (so ArkWeb-style DOM rules behave like the
// app) while Node performs every real HTTP request through curl.
//
// Safety: read-only. It never logs bodies, credentials, cookies or URLs. Output is per
// sample: stage reached, counts, and a stable failure label.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const crypto = require('node:crypto');
const { spawn, execFile } = require('node:child_process');
const { engineSources } = require('./engine-scripts.cjs');
const matrix = require('./build-compatibility-matrix.cjs');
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

function stableDeviceId() {
  const dir = path.join(os.homedir(), '.origo');
  const file = path.join(dir, 'verify-device-id');
  try {
    const existing = fs.readFileSync(file, 'utf8').trim();
    if (/^[0-9a-f]{16}$/.test(existing)) { return existing; }
  } catch (_) { /* create below */ }
  const generated = crypto.randomBytes(8).toString('hex');
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(file, generated, { mode: 0o600 });
  return generated;
}

function hostForRequest(request) {
  // Mirrors LegadoTransport: source headers, source timeout, bounded response size.
  // --compressed: sources commonly answer gzip/br. Without it the body arrives binary and
  // JSON rules fail with "Unexpected token '\u001f'".
  const argv = ['--silent', '--show-error', '--compressed', '--max-time', '25', '--max-filesize', '8388608',
    '--request', request.method || 'GET', '--dump-header', '-', '--location', '--max-redirs', '5'];
  for (const [key, value] of Object.entries(request.headers || {})) { argv.push('--header', `${key}: ${value}`); }
  if (request.body != null && request.body !== '') { argv.push('--data-binary', request.body); }
  argv.push(request.url);
  return new Promise(resolve => {
    execFile('curl', argv, { maxBuffer: 10 * 1024 * 1024, encoding: 'buffer' }, (error, stdout) => {
      if (error || !stdout || stdout.length === 0) {
        // Classify instead of collapsing every transport failure into "network":
        // DNS/TLS/timeout/http-status are different problems with different fixes.
        const message = String((error && (error.stderr || error.message)) || '').toLowerCase();
        let kind = 'network';
        if (message.includes('could not resolve') || message.includes('name or service')) { kind = 'dns'; }
        else if (message.includes('timed out') || message.includes('operation timeout')) { kind = 'timeout'; }
        else if (message.includes('ssl') || message.includes('certificate')) { kind = 'tls'; }
        else if (message.includes('empty reply')) { kind = 'empty-reply'; }
        else if (message.includes('too large') || message.includes('maximum file size')) { kind = 'too-large'; }
        else if (message.includes('403')) { kind = 'http-403'; }
        else if (message.includes('404')) { kind = 'http-404'; }
        resolve({ ok: false, error: kind });
        return;
      }
      // With --location curl writes one header block per hop. Only the last block precedes
      // the body; using the first separator leaks "HTTP/1.1 ..." into the body and breaks
      // JSON rules with "Unexpected token 'H'".
      const headText = stdout.toString('latin1');
      const lastBlock = headText.lastIndexOf('\r\nHTTP/');
      const searchFrom = lastBlock < 0 ? 0 : lastBlock + 2;
      const separator = headText.indexOf('\r\n\r\n', searchFrom);
      if (separator < 0) { resolve({ ok: false, error: 'no-headers' }); return; }
      const head = headText.slice(searchFrom, separator);
      const status = Number((head.match(/HTTP\/[\d.]+ (\d+)/) || [])[1]) || 0;
      const headers = {};
      for (const line of head.split('\r\n').slice(1)) {
        const split = line.indexOf(':');
        if (split > 0) { headers[line.slice(0, split).toLowerCase()] = line.slice(split + 1).trim(); }
      }
      let body;
      try { body = new TextDecoder(request.charset || 'utf-8').decode(stdout.subarray(separator + 4)); }
      catch (_) { resolve({ ok: false, error: 'decode' }); return; }
      resolve({ ok: true, value: { body, status, headers, url: request.url } });
    });
  });
}

const PAGE = `<!doctype html><meta charset="utf-8"><pre id="out"></pre>
__ENGINE_TAGS__
<script>
// The page runs the engine and asks the Node host for every real request. This mirrors
// LegadoRuntime's pending/completed replay loop exactly.
async function runAction(definition, action, input, maxRequests) {
  const payload = { definition, action, input, state: {}, completed: [] };
  for (let round = 0; round < 512; round++) {
    let envelope;
    try { envelope = JSON.parse(LegadoRuntime.run(payload)); }
    catch (error) { return { stage: 'throw', error: String(error.message || error) }; }
    if (envelope.pending) {
      if (envelope.pending.op !== 'request') { return { stage: 'needs-host', detail: envelope.pending.op }; }
      if (payload.completed.length >= maxRequests) { return { stage: 'request-cap' }; }
      const answer = await fetch('/request', { method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify(envelope.pending.args[0]) }).then(response => response.json());
      if (!answer.ok) { return { stage: 'network', detail: answer.error }; }
      payload.completed.push({ op: 'request', args: envelope.pending.args, value: answer.value });
      continue;
    }
    if (envelope.error) { return { stage: 'rule-error', error: String(envelope.error) }; }
    return { stage: 'value', value: envelope.value };
  }
  return { stage: 'bridge-limit' };
}

function usableBooks(value) {
  if (!value || !Array.isArray(value.books)) return [];
  return value.books.filter(book => book && String(book.name || '').trim() && String(book.bookUrl || '').trim());
}

function hanCount(text) {
  return (String(text || '').match(/[\\u3400-\\u9fff]/g) || []).length;
}

async function verifyOne(item) {
  const definition = JSON.parse(item.definition);
  const query = item.query;
  const report = { id: item.id, level: item.level };

  const failures = [];
  const note = (stage, result) => {
    if (result.stage !== 'value') {
      failures.push({ stage, stageLabel: result.stage, detail: String(result.detail || ''),
        error: String(result.error || '').slice(0, 180) });
    }
  };
  report.failures = failures;
  const search = await runAction(definition, 'search', { key: query, page: 1 }, 4);
  note('search', search);
  report.search = search.stage === 'value' ? 'ok' : search.stage + (search.detail ? ':' + search.detail : '');
  if (search.stage !== 'value') { return report; }
  const books = usableBooks(search.value);
  report.searchBooks = books.length;
  if (!books.length) { report.search = 'empty'; return report; }

  const seed = books[0];
  const detail = await runAction(definition, 'detail', { book: seed }, 4);
  note('detail', detail);
  report.detail = detail.stage === 'value' ? 'ok' : detail.stage;
  if (detail.stage !== 'value') { return report; }
  const book = detail.value || seed;

  const catalog = await runAction(definition, 'catalog', { book }, 24);
  note('catalog', catalog);
  report.catalog = catalog.stage === 'value' ? 'ok' : catalog.stage;
  if (catalog.stage !== 'value') { return report; }
  const chapters = (catalog.value && Array.isArray(catalog.value.chapters) ? catalog.value.chapters : [])
    .filter(chapter => chapter && chapter.url && !chapter.isVolume);
  report.chapters = chapters.length;
  if (!chapters.length) { report.catalog = 'empty'; return report; }

  // Content is checked on the first chapter: the link either yields readable prose or it
  // does not. Reading more chapters only costs the site bandwidth.
  const content = await runAction(definition, 'content',
    { book: (catalog.value && catalog.value.book) || book, chapter: chapters[0] }, 8);
  note('content', content);
  report.content = content.stage === 'value' ? 'ok' : content.stage;
  if (content.stage === 'value') {
    const text = typeof content.value === 'string' ? content.value : JSON.stringify(content.value || '');
    report.contentChars = text.length;
    report.contentHan = hanCount(text);
  }
  return report;
}

async function main() {
  const batch = await fetch('/batch').then(response => response.json());
  const results = [];
  for (const item of batch.items) {
    try { results.push(await verifyOne(item)); }
    catch (error) { results.push({ id: item.id, level: item.level, search: 'throw', detail: String(error.message) }); }
  }
  document.getElementById('out').textContent = JSON.stringify(results);
}
main().catch(error => {
  document.getElementById('out').textContent = JSON.stringify({ fatal: String(error && error.message || error) });
});
</script>`;

/** Bounded parallel host probe: records only whether a host answers HTTP at all. */
function probeHosts(origins, concurrency) {
  return new Promise(resolve => {
    const online = new Set();
    let index = 0;
    let active = 0;
    const next = () => {
      while (active < concurrency && index < origins.length) {
        const origin = origins[index++];
        active++;
        const argv = ['--silent', '--output', '/dev/null', '--write-out', '%{http_code}',
          '--max-time', '6', '--connect-timeout', '4', '--head', origin];
        execFile('curl', argv, { timeout: 9000, maxBuffer: 64 * 1024 }, (error, stdout) => {
          active--;
          const code = String(stdout || '').trim();
          // Any HTTP answer means the host is alive; 403/404 still host a working server.
          if (!error && /^[1-5]\d\d$/.test(code)) { online.add(origin); }
          if (index >= origins.length && active === 0) { resolve(online); }
          else { next(); }
        });
      }
      if (origins.length === 0) { resolve(online); }
    };
    next();
  });
}

function startServer(items, query) {
  return new Promise(resolve => {
    const server = http.createServer((request, response) => {
      const target = new URL(request.url, 'http://127.0.0.1');
      if (target.pathname === '/batch') {
        response.setHeader('content-type', 'application/json; charset=utf-8');
        response.end(JSON.stringify({ items, query }));
        return;
      }
      if (target.pathname === '/request' && request.method === 'POST') {
        let body = '';
        request.on('data', chunk => { body += chunk; if (body.length > 1024 * 1024) { request.destroy(); } });
        request.on('end', async () => {
          let answer;
          try { answer = await hostForRequest(JSON.parse(body)); }
          catch (error) { answer = { ok: false, error: 'host' }; }
          response.setHeader('content-type', 'application/json; charset=utf-8');
          response.end(JSON.stringify(answer));
        });
        return;
      }
      if (target.pathname.startsWith('/engine/')) {
        const relative = target.pathname.slice('/engine/'.length);
        if (!engineSources().some(script => script.relative === relative)) {
          response.writeHead(404); response.end(); return;
        }
        response.setHeader('content-type', 'application/javascript; charset=utf-8');
        response.end(fs.readFileSync(path.join(__dirname, '../entry/src/main/resources/rawfile', relative)));
        return;
      }
      const tags = engineSources().map(script => `<script src="/engine/${script.relative}"></script>`).join('\n');
      response.setHeader('content-type', 'text/html; charset=utf-8');
      response.end(PAGE.replace('__ENGINE_TAGS__', tags));
    });
    server.listen(0, '127.0.0.1', () => resolve({ server, port: server.address().port }));
  });
}

async function main() {
  const corpus = argument('--corpus');
  if (!corpus) {
    throw new Error('Usage: node scripts/verify-legado-live.cjs --corpus <file.json> ' +
      '[--query 书名] [--limit 5] [--seed 7] [--timeout 600000]');
  }
  const query = argument('--query', '三体');
  const limit = Number(argument('--limit', '5'));
  const chrome = findChrome();
  if (!chrome) { throw new Error('No Chrome/Chromium found; pass --chrome <path>'); }

  const raw = fs.readFileSync(corpus);
  const records = matrix.decode(raw);
  const seen = new Set();
  const pool = [];
  for (const record of records) {
    if (!record || typeof record.bookSourceUrl !== 'string' || !record.bookSourceUrl.trim()) { continue; }
    if (seen.has(record.bookSourceUrl)) { continue; }
    seen.add(record.bookSourceUrl);
    pool.push(record);
  }
  // Deterministic sample: same corpus and limit always select the same sources.
  pool.sort((a, b) => crypto.createHash('sha256').update(a.bookSourceUrl).digest('hex')
    .localeCompare(crypto.createHash('sha256').update(b.bookSourceUrl).digest('hex')));
  // --reachable-only keeps the run honest and polite: sources on dead hosts cannot tell
  // us anything about the engine, and probing thousands of sites wastes their bandwidth.
  // Host probing is bounded and parallel, and only an HTTP status is recorded.
  let candidates = pool;
  if (process.argv.includes('--reachable-only')) {
    const hosts = [];
    const seenHosts = new Set();
    for (const record of pool) {
      let origin;
      try { origin = new URL(record.bookSourceUrl).origin; } catch (_) { continue; }
      if (seenHosts.has(origin)) { continue; }
      seenHosts.add(origin);
      hosts.push(origin);
    }
    const probeLimit = Number(argument('--probe-hosts', '400'));
    const online = await probeHosts(hosts.slice(0, probeLimit), Number(argument('--probe-concurrency', '24')));
    process.stderr.write(`probed ${Math.min(hosts.length, probeLimit)} hosts, online ${online.size}\n`);
    candidates = pool.filter(record => {
      try { return online.has(new URL(record.bookSourceUrl).origin); } catch (_) { return false; }
    });
  }

  // --id lets a single known sample be re-run while debugging a stage failure.
  const wanted = argument('--id', '');
  const selected = wanted
    ? pool.filter(record => crypto.createHash('sha256').update(record.bookSourceUrl).digest('hex').startsWith(wanted))
    : candidates.slice(0, limit);
  const items = selected.map((record, index) => ({
    id: crypto.createHash('sha256').update(record.bookSourceUrl).digest('hex').slice(0, 12),
    level: matrix.classify(record).level,
    query,
    definition: JSON.stringify(record)
  }));

  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'origo-live-'));
  const { server, port } = await startServer(items, query);
  const browser = spawn(chrome, [
    '--headless=new', '--no-sandbox', '--disable-gpu', '--disable-background-networking',
    '--disable-dev-shm-usage', '--no-first-run',
    `--user-data-dir=${path.join(temporary, 'profile')}`,
    '--virtual-time-budget=600000',
    '--dump-dom', `http://127.0.0.1:${port}/`
  ], { stdio: ['ignore', 'pipe', 'ignore'] });
  let stdout = '';
  browser.stdout.on('data', chunk => { stdout += chunk.toString(); });
  const timeout = setTimeout(() => browser.kill('SIGKILL'), Number(argument('--timeout', '900000')));
  await new Promise(resolve => browser.on('close', resolve));
  clearTimeout(timeout);
  server.close();
  fs.rmSync(temporary, { recursive: true, force: true });

  const report = corpusReport.decodePre(stdout);
  if (!report || report.fatal) {
    console.error(JSON.stringify({ error: 'live verification produced no report', detail: report && report.fatal }));
    process.exitCode = 1;
    return;
  }

  const stages = ['search', 'detail', 'catalog', 'content'];
  const summary = { schema: 1, corpus: { sha256: crypto.createHash('sha256').update(raw).digest('hex') },
    query, requested: items.length, verified: report.length, stages: {}, samples: report.map(row => ({
      id: row.id, level: row.level,
      search: row.search, books: row.searchBooks, detail: row.detail,
      catalog: row.catalog, chapters: row.chapters,
      content: row.content, contentHan: row.contentHan,
      // Raw stage detail is needed to tell "site changed" apart from "our request failed".
      failures: row.failures
    })) };
  for (const stage of stages) {
    summary.stages[stage] = report.filter(row => row[stage] === 'ok').length;
  }
  summary.readable = report.filter(row => row.content === 'ok' && Number(row.contentHan) >= 100).length;
  console.log(JSON.stringify(summary, null, 2));
}

if (require.main === module) {
  main().catch(error => { console.error(`Live verification failed: ${error.message}`); process.exitCode = 1; });
}
module.exports = {};
