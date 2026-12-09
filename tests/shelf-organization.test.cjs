const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

// Same loader as tests/core-features.test.cjs: imports and state decorators are dropped and the module's
// own classes run in Node, with platform modules injected per test.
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
const source = file => readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8');

const { BookItem } = load('core/library/BookItem.ets', ['BookItem']);
const { ReadingBookmark } = load('core/library/ReadingBookmark.ets', ['ReadingBookmark']);
const { ShelfViewModel } = load('features/shelf/ShelfViewModel.ets', ['ShelfViewModel'], { LibraryStore: { shared: {} } });
const { DownloadQueue } = load('core/library/DownloadQueue.ets', ['DownloadQueue']);
const { ShelfGroup, ShelfGroupStore } = load('core/library/ShelfGroupStore.ets', ['ShelfGroup', 'ShelfGroupStore']);
const scanModule = load('core/library/FolderScanService.ets',
  ['FolderScanService', 'AuthorizedFolder', 'ScanReport', 'ScannedFile'], { preferences: {}, fs: {}, fileShare: {}, picker: {} });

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

/** A real LibraryStore over an in-memory file system; `content` maps a picked path to its bytes. */
async function libraryFixture(initial = {}, content = {}) {
  const storage = preferenceFixture(initial);
  const disk = new Map(Object.entries(content));
  const handles = new Map();
  let next = 3;
  const fs = {
    OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, CREATE: 2, TRUNC: 4 },
    accessSync: path => disk.has(path),
    mkdir: async () => {},
    unlink: async path => { disk.delete(path); },
    rmdir: async path => { disk.delete(path); },
    open: async (path, mode) => {
      if (mode === 0 && !disk.has(path)) { throw new Error('No such file or directory'); }
      if (mode & 4) { disk.set(path, Buffer.alloc(0)); }
      const fd = next++;
      handles.set(fd, path);
      return { fd, name: path };
    },
    stat: async fd => ({ size: disk.get(handles.get(fd)).length, isDirectory: () => false }),
    read: async (fd, scratch, options) => {
      const bytes = disk.get(handles.get(fd));
      const count = Math.min(options.length, bytes.length - options.offset);
      new Uint8Array(scratch, 0, count).set(bytes.subarray(options.offset, options.offset + count));
      return count;
    },
    write: async (fd, chunk) => {
      const path = handles.get(fd);
      const data = Buffer.from(chunk);
      disk.set(path, Buffer.concat([disk.get(path), data]));
      return data.length;
    },
    fsync: async () => {}, close: async fd => { handles.delete(fd); },
    rename: async (from, to) => { disk.set(to, disk.get(from)); disk.delete(from); }
  };
  const { LibraryStore } = load('core/library/LibraryStore.ets', ['LibraryStore'], {
    preferences: { getPreferences: async () => storage.prefs }, fs,
    fileUri: { FileUri: class { constructor(uri) { this.name = uri.slice(uri.lastIndexOf('/') + 1); } } },
    hash: { hash: async path => createHash('sha256').update(disk.get(path)).digest('hex') },
    ReadingWorker: { inspectFile: async () => ({ encoding: 'utf-8', characterCount: 12 }) },
    BookItem, ReadingBookmark,
    Palette: { blueTop: '#000', blueBottom: '#111' }, ReaderType: { defaultSize: 20, min: 16, max: 28 },
    ReaderMode: { Scroll: 'scroll' }, readerMode: value => value, ReaderLayout: class { static restore() { return new this(); } }
  });
  const library = new LibraryStore();
  await library.initialize({ filesDir: '/private' });
  assert.equal(library.error, '');
  return { library, storage, LibraryStore, disk };
}

const ids = ['a', 'b', 'c', 'd'].map(letter => letter.repeat(64));
/** 书0 to 书3, newest import first. `extra` overrides the trailing and reading fields. */
function makeBook(index, extra = {}) {
  return new BookItem(`书${index}`, '作者', 0, '#000', '#111', ids[index], extra.file ?? `${ids[index]}.txt`, 'utf-8',
    1000, extra.offset ?? 0, 40 - index * 10, extra.lastReadAt ?? 0, '', '', extra.sortOrder ?? 0,
    extra.folderId ?? '', extra.mediaType ?? '');
}
function stored(...books) {
  const initial = {};
  for (const book of books) { initial[`book_${book.id}`] = JSON.stringify(book); }
  return initial;
}
const shelf = vm => vm.visibleBooks.map(book => book.title);
const savedOrder = storage => id => JSON.parse(storage.disk()[`book_${id}`]).sortOrder;
const tick = () => new Promise(done => setImmediate(done));
function deferred() {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}
const digest = text => createHash('sha256').update(text).digest('hex');
/** Fake file size, so two names of equal length get different "size:mtime" keys. */
const sizeOf = uri => [...uri].reduce((total, char) => total + char.charCodeAt(0), 0);

