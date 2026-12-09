const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

// Node's type stripping rejects ArkTS enums, so they are projected to the equivalent
// name -> value table. Numeric and string enums both work this way at runtime.
function decodeEnums(source) {
  return source.replace(/\benum (\w+) \{([\s\S]*?)\n\}/g, (match, name, body) => {
    const entries = body.split(',').map(item => item.trim()).filter(Boolean).map(item => {
      const [key, value] = item.split('=').map(part => part.trim());
      return `${key}: ${value}`;
    });
    return `const ${name} = {${entries.join(', ')}};`;
  });
}

function load(file, names, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export \{.*\} from .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace |@Computed\s*/g, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(decodeEnums(source)) + `\nreturn {${names.join(',')}};`)
    (...Object.values(dependencies));
}
const { BookItem } = load('core/library/BookItem.ets', ['BookItem']);
const { ReadingBookmark } = load('core/library/ReadingBookmark.ets', ['ReadingBookmark']);
const workerUtil = { TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } } };
const { TextDocument } = load('core/library/TextDocument.ets', ['TextDocument'], { util: workerUtil });
const ReadingWorker = {
  online: async (text, title) => TextDocument.restore(TextDocument.onlineSnapshot(text, title)),
  download: async (text, title, index, offset) => TextDocument.downloadSnapshot(text, title, index, offset)
};
const { AloudText } = load('core/library/AloudText.ets', ['AloudText']);
const { TextSearch } = load('core/library/TextSearch.ets', ['TextSearch']);
const { ReadingLedger } = load('core/reading/ReadingLedger.ets', ['ReadingLedger']);
const loginRules = load('core/sources/SourceLoginRules.ets', ['SourceLoginControl', 'SourceLoginForm', 'parseLoginControls',
  'loginValues', 'loginInitialValues', 'loginActionLabel', 'isPrimaryLoginAction', 'loginActionKind',
  'isBrowserLoginAction', 'loginBlocks']);
const models = load('core/sources/SourceModels.ets', ['BookSource', 'SourceBook', 'SourceSelection', 'SourcePage', 'SourceSummary',
  'SourceExploreKind', 'SourceExploreControl', 'SourceExploreOption', 'manifestUrl', 'wireId'],
  { ...loginRules, url: { URL } });
const exploreRules = load('core/sources/SourceExploreRules.ets',
  ['parseExploreCatalog', 'parseExploreRequests', 'parseSourceMessages', 'sanitizeExploreValues'], models);
// Health is advisory; these tests are about discovery behaviour, so a no-op recorder and
// neutral ordering keep the focus on what is being asserted.
const healthStubs = {
  SourceHealth: { unknown: 'unknown', healthy: 'healthy', empty: 'empty', unreachable: 'unreachable',
    unsupported: 'unsupported' },
  SourceHealthStage: { none: '', search: 'search', catalog: 'catalog', content: 'content' },
  SourceHealthRecord: class { constructor() { this.state = 'unknown'; } get known() { return false; } },
  SourceHealthPolicy: {
    sort: items => items,
    fromError: () => 'unreachable',
    rank: () => 2
  },
  SourceHealthStore: { shared: { record: async () => {}, get: () => ({ state: 'unknown', known: false }) } }
};
const id = 'a'.repeat(64);
const book = new BookItem('春日阅读', '开元', 0, '#000', '#111', id, `${id}.txt`, 'utf-8', 1000);

function preferenceFixture(initial = {}) {
  let memory = { ...initial }, disk = { ...initial }, fail = false;
  const prefs = {
    get: async (key, fallback) => memory[key] ?? fallback,
    getAll: async () => ({ ...memory }),
    has: async key => Object.hasOwn(memory, key),
    put: async (key, value) => { memory[key] = value; },
    delete: async key => { delete memory[key]; },
    flush: async () => { if (fail) { fail = false; throw new Error('disk full'); } disk = { ...memory }; }
  };
  return { prefs, disk: () => disk, fail: () => { fail = true; } };
}
async function libraryFixture() {
  const storage = preferenceFixture({ [`book_${id}`]: JSON.stringify(book) });
  const files = { accessSync: () => false, mkdir: async () => {}, unlink: async () => {}, rmdir: async () => {} };
  const { LibraryStore } = load('core/library/LibraryStore.ets', ['LibraryStore'], {
    preferences: { getPreferences: async () => storage.prefs }, fs: files, BookItem, ReadingBookmark,
    Palette: { blueTop: '#000', blueBottom: '#111' }, ReaderType: { defaultSize: 20, min: 16, max: 28 },
    ReaderMode: { Scroll: 'scroll' }, readerMode: value => value, ReaderLayout: class { static restore() { return new this(); } }
  });
  const library = new LibraryStore();
  await library.initialize({ filesDir: '/private' });
  assert.equal(library.error, '');
  return { library, storage, LibraryStore };
}

