const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const { createHash } = require('node:crypto');

function load(file, exports, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace /g, '').replace(/^\s*@Computed\r?\n/gm, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source, { mode: 'transform' })
    + `\nreturn { ${exports} };`)(...Object.values(dependencies));
}
const { ReaderThemes, ReaderPalette } = load('core/theme/ReaderThemes.ets', 'ReaderThemes, ReaderPalette');
const { ReaderCustomTheme, ThemeColor } = load('core/theme/ReaderCustomTheme.ets', 'ReaderCustomTheme, ThemeColor', { ReaderPalette });
const { FontCatalog, FontDomain, FontOption } = load('core/fonts/FontCatalog.ets', 'FontCatalog, FontDomain, FontOption');
const { FontValidation } = load('core/fonts/FontValidation.ets', 'FontValidation');
const ColorMode = { COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1, COLOR_MODE_NOT_SET: -1 };

function fixture() {
  const tags = ['cmap', 'head', 'hhea', 'hmtx', 'maxp', 'name', 'glyf'];
  const buffer = new ArrayBuffer(12 + tags.length * 16 + tags.length * 4);
  const view = new DataView(buffer);
  view.setUint32(0, 0x00010000); view.setUint16(4, tags.length);
  tags.forEach((tag, i) => {
    const at = 12 + i * 16;
    view.setUint32(at, Buffer.from(tag).readUInt32BE());
    view.setUint32(at + 8, 12 + tags.length * 16 + i * 4); view.setUint32(at + 12, 4);
  });
  return buffer;
}

function environment(seed = {}) {
  const values = new Map(Object.entries(seed)), files = new Map(), appliedModes = [], appliedFonts = [], registered = [];
  const prefs = { get: async (key, fallback) => values.has(key) ? values.get(key) : fallback,
    put: async (key, value) => values.set(key, value), flush: async () => {} };
  const application = { setColorMode: mode => appliedModes.push(mode), setFont: family => appliedFonts.push(family) };
  const context = { filesDir: '/private', cacheDir: '/cache', config: { colorMode: ColorMode.COLOR_MODE_LIGHT },
    getApplicationContext: () => application };
  const fs = { OpenMode: { READ_ONLY: 0, CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 }, accessSync: path => files.has(path), mkdir: async () => {},
    open: async (path, mode) => {
      if (mode & 1) files.set(path, new ArrayBuffer(0));
      if (!files.has(path)) throw Error('missing'); return { fd: path };
    },
    stat: async path => ({ size: files.get(path).byteLength }), close: async () => {},
    read: async (path, target, { offset, length }) => {
      const count = Math.min(length, 29); // Exercise partial native reads.
      new Uint8Array(target).set(new Uint8Array(files.get(path), offset, count)); return count;
    }, write: async (path, data) => {
      const previous = files.get(path); const next = new Uint8Array(previous.byteLength + data.byteLength);
      next.set(new Uint8Array(previous)); next.set(new Uint8Array(data), previous.byteLength);
      files.set(path, next.buffer); return data.byteLength;
    }, fsync: async () => {}, copyFile: async (source, target) => files.set(target, files.get(source).slice(0)),
    unlink: async path => files.delete(path) };
  const hash = { hash: async path => createHash('sha256').update(Buffer.from(files.get(path))).digest('hex') };
  const downloadCalls = [];
  let downloadFailure = false;
  const request = { SESSION_SUCCESSFUL: 8, SESSION_FAILED: 16, downloadFile: async (_context, config) => {
    downloadCalls.push(config.url);
    if (!downloadFailure) files.set(config.filePath, fixture());
    return { on: () => {}, off: () => {}, delete: async () => {},
      getTaskInfo: async () => ({ status: downloadFailure ? 16 : 8 }) };
  } };
  const ui = { getFont: () => ({ registerFont: config => registered.push(config) }) };
  const preferences = { getPreferences: async () => prefs };
  const { AppearanceStore, AppColorMode } = load('core/theme/AppearanceStore.ets', 'AppearanceStore, AppColorMode',
    { preferences, ReaderThemes, ReaderCustomTheme, ConfigurationConstant: { ColorMode } });
  const { FontStore } = load('core/fonts/FontStore.ets', 'FontStore', { preferences, fs, hash, request, FontCatalog, FontOption,
    FontDomain, FontValidation, fileUri: { FileUri: class { constructor(uri) { this.name = uri.split('/').at(-1); } } } });
  return { values, files, prefs, context, ui, appliedModes, appliedFonts, registered, downloadCalls, AppColorMode,
    appearance: new AppearanceStore(), fonts: new FontStore(), failDownload: () => { downloadFailure = true; } };
}

