const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const { resolve } = require('node:path');
function load(file, names, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@(Concurrent|ObservedV2)\r?\n/gm, '').replace(/@Trace /g, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source) + `\nreturn {${names}};`)(...Object.values(dependencies));
}
const util = { TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } } };
const { TextDocument } = load('core/library/TextDocument.ets', 'TextDocument', { util });
test('plain snapshot restores methods without rebuilding paragraph or chapter arrays', () => {
  const indexed = new TextDocument('前言\n正文😀\n\n第一章 春日\n' + '字'.repeat(850));
  const snapshot = structuredClone(indexed.snapshot());
  const restored = TextDocument.restore(snapshot);
  assert.equal(restored.paragraphs, snapshot.paragraphs);
  assert.equal(restored.chapters, snapshot.chapters);
  assert.equal(restored.paragraphAt(restored.paragraphs[2].offset), 2);
  assert.deepEqual(restored.paragraphs, indexed.paragraphs.map(p => ({ ...p })));
});
test('online worker preserves exact first-title removal and sparse character offsets', () => {
  const original = '  第一章 春日  \n\n  内容😀\n尾声';
  const document = TextDocument.restore(TextDocument.onlineSnapshot(original, '第一章 春日'));
  assert.equal(document.paragraphs[0].offset, 1);
  assert.equal(document.paragraphs[0].text, '  内容😀');
  assert.equal(TextDocument.restore(TextDocument.onlineSnapshot('第一章 春日', '第一章 春日')).paragraphs[0].text, '第一章 春日');
});
test('download preparation preserves online-to-local CRLF, trimming and end clamping', () => {
  const original = '\n\t第一章 春日\r\n\n  内容😀\r\n结尾\n\n';
  const prepared = TextDocument.downloadSnapshot(original, '第一章 春日', 0, 99999);
  assert.equal(new TextDecoder().decode(prepared.bytes), '第一章 春日\n内容😀\r\n结尾\n\n\n\n');
  const full = new TextDocument(new TextDecoder().decode(prepared.bytes).replace(/\r\n?/g, '\n'));
  const last = full.paragraphs.at(-1);
  assert.equal(prepared.savedOffset, last.offset + last.text.length - 1);
  assert.equal(prepared.characterCount, new TextDecoder().decode(prepared.bytes).replace(/\r\n?/g, '\n').length);
});

test('production worker facade receives plain snapshots and propagates dispatch rejection', async () => {
  let calls = 0;
  const { ReadingWorker } = load('core/library/ReadingWorker.ets', 'ReadingWorker', {
    TextDocument,
    taskpool: { execute: async (fn, ...args) => { calls++; return structuredClone(await fn(...args)); } }
  });
  const document = await ReadingWorker.online('第一章\n正文', '第一章');
  assert.equal(calls, 1);
  assert.equal(document.paragraphAt(0), 0);
  assert.equal(Object.getPrototypeOf(document.paragraphs[0]), Object.prototype);
  const failed = load('core/library/ReadingWorker.ets', 'ReadingWorker', {
    TextDocument,
    taskpool: { execute: async () => { throw Error('worker dispatch failed'); } }
  }).ReadingWorker;
  await assert.rejects(failed.online('正文', ''), /worker dispatch failed/);
  await assert.rejects(failed.inspectFile('/private/fixture'), /worker dispatch failed/);
  await assert.rejects(failed.openFile('/private/fixture'), /worker dispatch failed/);
  await assert.rejects(failed.download('正文', '第一章', 0, 0), /worker dispatch failed/);
});

test('online reader discards a worker result that arrives after disposal', async () => {
  let finish;
  const { OnlineReaderViewModel } = load('features/reader/OnlineReaderViewModel.ets', 'OnlineReaderViewModel', {
    ReaderSession: class { dispose() {} clearScrollRestore() {} prepareScrollRestore() {} },
    ParagraphSource: class {},
    SourceApi: class { cancel() {} async content() { return '第一章\n正文'; } },
    ReadingWorker: { online: () => new Promise(resolve => { finish = resolve; }) }
  });
  const vm = new OnlineReaderViewModel();
  vm.chapters = [{ title: '第一章' }];
  const pending = vm.loadChapterContent({}, 0, 0);
  await Promise.resolve();
  assert.equal(typeof finish, 'function');
  vm.dispose();
  finish(new TextDocument('迟到正文'));
  await pending;
  assert.equal(vm.document, undefined);
});