test('a record without shelf fields opens as an unplaced ebook, and every copy keeps the shelf fields', () => {
  const legacy = new BookItem('旧书', '作者', 0, '#000', '#111', ids[0], `${ids[0]}.epub`);
  assert.deepEqual([legacy.sortOrder, legacy.folderId, legacy.mediaType], [0, '', 'ebook']);
  assert.equal(new BookItem('示例', '作者', 0, '#000', '#111').mediaType, 'source');
  const odd = new BookItem('有声', '作者', 0, '#000', '#111', ids[1], '', '', 0, 0, 0, 0, '', '', -3, 'x'.repeat(70), 'audio');
  assert.deepEqual([odd.sortOrder, odd.folderId.length, odd.mediaType], [0, 64, 'audio']);
  assert.equal(makeBook(2, { mediaType: 'novel' }).mediaType, 'ebook');
  const kept = legacy.withShelf(2048, 'g1', 'source').withPosition(300, false).withMetadata('新书名', '').withCovers('cover.jpg');
  // A sample-sized record has no characters, so a position inside it clamps to the start.
  assert.deepEqual([kept.sortOrder, kept.folderId, kept.mediaType, kept.progress, kept.readOffset, kept.title],
    [2048, 'g1', 'source', 0, 0, '新书名']);
  assert.deepEqual(JSON.parse(JSON.stringify(kept)), { ...kept });
});

test('old records keep their import order and new ones keep their place and group', async () => {
  const legacy = JSON.parse(JSON.stringify(makeBook(0)));
  for (const key of ['sortOrder', 'folderId', 'mediaType']) { delete legacy[key]; }
  const initial = stored(makeBook(1), makeBook(2, { sortOrder: 20, folderId: 'g1', mediaType: 'source' }));
  initial[`book_${ids[0]}`] = JSON.stringify(legacy);
  const { library } = await libraryFixture(initial);
  assert.deepEqual(library.books.map(book => book.title), ['书0', '书1', '书2']);
  assert.deepEqual([library.find(ids[0]).sortOrder, library.find(ids[0]).folderId, library.find(ids[0]).mediaType], [0, '', 'ebook']);
  assert.deepEqual([library.find(ids[2]).sortOrder, library.find(ids[2]).folderId, library.find(ids[2]).mediaType], [20, 'g1', 'source']);
});

test('a picked file imports as an ebook, a source save as source media, and a repeat import keeps the shelf place', async () => {
  const picked = '/picked/%E6%98%A5%E6%97%A5.txt';
  const { library, disk } = await libraryFixture({}, { [picked]: Buffer.from('春日阅读，第一行。'), '/picked/offline.txt': Buffer.from('离线缓存') });
  const imported = await library.importFile(picked);
  assert.deepEqual([imported.book.title, imported.book.mediaType, imported.book.sortOrder, imported.book.folderId, imported.duplicate],
    ['春日', 'ebook', 0, '', false]);
  await library.arrange(book => book.withShelf(1024, 'g1', book.mediaType));
  const again = await library.importFile(picked);
  assert.deepEqual([again.duplicate, again.book.sortOrder, again.book.folderId, again.book.mediaType], [true, 1024, 'g1', 'ebook']);
  const saved = await library.importFile('/picked/offline.txt', '离线书', '源作者', 'source');
  assert.deepEqual([saved.book.title, saved.book.author, saved.book.mediaType], ['离线书', '源作者', 'source']);
  // A lost file re-imported by a source save keeps its place and group and now counts under the source class.
  disk.delete(`/private/books/${imported.book.id}.txt`);
  const healed = await library.importFile(picked, '', '', 'source');
  assert.deepEqual([healed.duplicate, healed.book.title, healed.book.sortOrder, healed.book.folderId, healed.book.mediaType],
    [false, '春日', 1024, 'g1', 'source']);
});

test('arranging saves only the books whose place changed, and a failed write leaves the shelf as it was', async () => {
  const { library, storage, LibraryStore } = await libraryFixture(stored(makeBook(0), makeBook(1), makeBook(2)));
  const before = storage.disk();
  await library.arrange(book => book.id === ids[1] ? book.withShelf(1024, 'g1', 'source') : book);
  assert.equal(storage.disk()[`book_${ids[0]}`], before[`book_${ids[0]}`]);
  assert.equal(storage.disk()[`book_${ids[2]}`], before[`book_${ids[2]}`]);
  assert.deepEqual(JSON.parse(storage.disk()[`book_${ids[1]}`]), { ...makeBook(1, { sortOrder: 1024, folderId: 'g1', mediaType: 'source' }) });
  const restored = new LibraryStore();
  await restored.initialize({ filesDir: '/private' });
  assert.deepEqual(restored.books.map(book => book.title), ['书0', '书2', '书1']);
  // The list in memory keeps its own order; positions are read when the shelf is sorted or reopened.
  const inMemory = library.books.map(book => book.title);
  storage.fail();
  await assert.rejects(library.arrange(book => book.withShelf(book.sortOrder + 1)));
  assert.deepEqual([library.books.map(book => book.title), savedOrder(storage)(ids[1])], [inMemory, 1024]);
});

test('books saved from a source are marked in place, and books leave the shelf together', async () => {
  const { library, storage } = await libraryFixture(stored(makeBook(0), makeBook(1), makeBook(2)));
  await library.markSourceBooks([ids[1], ids[2]]);
  await library.markSourceBooks([ids[2]]);
  assert.deepEqual(library.books.map(book => book.mediaType), ['ebook', 'source', 'source']);
  await library.removeBooks([ids[0], ids[2]]);
  assert.deepEqual(library.books.map(book => book.title), ['书1']);
  assert.deepEqual(Object.keys(storage.disk()).filter(key => key.startsWith('book_')), [`book_${ids[1]}`]);
});

