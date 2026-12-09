const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const { createHash } = require('node:crypto');

// Same loader shape as the other model tests: strip types and inject dependencies.
function load(file, names, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export \{.*\} from .*;\r?\n/gm, '')
    .replace(/^export /gm, '').replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace |@Computed\s*/g, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source) + `\nreturn {${names.join(',')}};`)
    (...Object.values(dependencies));
}

const loginRules = load('core/sources/SourceLoginRules.ets', ['parseLoginControls']);
const models = load('core/sources/SourceModels.ets',
  ['BookSource', 'SourceBook', 'SourceSelection', 'SourcePage', 'SourceSummary'], {
    ...loginRules,
    url: { URL },
    util: { TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } } },
    cryptoFramework: { createMd: () => {
      const chunks = [];
      return { updateSync: input => chunks.push(Buffer.from(input.data)),
        digestSync: () => ({ data: new Uint8Array(createHash('sha256').update(Buffer.concat(chunks)).digest()) }) };
    } }
  });

function legadoSource(name, host) {
  return models.BookSource.legado(JSON.stringify({
    bookSourceName: name, bookSourceUrl: host, enabled: true,
    searchUrl: `https://${host}/s?q={{key}}`,
    ruleSearch: { bookList: '$.data[*]', name: '$.title', bookUrl: '$.url', author: '$.author' },
    ruleBookInfo: { name: '$.title' },
    ruleToc: { chapterList: '$.chapters', chapterName: '$.title', chapterUrl: '$.url' },
    ruleContent: { content: '$.content' }
  }), false);
}

/** Minimal stand-ins: the module only needs summary(), source() and search(). */
function harness(options) {
  const { sources, results, failures = {} } = options;
  const calls = [];
  const store = {
    enabled: sources.map(source => models.SourceSummary.of(source, 1)),
    source: async key => {
      const found = sources.find(source => source.key === key);
      if (!found) { throw new Error('missing'); }
      return found;
    }
  };
  const api = {
    // verify() only needs the catalog; a candidate with no chapters is unreadable.
    catalog: async selection => {
      calls.push({ catalog: selection.book.title });
      const chapters = (options.catalogs || {})[selection.key] || [];
      return chapters;
    },
    search: async (source, query, page) => {
      calls.push({ source: source.key, query, page });
      if (failures[source.key]) { throw new Error(failures[source.key]); }
      const rows = results[source.key] || [];
      return new models.SourcePage(rows.map(row => new models.SourceSelection(source, new models.SourceBook(row))), false);
    },
    cancel: () => { calls.push({ cancelled: true }); }
  };
  const { SourceAlternatives, SourceAlternativeError, SourceAlternativeCheck } =
    load('core/sources/SourceAlternatives.ets',
      ['SourceAlternatives', 'SourceAlternativeError', 'SourceAlternativeCheck'],
      { SourceStore: class {}, SourceApi: class {}, ...models });
  const alternatives = new SourceAlternatives(store, api);
  return { alternatives, calls, store };
}

function book(title, author, id = 'book-1') {
  // wireId only accepts [a-z0-9._~-]: book ids are opaque, URLs live in bookUrl.
  return { id, title, author, bookUrl: `https://source.test/${id}` };
}

test('finds the same title in other sources and skips the current one', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const third = legadoSource('源丙', 'c.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives, calls } = harness({
    sources: [current, other, third],
    results: {
      [other.key]: [book('三体', '刘慈欣', 'other-1')],
      [third.key]: [book('三体', '刘慈欣', 'third-1')]
    }
  });

  const found = await alternatives.find(selection);
  // Both sources are searched, but the same work collapses to one row (see the dedupe
  // test); the point here is that the current source is excluded.
  assert.equal(found.length, 1);
  assert.equal(calls.some(call => call.source === current.key), false, 'the current source is never searched');
  assert.ok(['源乙', '源丙'].includes(found[0].sourceName));
});

test('normalizes punctuation, brackets and spacing when matching titles', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体（全集）', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, other],
    results: { [other.key]: [book('三体', '刘慈欣')] }
  });
  const found = await alternatives.find(selection);
  assert.equal(found.length, 1, 'bracketed edition matches the plain title');
});

test('rejects unrelated books that merely appear in search results', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, other],
    results: { [other.key]: [book('三体前传：球状闪电', '刘慈欣'), book('完全无关的书', '别人')] }
  });
  const found = await alternatives.find(selection);
  // "三体前传：球状闪电" neither equals nor starts-with-extends "三体", so it is dropped;
  // the unrelated book is dropped too. Verified against real sources that returned
  // "三体文明" / "九星霸体诀" for a "三体" query.
  assert.deepEqual(found, []);
});

test('a source that ignores the query and returns its homepage list yields no replacements', async () => {
  const current = legadoSource('源甲', 'a.test');
  const noisy = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, noisy],
    results: { [noisy.key]: [book('九星霸体诀', '平凡魔术师'), book('天生孕体，嫁绝嗣世子多胎上位', '某某')] }
  });
  const found = await alternatives.find(selection);
  assert.deepEqual(found, [], 'unrelated homepage entries must never be offered as this book');
});

test('sequels that share the title prefix are not offered as the same book', async () => {
  const current = legadoSource('源甲', 'a.test');
  const sequel = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, sequel],
    // Observed in real results: "三体文明" is a different work that shares the prefix.
    results: { [sequel.key]: [book('三体文明', '刘慈欣')] }
  });
  const found = await alternatives.find(selection);
  assert.deepEqual(found, []);
});