test('bookmarks and Unicode searches preserve offsets across long Text nodes and EPUB-like sparse anchors', async () => {
  const text = '前言\nİABC spring\n第一章 春天\n' + '字'.repeat(397) + '春天你好😀' + '字'.repeat(450);
  const document = new TextDocument(text);
  const matches = await TextSearch.find(document, '春天你好😀');
  assert.equal(matches.length, 1);
  assert.equal(matches[0].offset, text.indexOf('春天你好😀'));
  assert.equal(matches[0].chapter, '第一章 春天');
  assert.equal((await TextSearch.find(document, 'abc'))[0].offset, text.indexOf('ABC'));
  assert.equal((await TextSearch.find(new TextDocument('a+b [hello]'), 'a+b'))[0].match, 'a+b');
  assert.deepEqual(await TextSearch.find(document, '春天', () => true), []);
});
test('search is bounded and bookmarks reject corrupt or duplicate persisted entries', async () => {
  assert.equal((await TextSearch.find(new TextDocument('spring '.repeat(1000)), 'spring')).length, 200);
  const saved = new ReadingBookmark(id, 402, '第一章', '春天你好', 42);
  const restored = ReadingBookmark.restore(JSON.stringify([saved, saved, { ...saved, offset: NaN }]));
  assert.equal(restored.length, 1);
  assert.equal(restored[0].key, `${id}:402`);
});
test('concurrent metadata, reading progress and bookmarks survive reload without overwriting each other', async () => {
  const { library, LibraryStore } = await libraryFixture();
  await Promise.all([
    library.savePosition(id, 400, false), library.editBook(id, '春日新书名', '新作者'),
    library.addBookmark(new ReadingBookmark(id, 402, '春日', '一页正文'))
  ]);
  assert.equal(library.find(id).title, '春日新书名');
  assert.equal(library.find(id).readOffset, 400);
  const restored = new LibraryStore(); await restored.initialize({ filesDir: '/private' });
  assert.equal(restored.find(id).title, '春日新书名');
  assert.equal(restored.bookmarksFor(id)[0].offset, 402);
});
test('failed deletion rolls back the Preferences cache and later successful writes cannot delete the book', async () => {
  const { library, storage } = await libraryFixture();
  await library.addBookmark(new ReadingBookmark(id, 42, '正文', '书签'));
  storage.fail(); await assert.rejects(library.removeBook(id));
  assert.ok(library.find(id)); assert.equal(library.bookmarksFor(id).length, 1);
  await library.saveFontSize(22);
  assert.ok(storage.disk()[`book_${id}`]);
  assert.equal(JSON.parse(storage.disk().bookmarks).length, 1);
  await library.removeBook(id); await library.savePosition(id, 20, false);
  assert.equal(library.find(id), undefined); assert.equal(library.bookmarksFor(id).length, 0);
  assert.equal(storage.disk()[`book_${id}`], undefined);
});
test('initial source position never overwrites a reader write already queued for the same book', async () => {
  const { library } = await libraryFixture();
  await library.saveInitialPosition(id, 120);
  assert.equal(library.find(id).readOffset, 120);
  await library.saveInitialPosition(id, 240);
  assert.equal(library.find(id).readOffset, 120);
  const second = await libraryFixture();
  await Promise.all([second.library.savePosition(id, 400, false), second.library.saveInitialPosition(id, 200)]);
  assert.equal(second.library.find(id).readOffset, 400);
});
test('empty shelves contain only real books and in-progress filtering excludes unopened books', async () => {
  const { library } = await libraryFixture();
  const { ShelfViewModel } = load('features/shelf/ShelfViewModel.ets', ['ShelfViewModel'], { LibraryStore: { shared: library } });
  const shelf = new ShelfViewModel();
  shelf.filterIndex = 1; assert.equal(shelf.visibleBooks.length, 0); assert.equal(shelf.continueBook, undefined);
  await library.savePosition(id, 200, false); assert.equal(shelf.visibleBooks.length, 1);
  assert.equal(shelf.continueBook.id, id);
  library.books = []; assert.deepEqual(shelf.books, []); assert.equal(shelf.continueBook, undefined);
});
test('reading heartbeat splits midnight, ignores suspension and preserves real elapsed seconds', () => {
  const start = new Date(2026, 9, 10, 23, 59, 50).getTime();
  const records = ReadingLedger.add([], id, start, start + 20000);
  assert.deepEqual(records.map(r => [r.day, r.seconds]), [['2026-10-10', 10], ['2026-10-11', 10]]);
  assert.equal(ReadingLedger.add(records, id, start, start + 60000), records);
  assert.equal(ReadingLedger.add(records, id, start, start - 1), records);
  assert.equal(ReadingLedger.restore(JSON.stringify(records)).length, 2);
});