test('reader presets match Flutter colors and the system reader follows device brightness', () => {
  assert.deepEqual(ReaderThemes.all(false).map(p => p.id),
    ['system', 'day', 'mist', 'green', 'rose', 'parchment', 'navy', 'night', 'pureBlack']);
  assert.equal(ReaderThemes.resolve('green', true).background, '#E9F1E5');
  assert.equal(ReaderThemes.resolve('system', true).background, '#000000');
  assert.equal(ReaderThemes.resolve('system', false).background, '#FFFFFF');
  assert.equal(ReaderThemes.resolve('missing', true).id, 'day');
});

test('app mode and reader theme survive reload and remain independent', async () => {
  const env = environment(); const { appearance, context, AppColorMode, values } = env;
  await appearance.initialize(context);
  await appearance.setAppMode(AppColorMode.Dark); await appearance.setReaderTheme('parchment');
  assert.equal(appearance.appDark, true); assert.equal(appearance.readerPalette.dark, false);
  assert.equal(appearance.systemDark, false);
  appearance.setReaderVisible(true); assert.equal(appearance.systemBarDark, false);
  appearance.setReaderVisible(false); assert.equal(appearance.systemBarDark, true);
  const restored = environment(Object.fromEntries(values)); await restored.appearance.initialize(context);
  assert.equal(restored.appearance.appMode, AppColorMode.Dark);
  assert.equal(restored.appearance.readerThemeId, 'parchment');
});

test('follow system can be restored after a forced app appearance and responds to configuration changes', async () => {
  const { appearance, context, AppColorMode, appliedModes } = environment();
  await appearance.initialize(context); await appearance.setAppMode(AppColorMode.Light);
  await appearance.setReaderTheme('system'); appearance.updateSystemMode(ColorMode.COLOR_MODE_DARK);
  assert.equal(appearance.appDark, false); assert.equal(appearance.readerPalette.dark, true);
  await appearance.setAppMode(AppColorMode.System);
  assert.equal(appliedModes.at(-1), -1); assert.equal(appearance.appDark, true);
});

test('rapid appearance changes persist the latest value and a failed write does not poison later writes', async () => {
  const { appearance, context, values, prefs, AppColorMode } = environment();
  await appearance.initialize(context);
  await Promise.all([appearance.setAppMode(AppColorMode.Dark), appearance.setAppMode(AppColorMode.Light),
    appearance.setReaderTheme('green'), appearance.setReaderTheme('navy')]);
  assert.equal(values.get('app_color_mode'), 'light'); assert.equal(values.get('reader_theme'), 'navy');
  prefs.flush = async () => { throw Error('disk full'); };
  await assert.rejects(appearance.setReaderTheme('rose'), /无法保存/);
  prefs.flush = async () => {};
  await appearance.setReaderTheme('day'); assert.equal(appearance.error, '');
});

function custom(name = '雨后', id = '') {
  return new ReaderCustomTheme(id, name, '#F3F5F7', '#27313A', '#E8EDF1', '#55758E');
}

