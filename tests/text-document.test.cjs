const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const { resolve } = require('node:path');

// Execute the production indexing/model logic. Native decoding and storage are checked on the emulator.
function loadClass(file, name) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/library', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '');
  return new Function(stripTypeScriptTypes(source) + `\nreturn ${name};`)();
}
const TextDocument = loadClass('TextDocument.ets', 'TextDocument');
const BookItem = loadClass('BookItem.ets', 'BookItem');

test('Chinese and English chapter indexes point to the actual heading paragraphs', () => {
  const doc = new TextDocument('前言\n开卷。\n\n第一章 春日\n在路上。\nChapter 2 Home\n回家。');
  assert.deepEqual(doc.chapters.map(c => [c.title, c.paragraphIndex]), [
    ['前言', 0], ['第一章 春日', 2], ['Chapter 2 Home', 4]
  ]);
  assert.deepEqual(doc.paragraphs.map(p => p.heading), [true, false, true, false, true, false]);
});
test('blank lines retain source offsets for bookmarks', () => {
  const text = '第一段\n\n  第二段\n\n第三段';
  const doc = new TextDocument(text);
  assert.equal(doc.paragraphs[1].offset, text.indexOf('  第二段'));
  assert.equal(doc.paragraphAt(text.indexOf('第二段') + 1), 1);
});
test('large unbroken lines are bounded and never split an emoji surrogate pair', () => {
  const text = '字'.repeat(399) + '😀' + '文'.repeat(850);
  const doc = new TextDocument(text);
  assert.equal(doc.paragraphs.map(p => p.text).join(''), text);
  for (const p of doc.paragraphs) {
    assert.ok(p.text.length <= 400);
    assert.ok(!/[\uD800-\uDBFF]$/.test(p.text));
    assert.ok(!/^[\uDC00-\uDFFF]/.test(p.text));
  }
});
test('bookmark lookup handles the beginning, exact boundaries, and end of the book', () => {
  const doc = new TextDocument('一段\n第二段\n第三段');
  assert.equal(doc.paragraphAt(-1), 0);
  assert.equal(doc.paragraphAt(3), 1);
  assert.equal(doc.paragraphAt(9999), 2);
});
test('a document without headings exposes one useful default chapter', () => {
  const doc = new TextDocument('读书。\n写字。');
  assert.deepEqual(doc.chapters.map(c => [c.title, c.paragraphIndex]), [['正文', 0]]);
});
test('progress is clamped and completion can be cleared by reopening an earlier position', () => {
  const book = new BookItem('书', '本地导入', 0, '#000', '#111', 'id', 'id.txt', 'utf-8', 100);
  assert.equal(book.withPosition(-10, false).progress, 0);
  assert.equal(book.withPosition(1000, false).readOffset, 100);
  assert.equal(book.withPosition(50, true).progress, 1);
  assert.equal(book.withPosition(50, true).withPosition(10, false).progress, 0.1);
});

test('large unchaptered TXT documents partition into paragraph-aligned virtual sections', () => {
  const para = '这是一段没有章节标题的长篇正文内容。'.repeat(20);
  const lines = Array.from({ length: 100 }, () => para).join('\n');
  assert.ok(lines.length > 24000);
  const doc = new TextDocument(lines);
  assert.ok(doc.chapters.length >= 2);
  assert.equal(doc.chapters[0].title, '正文 1');
  assert.equal(doc.chapters[0].paragraphIndex, 0);
  assert.equal(doc.chapters[1].title, '正文 2');
  assert.ok(doc.chapters[1].paragraphIndex > 0);
});