const manifest = { protocol: 'open-reading-source', protocolVersion: '1.5', id: 'org.origo.test',
  name: '开元测试书源', apiBaseUrl: 'https://source.test/api/', capabilities: ['search', 'detail', 'catalog', 'content'] };
const source = new models.BookSource(manifest, 'https://source.test/.well-known/open-reading-source.json');
const selection = new models.SourceSelection(source, new models.SourceBook({ id: 'book-1', title: '春日' }, source.apiBaseUrl));
function apiFixture(handler) {
  const requests = [];
  const { SourceApi } = load('core/sources/SourceApi.ets', ['SourceApi'], { ...models, ...exploreRules, ...loginRules,
    http: { RequestMethod: { GET: 'GET' }, HttpDataType: { STRING: 'STRING' }, createHttp: () => {
      const request = { destroyed: 0, destroy() { this.destroyed++; }, async request(location, options) {
        requests.push({ location, options }); const data = await handler(location);
        return { responseCode: 200, result: JSON.stringify(data) };
      } }; return request;
    } }
  });
  return { api: new SourceApi(), requests };
}
test('source identity includes origin, URL credentials and incompatible capabilities are rejected', () => {
  const other = new models.BookSource(manifest, 'https://other.test/.well-known/open-reading-source.json');
  assert.notEqual(source.key, other.key);
  assert.equal(models.manifestUrl('source.test/path'), 'https://source.test/.well-known/open-reading-source.json');
  assert.throws(() => models.manifestUrl('https://user:password@source.test/'));
  assert.throws(() => new models.BookSource({ ...manifest, capabilities: ['search'] }, source.manifestUrl));
  assert.throws(() => new models.BookSource({ ...manifest, apiBaseUrl: 'file:///tmp/' }, source.manifestUrl));
});

test('a failed source removal cannot be committed by a later successful download mapping', async () => {
  const { SourceStore } = load('core/sources/SourceStore.ets', ['SourceStore'], { ...models });
  const rows = []; const saved = {}; let failRemove = false;
  const repository = {
    initialize: async () => {}, migrateFromPreferences: async () => {},
    summaries: async () => rows.map(item => models.SourceSummary.of(item, 1)),
    find: async key => rows.find(item => item.key === key),
    savedBooks: async () => ({ ...saved }),
    upsert: async items => {
      for (const item of items) {
        const index = rows.findIndex(row => row.key === item.key);
        if (index >= 0) { rows[index] = item; } else { rows.push(item); }
      }
    },
    setEnabledMany: async (keys, enabled) => {
      for (let index = 0; index < rows.length; index++) {
        if (keys.includes(rows[index].key)) { rows[index] = rows[index].withEnabled(enabled); }
      }
    },
    setOrders: async orders => {
      for (let index = 0; index < rows.length; index++) {
        const order = orders.find(item => item.key === rows[index].key);
        if (order) { rows[index] = rows[index].withOrder(order.order); }
      }
    },
    noteLogin: async () => {},
    removeMany: async keys => {
      if (failRemove) { failRemove = false; throw new Error('disk full'); }
      for (let index = rows.length - 1; index >= 0; index--) {
        if (keys.includes(rows[index].key)) { rows.splice(index, 1); }
      }
      for (const selection of Object.keys(saved)) {
        if (keys.some(key => selection.startsWith(`${key}|`))) { delete saved[selection]; }
      }
    },
    saveBook: async (selectionKey, sourceKey, bookId) => { saved[selectionKey] = bookId; }
  };
  const store = new SourceStore(repository); await store.initialize({}); await store.add(source);
  failRemove = true; await assert.rejects(store.remove(source.key), /disk full/);
  await store.remember(selection.key, source.key, id);
  const restored = new SourceStore(repository); await restored.initialize({});
  assert.equal(restored.sources.length, 1);
  assert.equal(restored.savedBooks[selection.key], id);
  await store.remove(source.key);
  assert.equal(rows.length, 0);
  assert.equal(store.savedBooks[selection.key], undefined);
});
test('source transport respects API prefixes and page size, validates chapter identity and catalog duplicates', async () => {
  const f = apiFixture(location => {
    if (location.includes('/search?')) return { items: [{ id: 'book-1', title: '春日' }], hasMore: false, page: 1 };
    if (location.includes('/chapters?')) return { items: [{ id: 'c1', title: '春天', order: 1 }], hasMore: false, page: 1 };
    return { bookId: 'book-1', chapterId: 'WRONG', contentType: 'text/plain', content: '正文' };
  });
  assert.equal((await f.api.search(source, '春日')).books[0].key, selection.key);
  const chapters = await f.api.catalog(selection);
  assert.equal(chapters.length, 1);
  assert.ok(f.requests[0].location.startsWith('https://source.test/api/v1/search?'));
  assert.equal(f.requests[0].options.header.Authorization, undefined);
  await assert.rejects(f.api.content(selection, chapters[0]), /其他章节/);
  const duplicate = apiFixture(() => ({ items: [{ id: 'c1', title: '一', order: 1 }, { id: 'c1', title: '二', order: 2 }], hasMore: false }));
  await assert.rejects(duplicate.api.catalog(selection), /重复/);
});
test('cancelled requests cannot supply late content or retry on a disposed request scope', async () => {
  let resolveRequest;
  const f = apiFixture(() => new Promise(resolve => { resolveRequest = resolve; }));
  const pending = f.api.detail(selection); f.api.cancel();
  resolveRequest({ id: 'book-1', title: 'late response' });
  await assert.rejects(pending, /已取消/);
  await assert.rejects(f.api.detail(selection), /已取消/);
});