test('a restored backup takes the backed-up position, while the group and the class stay local', async () => {
  const { library } = await libraryFixture(stored(makeBook(0, { folderId: 'g1', sortOrder: 512 })));
  const saved = JSON.parse(JSON.stringify(makeBook(1, { offset: 500, lastReadAt: 9, sortOrder: 4096, folderId: 'g9', mediaType: 'source' })));
  await library.restoreBookMetadata(ids[0], saved);
  const healed = library.find(ids[0]);
  assert.deepEqual([healed.title, healed.progress, healed.lastReadAt, healed.sortOrder, healed.folderId, healed.mediaType],
    ['书1', 0.5, 9, 4096, 'g1', 'ebook']);
  // A backup from before shelf organization keeps the position the book has now, and so does a broken date.
  delete saved.sortOrder;
  await library.restoreBookMetadata(ids[0], saved);
  assert.equal(library.find(ids[0]).sortOrder, 4096);
  delete saved.lastReadAt;
  saved.importedAt = 'soon';
  await library.restoreBookMetadata(ids[0], saved);
  assert.deepEqual([library.find(ids[0]).lastReadAt, library.find(ids[0]).importedAt, library.find(ids[0]).sortOrder], [0, 30, 4096]);
});

test('filter chips keep the reading filters, add the two media classes, and a group narrows them', async () => {
  const { library } = await libraryFixture(stored(
    makeBook(3, { offset: 300, lastReadAt: 7 }), makeBook(2, { offset: 1000 }),
    makeBook(1, { mediaType: 'source', folderId: 'g1' }), makeBook(0, { folderId: 'g1' })));
  const vm = new ShelfViewModel();
  vm.library = library;
  assert.deepEqual(ShelfViewModel.filters.map(option => option.label), ['全部', '电子书', '书源', '在读', '已读完']);
  assert.deepEqual(ShelfViewModel.sorts, ['最近阅读', '最近导入', '书名', '手动排序']);
  assert.equal(shelf(vm).length, 4);
  vm.filterIndex = 1;
  assert.deepEqual(shelf(vm), ['书3']);
  assert.equal(vm.continueBook.id, ids[3]);
  vm.filterIndex = 2;
  assert.deepEqual(shelf(vm), ['书2']);
  vm.filterIndex = 3;
  assert.deepEqual(shelf(vm), ['书3', '书0', '书2']);
  vm.filterIndex = 4;
  assert.deepEqual(shelf(vm), ['书1']);
  vm.filterIndex = 9;
  assert.equal(shelf(vm).length, 4);
  vm.filterIndex = 0;
  vm.folderFilter = 'g1';
  assert.deepEqual(shelf(vm), ['书0', '书1']);
  vm.filterIndex = 3;
  assert.deepEqual(shelf(vm), ['书0']);
  vm.query = '没有这本书';
  assert.deepEqual(shelf(vm), []);
  vm.query = '';
  vm.folderFilter = '';
  vm.filterIndex = 0;
  vm.sortIndex = 2;
  assert.deepEqual(shelf(vm), ['书0', '书1', '书2', '书3']);
  assert.equal(vm.visibleBooks[0].id, ids[0]);
});

test('a run of adjacent selected books moves together, and a blocked run stays', () => {
  const names = ['a', 'b', 'c', 'd', 'e'];
  assert.deepEqual(ShelfViewModel.moved(names, ['c'], -1), ['a', 'c', 'b', 'd', 'e']);
  assert.deepEqual(ShelfViewModel.moved(names, ['a'], -1), names);
  assert.deepEqual(ShelfViewModel.moved(names, ['e'], 1), names);
  assert.deepEqual(ShelfViewModel.moved(names, ['b', 'c', 'd'], -1), ['b', 'c', 'd', 'a', 'e']);
  assert.deepEqual(ShelfViewModel.moved(names, ['b', 'c', 'd'], 1), ['a', 'e', 'b', 'c', 'd']);
  assert.deepEqual(ShelfViewModel.moved(names, ['a', 'b'], 1), ['c', 'a', 'b', 'd', 'e']);
  assert.deepEqual(ShelfViewModel.moved(names, ['a', 'c', 'e'], -1), ['a', 'c', 'b', 'e', 'd']);
  assert.deepEqual(ShelfViewModel.moved(names, names, -1), names);
  assert.deepEqual(ShelfViewModel.moved(names, ['a', 'zz'], -1), names);
  assert.deepEqual(ShelfViewModel.dropped(names, 3, 1), ['a', 'd', 'b', 'c', 'e']);
  assert.deepEqual(ShelfViewModel.dropped(names, 0, 4), ['b', 'c', 'd', 'e', 'a']);
  assert.deepEqual(ShelfViewModel.dropped(names, 2, 2), names);
});

