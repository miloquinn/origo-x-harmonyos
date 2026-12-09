const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');

const root = resolve(__dirname, '..');
const ets = rel => readFileSync(resolve(root, 'entry/src/main/ets', rel), 'utf8');

test('RouteDispatcher uses mutually exclusive if/else-if branches instead of unconditional builders', () => {
  const dispatcher = ets('pages/shell/routes/RouteDispatcher.ets');
  assert.match(dispatcher, /if\s*\(isReaderRoute\(name\)\)\s*\{[\s\S]*\}\s*else if\s*\(isLibraryRoute\(name\)\)\s*\{/);
  assert.match(dispatcher, /else if\s*\(isSourceRoute\(name\)\)\s*\{/);
  assert.match(dispatcher, /else if\s*\(isHelpRoute\(name\)\)\s*\{/);
  assert.match(dispatcher, /isLibraryRoute[\s\S]*RouteName\.stats/);
  assert.match(dispatcher, /isSourceRoute[\s\S]*RouteName\.globalSearch/);
});

test('every RouteName constant is handled by exactly one route module', () => {
  const router = ets('core/router/AppRouter.ets');
  const routeNames = [...router.matchAll(/static readonly (\w+):\s*string\s*=/g)].map(m => m[1]);
  assert.ok(routeNames.length >= 20);
  assert.ok(routeNames.includes('stats'));
  assert.ok(routeNames.includes('globalSearch'));

  const routeFiles = [
    'pages/shell/routes/ReaderRoutes.ets',
    'pages/shell/routes/LibraryRoutes.ets',
    'pages/shell/routes/SourceRoutes.ets',
    'pages/shell/routes/SettingsRoutes.ets',
    'pages/shell/routes/HelpRoutes.ets'
  ].map(f => ({ file: f, text: ets(f) }));

  for (const name of routeNames) {
    const handlers = routeFiles.filter(rf => new RegExp(`RouteName\\.${name}\\b`).test(rf.text));
    assert.equal(handlers.length, 1, `RouteName.${name} handled in ${handlers.map(h => h.file).join(', ')}`);
  }
});