test('source cover transport uses bounded binary requests without account credentials and cancels late images', async () => {
  let complete;
  const requests = [];
  const http = { RequestMethod: { GET: 'GET' }, HttpDataType: { ARRAY_BUFFER: 'binary' }, createHttp: () => {
    const request = { destroyed: 0, destroy() { this.destroyed++; }, request(location, options) {
      requests.push({ location, options }); return new Promise(resolve => { complete = resolve; });
    } };
    return request;
  } };
  const { SourceApi } = load('core/sources/SourceApi.ets', ['SourceApi'], { ...models, ...exploreRules, ...loginRules, http });
  const api = new SourceApi();
  const pending = api.cover('https://source.test/cover.png');
  const bytes = new Uint8Array([1, 2, 3]).buffer;
  complete({ responseCode: 200, result: bytes });
  assert.equal(await pending, bytes);
  assert.equal(requests[0].options.expectDataType, 'binary');
  assert.equal(requests[0].options.maxLimit, 4 * 1024 * 1024);
  assert.equal(requests[0].options.header.Authorization, undefined);
  const invalid = api.cover('https://source.test/not-image');
  complete({ responseCode: 200, result: 'an HTML error page' });
  await assert.rejects(invalid, /无法下载/);
  const late = api.cover('https://source.test/slow.png'); api.cancel();
  complete({ responseCode: 200, result: bytes }); await assert.rejects(late, /已取消/);
});

test('a failed optional source cover keeps the finished text; cancellation before import leaves no book', async () => {
  const imported = [];
  const files = new Set();
  const fs = { OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 }, accessSync: path => files.has(path),
    open: async path => { files.add(path); return { fd: 1 }; }, write: async (_fd, bytes) => bytes.byteLength,
    close: async () => {}, fsync: async () => {}, unlink: async path => files.delete(path) };
  const { ImportResult } = load('core/library/LibraryStore.ets', ['ImportResult'], {
    LibrarySnapshot: class {}, ReaderType: { defaultSize: 20 }, ReaderMode: { Scroll: 'scroll' }
  });
  const library = { importFile: async () => { imported.push(book); return new ImportResult(book, false); }, find: () => book };
  const { SourceDownload } = load('core/sources/SourceDownload.ets', ['SourceDownload'], {
    fs, util: { TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } } }, TextDocument, ReadingWorker,
    LibraryStore: { shared: library, maxFileBytes: 20 * 1024 * 1024 }, ImportResult,
    SourceReadingStore: { shared: { mark: () => undefined } }
  });
  let cancelled = false;
  const api = { check() { if (cancelled) throw new Error('已取消'); }, content: async () => '第一章 春日\n正文',
    cover: async () => { throw new Error('image offline'); } };
  const selectionWithCover = { source: { name: '源', manifestUrl: 'https://source.test/source.json' },
    book: { id: 'spring', title: '春日', author: '开元', coverUrl: 'https://source.test/cover.png' } };
  const result = await SourceDownload.save({ cacheDir: '/cache' }, api, selectionWithCover, [{ title: '第一章 春日' }], () => {});
  assert.equal(result.book.id, id); assert.match(result.warning, /正文已保存/); assert.equal(imported.length, 1); assert.equal(files.size, 0);
  api.cover = async () => { cancelled = true; throw new Error('closed'); };
  await assert.rejects(SourceDownload.save({ cacheDir: '/cache' }, api, selectionWithCover, [{ title: '第一章 春日' }], () => {}), /已取消/);
  assert.equal(imported.length, 1); assert.equal(files.size, 0);
});

