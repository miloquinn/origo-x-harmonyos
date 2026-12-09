const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const { resolve } = require('node:path');

function load(file, exports, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace /g, '');
  return new Function(...Object.keys(dependencies),
    stripTypeScriptTypes(source, { mode: 'transform' }) + `\nreturn { ${exports} };`)(...Object.values(dependencies));
}
const { ReaderType, ReaderMotion, ReaderLayoutLimits } = load('core/theme/ReaderTokens.ets', 'ReaderType, ReaderMotion, ReaderLayoutLimits');
const { Spacing } = load('core/theme/Metrics.ets', 'Spacing');
const { ReaderMode } = load('core/library/ReaderMode.ets', 'ReaderMode');
const { ReaderLayout, ReaderLayoutField } = load('core/library/ReaderLayout.ets', 'ReaderLayout, ReaderLayoutField', { ReaderLayoutLimits });
const { TextDocument } = load('core/library/TextDocument.ets', 'TextDocument');
const { ReaderPagination } = load('features/reader/ReaderPagination.ets', 'ReaderPagination', { ReaderType, Spacing });
const { ReaderPageMotion } = load('features/reader/ReaderPageMotion.ets', 'ReaderPageMotion', { ReaderMode, ReaderMotion });
const { ReaderScrollCallback, ReaderScrollCommands } =
  load('features/reader/ReaderScrollCommands.ets', 'ReaderScrollCallback, ReaderScrollCommands');
const measure = text => Math.ceil(Array.from(text).length / 10) * 20;

async function allPages(paginator) {
  const result = [await paginator.locate(0)];
  for (;;) {
    const next = await paginator.neighbour(result.at(-1), 1);
    if (!next) return result;
    assert.ok(next.offset > result.at(-1).offset, 'forward traversal must make progress');
    result.push(next);
    assert.ok(result.length < 1000, 'finite pagination');
  }
}

test('pages contain every source character once, preserve offsets and fit the viewport', async () => {
  const text = '第一章 初见\n' + '中文。😀English '.repeat(80) + '\n末段\n第二章 再见\n' + '正文'.repeat(75);
  const document = new TextDocument(text);
  const paginator = new ReaderPagination(document, 120, measure);
  const pages = await allPages(paginator);
  assert.equal(pages.flatMap(p => p.fragments).map(f => f.text).join(''), document.paragraphs.map(p => p.text).join(''));
  for (const page of pages) {
    const used = page.fragments.reduce((sum, f) => sum + measure(f.text) + f.top + f.bottom, 0)
      + (page.fragments.length - 1) * ReaderType.paragraphGap;
    assert.ok(used <= 120);
    for (const fragment of page.fragments) {
      assert.equal(text.slice(fragment.offset, fragment.offset + fragment.text.length), fragment.text);
      assert.ok(!/[\uD800-\uDBFF]$/.test(fragment.text));
      assert.ok(!/^[\uDC00-\uDFFF]/.test(fragment.text));
    }
  }
  assert.equal(await paginator.neighbour(pages[0], -1), undefined);
  assert.equal(await paginator.neighbour(pages.at(-1), 1), undefined);
  for (let i = pages.length - 1; i > 0; i--) {
    assert.equal((await paginator.neighbour(pages[i], -1)).offset, pages[i - 1].offset);
  }
});

test('chapter navigation and changed layout resolve the page containing the same reading offset', async () => {
  const text = '第一章\n' + '字'.repeat(270) + '\n第二章\n' + '文'.repeat(180);
  const document = new TextDocument(text);
  const oldLayout = new ReaderPagination(document, 100, measure);
  const newLayout = new ReaderPagination(document, 160, measure);
  const offset = text.indexOf('文') + 130;
  for (const paginator of [oldLayout, newLayout]) {
    const leaf = await paginator.locate(offset);
    assert.equal(leaf.chapterIndex, 1);
    assert.ok(leaf.offset <= offset && leaf.endOffset > offset);
    assert.equal((await paginator.locate(text.indexOf('第二章'))).pageIndex, 0);
  }
});

test('long paragraphs split within a paragraph and are not mistaken for the end of a book', async () => {
  const document = new TextDocument('😀'.repeat(200));
  const paginator = new ReaderPagination(document, 60, measure);
  const pages = await allPages(paginator);
  assert.ok(pages.length > 1);
  assert.equal(pages[0].lastParagraph, pages.at(-1).lastParagraph);
  assert.ok(await paginator.neighbour(pages[0], 1));
  assert.equal((await paginator.locate(250)).offset, pages.find(p => p.offset <= 250 && p.endOffset > 250).offset);
});

