const { test } = require('node:test');
const assert = require('node:assert/strict');
const { mkdtempSync, writeFileSync, mkdirSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join, resolve } = require('node:path');
const { execFileSync } = require('node:child_process');
const { scan, sourceList, bucket } = require('../scripts/audit-legado-corpus.cjs');

const secret = 'TOPSECRET-' + Date.now();

function source(overrides = {}) {
  return {
    bookSourceName: `SecretName-${secret}`,
    bookSourceUrl: 'https://secret.example/books',
    bookSourceType: 0,
    bookSourceGroup: 'private',
    header: `Authorization: Bearer ${secret}`,
    enabled: true,
    exploreUrl: 'https://secret.example/explore',
    searchUrl: 'https://secret.example/search?q={{key}}',
    ruleSearch: { bookList: '//div[@class="x"]', name: '{{book.name}}', author: '@js:java.ajax(url)' },
    ruleBookInfo: { name: '$.name' },
    ruleToc: { chapterList: '//li', chapterName: '.title' },
    ruleContent: { content: '<js>result</js>' },
    ...overrides
  };
}

function withCorpus(run) {
  const dir = mkdtempSync(join(tmpdir(), 'origo-corpus-'));
  try {
    writeFileSync(join(dir, 'one.json'), JSON.stringify([
      source(),
      source({ bookSourceUrl: 'https://second.example/book', loginUrl: 'login()', loginUi: '[{"type":"text"}]' }),
      source({ bookSourceUrl: 'https://image.example/book', bookSourceType: 2, ruleContent: { content: '//img' } })
    ]));
    writeFileSync(join(dir, 'wrapped.json'), JSON.stringify({
      bookSources: [source({ bookSourceUrl: 'https://audio.example/book', bookSourceType: 1 })]
    }));
    writeFileSync(join(dir, 'empty.json'), '[]');
    writeFileSync(join(dir, 'broken.json'), '{"bookSources": [');
    mkdirSync(join(dir, 'nested'));
    writeFileSync(join(dir, 'nested', 'single.json'), JSON.stringify(
      source({ bookSourceUrl: 'https://declarative.example/book', searchUrl: '', ruleSearch: { bookList: '.book' }, ruleContent: { content: '//p' } })
    ));
    return run(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test('corpus audit aggregates counts without leaking names, URLs, headers or rule text', () => {
  withCorpus(dir => {
    const stdout = execFileSync(process.execPath, [resolve(__dirname, '../scripts/audit-legado-corpus.cjs'), dir, '--json'], {
      encoding: 'utf8'
    });
    assert.ok(!stdout.includes('secret.example'));
    assert.ok(!stdout.includes('SecretName'));
    assert.ok(!stdout.includes(secret));
    assert.ok(!stdout.includes('java.ajax'));
    const report = JSON.parse(stdout);
    assert.equal(report.schema, 1);
    assert.equal(report.files, 4);
    assert.equal(report.fileErrors, 1);
    assert.equal(report.records, 5);
    assert.equal(report.sources, 5);
    assert.equal(report.duplicateUrls, 0);
    assert.deepEqual(report.types, { text: 3, audio: 1, image: 1, file: 0, video: 0, unknown: 0 });
    assert.deepEqual(report.buckets, { declarative: 1, scripted: 1, login: 1, media: 2 });
    assert.equal(report.advanced.contentBatch, 0);
    assert.equal(report.fields.header, 5);
    assert.equal(report.features.js, 4);
    assert.equal(report.features.xpath, 5);
    assert.equal(report.filesDetail.filter(file => file.sha256.length === 64).length, 5);
  });
});

test('source lists accept arrays, wrappers and single records; buckets stay descriptive', () => {
  const item = source();
  assert.equal(sourceList([item]).list.length, 1);
  assert.equal(sourceList({ bookSources: [item] }).wrapper, 'bookSources');
  assert.equal(sourceList(item).wrapper, 'single');
  assert.equal(sourceList({ nope: true }).list.length, 0);
  assert.equal(bucket('text', item, ['{{key}}']), 'declarative');
  assert.equal(bucket('text', item, ['<js>result</js>']), 'scripted');
  assert.equal(bucket('text', item, ['//div']), 'declarative');
  assert.equal(bucket(1, item, []), 'media');
  assert.equal(bucket('text', { ...item, loginUi: '[]' }, []), 'login');
});

test('duplicate source URLs are counted once while every record stays in totals', () => {
  withCorpus(dir => {
    const sourceFile = join(dir, 'duplicates.json');
    writeFileSync(sourceFile, JSON.stringify([source(), source()]));
    const report = scan([sourceFile], 64 * 1024 * 1024);
    assert.equal(report.records, 2);
    assert.equal(report.sources, 2);
    assert.equal(report.duplicateUrls, 1);
    assert.equal(report.files, 1);
  });
});