test('online reading notifies the chapter list and discards text from a superseded chapter', async () => {
  const pending = [];
  let catalogCalls = 0;
  class FakeApi {
    cancel() {}
    async catalog() {
      catalogCalls++;
      return [{ id: 'c1', title: '第一章 春天' }, { id: 'c2', title: '第二章 归途' },
        { id: 'c3', title: '第三章 夜读' }];
    }
    content(_selection, chapter) { return new Promise(resolve => pending.push({ chapter, resolve })); }
  }
  const { ReaderSession, ParagraphSource } = load('features/reader/ReaderSession.ets', ['ReaderSession', 'ParagraphSource'], {
    LibraryStore: { shared: { fontSize: 20, turnMode: 'horizontal', readerLayout: {} } },
    ReaderMode: { Horizontal: 'horizontal', Scroll: 'scroll' }, ReaderType: { defaultSize: 20 }
  });
  const { OnlineReaderViewModel } = load('features/reader/OnlineReaderViewModel.ets', ['OnlineReaderViewModel'], {
    TextDocument, ReadingWorker, SourceApi: FakeApi, sourceId: () => id, ParagraphSource, ReaderSession,
    SourceReadingStore: { shared: { mark: () => undefined, save: async () => {} } }
  });
  const tick = () => new Promise(resolve => setImmediate(resolve));
  const chapters = [{ id: 'c1', title: '第一章 春天' }, { id: 'c2', title: '第二章 归途' },
    { id: 'c3', title: '第三章 夜读' }];
  const vm = new OnlineReaderViewModel();
  await vm.load({ selection, chapterIndex: 0, catalog: chapters });
  assert.equal(catalogCalls, 0);
  assert.equal(vm.chapterCount, 3);
  const countChanges = [];
  const listener = { onDataReloaded() { countChanges.push(vm.chapterSource.totalCount()); } };
  vm.chapterSource.registerDataChangeListener(listener);
  pending[0].resolve('第一章 春天\n\n春天的正文。\n春天的下一段。'); await tick();
  assert.equal(vm.paragraphs.getData(0).text, '春天的正文。');
  vm.chapterSource.replace(vm.chapters);
  assert.deepEqual(countChanges, [3]);
  vm.chapterSource.unregisterDataChangeListener(listener);
  vm.openChapter(1); vm.openChapter(2);
  pending[1].resolve('第二章 归途\n迟到的归途正文。'); await tick();
  assert.equal(vm.chapterTitle, '第三章 夜读');
  assert.equal(vm.chapterLoading, true);
  pending[2].resolve('第三章 夜读\n夜读的正文。'); await tick();
  assert.equal(vm.paragraphs.getData(0).text, '夜读的正文。');
  assert.equal(vm.chapterLoading, false);
  vm.dispose();
});
test('one source failing preserves another source results, and an edited query discards old responses', async () => {
  let finishOld;
  let signalOld;
  const oldStarted = new Promise(resolve => { signalOld = resolve; });
  class FakeApi {
    cancel() {}
    async search(source, query) {
      if (query === 'old') { signalOld(); return new Promise(resolve => { finishOld = resolve; }); }
      if (source.name === 'failed') throw new Error('offline');
      return new models.SourcePage([new models.SourceSelection(source, selection.book)], false);
    }
  }
  const failed = new models.BookSource({ ...manifest, name: 'failed', id: 'org.origo.failed' }, 'https://failed.test/source.json');
  const store = { enabled: [source, failed],
    source: async key => [source, failed].find(item => item.key === key) };
  const { DiscoverViewModel } = load('features/discover/DiscoverViewModel.ets', ['DiscoverViewModel'], { SourceStore: { shared: store }, SourceApi: FakeApi, ...healthStubs });
  const vm = new DiscoverViewModel(); vm.query = 'spring'; await vm.search();
  assert.equal(vm.results.length, 1); assert.equal(vm.errors.length, 1); assert.equal(vm.hasMore, true);
  store.enabled = [source]; vm.query = 'old'; const pending = vm.search();
  await oldStarted;
  vm.reset('new'); finishOld(new models.SourcePage([selection], false)); await pending;
  assert.deepEqual(vm.results, []); assert.equal(vm.query, 'new'); assert.equal(vm.loading, false);
});

test('discovery selects an available source after import and replaces a removed or unsupported source', () => {
  const store = { enabled: [] };
  const { DiscoverViewModel } = load('features/discover/DiscoverViewModel.ets', ['DiscoverViewModel'], {
    SourceStore: { shared: store }, SourceApi: class { cancel() {} }, ...healthStubs
  });
  const vm = new DiscoverViewModel();
  const loaded = [];
  vm.loadKinds = async () => { loaded.push(vm.exploreSourceKey); };
  vm.switchMode('explore');
  assert.equal(vm.exploreSourceKey, '');
  store.enabled = [{ key: 'first', hasExplore: true }, { key: 'second', hasExplore: true }];
  vm.syncExploreSources();
  assert.equal(vm.exploreSourceKey, 'first');
  store.enabled[0].hasExplore = false;
  vm.syncExploreSources();
  assert.equal(vm.exploreSourceKey, 'second');
  assert.deepEqual(loaded, ['first', 'second']);
  store.enabled = [];
  vm.syncExploreSources();
  assert.equal(vm.exploreSourceKey, '');
  vm.switchMode('search');
  store.enabled = [{ key: 'first', hasExplore: true }];
  vm.syncExploreSources();
  assert.equal(vm.exploreSourceKey, '');
  assert.deepEqual(loaded, ['first', 'second']);
});

