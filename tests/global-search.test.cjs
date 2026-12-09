const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

const src = readFileSync(
  resolve(__dirname, '../entry/src/main/ets/features/discover/search/GlobalSearchLogic.ets'),
  'utf8'
).replace(/^export /gm, '');
const mod = new Function(
  stripTypeScriptTypes(src, { mode: 'transform' }) +
  '\nreturn { matchesSearchText, matchingBookIndices, matchingSelectionIndices, recentBookIndices };'
)();

test('matchesSearchText distinguishes fuzzy and exact matching across title and author', () => {
  assert.equal(mod.matchesSearchText('狂人日记', '鲁迅', '狂人', false), true);
  assert.equal(mod.matchesSearchText('狂人日记', '鲁迅', '狂人', true), false);
  assert.equal(mod.matchesSearchText('狂人日记', '鲁迅', '狂人日记', true), true);
  assert.equal(mod.matchesSearchText('狂人日记', '鲁迅', '鲁迅', true), true);
  assert.equal(mod.matchesSearchText('狂人日记', '鲁迅', '   ', false), false);
});

test('matchingBookIndices and matchingSelectionIndices return matching indices cleanly', () => {
  const books = [
    { id: '1', title: '三体', author: '刘慈欣', lastReadAt: 10 },
    { id: '2', title: '三体II·黑暗森林', author: '刘慈欣', lastReadAt: 30 },
    { id: '3', title: '呐喊', author: '鲁迅', lastReadAt: 20 }
  ];
  assert.deepEqual(mod.matchingBookIndices(books, '三体', false), [0, 1]);
  assert.deepEqual(mod.matchingBookIndices(books, '三体', true), [0]);
  assert.deepEqual(mod.recentBookIndices(books, 2), [1, 2]);

  const selections = [
    { key: 'a', title: '三体', author: '刘慈欣' },
    { key: 'b', title: '三体外传', author: '其他' }
  ];
  assert.deepEqual(mod.matchingSelectionIndices(selections, '三体', false), [0, 1]);
  assert.deepEqual(mod.matchingSelectionIndices(selections, '三体', true), [0]);
});