test('organize mode moves and drags books into saved positions and rewrites only what moved', async () => {
  const { library, storage, LibraryStore } = await libraryFixture(stored(makeBook(0), makeBook(1), makeBook(2), makeBook(3)));
  const vm = new ShelfViewModel();
  vm.library = library;
  vm.filterIndex = 1;
  vm.query = '书';
  vm.beginArrange();
  assert.deepEqual([vm.arranging, vm.sortIndex, vm.filterIndex, vm.query, shelf(vm)], [true, 3, 0, '', ['书0', '书1', '书2', '书3']]);
  // The last book cannot go further down, and a blocked move writes nothing.
  vm.toggle(ids[3]);
  const before = JSON.stringify(storage.disk());
  assert.deepEqual([vm.canMoveUp, vm.canMoveDown, vm.selectedCount, vm.allSelected], [true, false, 1, false]);
  await vm.moveSelected(1);
  assert.equal(JSON.stringify(storage.disk()), before);
  await vm.moveSelected(-1);
  assert.deepEqual(shelf(vm), ['书0', '书1', '书3', '书2']);
  // A shelf that was never arranged gets real positions first.
  assert.deepEqual(ids.map(savedOrder(storage)), [1024, 2048, 4096, 3072]);
  const settled = storage.disk();
  await vm.moveSelected(-1);
  assert.deepEqual(shelf(vm), ['书0', '书3', '书1', '书2']);
  assert.deepEqual(ids.map(savedOrder(storage)), [1024, 3072, 4096, 2048]);
  assert.equal(storage.disk()[`book_${ids[0]}`], settled[`book_${ids[0]}`]);
  assert.equal(storage.disk()[`book_${ids[2]}`], settled[`book_${ids[2]}`]);
  // Three adjacent selected books travel up as one run.
  vm.toggle(ids[1]);
  vm.toggle(ids[2]);
  await vm.moveSelected(-1);
  assert.deepEqual(shelf(vm), ['书3', '书1', '书2', '书0']);
  await vm.drop(3, 0, true);
  assert.deepEqual(shelf(vm), ['书0', '书3', '书1', '书2']);
  const afterDrop = JSON.stringify(storage.disk());
  await Promise.all([vm.drop(0, 99, true), vm.drop(0, 1, false), vm.drop(-1, 0, true), vm.drop(2, 2, true)]);
  assert.equal(JSON.stringify(storage.disk()), afterDrop);
  vm.toggleAll();
  assert.deepEqual([vm.selectedCount, vm.allSelected], [4, true]);
  vm.toggleAll();
  assert.deepEqual([vm.selectedCount, vm.canMoveUp, vm.canMoveDown], [0, false, false]);
  vm.endArrange();
  assert.deepEqual([vm.arranging, vm.selectedIds, shelf(vm)], [false, [], ['书0', '书3', '书1', '书2']]);
  const restored = new LibraryStore();
  await restored.initialize({ filesDir: '/private' });
  vm.library = restored;
  assert.deepEqual(shelf(vm), ['书0', '书3', '书1', '书2']);
});

test('two quick moves each read the order the previous one saved, and a failed write does not stall the next', async () => {
  const { library, storage } = await libraryFixture(stored(makeBook(0), makeBook(1), makeBook(2)));
  const vm = new ShelfViewModel();
  vm.library = library;
  vm.beginArrange();
  vm.toggle(ids[2]);
  await Promise.all([vm.moveSelected(-1), vm.moveSelected(-1)]);
  assert.deepEqual(shelf(vm), ['书2', '书0', '书1']);
  assert.deepEqual(ids.slice(0, 3).map(savedOrder(storage)), [2048, 3072, 1024]);
  storage.fail();
  await assert.rejects(vm.moveSelected(1));
  assert.deepEqual([vm.busy, shelf(vm)], [false, ['书2', '书0', '书1']]);
  await vm.moveSelected(1);
  assert.deepEqual(shelf(vm), ['书0', '书2', '书1']);
});

test('books move into a group and back, a deleted group releases them, and removal prunes the selection', async () => {
  const { library } = await libraryFixture(stored(makeBook(0), makeBook(1), makeBook(2)));
  const vm = new ShelfViewModel();
  vm.library = library;
  vm.beginArrange();
  vm.toggle(ids[0]);
  vm.toggle(ids[1]);
  await vm.moveSelectedToFolder('g1');
  assert.deepEqual(library.books.map(book => book.folderId), ['g1', 'g1', '']);
  assert.deepEqual(shelf(vm), ['书0', '书1', '书2']);
  vm.endArrange();
  vm.folderFilter = 'g1';
  assert.deepEqual(shelf(vm), ['书0', '书1']);
  await vm.moveSelectedToFolder('g1');
  await vm.releaseFolder('g1');
  assert.deepEqual([shelf(vm), library.books.filter(book => book.folderId === '').length], [[], 3]);
  vm.folderFilter = '';
  vm.beginArrange();
  vm.toggleAll();
  await vm.removeSelected();
  assert.deepEqual([shelf(vm), vm.selectedIds, vm.busy, library.books.length], [[], [], false, 0]);
});

test('downloads run one at a time in arrival order and report their progress', async () => {
  const queue = new DownloadQueue();
  const first = deferred(), second = deferred();
  const one = queue.enqueue({ title: '甲', kind: 'source', total: 3, run: async report => { report(1, 3); return first.promise; } });
  const two = queue.enqueue({ title: '乙', kind: 'cache', total: -5, run: () => second.promise });
  assert.deepEqual([one.state, two.state, one.completed, one.total, one.progress, queue.activeCount], ['running', 'queued', 1, 3, 1 / 3, 2]);
  assert.deepEqual([one.id.startsWith('dl-'), two.id === one.id, one.title, two.kind], [true, false, '甲', 'cache']);
  first.resolve('封面未能下载');
  await tick();
  assert.deepEqual([one.state, one.message, one.progress, two.state], ['completed', '封面未能下载', 1, 'running']);
  assert.equal(two.progress, 0);
  second.resolve('');
  await tick();
  assert.deepEqual([two.state, two.message, queue.activeCount, queue.finishedCount], ['completed', '', 0, 2]);
  assert.equal(queue.pause(two.id), false);
  assert.equal(queue.retry(two.id), false);
  queue.clearCompleted();
  assert.deepEqual(queue.tasks, []);
  assert.deepEqual(['queued', 'running', 'paused', 'completed', 'failed', 'cancelled'].map(DownloadQueue.label),
    ['等待下载', '正在下载', '已暂停', '下载完成', '下载失败', '已取消']);
});

