const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/theme/ResponsiveLayout.ets'), 'utf8')
  .replace(/^export /gm, '');
const Layout = new Function(stripTypeScriptTypes(source, { mode: 'transform' }) + '\nreturn ResponsiveLayout;')();

test('phone windows retain three columns and touch-safe side margins', () => {
  for (const width of [320, 360, 390, 480, 599]) {
    assert.equal(Layout.shelfColumns(width), 3);
    assert.equal(Layout.inset(width, Layout.shelfMax), 16);
    assert.ok(Layout.tabsWidth(width) <= width - 32);
  }
});

test('large windows add columns while keeping covers readable and content bounded', () => {
  for (let width = 600; width <= 2560; width += 10) {
    const content = width - Layout.inset(width, Layout.shelfMax) * 2;
    const columns = Layout.shelfColumns(width);
    const cover = (content - Layout.shelfGap(width) * (columns - 1)) / columns;
    assert.ok(columns >= 4 && columns <= 8);
    assert.ok(cover >= 120 && cover < 192, `cover width at ${width}: ${cover}`);
    assert.ok(content <= Layout.shelfMax);
  }
  assert.ok(Layout.shelfColumns(1280) > Layout.shelfColumns(800));
});

test('content and floating navigation recenter when switching to split screen', () => {
  const windows = [1600, 800, 390, 1280];
  assert.deepEqual(windows.map(width => Layout.shelfColumns(width)), [7, 4, 3, 7]);
  for (const max of [Layout.discoverMax, Layout.statsMax, Layout.settingsMax]) {
    for (const width of windows) {
      const inset = Layout.inset(width, max);
      assert.ok(width - inset * 2 <= max);
      assert.ok(inset >= 16);
    }
  }
  assert.equal(Layout.tabsWidth(1280), 480);
  assert.equal(Layout.tabsWidth(390), 358);
});

test('scroll and paged readers use the same bounded text width', () => {
  for (const width of [320, 390, 600, 800, 1280, 1920]) {
    for (const margin of [0, 18, 40, 80]) {
      const scrollText = width - Layout.readerInset(width, margin) * 2;
      const pagedText = Layout.readerWidth(width, margin) - margin * 2;
      assert.equal(scrollText, pagedText);
      assert.ok(pagedText <= 720);
    }
  }
});

test('unmeasured windows use a finite phone layout until the first size callback', () => {
  for (const width of [0, -1, NaN, Infinity]) {
    assert.equal(Layout.shelfColumns(width), 3);
    assert.equal(Layout.tabsWidth(width), 328);
    assert.equal(Layout.readerWidth(width, 18), 360);
    assert.equal(Layout.inset(width, Layout.shelfMax), 16);
  }
});

test('bottom navigation indicator avoidance enforces at least 28vp when present and adapts non-floating tabs', () => {
  const envSource = readFileSync(resolve(__dirname, '../entry/src/main/ets/app/AppEnv.ets'), 'utf8')
    .replace(/^\s*@(?:ObservedV2|Trace)\s*/gm, '')
    .replace(/^export /gm, '');
  const AppEnv = new Function(stripTypeScriptTypes(envSource, { mode: 'transform' }) + '\nreturn AppEnv;')();
  AppEnv.bottomAvoidVp = 0;
  assert.equal(AppEnv.safeBottomVp, 0);
  AppEnv.bottomAvoidVp = 20;
  assert.equal(AppEnv.safeBottomVp, 28);
  AppEnv.bottomAvoidVp = 34;
  assert.equal(AppEnv.safeBottomVp, 34);

  const glassModifiers = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/theme/GlassModifiers.ets'), 'utf8');
  assert.match(glassModifiers, /barHeight\(Size\.tabBar \+ safeBottom\)/);
  const shellTabsSource = readFileSync(resolve(__dirname, '../entry/src/main/ets/pages/shell/ShellTabs.ets'), 'utf8');
  assert.match(shellTabsSource, /!NativeUI\.usesFloatingTabs\(\) && AppEnv\.safeBottomVp > 0/);
  assert.match(shellTabsSource, /style\.padding\(\{ top: Spacing\.xs, bottom: AppEnv\.safeBottomVp \}\)/);
});

test('isWideLayout activates only for wide landscape windows', () => {
  assert.equal(Layout.isWideLayout(1280, 800), true);
  assert.equal(Layout.isWideLayout(600, 500), true);
  assert.equal(Layout.isWideLayout(600, 900), false);
  assert.equal(Layout.isWideLayout(390, 844), false);
  assert.equal(Layout.isWideLayout(0, 0), false);
  assert.equal(Layout.isWideLayout(800, 0), false);
});