test('cancelled pagination yields and rejects; unusable viewport fails without an infinite loop', async () => {
  const paginator = new ReaderPagination(new TextDocument(('字'.repeat(30) + '\n').repeat(100)), 60, measure);
  const pending = paginator.locate(0);
  paginator.dispose();
  await assert.rejects(pending, /取消/);
  await assert.rejects(new ReaderPagination(new TextDocument('文字'), 1, measure).locate(0), /窗口太小/);
});

test('slide moves both pages while cover keeps the revealed page stationary in either direction', () => {
  assert.equal(ReaderPageMotion.current(ReaderMode.Horizontal, -100, true), -100);
  assert.equal(ReaderPageMotion.next(ReaderMode.Horizontal, -100, 400), 300);
  assert.equal(ReaderPageMotion.current(ReaderMode.Cover, -100, true), -100);
  assert.equal(ReaderPageMotion.next(ReaderMode.Cover, -100, 400), 0);
  assert.equal(ReaderPageMotion.current(ReaderMode.Horizontal, 100, true), 100);
  assert.equal(ReaderPageMotion.current(ReaderMode.Cover, 100, true), 0);
  assert.equal(ReaderPageMotion.previous(ReaderMode.Cover, 100, 400), -300);
});

test('short drags cancel, fast flings commit, reverse flings cancel and book boundaries resist', () => {
  for (const direction of [-1, 1]) {
    assert.equal(ReaderPageMotion.commits(direction * 30, 0, 400, true), false);
    assert.equal(ReaderPageMotion.commits(direction * 130, 0, 400, true), true);
    assert.equal(ReaderPageMotion.commits(direction * 30, direction * 400, 400, true), true);
    assert.equal(ReaderPageMotion.commits(direction * 180, -direction * 400, 400, true), false);
    assert.equal(ReaderPageMotion.commits(direction * 400, direction * 1000, 400, false), false);
    const stretch = ReaderPageMotion.drag(direction * 200, 400, false);
    assert.equal(Math.sign(stretch), direction);
    assert.ok(Math.abs(stretch) < 400 * ReaderMotion.rubberFraction);
  }
});

test('layout defaults use minimal vertical margins and round-trip all custom typography preferences', () => {
  const defaults = new ReaderLayout();
  assert.equal(defaults.topMargin, 4);
  assert.equal(defaults.bottomMargin, 0);
  assert.equal(defaults.horizontalMargin, 18);
  const values = { lineHeight: 1.4, paragraphGap: 0, letterSpacing: 1.5, horizontalMargin: 8,
    topMargin: 0, bottomMargin: 10, fontWeight: 700, paragraphIndent: 2, textJustify: 1, showInfoBar: 0 };
  for (const [field, value] of Object.entries(values)) defaults.set(field, value);
  assert.deepEqual(JSON.parse(ReaderLayout.restore(defaults.serialize()).serialize()), values);
  defaults.reset();
  assert.equal(defaults.serialize(), new ReaderLayout().serialize());
  // Legacy snapshots without indent/justify/infoBar fields restore cleanly with defaults.
  const legacy = ReaderLayout.restore(JSON.stringify({ lineHeight: 1.6, paragraphGap: 12,
    letterSpacing: 0.5, horizontalMargin: 20, topMargin: 4, bottomMargin: 0, fontWeight: 500 }));
  assert.equal(legacy.paragraphIndent, 0);
  assert.equal(legacy.textJustify, 0);
  assert.equal(legacy.showInfoBar, 1);
});

test('corrupted preferences fall back safely and invalid values cannot break native measurement', () => {
  for (const value of ['null', 'no JSON', '{}', '[]']) {
    assert.equal(ReaderLayout.restore(value).serialize(), new ReaderLayout().serialize());
  }
  const layout = ReaderLayout.restore(JSON.stringify({ lineHeight: -10, paragraphGap: 10000,
    letterSpacing: 'bad', horizontalMargin: -20, topMargin: 999, bottomMargin: -10, fontWeight: 900,
    paragraphIndent: 99, textJustify: -1, showInfoBar: 5 }));
  assert.equal(layout.lineHeight, ReaderLayoutLimits.minLineHeight);
  assert.equal(layout.paragraphGap, ReaderLayoutLimits.maxParagraphGap);
  assert.equal(layout.letterSpacing, 0);
  assert.equal(layout.horizontalMargin, 0);
  assert.equal(layout.topMargin, ReaderLayoutLimits.maxVerticalMargin);
  assert.equal(layout.bottomMargin, 0);
  assert.equal(layout.fontWeight, 700);
  assert.equal(layout.paragraphIndent, 2);
  assert.equal(layout.textJustify, 0);
  assert.equal(layout.showInfoBar, 1);
});