test('pausing stops the worker, ignores what it reports afterwards, and resumes only once it has stopped', async () => {
  const queue = new DownloadQueue();
  const work = deferred(), rerun = deferred();
  let hook, cancelled = 0, runs = 0;
  const task = queue.enqueue({ title: '甲', kind: 'source', total: 10,
    run: report => { runs++; hook = report; return runs === 1 ? work.promise : rerun.promise; }, cancel: () => { cancelled++; } });
  hook(4, 10);
  assert.equal(task.completed, 4);
  assert.deepEqual([queue.pause(task.id), task.state, cancelled], [true, 'paused', 1]);
  hook(9, 10);
  assert.equal(task.completed, 4);
  assert.deepEqual([queue.pause(task.id), queue.resume('dl-none')], [false, false]);
  assert.deepEqual([queue.resume(task.id), task.state, task.completed], [true, 'queued', 0]);
  // The first launch is still stopping, so the queue does not start the second yet.
  await tick();
  assert.deepEqual([runs, task.state], [1, 'queued']);
  // The first launch settles after it was stopped: its outcome is dropped and its progress no longer counts.
  work.resolve('迟到的结果');
  hook(10, 10);
  await tick();
  assert.deepEqual([task.state, task.message, runs, task.completed], ['running', '', 2, 0]);
  rerun.resolve('封面未能下载');
  await tick();
  assert.deepEqual([task.state, task.message, task.progress], ['completed', '封面未能下载', 1]);
});

test('a failed save keeps its reason, retry runs it again, and only settled tasks are removed or cleared', async () => {
  const queue = new DownloadQueue();
  let runs = 0;
  const failing = queue.enqueue({ title: '甲', kind: 'source', total: 0, run: async () => { runs++; throw new Error('网络不可用'); } });
  await tick();
  assert.deepEqual([failing.state, failing.message, queue.activeCount], ['failed', '网络不可用', 0]);
  assert.equal(queue.clearCompleted(), undefined);
  assert.equal(queue.tasks.length, 1);
  // An idle queue starts the retried save at once.
  assert.deepEqual([queue.retry(failing.id), failing.state, failing.message], [true, 'running', '']);
  await tick();
  assert.deepEqual([runs, failing.state], [2, 'failed']);
  const blocked = queue.enqueue({ title: '乙', kind: 'source', total: 0, run: () => new Promise(() => {}) });
  await tick();
  const waiting = queue.enqueue({ title: '丙', kind: 'cache', total: 0, run: async () => '' });
  assert.deepEqual([blocked.state, waiting.state, queue.remove(waiting.id)], ['running', 'queued', false]);
  assert.deepEqual([queue.cancel(waiting.id), waiting.state], [true, 'cancelled']);
  assert.deepEqual([queue.pause(blocked.id), blocked.state, queue.cancel(blocked.id), blocked.state], [true, 'paused', true, 'cancelled']);
  assert.equal(queue.cancel(failing.id), false);
  queue.clearCompleted();
  assert.deepEqual(queue.tasks.map(task => task.id), [failing.id]);
  assert.deepEqual([queue.remove(failing.id), queue.tasks], [true, []]);
  assert.equal(queue.remove('dl-none'), false);
});

test('groups survive damaged records, validate names, and roll back when the record cannot be saved', async () => {
  assert.deepEqual(ShelfGroupStore.restore('not json'), []);
  assert.deepEqual(ShelfGroupStore.restore('{"id":"gabc-1"}'), []);
  const restored = ShelfGroupStore.restore(JSON.stringify([
    { id: 'gabc-1', name: ' 小说 ', order: 2, createdAt: 5 }, null, { id: 'bad', name: 'x', createdAt: 1 },
    { id: 'gabc-2', name: '  ', order: 0, createdAt: 2 }, { id: 'gabc-3', name: '工作', createdAt: 3 }
  ]));
  assert.deepEqual(restored.map(group => [group.name, group.order]), [['工作', 1], ['小说', 2]]);
  assert.deepEqual(ShelfGroupStore.restore(ShelfGroupStore.serialize(restored)), restored);
  assert.throws(() => ShelfGroupStore.clean('   '), /请输入分组名称/);
  assert.throws(() => ShelfGroupStore.clean('名'.repeat(61)), /分组名称最多 60 个字/);
  assert.equal(ShelfGroupStore.clean('  工作  '), '工作');
  const storage = preferenceFixture({ groups: JSON.stringify([{ id: 'gabc-1', name: '旧名', order: 1, createdAt: 1 }]) });
  const { ShelfGroupStore: Fresh } = load('core/library/ShelfGroupStore.ets', ['ShelfGroupStore'],
    { preferences: { getPreferences: async () => storage.prefs } });
  const store = new Fresh();
  await assert.rejects(store.create('尚未读取'));
  await store.load({});
  assert.deepEqual([store.ready, store.error, store.groups.map(group => group.name)], [true, '', ['旧名']]);
  const created = await store.create(' 新建 ');
  assert.deepEqual([created.name, created.order, store.groups.length], ['新建', 2, 2]);
  await store.rename(created.id, '改名');
  await store.rename(created.id, '改名');
  await store.rename('gabc-none', '无此分组');
  assert.deepEqual(JSON.parse(await storage.prefs.get('groups', '[]')).map(group => group.name), ['旧名', '改名']);
  storage.fail();
  await assert.rejects(store.rename(created.id, '不会保存'), /保存失败/);
  assert.deepEqual(store.groups.map(group => group.name), ['旧名', '改名']);
  assert.equal(await storage.prefs.get('groups', ''), ShelfGroupStore.serialize(store.groups));
  await store.remove(created.id);
  await store.remove(created.id);
  assert.deepEqual(store.groups.map(group => group.name), ['旧名']);
  const broken = new Fresh();
  await broken.load();
  assert.deepEqual([broken.ready, /加载失败/.test(broken.error)], [false, true]);
});

