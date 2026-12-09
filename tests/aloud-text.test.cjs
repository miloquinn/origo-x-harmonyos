const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function load(file, names) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export \{.*\} from .*;\r?\n/gm, '')
    .replace(/^export /gm, '');
  return new Function(stripTypeScriptTypes(source) + `\nreturn {${names.join(',')}};`)();
}

const { AloudText } = load('core/library/AloudText.ets', ['AloudText']);

test('sentence punctuation survives so the engine still pauses', () => {
  const speech = AloudText.from('他说，这不是真的。');
  assert.equal(speech.text, '他说，这不是真的。');
  assert.equal(speech.leadingOffset, 0);
  assert.equal(speech.empty, false);
});

test('typographic wrappers are silent instead of being read aloud', () => {
  // Without this the engine voices "左双引号" / "书名号" between sentences.
  const speech = AloudText.from('“狂人日记”《呐喊》【注释】');
  assert.equal(speech.text, '狂人日记 呐喊 注释');
});

test('decorative marks and bullets are removed', () => {
  const speech = AloudText.from('★第一章　◆开始');
  assert.equal(speech.text, '第一章 开始');
});

test('long dashes and ellipses become a pause, not a spelled-out symbol', () => {
  assert.equal(AloudText.from('等等……').text, '等等，');
  assert.equal(AloudText.from('一年——两年').text, '一年，两年');
  assert.equal(AloudText.from('好...吧').text, '好，吧');
});

test('apostrophes inside English words are kept', () => {
  // The Flutter reader keeps word-internal apostrophes; only quotes become spaces.
  assert.equal(AloudText.from("don't stop").text, "don't stop");
});

test('leading whitespace is trimmed and reported so offsets stay correct', () => {
  const speech = AloudText.from('　　第一段');
  assert.equal(speech.text, '第一段');
  assert.equal(speech.leadingOffset, 2);
});

test('punctuation-only paragraphs are reported empty and never spoken', () => {
  assert.equal(AloudText.from('——').empty, true);
  assert.equal(AloudText.from('……').empty, true);
  assert.equal(AloudText.from('　　').empty, true);
  assert.equal(AloudText.from('').empty, true);
});

test('numbers and Latin text count as readable content', () => {
  assert.equal(AloudText.from('2026').empty, false);
  assert.equal(AloudText.from('Chapter 1').empty, false);
  assert.equal(AloudText.from('１２３').empty, false);
});

test('whitespace runs collapse but words stay separated', () => {
  assert.equal(AloudText.from('a    b　　 c').text, 'a b c');
});