test('custom paragraph spacing changes page breaks without losing or repeating text', async () => {
  const document = new TextDocument(('一二三四五六七八九十\n').repeat(12));
  const compact = await allPages(new ReaderPagination(document, 100, measure, 0));
  const spacious = await allPages(new ReaderPagination(document, 100, measure, 24));
  assert.ok(spacious.length > compact.length);
  for (const pages of [compact, spacious]) {
    assert.equal(pages.flatMap(p => p.fragments).map(f => f.text).join(''), document.paragraphs.map(p => p.text).join(''));
  }
});

test('pagination marks only the first fragment of a non-heading paragraph as firstLine for indentation', async () => {
  const document = new TextDocument('第一章 起始\n' + '甲乙丙丁戊己庚辛壬癸'.repeat(12));
  const pages = await allPages(new ReaderPagination(document, 100, measure, 0));
  const fragments = pages.flatMap(p => p.fragments);
  assert.ok(fragments.length >= 3);
  assert.equal(fragments[0].heading, true);
  assert.equal(fragments[0].firstLine, false);
  assert.equal(fragments[1].heading, false);
  assert.equal(fragments[1].firstLine, true);
  for (const continuation of fragments.slice(2)) {
    assert.equal(continuation.firstLine, false);
  }
});

test('paged progress preserves offsets inside a paragraph and completion only follows the actual final page', async () => {
  const saves = [];
  const shared = { fontSize: 20, turnMode: ReaderMode.Horizontal, readerLayout: new ReaderLayout(),
    savePosition: async (...args) => saves.push(args), saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession, ParagraphSource } = load('features/reader/ReaderSession.ets',
    'ReaderSession, ParagraphSource',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource, ReaderSession });
  const vm = new ReaderViewModel();
  vm.book = { id: 'test', characterCount: 401 };
  vm.document = new TextDocument('字'.repeat(400));
  vm.updatePagedPosition(240, 0, false, 3, 4);
  vm.updatePosition(0, 0); // A late scroll callback from the old mode must not reset the offset.
  await vm.savePosition();
  assert.deepEqual(saves.at(-1), ['test', 240, false]);
  vm.updatePagedPosition(360, 0, true, 4, 4);
  await vm.savePosition();
  assert.deepEqual(saves.at(-1), ['test', 360, true]);
  vm.seek(100);
  vm.updatePosition(0, 0); // API 21 can deliver the old scroll position after a chapter jump.
  assert.equal(vm.readOffset, 100);
  await vm.savePosition();
  assert.deepEqual(saves.at(-1), ['test', 100, false]);
  await vm.setTurnMode(ReaderMode.Scroll);
  assert.equal(vm.initialIndex, 0);
  assert.equal(vm.readOffset, 100);
  vm.dispose();
});

test('scroll restoration is scoped to the current document and accepts user scrolling after arrival', async () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Horizontal, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 10 }, (_, index) => `第${index}段`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'scroll-race', characterCount: document.paragraphs.at(-1).offset + 6 };
  vm.document = document;
  const targetOffset = document.paragraphs[8].offset;
  vm.updatePagedPosition(targetOffset, 8, false, 3, 4);
  vm.seek(targetOffset);
  assert.equal(vm.pendingScrollTarget, -1, 'paged seeks must not retain a scroll target');

  await vm.setTurnMode(ReaderMode.Scroll);
  assert.equal(vm.pendingScrollTarget, 8);
  assert.equal(vm.pendingScrollDocumentRevision, vm.documentRevision);
  vm.updatePosition(2, 2);
  assert.equal(vm.paragraphIndex, 8, 'an old callback before the restored paragraph must not win');
  vm.updatePosition(7, 8);
  assert.equal(vm.pendingScrollTarget, -1, 'the target is present when the list end reaches it');
  await new Promise(resolve => setTimeout(resolve, 260));
  vm.updatePosition(2, 2);
  assert.equal(vm.paragraphIndex, 2, 'an upward user scroll after restoration must update progress');

  const shorter = new TextDocument('短章\n结尾');
  vm.document = shorter;
  vm.documentRevision++;
  vm.readOffset = shorter.paragraphs[1].offset;
  vm.paragraphIndex = 1;
  vm.prepareScrollRestore(1);
  vm.updatePosition(0, 0);
  assert.equal(vm.paragraphIndex, 1, 'a callback before the short-chapter ending is still stale');
  vm.documentRevision++;
  vm.updatePosition(0, 0, vm.documentRevision - 1);
  assert.equal(vm.paragraphIndex, 1, 'an old list callback must not update a replacement document');
  vm.dispose();
});