test('scan helpers keep book files, join their URIs, name a folder and read back a saved record', () => {
  const { FolderScanService } = scanModule;
  assert.deepEqual(FolderScanService.bookPaths(['a.txt', 'B.EPUB', 'c.pdf', 'cover.png', '/sub/d.txt', '/.hidden/e.txt', '.DS_Store']),
    ['a.txt', 'B.EPUB', 'c.pdf', '/sub/d.txt']);
  assert.equal(FolderScanService.bookPaths(new Array(3000).fill('/a.txt')).length, FolderScanService.maxFiles);
  assert.equal(FolderScanService.fileUri('file://docs/Books/', '/sub/三体 #1.txt'), 'file://docs/Books/sub/%E4%B8%89%E4%BD%93%20%231.txt');
  assert.equal(FolderScanService.fileUri('file://docs/Books', 'a.txt'), 'file://docs/Books/a.txt');
  assert.equal(FolderScanService.displayName('file://docs/storage/Users/currentUser/Download/%E5%B0%8F%E8%AF%B4'), '小说');
  assert.equal(FolderScanService.displayName('file://docs/100%'), '100%');
  assert.equal(FolderScanService.displayName('file://docs/'), '已选文件夹');
  assert.deepEqual(FolderScanService.restore('nope'), []);
  const saved = FolderScanService.restore(JSON.stringify([
    { uri: 'file://docs/a', name: 'A', addedAt: 1, seen: { '1:2': 'x', bad: 3 } }, null,
    { uri: '/not-a-uri', name: 'B', addedAt: 1 }, { uri: 'file://docs/c', name: 'C' }, { uri: 'file://docs/d', name: 'D', addedAt: 4, seen: null }
  ]));
  assert.deepEqual(saved.map(folder => [folder.name, folder.addedAt, folder.seen]), [['A', 1, { '1:2': 'x' }], ['D', 4, {}]]);
  const folder = new scanModule.AuthorizedFolder('file://docs/a', 'A', 1, { '1:2': 'x' });
  const library = { find: id => (id === 'kept' ? { id } : undefined) };
  const file = (path, key) => new scanModule.ScannedFile(`file://docs/a/${path}`, path, key);
  const files = [file('new.txt', '5:5'), file('kept.txt', '6:6'), file('gone.txt', '7:7'), file('unmeasured.txt', '')];
  folder.seen['6:6'] = 'kept';
  folder.seen['7:7'] = 'removed';
  assert.deepEqual(FolderScanService.pending(files, folder, library).map(item => item.path), ['new.txt', 'gone.txt', 'unmeasured.txt']);
  assert.equal(new scanModule.ScanReport().summary(), '该文件夹中没有找到 TXT、EPUB 或 PDF 书籍');
});

const booksUri = 'file://docs/storage/Users/currentUser/Download/Books';

/** A folder service over fake files and grants. `tree` maps a path a listing accepts to its entries. */
function scanFixture(tree, options = {}) {
  const memory = { folders: '[]' };
  const prefs = {
    get: async (key, fallback) => memory[key] ?? fallback,
    put: async (key, value) => { memory[key] = value; },
    flush: async () => {}
  };
  const handles = new Map();
  let next = 3;
  const fs = {
    OpenMode: { READ_ONLY: 0 },
    listFile: async path => { if (!(path in tree)) { throw new Error('13900002'); } return tree[path]; },
    open: async uri => {
      if (options.unreadable && options.unreadable(uri)) { throw new Error('13900002'); }
      const fd = next++;
      handles.set(fd, uri);
      return { fd, name: options.handles ? options.handles[uri] ?? uri : uri };
    },
    stat: async fd => {
      const uri = handles.get(fd);
      return { size: sizeOf(uri), mtime: 5,
        isDirectory: () => !!(options.directories && options.directories.includes(uri)) };
    },
    close: async fd => { handles.delete(fd); }
  };
  const grants = { persisted: [], revoked: [], activated: [] };
  const fileShare = {
    OperationMode: { READ_MODE: 1 },
    persistPermission: async policies => { if (options.grantFails) { throw new Error('13900042'); } grants.persisted.push(...policies); },
    revokePermission: async policies => grants.revoked.push(...policies),
    activatePermission: async policies => {
      grants.activated.push(...policies);
      if (options.revoke && options.revoke(policies)) { throw new Error('13900042'); }
    }
  };
  const names = ['FolderScanService', 'AuthorizedFolder', 'ScanReport', 'ScannedFile'];
  const module = load('core/library/FolderScanService.ets', names, { preferences: { getPreferences: async () => prefs }, fs, fileShare, picker: {} });
  return { service: new module.FolderScanService(), Fresh: module.FolderScanService, AuthorizedFolder: module.AuthorizedFolder, memory, grants, prefs };
}