test('discovery group tabs expose only their own categories and direct category selection updates both levels', () => {
  const { DiscoverViewModel } = load('features/discover/DiscoverViewModel.ets', ['DiscoverViewModel'], {
    SourceStore: { shared: { enabled: [{ key: 'source', name: '书源', hasExplore: true }] } },
    SourceApi: class { cancel() {} }, ...healthStubs
  });
  const vm = new DiscoverViewModel();
  vm.exploreSourceKey = 'source';
  const requests = [];
  vm.explore = async () => { requests.push(vm.selectedKind.url); };
  vm.kinds = [
    { title: '推荐', url: '/recommend', group: '', groupId: '' },
    { title: '都市', url: '/city', group: '热门标签', groupId: 'tags' },
    { title: '玄幻', url: '/fantasy', group: '热门标签', groupId: 'tags' },
    { title: '修仙', url: '/cultivation', group: '主题', groupId: 'themes' }
  ];
  vm.selectKind(0);
  assert.equal(vm.hasKindGroups, true);
  assert.deepEqual(vm.kindGroupIds, ['', 'tags', 'themes']);
  assert.equal(vm.kindGroupTitle(''), '书源');
  vm.selectKindGroup(1);
  assert.equal(vm.kindGroupIndex, 1);
  assert.deepEqual(vm.visibleKinds.map(kind => kind.title), ['都市', '玄幻']);
  vm.selectKind(2);
  vm.selectKindGroup(1);
  assert.equal(vm.selectedKind.title, '玄幻');
  assert.equal(vm.visibleKindIndex, 1);
  vm.selectKind(3); // The all-categories picker selects across groups.
  assert.equal(vm.kindGroupIndex, 2);
  assert.deepEqual(vm.visibleKinds.map(kind => kind.title), ['修仙']);
  assert.deepEqual(requests, ['/recommend', '/city', '/fantasy', '/cultivation']);
  vm.kinds = [{ title: '排行', url: '/rank', group: '', groupId: '' }];
  vm.kindIndex = 0;
  assert.equal(vm.hasKindGroups, false);
  assert.equal(vm.visibleKinds.length, 1);
});

test('backup manifests reject foreign formats, traversal, duplicate IDs and corrupt book records before import', () => {
  const { BackupValidation } = load('core/backup/BackupManifest.ets', ['BackupValidation']);
  const manifest = { format: 'origo-harmony-library', version: 1, books: [book], bookmarks: [], reading: [] };
  assert.equal(BackupValidation.parse(JSON.stringify(manifest)).books[0].id, id);
  assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, version: 3 })));
  assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, books: [book, book] })));
  assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, books: [{ ...book, fileName: '../book.txt' }] })));
});

test('portable backup covers allow only the matching book basename and preserve legacy archives', () => {
  const { BackupValidation } = load('core/backup/BackupManifest.ets', ['BackupValidation']);
  const manifest = { format: 'origo-harmony-library', version: 2,
    books: [{ ...book, coverPath: `${id}.source-cover.jpg`, customCoverPath: `${id}.cover.jpg` }], bookmarks: [], reading: [] };
  assert.equal(BackupValidation.parse(JSON.stringify(manifest)).books[0].customCoverPath, `${id}.cover.jpg`);
  for (const coverPath of ['../escape.jpg', 'file:///private/cover.jpg', `${'b'.repeat(64)}.source-cover.jpg`]) {
    assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, books: [{ ...manifest.books[0], coverPath }] })));
  }
  assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, books: [{ ...manifest.books[0], customCoverPath: '../escape.jpg' }] })));
  assert.equal(BackupValidation.parse(JSON.stringify({ ...manifest, version: 1, books: [{ ...book, coverPath: 'file:///old/cache.png' }] })).version, 1);
});