test('a failed app appearance change restores its selection and does not affect reader themes', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  await env.appearance.setReaderTheme('navy');
  env.prefs.flush = async () => { throw Error('disk full'); };
  await assert.rejects(env.appearance.setAppMode(env.AppColorMode.Dark), /无法保存/);
  assert.equal(env.appearance.appMode, env.AppColorMode.System);
  assert.equal(env.values.get('app_color_mode'), 'system');
  assert.equal(env.appliedModes.at(-1), -1);
  assert.equal(env.appearance.readerThemeId, 'navy');
  env.prefs.flush = async () => {};
  await env.appearance.setAppMode(env.AppColorMode.Light);
  assert.equal(env.appearance.error, ''); assert.equal(env.appearance.appMode, env.AppColorMode.Light);
});

test('custom colors normalize, validate readable text and derive accessible controls', () => {
  assert.equal(ThemeColor.normalize('  f3f5f7 '), '#F3F5F7');
  assert.equal(ThemeColor.normalize('#fff'), undefined);
  assert.equal(ThemeColor.contrast('#FFFFFF', '#000000'), 21);
  assert.equal(ThemeColor.fromChannels(-5, 300, 127.8), '#00FF80');
  assert.throws(() => ReaderCustomTheme.validate(custom('   ')), /主题名称/);
  assert.throws(() => ReaderCustomTheme.validate(custom('a'.repeat(25))), /主题名称/);
  assert.throws(() => ReaderCustomTheme.validate(custom('不可\n换行')), /主题名称/);
  assert.throws(() => ReaderCustomTheme.validate(custom('雨后', 'day')), /主题信息无效/);
  assert.throws(() => ReaderCustomTheme.validate(new ReaderCustomTheme('', '低对比', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#FFFFFF')), /正文/);
  assert.throws(() => ReaderCustomTheme.validate(new ReaderCustomTheme('', '低对比', '#FFFFFF', '#202124', '#202124', '#3F63B8')), /控制栏/);
  const light = ReaderCustomTheme.validate(new ReaderCustomTheme('custom:test', ' 雨后 ', '#f3f5f7', '#27313a', '#e8edf1', '#FFFFFF')).palette();
  assert.equal(light.label, '雨后'); assert.equal(light.dark, false);
  assert.ok(ThemeColor.contrast(light.secondaryText, light.background) >= 4.5);
  assert.ok(ThemeColor.contrast(light.secondaryText, light.surface) >= 4.5);
  assert.ok(ThemeColor.contrast(light.text, light.controlFill) >= 4.5);
  assert.ok(ThemeColor.contrast(light.accent, light.surface) >= 3);
  assert.ok(ThemeColor.contrast(light.onAccent, light.accent) >= 4.5);
  const dark = new ReaderCustomTheme('custom:dark', '雨夜', '#15202B', '#DDE7F0', '#223443', '#85B7D6').palette();
  assert.equal(dark.dark, true); assert.equal(dark.theme().colors.backgroundPrimary, '#15202B');
});

test('custom themes create, edit, reorder and restore together with the selected theme', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  await env.appearance.setAppMode(env.AppColorMode.Dark);
  const first = await env.appearance.saveCustomTheme(custom('雨后'));
  const second = await env.appearance.saveCustomTheme(custom('清晨'));
  assert.notEqual(first, second); assert.equal(env.appearance.readerThemeId, second);
  await env.appearance.saveCustomTheme(new ReaderCustomTheme(first, '雨夜', '#15202B', '#DDE7F0', '#223443', '#85B7D6'));
  assert.equal(env.appearance.customThemes.length, 2); assert.equal(env.appearance.readerPalette.label, '雨夜');
  env.appearance.setReaderVisible(true); assert.equal(env.appearance.systemBarDark, true);
  await env.appearance.moveCustomTheme(first, 1);
  assert.deepEqual(env.appearance.customThemes.map(t => t.id), [second, first]);
  const restored = environment(Object.fromEntries(env.values)); await restored.appearance.initialize(restored.context);
  assert.equal(restored.appearance.readerThemeId, first); assert.equal(restored.appearance.readerPalette.background, '#15202B');
  assert.deepEqual(restored.appearance.customThemes.map(t => t.name), ['清晨', '雨夜']);
  assert.equal(restored.appearance.appMode, env.AppColorMode.Dark);
});

test('deleting the active custom theme restores daylight while deleting an inactive one preserves selection', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  const first = await env.appearance.saveCustomTheme(custom('雨后'));
  const second = await env.appearance.saveCustomTheme(custom('清晨'));
  await env.appearance.removeCustomTheme(first); assert.equal(env.appearance.readerThemeId, second);
  await env.appearance.removeCustomTheme(second); assert.equal(env.appearance.readerThemeId, 'day');
  assert.equal(env.appearance.customThemes.length, 0);
  const restored = environment(Object.fromEntries(env.values)); await restored.appearance.initialize(restored.context);
  assert.equal(restored.appearance.readerThemeId, 'day'); assert.equal(restored.appearance.customThemes.length, 0);
});

test('queued custom mutations retain every theme and preserve the final user selection', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  const ids = await Promise.all([env.appearance.saveCustomTheme(custom('一')), env.appearance.saveCustomTheme(custom('二')),
    env.appearance.saveCustomTheme(custom('三'))]);
  assert.equal(new Set(ids).size, 3); assert.equal(env.appearance.customThemes.length, 3);
  await Promise.all([env.appearance.moveCustomTheme(ids[0], 1), env.appearance.removeCustomTheme(ids[1]),
    env.appearance.setReaderTheme('navy')]);
  assert.deepEqual(env.appearance.customThemes.map(t => t.id), [ids[0], ids[2]]);
  assert.equal(env.appearance.readerThemeId, 'navy');
  const state = JSON.parse(env.values.get('reader_appearance_v2'));
  assert.equal(state.selectedId, 'navy'); assert.equal(state.themes.length, 2);
});