function fakeLibrary() {
  const books = new Map();
  const imports = [];
  return {
    books, imports, ready: true,
    find(id) { return books.get(id); },
    async importFile(uri) {
      imports.push(uri);
      const id = digest(uri);
      const duplicate = books.has(id);
      books.set(id, { id });
      return { book: { id }, duplicate, warning: '' };
    }
  };
}

test('a folder scan imports only new books and remembers files so the next scan skips them', async () => {
  const library = fakeLibrary();
  const { service, memory, AuthorizedFolder } = scanFixture({
    [booksUri]: ['/a.txt', '/b.epub', '/notes.pdf', '/cover.png', '/sub/三体.txt', '/.hidden/d.txt']
  });
  await service.load({});
  assert.deepEqual([service.ready, service.error], [true, '']);
  const folder = new AuthorizedFolder(booksUri, 'Books', 1);
  service.folders = [folder];
  const first = await service.scan(folder, library);
  assert.deepEqual([first.added, first.duplicates, first.unchanged, first.failed, first.message, first.summary()],
    [4, 0, 0, 0, '', '新增 4 本']);
  assert.deepEqual(library.imports, [`${booksUri}/a.txt`, `${booksUri}/b.epub`, `${booksUri}/notes.pdf`, `${booksUri}/sub/%E4%B8%89%E4%BD%93.txt`]);
  assert.deepEqual(Object.values(JSON.parse(memory.folders)[0].seen), library.imports.map(digest));
  assert.notEqual(service.folders[0], folder);
  const second = await service.scan(service.folders[0], library);
  assert.deepEqual([second.added, second.unchanged, library.imports.length, second.summary()], [0, 4, 4, '4 本已在书库']);
  // A book removed from the shelf comes back on the next scan; the others stay untouched.
  library.books.delete(digest(`${booksUri}/b.epub`));
  const third = await service.scan(service.folders[0], library);
  assert.deepEqual([third.added, third.unchanged, library.imports.length], [1, 3, 5]);
  assert.deepEqual([service.scanning, service.isLost(booksUri), service.folders.length], [false, false, 1]);
});

test('a changed file is imported again, a folder listed through a handle still scans, and unreadable files are counted', async () => {
  const library = fakeLibrary();
  library.books.set('present', { id: 'present' });
  const aKey = `${sizeOf(`${booksUri}/a.txt`)}:1`;
  const bKey = `${sizeOf(`${booksUri}/b.txt`)}:5`;
  const { service, memory, Fresh } = scanFixture({ '/real/Books': ['/a.txt', '/b.txt', '/c.txt', '/dir.txt'] },
    { handles: { [booksUri]: '/real/Books' }, unreadable: uri => uri.endsWith('/c.txt'), directories: [`${booksUri}/dir.txt`] });
  memory.folders = JSON.stringify([{ uri: booksUri, name: 'Books', addedAt: 1, seen: { [aKey]: 'old-a', [bKey]: 'present' } }]);
  const reloaded = new Fresh();
  await reloaded.load({});
  const outcome = await reloaded.scan(reloaded.folders[0], library);
  assert.deepEqual([outcome.added, outcome.duplicates, outcome.unchanged, outcome.failed, library.imports], [1, 0, 1, 1, [`${booksUri}/a.txt`]]);
  assert.equal(outcome.summary(), '新增 1 本 · 1 本已在书库 · 1 个文件导入失败');
  assert.deepEqual(Object.values(JSON.parse(memory.folders)[0].seen), ['old-a', 'present', digest(`${booksUri}/a.txt`)]);
});

test('a folder that can no longer be read is reported, not dropped, an empty folder says so, and a scan stops on request', async () => {
  const library = fakeLibrary();
  const { service, AuthorizedFolder } = scanFixture({ 'file://docs/empty': [], [booksUri]: ['/a.txt', '/b.txt', '/c.txt'] });
  await service.load({});
  const gone = new AuthorizedFolder('file://docs/gone', 'Gone', 1);
  const lost = await service.scan(gone, library);
  assert.match(lost.message, /重新选择/);
  assert.deepEqual([service.isLost(gone.uri), service.scanning, library.imports], [true, false, []]);
  const empty = await service.scan(new AuthorizedFolder('file://docs/empty', 'Empty', 1), library);
  assert.deepEqual([empty.summary(), empty.message], ['该文件夹中没有找到 TXT、EPUB 或 PDF 书籍', '']);
  const folder = new AuthorizedFolder(booksUri, 'Books', 1);
  service.folders = [folder];
  const importFile = library.importFile;
  library.importFile = async uri => { const result = await importFile(uri); service.requestStop(); return result; };
  const stopped = await service.scan(folder, library);
  assert.deepEqual([stopped.added, service.total, service.done, library.imports.length, service.scanning], [1, 3, 1, 1, false]);
  // A shelf that is not ready is neither a lost folder nor a crash.
  const next = await service.scan(service.folders[0], { ready: false });
  assert.deepEqual([next.added, next.unchanged, next.message, service.isLost(booksUri), service.scanning],
    [0, 0, '书库正在加载，请稍后再试', false, false]);
});

