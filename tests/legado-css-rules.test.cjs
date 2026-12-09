const { test } = require('node:test');
const assert = require('node:assert/strict');
// vm contexts have their own Object/Array prototypes; compare by value, not identity.
const deepEqual = (actual, expected) => assert.deepEqual(JSON.parse(JSON.stringify(actual)), expected);
const vm = require('node:vm');
const fs = require('node:fs');
const { resolve } = require('node:path');

// CSS selector grammar is verified without a browser: parsing and index semantics are
// pure functions. Real DOM behaviour is covered by legado-runtime.test.cjs (headless
// Chrome) and by scripts/compatibility-dom-scan.cjs against the corpus.
const css = (() => {
  const context = vm.createContext({});
  vm.runInContext(fs.readFileSync(resolve(__dirname,
    '../entry/src/main/resources/rawfile/engine/legado-css.js'), 'utf8'), context);
  return context.LegadoCss;
})();

test('legacy index keeps one match, ! excludes it, and negatives count from the end', () => {
  // Reader AnalyzeByJSoup.findIndexSet: '.' filters, '!' excludes.
  deepEqual(css.parseIndex('tag.a.0'), { selector: 'tag.a', indexes: [0], exclude: false });
  deepEqual(css.parseIndex('tag.a.-1'), { selector: 'tag.a', indexes: [-1], exclude: false });
  deepEqual(css.parseIndex('tr!0'), { selector: 'tr', indexes: [0], exclude: true });
  deepEqual(css.parseIndex('.list-group-item!0'), { selector: '.list-group-item', indexes: [0], exclude: true });
});

test('ranges and bracket forms follow AnalyzeByJSoup index semantics', () => {
  const range = css.parseIndex('tag.div.0:3');
  deepEqual(range.selector, 'tag.div');
  deepEqual(range.indexes, [[0, 3, 1]]);
  const bracket = css.parseIndex('tag.div[-1, 3]');
  deepEqual(bracket.selector, 'tag.div');
  deepEqual(bracket.indexes, [-1, 3]);
  const excluded = css.parseIndex('tag.div[!1,3]');
  assert.equal(excluded.exclude, true);
  const step = css.parseIndex('tag.div[0:6:2]');
  deepEqual(step.indexes, [[0, 6, 2]]);
});

test('applyIndexes keeps, excludes, slices and clamps like Reader', () => {
  const nodes = ['a', 'b', 'c', 'd', 'e'];
  deepEqual(css.applyIndexes(nodes, { indexes: [1], exclude: false }), ['b']);
  deepEqual(css.applyIndexes(nodes, { indexes: [-1], exclude: false }), ['e']);
  deepEqual(css.applyIndexes(nodes, { indexes: [0], exclude: true }), ['b', 'c', 'd', 'e']);
  deepEqual(css.applyIndexes(nodes, { indexes: [[1, 3, 1]], exclude: false }), ['b', 'c', 'd']);
  deepEqual(css.applyIndexes(nodes, { indexes: [[0, 4, 2]], exclude: false }), ['a', 'c', 'e']);
  // Same-side out-of-range ranges are invalid.
  deepEqual(css.applyIndexes(nodes, { indexes: [[9, 12, 1]], exclude: false }), []);
  // Out-of-range ends are clamped, matching Reader.
  deepEqual(css.applyIndexes(nodes, { indexes: [[3, 99, 1]], exclude: false }), ['d', 'e']);
  deepEqual(css.applyIndexes(nodes, { indexes: [], exclude: false }), nodes);
});

test('attribute names are never mistaken for indexes', () => {
  deepEqual(css.parseIndex('data-kind'), { selector: 'data-kind', indexes: [], exclude: false });
  deepEqual(css.parseIndex('[property=og:image]'), { selector: '[property=og:image]', indexes: [], exclude: false });
});

test('alternatives split only on top-level ||, not inside brackets or quotes', () => {
  deepEqual(css.alternatives('.list-item||tag.html'), ['.list-item', 'tag.html']);
  deepEqual(css.alternatives('a||b||c'), ['a', 'b', 'c']);
  deepEqual(css.alternatives('div[data-x="a||b"]'), ['div[data-x="a||b"]']);
  deepEqual(css.alternatives('a'), ['a']);
});

test('extraction is separated from selectors without eating legacy or tag tokens', () => {
  deepEqual(css.parseChain('class.author@text'), { tokens: ['class.author'], extraction: 'text' });
  deepEqual(css.parseChain('id.meta@data-kind'), { tokens: ['id.meta'], extraction: 'data-kind' });
  deepEqual(css.parseChain('tag.a.0@href'), { tokens: ['tag.a.0'], extraction: 'href' });
  deepEqual(css.parseChain('@css:.name@text'), { tokens: ['.name'], extraction: 'text' });
  // A bare tag is a selector, not an extraction.
  deepEqual(css.parseChain('class.slist@li'), { tokens: ['class.slist', 'li'], extraction: '' });
  deepEqual(css.parseChain('class.s2@a@text'), { tokens: ['class.s2', 'a'], extraction: 'text' });
  deepEqual(css.parseChain('tr!0'), { tokens: ['tr!0'], extraction: '' });
});

test('ownText/html/outerHtml are recognized as extraction names', () => {
  assert.equal(css.parseChain('div.item@ownText').extraction, 'ownText');
  assert.equal(css.parseChain('div.item@html').extraction, 'html');
  assert.equal(css.parseChain('div.item@outerHtml').extraction, 'outerHtml');
});
