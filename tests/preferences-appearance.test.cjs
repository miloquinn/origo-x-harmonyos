const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function load(file, exports) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace /g, '').replace(/^\s*@Computed\r?\n/gm, '');
  return new Function(stripTypeScriptTypes(source, { mode: 'transform' })
    + `\nreturn { ${exports} };`)();
}

const {
  defaultAppPreferences, restoreAppPreferences, serializeAppPreferences,
  clampGlassOpacity, clampUiFontScale, clampShelfColumns,
  normalizeLoadingStyle, normalizeGlassStyle, normalizeShelfLayout,
  loadingAnimationLabel, glassStyleLabel, shelfLayoutLabel,
  GLASS_OPACITY_MIN, GLASS_OPACITY_MAX, UI_FONT_SCALE_MIN, UI_FONT_SCALE_MAX
} = load('core/theme/AppearanceStore.ets',
  'defaultAppPreferences, restoreAppPreferences, serializeAppPreferences, '
  + 'clampGlassOpacity, clampUiFontScale, clampShelfColumns, '
  + 'normalizeLoadingStyle, normalizeGlassStyle, normalizeShelfLayout, '
  + 'loadingAnimationLabel, glassStyleLabel, shelfLayoutLabel, '
  + 'GLASS_OPACITY_MIN, GLASS_OPACITY_MAX, UI_FONT_SCALE_MIN, UI_FONT_SCALE_MAX');

test('新增偏好字段具有安全默认值', () => {
  const defaults = defaultAppPreferences();
  assert.equal(defaults.loadingAnimationStyle, 'ring');
  assert.equal(defaults.liquidGlassEnabled, true);
  assert.equal(defaults.progressiveBlurEnabled, true);
  assert.equal(defaults.glassStyle, 'regular');
  assert.equal(defaults.glassOpacity, 0.72);
  assert.equal(defaults.uiFontScale, 1);
  assert.equal(defaults.epubFontFamily, '');
  assert.equal(defaults.shelfLayoutMode, 'grid');
  assert.equal(defaults.shelfColumns, 3);
  assert.equal(defaults.floatingNavEnabled, true);
  assert.equal(defaults.keepScreenOn, false);
  assert.equal(defaults.volumeKeyTurnPage, true);
  assert.equal(defaults.hapticFeedbackEnabled, true);
  assert.equal(defaults.autoRestoreLastBook, true);
  assert.equal(defaults.powerSavingMode, false);
  assert.equal(defaults.reduceAnimations, false);
});

test('玻璃不透明度钳制在 0.4–1.0', () => {
  assert.equal(clampGlassOpacity(0.1), GLASS_OPACITY_MIN);
  assert.equal(clampGlassOpacity(2), GLASS_OPACITY_MAX);
  assert.equal(clampGlassOpacity(0.555), 0.56);
  assert.equal(clampGlassOpacity(NaN), 0.72);
  assert.equal(clampGlassOpacity(Infinity), 0.72);
});

test('界面字体缩放钳制在 0.85–1.25', () => {
  assert.equal(clampUiFontScale(0.5), UI_FONT_SCALE_MIN);
  assert.equal(clampUiFontScale(2), UI_FONT_SCALE_MAX);
  assert.equal(clampUiFontScale(1.07), 1.07);
  assert.equal(clampUiFontScale(Number.NaN), 1);
});

test('网格列数只允许 2/3/4 并取整', () => {
  assert.equal(clampShelfColumns(1), 2);
  assert.equal(clampShelfColumns(2), 2);
  assert.equal(clampShelfColumns(3.4), 3);
  assert.equal(clampShelfColumns(5), 4);
  assert.equal(clampShelfColumns(Number.NaN), 3);
});

test('未知枚举值回落到默认样式', () => {
  assert.equal(normalizeLoadingStyle('spin'), 'ring');
  assert.equal(normalizeLoadingStyle('dots'), 'dots');
  assert.equal(normalizeGlassStyle('frosted'), 'regular');
  assert.equal(normalizeGlassStyle('thick'), 'thick');
  assert.equal(normalizeShelfLayout('columns'), 'grid');
  assert.equal(normalizeShelfLayout('list'), 'list');
});