test('authorizing keeps read access to one folder, a cancelled picker changes nothing, and a failed grant shows the way out', async () => {
  const memory = { folders: '[]' };
  const prefs = {
    get: async (key, fallback) => memory[key] ?? fallback,
    put: async (key, value) => { memory[key] = value; },
    flush: async () => {}
  };
  const grants = { persisted: [], revoked: [] };
  let picked = [`${booksUri}/`], pickerFails = false, grantFails = false, query;
  const fileShare = {
    OperationMode: { READ_MODE: 1 },
    persistPermission: async policies => { if (grantFails) { throw new Error('13900042'); } grants.persisted.push(...policies); },
    revokePermission: async policies => grants.revoked.push(...policies),
    activatePermission: async () => {}
  };
  const picker = { DocumentSelectMode: { FOLDER: 1 },
    DocumentViewPicker: class { async select(options) { if (pickerFails) { throw new Error('13900042'); } query = options; return picked; } } };
  const { FolderScanService } = load('core/library/FolderScanService.ets', ['FolderScanService'],
    { preferences: { getPreferences: async () => prefs }, fs: {}, fileShare, picker });
  const service = new FolderScanService();
  await service.load({});
  const folder = await service.authorize({});
  assert.deepEqual([query.selectMode, query.maxSelectNumber], [1, 1]);
  assert.deepEqual([folder.uri, folder.name, folder.addedAt > 0, service.folders.length], [booksUri, 'Books', true, 1]);
  assert.deepEqual(grants.persisted, [{ uri: booksUri, operationMode: 1 }]);
  assert.equal(await service.authorize({}), service.folders[0]);
  assert.equal(service.folders.length, 1);
  picked = [];
  assert.equal(await service.authorize({}), undefined);
  picked = ['file://docs/other'];
  grantFails = true;
  await assert.rejects(service.authorize({}), /手动选择书籍文件导入/);
  grantFails = false;
  pickerFails = true;
  await assert.rejects(service.authorize({}), /无法打开文件夹列表/);
  assert.equal(service.folders.length, 1);
  await service.forget('file://docs/none');
  await service.forget(booksUri);
  assert.deepEqual([service.folders.length, JSON.parse(memory.folders), grants.revoked], [0, [], [{ uri: booksUri, operationMode: 1 }]]);
});

test('a grant that no longer activates is marked lost on load and cleared once it works again', async () => {
  let revoked = true;
  const { service, memory, Fresh, AuthorizedFolder } = scanFixture({}, { revoke: policies => revoked && policies[0].uri === booksUri });
  memory.folders = JSON.stringify([{ uri: booksUri, name: 'Books', addedAt: 1, seen: {} }, { uri: 'file://docs/other', name: 'Other', addedAt: 2, seen: {} }]);
  const reloaded = new Fresh();
  await reloaded.load({});
  assert.deepEqual(reloaded.folders.map(folder => [folder.name, reloaded.isLost(folder.uri)]), [['Books', true], ['Other', false]]);
  revoked = false;
  await reloaded.load({});
  assert.deepEqual(reloaded.lostUris, []);
  const notReady = new Fresh();
  await notReady.load();
  assert.deepEqual([notReady.ready, /加载失败/.test(notReady.error)], [false, true]);
  await notReady.forget(booksUri);
  assert.deepEqual([notReady.folders.length, new AuthorizedFolder('u', 'n', 1).seen], [0, {}]);
});

test('the shelf page wires the new entries without chaining sheets or reaching into other features', () => {
  const page = source('features/shelf/ShelfPage.ets');
  assert.equal((page.match(/\.bindSheet\(/g) || []).length, 1);
  assert.equal((page.match(/\.bindContentCover\(/g) || []).length, 0);
  for (const label of ['导入书籍', '管理分组', '整理书库', '下载任务', '从文件夹导入']) {
    assert.ok(page.includes(`'${label}'`), label);
  }
  for (const marker of ['editMode(true)', 'onItemDrop(', 'ShelfArrangeBar({', 'FolderScanSheet({', 'FolderSheet({',
    'AppRouter.push(RouteName.downloadTasks)', 'ShelfViewModel.filters', 'this.groups.load(context)', 'this.scan.load(context)']) {
    assert.ok(page.includes(marker), marker);
  }
  const libraryRoutes = source('pages/shell/routes/LibraryRoutes.ets');
  assert.match(libraryRoutes, /RouteName\.downloadTasks[\s\S]*DownloadTasksPage\(/);
  const tasks = source('features/shelf/DownloadTasksPage.ets');
  assert.match(tasks, /export struct DownloadTasksPage\b/);
  assert.match(tasks, /export const DownloadTasksRouteName: string = 'downloadTasks'/);
  assert.match(tasks, /export struct DownloadTasksView\b/);
  const sheets = source('features/shelf/FolderSheet.ets');
  assert.match(sheets, /export struct FolderSheet\b/);
  assert.match(sheets, /export struct FolderScanSheet\b/);
  assert.match(source('features/shelf/ShelfArrangeBar.ets'), /export struct ShelfArrangeBar\b/);
  for (const file of ['ShelfPage.ets', 'FolderSheet.ets', 'ShelfArrangeBar.ets', 'DownloadTasksPage.ets', 'ShelfViewModel.ets']) {
    const text = source(`features/shelf/${file}`);
    assert.deepEqual([...text.matchAll(/from '([^']*features\/[^']+)'/g)].map(match => match[1]), [], file);
    assert.doesNotMatch(text, /enum\s+\w+/, `${file}: the node loader cannot read enums`);
  }
});