test('failed theme saves restore both visible state and the native preferences cache', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  const id = await env.appearance.saveCustomTheme(custom());
  const previous = env.values.get('reader_appearance_v2'); let notifications = 0;
  env.appearance.setBarListener(() => notifications++);
  env.prefs.flush = async () => { throw Error('disk full'); };
  await assert.rejects(env.appearance.saveCustomTheme(custom('修改', id)), /无法保存/);
  await assert.rejects(env.appearance.removeCustomTheme(id), /无法保存/);
  await assert.rejects(env.appearance.setReaderTheme('night'), /无法保存/);
  assert.equal(env.appearance.readerThemeId, id); assert.equal(env.appearance.readerPalette.label, '雨后');
  assert.equal(env.values.get('reader_appearance_v2'), previous); assert.equal(env.values.get('reader_theme'), id);
  assert.equal(notifications, 0);
  env.prefs.flush = async () => {};
  await env.appearance.setReaderTheme('green'); assert.equal(env.appearance.error, '');
  const restored = environment(Object.fromEntries(env.values)); await restored.appearance.initialize(restored.context);
  assert.equal(restored.appearance.readerThemeId, 'green'); assert.equal(restored.appearance.customThemes[0].name, '雨后');
});

test('partial preference writes cannot publish a theme or poison a later flush', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  await env.appearance.setReaderTheme('navy');
  const before = env.values.get('reader_appearance_v2'); const originalPut = env.prefs.put;
  let fail = true;
  env.prefs.put = async (key, value) => { if (key === 'reader_theme' && fail) { fail = false; throw Error('put failed'); } await originalPut(key, value); };
  await assert.rejects(env.appearance.saveCustomTheme(custom()), /无法保存/);
  assert.equal(env.appearance.customThemes.length, 0); assert.equal(env.values.get('reader_appearance_v2'), before);
  assert.equal(env.appearance.readerThemeId, 'navy');
  await env.appearance.saveCustomTheme(custom()); assert.equal(env.appearance.customThemes.length, 1);
});