test('an old list callback cannot complete or reclaim a newer document scroll', () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Scroll, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const oldDocument = new TextDocument(Array.from({ length: 10 }, (_, index) => `旧${index}`).join('\n'));
  const newDocument = new TextDocument(Array.from({ length: 10 }, (_, index) => `新${index}`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'cross-document-callback', characterCount: newDocument.paragraphs.at(-1).offset + 3 };
  vm.document = oldDocument;
  vm.updatePosition(5, 8);
  const oldRevision = vm.documentRevision;
  vm.document = newDocument;
  vm.documentRevision++;
  vm.paragraphIndex = 8;
  vm.readOffset = newDocument.paragraphs[8].offset;
  vm.prepareScrollRestore(8);
  vm.updatePosition(5, 8, oldRevision);
  assert.equal(vm.pendingScrollTarget, 8, 'an old callback covering the same index must not complete restoration');
  assert.equal(vm.paragraphIndex, 8);
  vm.updatePosition(7, 8, vm.documentRevision);
  assert.equal(vm.completedScrollTarget, 8, 'the current list callback can complete restoration');
  vm.updatePosition(5, 8, oldRevision);
  assert.equal(vm.paragraphIndex, 7, 'an old callback after completion must not update a replacement document');
  vm.prepareScrollRestore(8);
  vm.suppressScrollUpdateUntil = Date.now() - 1;
  vm.updatePosition(5, 8, oldRevision);
  assert.equal(vm.paragraphIndex, 7, 'an expired old callback must not write replacement-document progress');
  vm.updatePosition(6, 6, vm.documentRevision);
  assert.equal(vm.paragraphIndex, 6, 'the current list can take over after an expired command');
  vm.dispose();
});

test('successive scroll restores do not accumulate suppression and trailing stale callbacks expire', async () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Horizontal, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 10 }, (_, index) => `第${index}段`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'successive-seek', characterCount: document.paragraphs.at(-1).offset + 6 };
  vm.document = document;
  await vm.setTurnMode(ReaderMode.Scroll);
  vm.prepareScrollRestore(2);
  assert.equal(vm.suppressScrollUpdateUntil - Date.now() <= 500, true);
  await new Promise(resolve => setTimeout(resolve, 10));
  vm.prepareScrollRestore(3);
  assert.equal(vm.suppressScrollUpdateUntil - Date.now() <= 500, true);
  await new Promise(resolve => setTimeout(resolve, 10));
  vm.readOffset = document.paragraphs[4].offset;
  vm.paragraphIndex = 4;
  vm.prepareScrollRestore(4);
  assert.equal(vm.suppressScrollUpdateUntil - Date.now() <= 500, true);
  vm.updatePosition(9, 9);
  assert.equal(vm.paragraphIndex, 4, 'the seek value remains authoritative through a passed-target callback');
  vm.updatePosition(3, 4);
  assert.equal(vm.completedScrollTarget, 4, 'a callback covering the target completes restoration');
  assert.equal(vm.paragraphIndex, 3, 'the target callback updates the visible start');
  await new Promise(resolve => setTimeout(resolve, 260));
  vm.updatePosition(2, 2);
  assert.equal(vm.paragraphIndex, 2, 'a user scroll after the trailing window expires updates progress');
  vm.dispose();
});