test('bracket editions normalize to the same title and are offered', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体（全集）', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, other],
    results: { [other.key]: [book('三体', '刘慈欣')] }
  });
  const found = await alternatives.find(selection);
  assert.equal(found.length, 1);
});

test('a failing source never hides results from other sources', async () => {
  const current = legadoSource('源甲', 'a.test');
  const broken = legadoSource('源乙', 'b.test');
  const working = legadoSource('源丙', 'c.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, broken, working],
    results: { [working.key]: [book('三体', '刘慈欣')] },
    failures: { [broken.key]: '连接失败' }
  });
  const found = await alternatives.find(selection);
  assert.equal(found.length, 1);
  assert.equal(found[0].sourceName, '源丙');
});

test('a same-title, same-author match ranks above a same-title different-author one', async () => {
  const current = legadoSource('源甲', 'a.test');
  const stranger = legadoSource('源乙', 'b.test');
  const same = legadoSource('源丙', 'c.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, stranger, same],
    results: {
      [stranger.key]: [book('三体', '别人的名字')],
      [same.key]: [book('三体', '刘慈欣')]
    }
  });
  const found = await alternatives.find(selection);
  assert.equal(found.length, 2, 'both share the title, so both are shown');
  assert.equal(found[0].selection.book.author, '刘慈欣', 'same author ranks first');
  assert.equal(found[0].exactTitle, true);
  assert.equal(found[1].exactTitle, false);
});

test('the same work is listed once even when several sources offer it', async () => {
  const current = legadoSource('源甲', 'a.test');
  const first = legadoSource('源乙', 'b.test');
  const second = legadoSource('源丙', 'c.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, first, second],
    results: {
      [first.key]: [book('三体', '刘慈欣', 'one-1')],
      [second.key]: [book('三体', '刘慈欣', 'two-1')]
    }
  });
  const found = await alternatives.find(selection);
  assert.equal(found.length, 1, 'duplicate works collapse to one row');
});

test('an empty or punctuation-only title never triggers a fan-out', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('《》', '未知')));
  const { alternatives, calls } = harness({ sources: [current, other], results: {} });
  const found = await alternatives.find(selection);
  assert.deepEqual(found, []);
  assert.deepEqual(calls, [], 'no request is made for an unusable title');
});

test('cancellation is delegated to the transport', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives, calls } = harness({ sources: [current, other], results: {} });
  alternatives.cancel();
  assert.equal(calls.some(call => call.cancelled), true);
});


// ---- verify(): never migrate into another dead source ----------------------

test('verify accepts a candidate that serves a real catalog', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const target = new models.SourceSelection(other, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, other],
    results: { [other.key]: [book('三体', '刘慈欣')] },
    catalogs: { [target.key]: [
      { id: 'c1', title: '第一章', order: 0 },
      { id: 'c2', title: '第二章', order: 1 }
    ] }
  });
  const found = await alternatives.find(selection);
  const check = await alternatives.verify(found[0]);
  assert.equal(check.readable, true);
  assert.equal(check.chapters, 2);
  assert.equal(check.firstChapterTitle, '第一章');
  assert.ok(check.elapsedMs >= 0);
});

test('verify rejects a candidate whose catalog is empty', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const target = new models.SourceSelection(other, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, other],
    results: { [other.key]: [book('三体', '刘慈欣')] },
    catalogs: { [target.key]: [] }
  });
  const found = await alternatives.find(selection);
  await assert.rejects(alternatives.verify(found[0]), /无法读取目录/);
});

test('verify ignores volume rows and chapterless entries', async () => {
  const current = legadoSource('源甲', 'a.test');
  const other = legadoSource('源乙', 'b.test');
  const selection = new models.SourceSelection(current, new models.SourceBook(book('三体', '刘慈欣')));
  const target = new models.SourceSelection(other, new models.SourceBook(book('三体', '刘慈欣')));
  const { alternatives } = harness({
    sources: [current, other],
    results: { [other.key]: [book('三体', '刘慈欣')] },
    catalogs: { [target.key]: [
      { id: 'v1', title: '第一卷', order: 0, isVolume: true },
      { id: '', title: '无标识章节', order: 1 },
      { id: 'c1', title: '第一章', order: 2 }
    ] }
  });
  const found = await alternatives.find(selection);
  const check = await alternatives.verify(found[0]);
  assert.equal(check.chapters, 1, 'only real chapters count');
  assert.equal(check.firstChapterTitle, '第一章');
  assert.equal(check.catalog.length, 1);
  assert.equal(check.catalog[0].id, 'c1');
});

test('matchChapterIndex aligns by normalized title, chapter number (Arabic/Chinese), then clamped index', () => {
  const { SourceAlternatives } = load('core/sources/SourceAlternatives.ets', ['SourceAlternatives'],
    { SourceStore: class {}, SourceApi: class {}, ...models });
  const catalog = [
    { id: 'c1', title: '第一章 科学边界', order: 0 },
    { id: 'c2', title: '第2章 台球', order: 1 },
    { id: 'c3', title: '第123章 黑暗森林', order: 2 },
    { id: 'c4', title: '番外 后记', order: 3 }
  ];
  assert.equal(SourceAlternatives.matchChapterIndex(catalog, '第一章：科学边界（修）', 0), 0);
  assert.equal(SourceAlternatives.matchChapterIndex(catalog, '第二章 不同的副标题', 0), 1);
  assert.equal(SourceAlternatives.matchChapterIndex(catalog, '第一百二十三章 威慑纪元', 0), 2);
  assert.equal(SourceAlternatives.matchChapterIndex(catalog, '完全不匹配章节', 10), 3);
  assert.equal(SourceAlternatives.matchChapterIndex(catalog, '', -1), 0);
});
