import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry, Driver, ON, MatchPattern, DisplayRotation, Rect } from '@kit.TestKit';
import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { LibraryStore } from '../../../main/ets/core/library/LibraryStore';
import { EpubTestContext } from './Epub.test';

async function firstRowCount(driver: Driver): Promise<number> {
  const cards = await driver.findComponents(ON.id('shelfBookCard-', MatchPattern.STARTS_WITH));
  const bounds: Rect[] = [];
  for (const card of cards) { bounds.push(await card.getBounds()); }
  expect(bounds.length > 7).assertTrue();
  const top = Math.min(...bounds.map((rect: Rect) => rect.top));
  return bounds.filter((rect: Rect) => Math.abs(rect.top - top) < 2).length;
}

/** Run only on the isolated 2560×1600 / 320 dpi instance with seeded UI books. */
export default function responsiveTest(): void {
  if (abilityDelegatorRegistry.getArguments().parameters['-s layout_test'] !== 'true') { return; }
  describe('ResponsiveNativeUI', () => {
    it('largeWindowRotationReflowsCoversAndKeepsReaderContentBounded', 0, async () => {
      const driver = Driver.create();
      await abilityDelegatorRegistry.getAbilityDelegator().startAbility({
        bundleName: 'com.origox.harmonyos', moduleName: 'entry', abilityName: 'EntryAbility'
      });
      await driver.delayMs(800);
      const original = await driver.getDisplayRotation();
      try {
        await driver.setDisplayRotationEnabled(true);
        await driver.setDisplayRotation(DisplayRotation.ROTATION_90);
        await driver.delayMs(800);
        expect(await firstRowCount(driver)).assertEqual(7);
        await driver.screenCap(`${EpubTestContext.current().cacheDir}/origo-large-landscape.png`);
        await driver.setDisplayRotation(DisplayRotation.ROTATION_0);
        await driver.delayMs(800);
        expect(await firstRowCount(driver)).assertEqual(4);
        await driver.screenCap(`${EpubTestContext.current().cacheDir}/origo-large-portrait.png`);
        if (!EpubTestContext.uiContext) { throw new Error('Run layout_test with seed_ui true and seed_large_ui true'); }
        const main = await window.getLastWindow(EpubTestContext.uiContext);
        const library = new LibraryStore();
        await library.initialize(main.getUIContext().getHostContext() as common.UIAbilityContext);
        const book = library.books.find((item) => item.title === '雨后的花园');
        expect(!!book).assertTrue();
        await (await driver.findComponent(ON.id(`shelfBookCard-${book?.id}`))).click();
        await driver.delayMs(800);
        await (await driver.findComponent(ON.id('readerChapters'))).click();
        await driver.delayMs(300);
        await (await driver.findComponent(ON.id('readerChapter-0'))).click();
        await driver.delayMs(500);
        const density = main.getUIContext().vp2px(1);
        const paragraph = await driver.findComponent(ON.id('readerParagraph-0'));
        const narrow = await paragraph.getBounds();
        expect(Math.abs((narrow.right - narrow.left) / density - 720) < 2).assertTrue();
        await driver.setDisplayRotation(DisplayRotation.ROTATION_90);
        await driver.delayMs(800);
        const wide = await (await driver.findComponent(ON.id('readerParagraph-0'))).getBounds();
        expect(Math.abs((wide.right - wide.left) / density - 720) < 2).assertTrue();
        const displaySize = await driver.getDisplaySize();
        expect(Math.abs(wide.left + wide.right - displaySize.x) < 2).assertTrue();
        await driver.swipe(displaySize.x / 2, displaySize.y * 0.8, displaySize.x / 2, displaySize.y * 0.3);
        await driver.delayMs(800);
        const visible = await driver.findComponents(ON.id('readerParagraph-', MatchPattern.STARTS_WITH));
        expect(visible.length > 0).assertTrue();
        const anchor = await visible[0].getId();
        await driver.screenCap(`${EpubTestContext.current().cacheDir}/reader-before-rotation.png`);
        await driver.setDisplayRotation(DisplayRotation.ROTATION_0);
        await driver.waitForComponent(ON.id(anchor), 5000);
        await driver.screenCap(`${EpubTestContext.current().cacheDir}/reader-after-rotation.png`);
        const rotated = await driver.findComponents(ON.id('readerParagraph-', MatchPattern.STARTS_WITH));
        expect(rotated.length > 0).assertTrue();
        expect(await rotated[0].getId()).assertEqual(anchor);
        await driver.pressBack();
      } finally { await driver.setDisplayRotation(original); }
    });
  });
}