test('custom covers survive progress, edits and reload; failed replacements preserve the committed cover and clean new files', async () => {
  const storage = preferenceFixture({ [`book_${id}`]: JSON.stringify(book) });
  const files = new Map();
  const fs = { accessSync: path => files.has(path), mkdir: async path => files.set(path, null), unlink: async path => files.delete(path) };
  const { LibraryStore } = load('core/library/LibraryStore.ets', ['LibraryStore'], {
    preferences: { getPreferences: async () => storage.prefs }, fs, BookItem, ReadingBookmark,
    CoverStore: { normalize: async bytes => { if (!bytes.byteLength) throw new Error('invalid image'); return bytes; } },
    LocalFiles: { write: async (path, bytes) => { files.set(path, bytes); } },
    Palette: { blueTop: '#000', blueBottom: '#111' }, ReaderType: { defaultSize: 20, min: 16, max: 28 },
    ReaderMode: { Scroll: 'scroll' }, readerMode: value => value, ReaderLayout: class { static restore() { return new this(); } }
  });
  const library = new LibraryStore(); await library.initialize({ filesDir: '/private' });
  await library.setCoverBytes(id, new Uint8Array([1]).buffer, false);
  const original = library.find(id).coverPath;
  await library.setCoverBytes(id, new Uint8Array([2]).buffer);
  const custom = library.find(id).customCoverPath;
  await Promise.all([library.savePosition(id, 150, false), library.editBook(id, '新版书名', '作者')]);
  assert.equal(library.find(id).customCoverPath, custom);
  const before = files.size; storage.fail();
  await assert.rejects(library.setCoverBytes(id, new Uint8Array([3]).buffer), /保存失败/);
  assert.equal(files.size, before); assert.ok(files.has(custom.slice(7)));
  assert.equal(JSON.parse(storage.disk()[`book_${id}`]).customCoverPath, custom);
  await assert.rejects(library.setCoverBytes(id, new ArrayBuffer(0)), /invalid image/);
  const reloaded = new LibraryStore(); await reloaded.initialize({ filesDir: '/private' });
  assert.equal(reloaded.find(id).customCoverPath, custom); assert.equal(reloaded.find(id).title, '新版书名');
  await reloaded.resetCover(id);
  assert.equal(reloaded.find(id).customCoverPath, ''); assert.equal(reloaded.find(id).coverPath, original);
  assert.equal(reloaded.find(id).readOffset, 150); assert.equal(files.has(custom.slice(7)), false);
  await reloaded.setCoverBytes(id, new Uint8Array([4]).buffer);
  const finalCover = reloaded.find(id).customCoverPath;
  await reloaded.removeBook(id);
  assert.equal(files.has(original.slice(7)), false); assert.equal(files.has(finalCover.slice(7)), false);
});

test('TTS advances only after playback completes and ignores callbacks from paused requests', async () => {
  const requests = [], positions = [];
  let listener;
  const engine = { shutdown() {}, stop() {}, setListener(value) { listener = value; }, speak(text, params) { requests.push({ text, ...params }); } };
  const { ReaderAloud } = load('features/reader/ReaderAloud.ets', ['ReaderAloud'],
    { textToSpeech: { createEngine: async () => engine }, AloudText });
  const aloud = new ReaderAloud();
  const document = new TextDocument('第一段春日\n第二段归途');
  await aloud.play(document, 0, offset => positions.push(offset));
  assert.equal(aloud.starting, false); assert.equal(aloud.playing, true);
  const first = requests[0].requestId;
  listener.onComplete(first, { type: 0 }); assert.equal(requests.length, 1);
  listener.onComplete(first, { type: 1 }); assert.equal(requests.length, 2);
  assert.equal(positions[1], document.paragraphs[1].offset);
  aloud.pause(); listener.onComplete(requests[1].requestId, { type: 1 });
  assert.equal(aloud.playing, false); assert.equal(requests.length, 2);
  await aloud.play(document, 0, () => {});
  listener.onComplete(first, { type: 1 }); assert.equal(requests.length, 3);
  aloud.dispose(); assert.equal(aloud.visible, false);
});

test('a paused TTS initialization shuts down its late engine without starting speech', async () => {
  let complete; let shutdown = 0; let spoken = 0;
  const { ReaderAloud } = load('features/reader/ReaderAloud.ets', ['ReaderAloud'], { textToSpeech: {
    createEngine: () => new Promise(resolve => { complete = resolve; })
  }, AloudText });
  const aloud = new ReaderAloud();
  const pending = aloud.play(new TextDocument('正文'), 0, () => {});
  aloud.dispose();
  complete({ shutdown: () => shutdown++, speak: () => spoken++ });
  await pending;
  assert.equal(shutdown, 1); assert.equal(spoken, 0); assert.equal(aloud.starting, false); assert.equal(aloud.visible, false);
});

test('reading visibility and background transitions exclude hidden time and stale page owners', async () => {
  let now = new Date(2026, 9, 10, 12).getTime();
  class ClockDate extends Date { static now() { return now; } }
  const storage = preferenceFixture();
  const { ReadingStore } = load('core/reading/ReadingStore.ets', ['ReadingStore'], { ReadingLedger,
    preferences: { getPreferences: async () => storage.prefs }, Date: ClockDate, setInterval: () => 1, clearInterval: () => {} });
  const reading = new ReadingStore(); await reading.initialize({});
  reading.setBook(id, true, 'first'); now += 15000; reading.checkpoint();
  now += 3000; reading.setForeground(false); now += 90000;
  reading.setForeground(true); now += 10000; reading.setBook(id, true, 'second');
  reading.setBook(id, false, 'first'); now += 5000; reading.checkpoint();
  assert.equal(reading.seconds(), 33);
  reading.setVisible(false); now += 60000; await reading.flush();
  assert.equal(reading.seconds(), 33);
  await reading.merge(reading.records); assert.equal(reading.seconds(), 33);
});