test('corrupt and duplicate custom records restore only validated themes and resolve missing selections safely', async () => {
  const good = custom('雨后', 'custom:good');
  const env = environment({ reader_appearance_v2: JSON.stringify({ version: 1, selectedId: 'custom:missing',
    themes: [null, {}, good, good, { ...good, id: 'custom:bad', background: 'not-a-color' }] }) });
  await env.appearance.initialize(env.context);
  assert.equal(env.appearance.customThemes.length, 1); assert.equal(env.appearance.readerThemeId, 'day');
  assert.match(env.appearance.error, /部分自定义主题/);
  for (const raw of ['{bad', 'null', JSON.stringify({ version: 2, selectedId: 'custom:good', themes: [good] }), ' '.repeat(65537)]) {
    const damaged = environment({ reader_appearance_v2: raw, reader_theme: 'green' });
    await damaged.appearance.initialize(damaged.context);
    assert.equal(damaged.appearance.readerThemeId, 'green'); assert.equal(damaged.appearance.customThemes.length, 0);
  }
});

test('theme capacity permits edits and rejects stale editors without creating unintended copies', async () => {
  const env = environment(); await env.appearance.initialize(env.context);
  for (let i = 0; i < ReaderCustomTheme.maximum; i++) { await env.appearance.saveCustomTheme(custom(`主题${i}`)); }
  await assert.rejects(env.appearance.saveCustomTheme(custom('超出容量')), /最多保存/);
  const id = env.appearance.customThemes[0].id;
  await env.appearance.saveCustomTheme(custom('修改原主题', id)); assert.equal(env.appearance.customThemes.length, 24);
  await env.appearance.removeCustomTheme(id);
  await assert.rejects(env.appearance.saveCustomTheme(custom('旧编辑页', id)), /已被删除/);
  assert.equal(env.appearance.customThemes.length, 23);
});

test('font validator rejects unsupported, truncated, out of bounds and missing glyph data', () => {
  FontValidation.validate(fixture());
  assert.throws(() => FontValidation.validate(new ArrayBuffer(12)), /有效的 TTF/);
  const truncated = fixture().slice(0, 25); assert.throws(() => FontValidation.validate(truncated), /损坏/);
  const invalid = fixture(); new DataView(invalid).setUint32(20, 0xffffffff);
  assert.throws(() => FontValidation.validate(invalid), /损坏/);
  const noOutline = fixture(); new DataView(noOutline).setUint32(12 + 6 * 16, 0x41414141);
  assert.throws(() => FontValidation.validate(noOutline), /不完整/);
});

test('app and reader fonts change independently, downloaded fonts register from private file URLs', async () => {
  const { fonts, context, ui, appliedFonts, registered, downloadCalls, values } = environment();
  await fonts.initialize(context); fonts.attachUI(ui);
  await fonts.select('source_han_serif', FontDomain.Reader);
  assert.equal(fonts.appFontId, 'system'); assert.equal(fonts.readerFontId, 'source_han_serif');
  const appFont = appliedFonts.at(-1);
  await fonts.select('jetbrains_mono', FontDomain.App);
  assert.notEqual(appliedFonts.at(-1), appFont); assert.equal(fonts.readerFontId, 'source_han_serif');
  assert.equal(values.get('app_font_id'), 'jetbrains_mono');
  assert.equal(values.get('reader_font_id'), 'source_han_serif');
  assert.ok(registered.every(font => font.familySrc.startsWith('file:///private/')));
  await fonts.select('source_han_serif', FontDomain.App);
  assert.equal(downloadCalls.length, 2, 'cached font must not be downloaded twice');
});

