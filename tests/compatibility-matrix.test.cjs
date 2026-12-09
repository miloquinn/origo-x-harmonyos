const { test } = require('node:test');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { resolve } = require('node:path');
const { mkdtempSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

const ROOT = resolve(__dirname, '..');
const scan = require('../scripts/compatibility-scan.cjs');
const corpusReport = require('../scripts/corpus-report.cjs');
const matrix = require('../scripts/build-compatibility-matrix.cjs');

function corpus(sources) {
  const dir = mkdtempSync(join(tmpdir(), 'origo-matrix-'));
  const file = join(dir, 'sources.json');
  writeFileSync(file, JSON.stringify(sources));
  return file;
}

function source(overrides = {}) {
  return {
    bookSourceName: '合成源', bookSourceUrl: `https://${overrides.host || 'a'}.test`, enabled: true,
    searchUrl: 'https://a.test/s?q={{key}}',
    ruleSearch: { bookList: '$.data[*]', name: '$.title', bookUrl: '$.url' },
    ruleBookInfo: { name: '$.title' },
    ruleToc: { chapterList: '$.chapters', chapterName: '$.title', chapterUrl: '$.url' },
    ruleContent: { content: '$.content' },
    ...overrides
  };
}

test('the matrix script samples deterministically and stratifies across levels', () => {
  const declaration = Array.from({ length: 6 }, (_, index) => source({ host: `c1-${index}` }));
  const scripted = Array.from({ length: 4 }, (_, index) =>
    source({ host: `c2-${index}`, searchUrl: '<js>"https://a.test/s?q=" + key</js>' }));
  const file = corpus([...declaration, ...scripted]);

  const run = () => JSON.parse(execFileSync('node',
    [join(ROOT, 'scripts/build-compatibility-matrix.cjs'), '--corpus', file, '--size', '6'], { encoding: 'utf8' }));
  const first = run();
  const second = run();
  assert.deepEqual(first.rows.map(row => row.sample), second.rows.map(row => row.sample), 'sampling must be reproducible');
  assert.equal(first.distribution.C1, 6);
  assert.equal(first.distribution.C2, 4);
  // Both represented levels must appear, not just whichever sorts first.
  const levels = new Set(first.rows.map(row => row.level));
  assert.deepEqual([...levels].sort(), ['C1', 'C2']);
  assert.equal(first.rows.length, 6);
});

test('the matrix script never emits identifying source data', () => {
  const file = corpus([source({ bookSourceName: '不应出现的名称', bookSourceUrl: 'https://secret.example/private' })]);
  const output = execFileSync('node',
    [join(ROOT, 'scripts/build-compatibility-matrix.cjs'), '--corpus', file, '--size', '1'], { encoding: 'utf8' });
  assert.doesNotMatch(output, /不应出现的名称/);
  assert.doesNotMatch(output, /secret\.example/);
  const report = JSON.parse(output);
  assert.match(report.rows[0].sample, /^[a-f0-9]{12}$/);
  assert.doesNotMatch(JSON.stringify(report), /https?:\/\//, 'no URLs may appear in the matrix');
});

test('offline contract distinguishes usable rules from engine refusals', () => {
  const context = execFileSync('node', ['-e', `
    const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
    const dir = ${JSON.stringify(join(ROOT, 'entry/src/main/resources/rawfile'))};
    const ctx = vm.createContext({ URL, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer });
    for (const f of ['engine/legado-explore.js','engine/legado-login.js','legado-runtime.js'])
      vm.runInContext(fs.readFileSync(path.join(dir, f), 'utf8'), ctx);
    process.stdout.write('ready');
  `], { encoding: 'utf8' });
  assert.equal(context, 'ready');

  // The vocabulary must stay stable: these labels are what the matrix reports.
  assert.equal(corpusReport.reasonOf('WebView requests and webJs are unsupported in background source execution.'),
    'unsupported:webView');
  assert.equal(corpusReport.reasonOf('java.md5Encode is not a function'), 'missing:javaMember');
  assert.equal(corpusReport.reasonOf('JavaImporter is not defined'), 'missing:javaImporter');
  assert.match(corpusReport.reasonOf('a brand new refusal'), /^unknown:[a-f0-9]{8}$/);
});

test('a source whose rules resolve offline reports ok, a webView source reports the refusal', () => {
  const file = corpus([
    source({ host: 'plain' }),
    source({ host: 'webview', searchUrl: 'https://b.test/s?q={{key}},{"webView":true}' })
  ]);
  const report = JSON.parse(execFileSync('node',
    [join(ROOT, 'scripts/compatibility-scan.cjs'), '--corpus', file], { encoding: 'utf8' }));
  assert.equal(report.scanned, 2);
  assert.equal(report.levels.C1, 1);
  assert.equal(report.levels.C3, 1);
  const reasons = report.outcomes.map(entry => entry.reason);
  assert.ok(reasons.includes('ok'), 'a plain declarative source must pass');
  assert.ok(reasons.includes('unsupported:webView'), 'a webView request must be refused explicitly');
  assert.equal(report.outcomes.find(entry => entry.reason === 'ok').count, 1);
});

test('duplicate source URLs are counted once', () => {
  const file = corpus([source({ host: 'dup' }), source({ host: 'dup' }), source({ host: 'other' })]);
  const report = JSON.parse(execFileSync('node',
    [join(ROOT, 'scripts/compatibility-scan.cjs'), '--corpus', file], { encoding: 'utf8' }));
  assert.equal(report.corpus.records, 3);
  assert.equal(report.scanned, 2);
});