test('backward scroll restoration rejects successive stale callbacks without blocking touch', async () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Scroll, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 10 }, (_, index) => `第${index}段`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'backward-scroll-race', characterCount: document.paragraphs.at(-1).offset + 6 };
  vm.document = document;
  vm.updatePosition(9, 9);
  vm.readOffset = document.paragraphs[4].offset;
  vm.paragraphIndex = 4;
  vm.prepareScrollRestore(4);
  assert.equal(vm.pendingScrollDirection, -1);

  vm.updatePosition(9, 9);
  assert.equal(vm.pendingScrollTarget, 4, 'a callback entirely after the target must not complete restoration');
  assert.equal(vm.paragraphIndex, 4);
  vm.updatePosition(3, 4);
  assert.equal(vm.completedScrollTarget, 4);
  assert.equal(vm.paragraphIndex, 3);
  vm.updatePosition(9, 9);
  assert.equal(vm.paragraphIndex, 3, 'a late stale callback from before the jump must not win');
  vm.updatePosition(8, 9);
  assert.equal(vm.paragraphIndex, 3, 'a different stale callback from the same old layout must not win');
  vm.markScrollUserInteraction();
  vm.updatePosition(7, 7);
  assert.equal(vm.paragraphIndex, 7, 'explicit touch ownership lets a changed callback win');
  vm.updatePosition(9, 9);
  assert.equal(vm.paragraphIndex, 9, 'a later user scroll in either direction must win');
  await new Promise(resolve => setTimeout(resolve, 260));
  vm.updatePosition(5, 5);
  assert.equal(vm.paragraphIndex, 5, 'a continuous user scroll after restoration must update progress');
  vm.dispose();
});

test('an incomplete scroll command releases control when its deadline expires', () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Scroll, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 10 }, (_, index) => `第${index}段`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'incomplete-scroll-command', characterCount: document.paragraphs.at(-1).offset + 6 };
  vm.document = document;
  vm.updatePosition(8, 8);
  vm.prepareScrollRestore(3);
  vm.suppressScrollUpdateUntil = Date.now() - 1;
  vm.updatePosition(2, 2);
  assert.equal(vm.paragraphIndex, 2, 'a callback in the command direction after timeout is a user takeover');
  vm.dispose();
});

test('an expired scroll command rejects an old callback before user scrolling', () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Scroll, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 10 }, (_, index) => `第${index}段`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'expired-scroll-old-callback', characterCount: document.paragraphs.at(-1).offset + 6 };
  vm.document = document;
  vm.updatePosition(8, 8);
  vm.prepareScrollRestore(3);
  vm.suppressScrollUpdateUntil = Date.now() - 1;
  vm.updatePosition(8, 8);
  assert.equal(vm.paragraphIndex, 8, 'the old callback must not immediately reclaim an expired command');
  vm.updatePosition(8, 8);
  assert.equal(vm.paragraphIndex, 8, 'a repeated old callback stays rejected');
  vm.updatePosition(7, 8);
  assert.equal(vm.paragraphIndex, 8, 'a different old callback from the same layout stays rejected');
  vm.markScrollUserInteraction();
  vm.updatePosition(7, 7);
  assert.equal(vm.paragraphIndex, 7, 'explicit touch ownership allows a changed opposite callback');
  vm.dispose();
});

test('explicit user touch releases scroll restoration guards immediately', () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Scroll, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; } };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 10 }, (_, index) => `第${index}段`).join('\n'));
  const vm = new ReaderViewModel();
  vm.book = { id: 'scroll-user-touch', characterCount: document.paragraphs.at(-1).offset + 6 };
  vm.document = document;
  vm.updatePosition(8, 8);
  vm.prepareScrollRestore(3);
  vm.markScrollUserInteraction();
  assert.equal(vm.pendingScrollTarget, -1);
  vm.updatePosition(8, 8);
  assert.equal(vm.paragraphIndex, 8, 'touch ownership allows the visible old callback to become progress');
  assert.equal(vm.pendingScrollTarget, -1, 'an expired command must release scroll ownership');
  vm.dispose();
});

test('every local seek revision drives the reader scroll command path', () => {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/features/reader/ReaderPage.ets'), 'utf8');
  assert.match(source, /@Monitor\('vm\.seekRevision'\)/);
  assert.match(source, /seekPositionChanged\(\): void[\s\S]*?scrollCommands\.jump/);
  const goToOffset = source.match(/private goToOffset\([\s\S]*?\n  \}/)?.[0] ?? '';
  assert.equal(goToOffset.includes('scrollToIndex'), false, 'direct scrolling must not bypass the command path');
});

