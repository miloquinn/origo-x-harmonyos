const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { spawn } = require('node:child_process');
const { engineSources, RAWFILE } = require('../scripts/engine-scripts.cjs');

// Jsoup element helpers are only meaningful with a real DOM, so this runs in headless
// Chrome like the app's ArkWeb runtime. 129 sources call result.select()/hasClass()
// inside @js: rules; without them the whole rule throws "is not a function".
const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

function runInChrome(script, body) {
  return new Promise((resolve, reject) => {
    const page = `<!doctype html><meta charset="utf-8"><pre id="out"></pre>
${engineSources().map(item => `<script src="/engine/${item.relative}"></script>`).join('\n')}
<script>
const doc = new DOMParser().parseFromString(${JSON.stringify(body)}, 'text/html');
try {
  const result = (function () { ${script} })();
  document.getElementById('out').textContent = JSON.stringify({ ok: true, result });
} catch (error) {
  document.getElementById('out').textContent = JSON.stringify({ ok: false, error: String(error && error.message) });
}
</script>`;
    const server = http.createServer((request, response) => {
      const target = new URL(request.url, 'http://127.0.0.1');
      if (target.pathname.startsWith('/engine/')) {
        response.setHeader('content-type', 'application/javascript; charset=utf-8');
        response.end(fs.readFileSync(path.join(RAWFILE, target.pathname.slice('/engine/'.length))));
        return;
      }
      response.setHeader('content-type', 'text/html; charset=utf-8');
      response.end(page);
    });
    server.listen(0, '127.0.0.1', () => {
      const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'origo-jsoup-'));
      const browser = spawn(CHROME, ['--headless=new', '--no-sandbox', '--disable-gpu',
        '--disable-background-networking', `--user-data-dir=${path.join(temporary, 'profile')}`,
        '--virtual-time-budget=20000', '--dump-dom', `http://127.0.0.1:${server.address().port}/`],
      { stdio: ['ignore', 'pipe', 'ignore'] });
      let stdout = '';
      browser.stdout.on('data', chunk => { stdout += chunk.toString(); });
      browser.on('close', () => {
        server.close();
        fs.rmSync(temporary, { recursive: true, force: true });
        const match = stdout.match(/<pre id="out">([\s\S]*?)<\/pre>/);
        if (!match) { reject(new Error('no DOM report')); return; }
        const text = match[1].replace(/&quot;/g, '"').replace(/&#39;/g, "'")
          .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
        resolve(JSON.parse(text));
      });
    });
  });
}

const BODY = `<div class="list">
  <li><a href="/c/1">第一章</a><em class="lock">VIP</em></li>
  <li><a href="/c/2">第二章</a></li>
</div>`;

test('Jsoup helpers work on nodes returned by CSS list rules', { timeout: 40000 }, async t => {
  if (!fs.existsSync(CHROME)) { t.skip('headless Chrome is unavailable'); return; }
  const report = await runInChrome(`
    const items = LegadoCss.evaluate(doc, 'class.list@tag.li', true);
    return {
      count: items.length,
      firstHref: items[0].select('a').attr('href'),
      firstText: items[0].select('a').text(),
      firstHasLock: items[0].select('em').hasClass('lock'),
      secondLocks: items[1].select('em').length,
      selectFirst: items[0].selectFirst('a').text(),
      tagName: items[0].tagName(),
      ownText: items[0].ownText()
    };
  `, BODY);
  assert.equal(report.ok, true, report.error);
  const result = report.result;
  assert.equal(result.count, 2);
  assert.equal(result.firstHref, '/c/1');
  assert.equal(result.firstText, '第一章');
  assert.equal(result.firstHasLock, true);
  assert.equal(result.secondLocks, 0);
  assert.equal(result.selectFirst, '第一章');
  assert.equal(result.tagName, 'li');
});

test('a rule that uses result.select() inside @js: no longer throws', { timeout: 40000 }, async t => {
  if (!fs.existsSync(CHROME)) { t.skip('headless Chrome is unavailable'); return; }
  // This is the exact shape that failed against a live source: isVip via result.select.
  const report = await runInChrome(`
    const items = LegadoCss.evaluate(doc, 'class.list@tag.li', true);
    const definitions = {};
    for (const item of items) {
      definitions[item.select('a').text()] = item.select('em').hasClass('lock');
    }
    return definitions;
  `, BODY);
  assert.equal(report.ok, true, report.error);
  assert.deepEqual(report.result, { '第一章': true, '第二章': false });
});

test('LegadoJsoup.wrapElement still reads tagName cleanly on LegadoCss-decorated elements', { timeout: 40000 }, async t => {
  if (!fs.existsSync(CHROME)) { t.skip('headless Chrome is unavailable'); return; }
  const report = await runInChrome(`
    const item = LegadoCss.evaluate(doc, 'class.list@tag.li', true)[0];
    const docWrapped = LegadoJsoup.parse(doc.documentElement.outerHTML);
    const wrapped = docWrapped.selectFirst('li');
    const decorated = LegadoCss.decorateElement(wrapped._node);
    return {
      decoratedTag: decorated.tagName(),
      jsoupTagAfterDecorate: LegadoJsoup.parse('<ul><li>x</li></ul>') &&
        wrapped.tagName()
    };
  `, BODY);
  assert.equal(report.ok, true, report.error);
  assert.equal(report.result.decoratedTag, 'li');
  assert.equal(report.result.jsoupTagAfterDecorate, 'li');
});