test('source snapshots migrate matching online positions using normalized UTF-16 coordinates without overwriting local progress', async () => {
  const files = new Map();
  const fs = { OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 }, accessSync: path => files.has(path),
    open: async path => { files.set(path, []); return { fd: path }; },
    write: async (fd, bytes) => { files.get(fd).push(Buffer.from(bytes)); return bytes.byteLength; },
    close: async () => {}, fsync: async () => {}, unlink: async path => files.delete(path) };
  const { ImportResult } = load('core/library/LibraryStore.ets', ['ImportResult'], {
    LibrarySnapshot: class {}, ReaderType: { defaultSize: 20 }, ReaderMode: { Scroll: 'scroll' }
  });
  let mark, duplicate = false, existingProgress = false, current, written, failPosition = false;
  const library = { importFile: async uri => {
    written = Buffer.concat(files.get(uri.slice(7))).toString('utf8').replace(/\r\n?/g, '\n');
    current = { ...book, readOffset: duplicate ? 19 : 0, lastReadAt: existingProgress ? 42 : 0, progress: 0 };
    return new ImportResult(current, duplicate);
  }, find: () => current, saveInitialPosition: async (_id, offset) => {
    if (failPosition) throw new Error('position failed');
    if (current.readOffset === 0 && current.lastReadAt === 0 && current.progress === 0) {
      current = { ...current, readOffset: offset };
    }
  } };
  const { SourceDownload } = load('core/sources/SourceDownload.ets', ['SourceDownload'], {
    fs, util: { TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } } }, TextDocument, ReadingWorker,
    LibraryStore: { shared: library, maxFileBytes: 20 * 1024 * 1024 }, ImportResult,
    SourceReadingStore: { shared: { mark: () => mark } }
  });
  const chapters = [{ id: 'a', title: '第一章' }, { id: 'b', title: '第二章' }];
  const texts = { a: '首章\r\n正文😀', b: '第二章\r\n \r\n😀甲\r\n乙终' };
  const api = { check() {}, content: async (_selection, chapter) => texts[chapter.id] };
  const selected = { key: 'key', source: { name: '源', manifestUrl: 'source' }, book: { id: 'book', title: '书', author: '作者' } };
  const save = () => SourceDownload.save({ cacheDir: '/cache' }, api, selected, chapters, () => {});
  mark = { chapterId: 'b', chapterIndex: 0, offset: ' \r\n😀甲\r\n'.length };
  let result = await save();
  assert.equal(result.book.readOffset, written.indexOf('乙终'));
  mark = { chapterId: 'b', chapterIndex: 1, offset: 99999 };
  result = await save(); assert.equal(result.book.readOffset, written.indexOf('乙终') + 1);
  mark = { chapterId: 'b', chapterIndex: 1, offset: NaN };
  result = await save(); assert.equal(result.book.readOffset, written.indexOf('😀甲'));
  texts.b = '  \r\n  第二章\r\n \r\n😀甲\r\n乙终';
  mark = { chapterId: 'b', chapterIndex: 1, offset: texts.b.indexOf('乙终') };
  result = await save(); assert.equal(result.book.readOffset, written.indexOf('乙终'));
  mark = { chapterId: 'b', chapterIndex: 1, offset: -10 };
  result = await save(); assert.equal(result.book.readOffset, written.indexOf('😀甲'));
  mark = { chapterId: 'missing', chapterIndex: 1, offset: 2 };
  result = await save(); assert.equal(result.book.readOffset, 0);
  mark = { chapterId: 'b', chapterIndex: 1, offset: 3 }; duplicate = true;
  result = await save(); assert.equal(result.book.readOffset, 19);
  duplicate = false; existingProgress = true;
  result = await save(); assert.equal(result.book.readOffset, 0);
  existingProgress = false; failPosition = true;
  result = await save();
  assert.equal(result.book.readOffset, 0);
  assert.match(result.warning, /原阅读位置未能保存/);
  assert.equal(files.size, 0);
  selected.book.coverUrl = 'fixture-cover';
  api.cover = async () => new ArrayBuffer(1);
  library.setCoverBytes = async () => { throw new Error('cover failed'); };
  result = await save();
  assert.match(result.warning, /原阅读位置未能保存/);
  assert.match(result.warning, /封面无法读取/);
  assert.equal(files.size, 0);
});