test('both reader pages bind list revisions and cancel queued scrolling on touch', () => {
  const local = readFileSync(resolve(__dirname, '../entry/src/main/ets/features/reader/ReaderPage.ets'), 'utf8');
  const online = readFileSync(resolve(__dirname, '../entry/src/main/ets/features/reader/OnlineReaderPage.ets'), 'utf8');
  for (const source of [local, online]) {
    assert.match(source, /private scrollPositionHandler\(\)[\s\S]*?ReaderScrollCallback/);
    assert.match(source, /\.onScrollIndex\(this\.scrollPositionHandler\(\)\)/);
    assert.match(source, /TouchType\.Down\)\s*\{\s*this\.scrollCommands\.cancel\(\);\s*this\.vm\.markScrollUserInteraction\(\);/s);
  }
});

test('paged surface uses an explicit ArkTS direction union', () => {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/features/reader/ReaderPagedSurface.ets'), 'utf8');
  assert.doesNotMatch(source, /Math\.sign/);
  assert.match(source, /const direction: -1 \| 0 \| 1 = this\.delta < 0 \? -1 : this\.delta > 0 \? 1 : 0;/);
});

test('scroll callbacks retain the document revision of their list instance', () => {
  const calls = [];
  const callback = new ReaderScrollCallback((start, end, revision) => calls.push([start, end, revision]), 7);
  callback.update(3, 5);
  assert.deepEqual(calls, [[3, 5, 7]]);
});

test('a newer reader jump cancels delayed reflow scrolling', async () => {
  const commands = new ReaderScrollCommands();
  const actions = [];
  let target = { anchor: 2, documentRevision: 7, active: true };
  commands.schedule(2, 5, () => target, anchor => actions.push(anchor));
  commands.jump(8, () => {
    target = { anchor: 8, documentRevision: 7, active: true };
    return target;
  }, anchor => actions.push(anchor));
  await new Promise(resolve => setTimeout(resolve, 15));
  assert.deepEqual(actions, [8]);

  actions.length = 0;
  commands.schedule(2, 1, () => target, anchor => actions.push(anchor));
  target = { anchor: 5, documentRevision: 7, active: true };
  await new Promise(resolve => setTimeout(resolve, 10));
  assert.deepEqual(actions, [], 'the delayed callback must not overwrite a newer position');

  commands.schedule(2, 1, () => target, anchor => actions.push(anchor));
  target = { anchor: 2, documentRevision: 8, active: true };
  await new Promise(resolve => setTimeout(resolve, 10));
  assert.deepEqual(actions, [], 'the delayed callback must be bound to the current document');
});

test('seekPercentage keeps requested progress across non-scrollable tail callbacks until user touches', async () => {
  const shared = { fontSize: 20, turnMode: ReaderMode.Scroll, readerLayout: new ReaderLayout(),
    saveReaderMode: async mode => { shared.turnMode = mode; },
    savePosition: async () => {} };
  const { ReaderSession } = load('features/reader/ReaderSession.ets', 'ReaderSession',
    { ReaderMode, ReaderType, ReaderLayout, ReaderLayoutField, LibraryStore: { shared } });
  const { ReaderViewModel } = load('features/reader/ReaderViewModel.ets', 'ReaderViewModel',
    { ReaderMode, LibraryStore: { shared }, ParagraphSource: class {}, ReaderSession });
  const document = new TextDocument(Array.from({ length: 16 }, (_, index) => `第${index + 1}段正文内容。`).join('\n'));
  const totalChars = document.paragraphs.at(-1).offset + document.paragraphs.at(-1).text.length;
  const vm = new ReaderViewModel();
  vm.book = { id: 'short-book', characterCount: totalChars };
  vm.document = document;
  vm.loading = false;

  vm.seekPercentage(50);
  assert.equal(vm.percentage, 50);
  // Short-book or near-end scrollToIndex cannot push the target to row 0; onScrollIndex reports [0, 15].
  vm.updatePosition(0, 15);
  assert.equal(vm.percentage, 50, 'programmatic seek must not snap back to start or jump to 100%');
  await new Promise(resolve => setTimeout(resolve, 260));
  vm.updatePosition(0, 15);
  assert.equal(vm.percentage, 50, 'late layout callbacks after seek must not overwrite progress');

  vm.seekPercentage(100);
  assert.equal(vm.percentage, 100, 'seeking to 100% must display 100% immediately');

  // Once the user actually touches and scrolls the list, scroll callbacks resume tracking.
  vm.markScrollUserInteraction();
  vm.updatePosition(2, 10);
  assert.equal(vm.paragraphIndex, 2);
  assert.ok(vm.percentage < 50);
  vm.dispose();
});
