import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry, Driver, ON, MatchPattern } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { LibraryStore } from '../../../main/ets/core/library/LibraryStore';
import { EpubTestContext } from './Epub.test';

export default function readerSmokeTest(): void {
  if (abilityDelegatorRegistry.getArguments().parameters['-s smoke_ui'] !== 'true') { return; }
  describe('ReaderSmoke', () => {
    it('opensStarterBookAndResumesSecondChapter', 0, async () => {
      const driver = Driver.create();
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
      await delegator.addAbilityMonitor(monitor);
      await delegator.startAbility({ bundleName: 'com.origox.harmonyos', moduleName: 'entry', abilityName: 'EntryAbility' });
      const ability = await delegator.waitAbilityMonitor(monitor, 10000);
      await delegator.removeAbilityMonitor(monitor);
      const context = ability.context as common.UIAbilityContext;
      let homeReady = false;
      for (let attempt = 0; attempt < 50; attempt++) {
        const consent = await driver.findComponent(ON.id('legalConsent'));
        if (consent) {
          await (await driver.waitForComponent(ON.id('legalConsent').enabled(true), 10000)).click();
          await (await driver.waitForComponent(ON.id('legalAccept').enabled(true), 10000)).click();
        }
        if (await driver.findComponent(ON.text('我的'))) { homeReady = true; break; }
        await driver.delayMs(200);
      }
      expect(homeReady).assertTrue();
      const welcomeConfirm = await driver.findComponent(ON.id('welcomeLetterConfirm'));
      if (welcomeConfirm) {
        await welcomeConfirm.click();
        await driver.delayMs(300);
      }
      await (await driver.waitForComponent(ON.text('我的'), 10000)).click();
      await (await driver.waitForComponent(ON.text('新手教程'), 10000)).click();
      await (await driver.waitForComponent(ON.id('openStarterBook'), 10000)).click();
      await driver.waitForComponent(ON.id('readerChapters'), 15000);

      const library = new LibraryStore();
      await library.initialize(context);
      expect(library.error).assertEqual('');
      const book = library.books.find((item) => item.title === '元知 · 初次相遇');
      if (!book) { throw new Error('示例书未进入书库'); }
      const document = await library.readBook(book.id);
      const second = document.chapters.find((chapter) => chapter.title === '第二章 留下一个记号');
      const third = document.chapters.find((chapter) => chapter.title === '第三章 下一本书');
      if (!second || !third) { throw new Error('示例书缺少预期目录'); }
      const secondOffset = document.paragraphs[second.paragraphIndex].offset;
      const thirdOffset = document.paragraphs[third.paragraphIndex].offset;
      await (await driver.waitForComponent(ON.id('readerChapters'), 10000)).click();
      await (await driver.waitForComponent(ON.id(`readerChapter-${second.paragraphIndex}`), 10000)).click();
      let sheetClosed = false;
      for (let attempt = 0; attempt < 25; attempt++) {
        if (!(await driver.findComponent(ON.id(`readerChapter-${second.paragraphIndex}`)))) { sheetClosed = true; break; }
        await driver.delayMs(200);
      }
      expect(sheetClosed).assertTrue();
      const secondBody = await driver.waitForComponent(ON.text('读到', MatchPattern.STARTS_WITH), 10000);
      expect(!!secondBody).assertTrue();
      expect(await driver.screenCap(`${EpubTestContext.current().cacheDir}/reader-smoke-second-chapter.png`)).assertTrue();
      await driver.pressBack();
      await driver.waitForComponent(ON.id('openStarterBook'), 10000);

      let savedOffset = -1;
      for (let attempt = 0; attempt < 30; attempt++) {
        const restored = new LibraryStore();
        await restored.initialize(context);
        if (restored.error) { throw new Error(restored.error); }
        savedOffset = restored.find(book.id)?.readOffset ?? -1;
        if (savedOffset >= secondOffset && savedOffset < thirdOffset) { break; }
        await driver.delayMs(200);
      }
      expect(savedOffset >= secondOffset && savedOffset < thirdOffset).assertTrue();
      await driver.pressBack();
      await driver.waitForComponent(ON.text('新手教程'), 10000);
      await (await driver.waitForComponent(ON.text('书库'), 10000)).click();
      await (await driver.waitForComponent(ON.id(`shelfBookCard-${book.id}`), 10000)).click();
      await driver.waitForComponent(ON.id('readerChapters'), 10000);
      expect(!!(await driver.waitForComponent(ON.text('读到', MatchPattern.STARTS_WITH), 10000))).assertTrue();
      await driver.pressBack();
    });
  });
}
