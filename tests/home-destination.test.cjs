const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/router/HomeDestination.ets'), 'utf8')
  .replace(/^export /gm, '');
const mod = new Function(
  stripTypeScriptTypes(source, { mode: 'transform' }) +
  '\nreturn { DEFAULT_HOME_DESTINATION_ORDER, parseHomeDestinationId, isPageDestination, normalizeHomeNavigationOrder, ensureSearchAfterFirstVisiblePage };'
)();

test('default order matches Flutter HomeNavigationDestination and maps legacy discover id', () => {
  assert.deepEqual(mod.DEFAULT_HOME_DESTINATION_ORDER, ['home', 'library', 'bookSources', 'settings', 'search']);
  assert.equal(mod.parseHomeDestinationId('discover'), 'bookSources');
  assert.equal(mod.parseHomeDestinationId('unknown'), undefined);
  assert.equal(mod.isPageDestination('search'), false);
  assert.equal(mod.isPageDestination('home'), true);
});

test('normalizeHomeNavigationOrder deduplicates, fills missing defaults, and keeps search off slot 0', () => {
  assert.deepEqual(
    mod.normalizeHomeNavigationOrder(['search', 'library', 'library', 'bogus']),
    ['library', 'search', 'home', 'bookSources', 'settings']
  );
  assert.deepEqual(
    mod.normalizeHomeNavigationOrder(undefined),
    ['home', 'library', 'bookSources', 'settings', 'search']
  );
});

test('ensureSearchAfterFirstVisiblePage moves search behind first visible page when leading pages are hidden', () => {
  const order = ['home', 'search', 'library', 'bookSources', 'settings'];
  const hidden = new Set(['home']);
  assert.deepEqual(
    mod.ensureSearchAfterFirstVisiblePage(order, hidden, true),
    ['home', 'library', 'search', 'bookSources', 'settings']
  );

  const allHiddenExceptSettings = new Set(['home', 'library']);
  assert.deepEqual(
    mod.ensureSearchAfterFirstVisiblePage(order, allHiddenExceptSettings, false),
    ['home', 'library', 'bookSources', 'settings', 'search']
  );
});