test('旧版本缺少字段的数据按默认值补齐', () => {
  const defaults = defaultAppPreferences();
  const restored = restoreAppPreferences(JSON.stringify({ glassOpacity: 0.5, shelfLayoutMode: 'list' }));
  assert.equal(restored.glassOpacity, 0.5);
  assert.equal(restored.shelfLayoutMode, 'list');
  assert.equal(restored.loadingAnimationStyle, defaults.loadingAnimationStyle);
  assert.equal(restored.shelfColumns, defaults.shelfColumns);
  assert.equal(restored.powerSavingMode, defaults.powerSavingMode);
  assert.equal(restored.version, 1);
});

test('越界或错误类型的历史值读取时被修正', () => {
  const restored = restoreAppPreferences(JSON.stringify({
    version: 1, glassOpacity: 9, uiFontScale: 0.1, shelfColumns: 9,
    glassStyle: 'frosted', loadingAnimationStyle: 'spin',
    keepScreenOn: 'yes', epubFontFamily: 42
  }));
  assert.equal(restored.glassOpacity, GLASS_OPACITY_MAX);
  assert.equal(restored.uiFontScale, UI_FONT_SCALE_MIN);
  assert.equal(restored.shelfColumns, 4);
  assert.equal(restored.glassStyle, 'regular');
  assert.equal(restored.loadingAnimationStyle, 'ring');
  assert.equal(restored.keepScreenOn, false);
  assert.equal(restored.epubFontFamily, '');
});

test('序列化往返保持全部字段', () => {
  const state = {
    ...defaultAppPreferences(),
    loadingAnimationStyle: 'pulse',
    liquidGlassEnabled: false,
    glassStyle: 'thick',
    glassOpacity: 0.55,
    uiFontScale: 1.2,
    epubFontFamily: 'Source Han Serif',
    shelfLayoutMode: 'list',
    shelfColumns: 2,
    floatingNavEnabled: false,
    keepScreenOn: true,
    reduceAnimations: true
  };
  assert.deepEqual(restoreAppPreferences(serializeAppPreferences(state)), state);
});

test('序列化结果包含新增字段，便于后续迁移', () => {
  const parsed = JSON.parse(serializeAppPreferences(defaultAppPreferences()));
  for (const key of ['loadingAnimationStyle', 'liquidGlassEnabled', 'progressiveBlurEnabled', 'glassStyle',
    'glassOpacity', 'uiFontScale', 'epubFontFamily', 'shelfLayoutMode', 'shelfColumns', 'floatingNavEnabled',
    'keepScreenOn', 'volumeKeyTurnPage', 'hapticFeedbackEnabled', 'autoRestoreLastBook',
    'powerSavingMode', 'reduceAnimations']) {
    assert.ok(Object.prototype.hasOwnProperty.call(parsed, key), `${key} missing`);
  }
});

test('损坏或过大的数据抛出异常，由调用方回落到默认值', () => {
  assert.throws(() => restoreAppPreferences('{not json'));
  assert.throws(() => restoreAppPreferences('null'));
  assert.throws(() => restoreAppPreferences(''));
  assert.throws(() => restoreAppPreferences('x'.repeat(65537)));
});

test('展示标签覆盖全部样式', () => {
  assert.equal(loadingAnimationLabel('ring'), '圆环');
  assert.equal(loadingAnimationLabel('dots'), '点阵');
  assert.equal(loadingAnimationLabel('pulse'), '呼吸');
  assert.equal(loadingAnimationLabel('minimal'), '极简');
  assert.equal(glassStyleLabel('thin'), '纤细');
  assert.equal(glassStyleLabel('regular'), '标准');
  assert.equal(glassStyleLabel('thick'), '厚实');
  assert.equal(shelfLayoutLabel('grid'), '网格');
  assert.equal(shelfLayoutLabel('list'), '列表');
});
