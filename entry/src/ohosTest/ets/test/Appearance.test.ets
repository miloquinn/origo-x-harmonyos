import { describe, it, expect } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import { AppearanceStore, AppColorMode } from '../../../main/ets/core/theme/AppearanceStore';
import { ReaderCustomTheme } from '../../../main/ets/core/theme/ReaderCustomTheme';
import { FontStore } from '../../../main/ets/core/fonts/FontStore';
import { FontDomain } from '../../../main/ets/core/fonts/FontCatalog';

export class AppearanceTestContext {
  static context: common.UIAbilityContext | undefined = undefined;
  static ui: UIContext | undefined = undefined;
  static async ready(): Promise<void> {
    for (let count = 0; count < 60; count++) {
      if (AppearanceTestContext.ui && AppearanceTestContext.context) { return; }
      await new Promise<void>((resolve) => setTimeout(resolve, 50));
    }
    throw new Error('Native test window is not ready');
  }
}

export default function appearanceTest(): void {
  describe('AppearanceNativeIntegration', () => {
    it('customThemeCreateEditReorderDeleteAndNativePreferenceRestore', 0, async () => {
      await AppearanceTestContext.ready();
      const context = AppearanceTestContext.context!;
      const store = new AppearanceStore();
      await store.initialize(context, 'appearance_custom_test_v1');
      for (const theme of store.customThemes.slice()) { await store.removeCustomTheme(theme.id); }
      try {
        const first = await store.saveCustomTheme(new ReaderCustomTheme('', '清晨', '#F3F5F7', '#27313A', '#E8EDF1', '#55758E'));
        const second = await store.saveCustomTheme(new ReaderCustomTheme('', '雨夜', '#15202B', '#DDE7F0', '#223443', '#85B7D6'));
        await store.moveCustomTheme(first, 1);
        const restored = new AppearanceStore();
        await restored.initialize(context, 'appearance_custom_test_v1');
        expect(restored.customThemes.length).assertEqual(2);
        expect(restored.customThemes[0].id).assertEqual(second);
        expect(restored.readerThemeId).assertEqual(second);
        expect(restored.readerPalette.background).assertEqual('#15202B');
        restored.setReaderVisible(true);
        expect(restored.systemBarDark).assertTrue();
        await restored.saveCustomTheme(new ReaderCustomTheme(second, '新的雨夜', '#000000', '#F2F2F2', '#101010', '#E2E2E2'));
        await restored.removeCustomTheme(second);
        expect(restored.readerThemeId).assertEqual('day');
        const finalState = new AppearanceStore();
        await finalState.initialize(context, 'appearance_custom_test_v1');
        expect(finalState.customThemes.length).assertEqual(1);
        expect(finalState.readerThemeId).assertEqual('day');
      } finally {
        const cleanup = new AppearanceStore();
        await cleanup.initialize(context, 'appearance_custom_test_v1');
        for (const theme of cleanup.customThemes.slice()) { await cleanup.removeCustomTheme(theme.id); }
      }
    });

    it('appModeAndReaderPaletteRestoreFromNativePreferences', 0, async () => {
      await AppearanceTestContext.ready();
      const context = AppearanceTestContext.context!;
      const store = new AppearanceStore();
      await store.initialize(context, 'appearance_test_v1');
      try {
        await store.setAppMode(AppColorMode.Dark);
        await store.setReaderTheme('parchment');
        const restored = new AppearanceStore();
        await restored.initialize(context, 'appearance_test_v1');
        expect(restored.appMode).assertEqual(AppColorMode.Dark);
        expect(restored.readerPalette.background).assertEqual('#DDC99F');
        expect(restored.readerPalette.dark).assertFalse();
        restored.setReaderVisible(true);
        expect(restored.systemBarDark).assertFalse();
        restored.setReaderVisible(false);
        expect(restored.systemBarDark).assertTrue();
        await restored.setReaderTheme('pureBlack');
        expect(restored.readerPalette.background).assertEqual('#000000');
      } finally { await store.setAppMode(AppColorMode.System); await store.setReaderTheme('day'); }
    });

    it('nativeFontImportRegistrationDeduplicationAndOfflineRestore', 0, async () => {
      await AppearanceTestContext.ready();
      const context = AppearanceTestContext.context!;
      const ui = AppearanceTestContext.ui!;
      const source = '/system/fonts/HarmonyOS_Sans.ttf';
      expect(fs.accessSync(source)).assertTrue();
      const path = `${context.cacheDir}/native-font.ttf`;
      await fs.copyFile(source, path);
      const store = new FontStore();
      await store.initialize(context, 'fonts_test_v1');
      store.attachUI(ui);
      let importedId = '';
      try {
        await store.importFile(`file://${path}`, FontDomain.Reader);
        importedId = store.readerFontId;
        expect(importedId.startsWith('custom_')).assertTrue();
        const count = store.records.length;
        await store.importFile(`file://${path}`, FontDomain.App);
        expect(store.records.length).assertEqual(count);
        expect(store.appFontId).assertEqual(importedId);
        const restored = new FontStore();
        await restored.initialize(context, 'fonts_test_v1');
        restored.attachUI(ui);
        expect(restored.appFontId).assertEqual(importedId);
        expect(restored.readerFontId).assertEqual(importedId);
        const measured = ui.getMeasureUtils().measureTextSize({ textContent: 'Native font 汉字 0123',
          fontFamily: restored.readerFamily, fontSize: 20, constraintWidth: '300vp' });
        expect(Number(measured.width) > 0 && Number(measured.height) > 0).assertTrue();
        await restored.removeCustom(importedId);
        expect(restored.appFontId).assertEqual('system');
        expect(restored.readerFontId).assertEqual('system');
        expect(restored.available(importedId)).assertFalse();
      } finally {
        await store.select('system', FontDomain.App);
        await store.select('system', FontDomain.Reader);
        if (fs.accessSync(path)) { await fs.unlink(path); }
      }
    });
  });
}