test('cached fonts verify and register after restart without accessing the network', async () => {
  const env = environment(); await env.fonts.initialize(env.context); env.fonts.attachUI(env.ui);
  await env.fonts.select('source_han_serif', FontDomain.Reader);
  const restored = environment(Object.fromEntries(env.values));
  env.files.forEach((value, key) => restored.files.set(key, value));
  await restored.fonts.initialize(restored.context); restored.fonts.attachUI(restored.ui);
  assert.equal(restored.fonts.readerFontId, 'source_han_serif');
  assert.equal(restored.registered.length, 1); assert.equal(restored.downloadCalls.length, 0);
});

test('missing or tampered cache files and unknown font IDs restore the system font safely', async () => {
  const env = environment(); await env.fonts.initialize(env.context); env.fonts.attachUI(env.ui);
  await env.fonts.select('source_han_serif', FontDomain.Reader);
  for (const tampered of [false, true]) {
    const restored = environment({ ...Object.fromEntries(env.values), app_font_id: 'unknown' });
    if (tampered) {
      env.files.forEach((value, key) => {
        const bytes = value.slice(0); new Uint8Array(bytes)[bytes.byteLength - 1] ^= 1; restored.files.set(key, bytes);
      });
    }
    await restored.fonts.initialize(restored.context);
    assert.equal(restored.fonts.readerFontId, 'system'); assert.equal(restored.fonts.appFontId, 'system');
  }
});

test('failed downloads leave both selected fonts intact and expose a retryable error', async () => {
  const env = environment(); await env.fonts.initialize(env.context); env.fonts.attachUI(env.ui);
  env.failDownload();
  await assert.rejects(env.fonts.select('source_han_serif', FontDomain.Reader), /下载失败/);
  assert.equal(env.fonts.readerFontId, 'system'); assert.equal(env.fonts.appFontId, 'system');
  assert.equal(env.fonts.busyId, ''); assert.equal(env.fonts.available('source_han_serif'), false);
});

test('Newsreader downloads its Chinese serif fallback before selecting and keeps the same family chain', async () => {
  const env = environment(); await env.fonts.initialize(env.context); env.fonts.attachUI(env.ui);
  await env.fonts.select('newsreader', FontDomain.Reader);
  assert.equal(env.downloadCalls.length, 2);
  assert.equal(env.downloadCalls[0], FontCatalog.serif.url);
  assert.equal(env.fonts.readerFamily, `${FontCatalog.newsreader.family},${FontCatalog.serif.family},${FontCatalog.systemFamily}`);
});

test('local font import deduplicates and deleting an active font resets both domains', async () => {
  const env = environment(); await env.fonts.initialize(env.context); env.fonts.attachUI(env.ui);
  env.files.set('/selected/Book.otf', fixture());
  await env.fonts.importFile('/selected/Book.otf', FontDomain.Reader);
  const id = env.fonts.readerFontId;
  assert.ok(id.startsWith('custom_')); assert.equal(env.fonts.appFontId, 'system');
  await env.fonts.importFile('/selected/Book.otf', FontDomain.App);
  assert.equal(env.fonts.records.length, 1); assert.equal(env.fonts.appFontId, id);
  await env.fonts.removeCustom(id);
  assert.equal(env.fonts.records.length, 0); assert.equal(env.fonts.readerFontId, 'system');
  assert.equal(env.fonts.appFontId, 'system');
});

test('failed preference save rolls the visible app font back and does not select the reader font', async () => {
  const env = environment(); await env.fonts.initialize(env.context); env.fonts.attachUI(env.ui);
  env.prefs.flush = async () => { throw Error('disk full'); };
  await assert.rejects(env.fonts.select('harmony_os_sans', FontDomain.App));
  assert.equal(env.fonts.appFontId, 'system'); assert.equal(env.appliedFonts.at(-1), FontCatalog.systemFamily);
  assert.equal(env.values.get('app_font_id'), 'system', 'later flush must not persist the rejected selection');
  await assert.rejects(env.fonts.select('harmony_os_sans', FontDomain.Reader));
  assert.equal(env.fonts.readerFontId, 'system');
  assert.equal(env.values.get('reader_font_id'), 'system');
});
