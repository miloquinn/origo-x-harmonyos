import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { EpubZip } from '../../../main/ets/core/library/EpubZip';
import { EpubStore } from '../../../main/ets/core/library/EpubStore';
import { LibraryStore } from '../../../main/ets/core/library/LibraryStore';

export class EpubTestContext {
  static context: common.UIAbilityContext | undefined = undefined;
  static uiContext: common.UIAbilityContext | undefined = undefined;
  static current(): common.UIAbilityContext {
    if (!EpubTestContext.context) { throw new Error('EPUB test ability is not ready'); }
    return EpubTestContext.context;
  }
}

export default function epubTest(): void {
  describe('EpubNativeIntegration', () => {
    it('nativeRawInflateAndEpub2And3Indexes', 0, async () => {
      const context = EpubTestContext.current();
      const resources = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry_test').resourceManager;
      for (const version of [2, 3]) {
        const fixture = await resources.getRawFileContent(`reader-epub${version}.epub`);
        const bytes = fixture.buffer.slice(fixture.byteOffset, fixture.byteOffset + fixture.byteLength) as ArrayBuffer;
        const archive = new EpubZip(bytes);
        expect(await archive.text('mimetype')).assertEqual('application/epub+zip');
        expect((await archive.text('OPS/text/one.xhtml')).includes('春日')).assertTrue();
        const directory = `${context.cacheDir}/epub-test-${version}`;
        try {
          const publication = await EpubStore.open(bytes, directory);
          expect(publication.title).assertEqual(`EPUB ${version} 阅读验证`);
          expect(publication.document.chapters.length).assertEqual(3);
          expect(publication.document.chapters[1].title).assertEqual('章内跳转');
          expect(publication.cover.startsWith('file://')).assertTrue();
          const cover = image.createImageSource(publication.cover.slice('file://'.length));
          try { expect((await cover.getImageInfo()).size.width).assertEqual(120); }
          finally { await cover.release(); }
          expect(publication.document.paragraphs.some((paragraph) => paragraph.image.length > 0)).assertTrue();
          const reopened = await EpubStore.open(bytes, directory);
          expect(reopened.characterCount).assertEqual(publication.characterCount);
          expect(reopened.document.chapters[2].paragraphIndex).assertEqual(publication.document.chapters[2].paragraphIndex);
        } finally { if (fs.accessSync(directory)) { await fs.rmdir(directory); } }
      }
    });

    it('importDeduplicationAndProgressSurviveLibraryReload', 0, async () => {
      const context = EpubTestContext.current();
      const resources = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry_test').resourceManager;
      const fixture = await resources.getRawFileContent('reader-epub3.epub');
      const path = `${context.cacheDir}/reader-epub3.epub`;
      const file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try { await fs.write(file.fd, fixture.buffer.slice(fixture.byteOffset, fixture.byteOffset + fixture.byteLength) as ArrayBuffer); }
      finally { await fs.close(file); }
      try {
        const library = new LibraryStore();
        await library.initialize(context, 'epub_test_library_v1');
        expect(library.error).assertEqual('');
        const result = await library.importFile(`file://${path}`);
        expect(result.book.title).assertEqual('EPUB 3 阅读验证');
        expect(result.book.fileName.endsWith('.epub')).assertTrue();
        const count = library.books.length;
        const duplicate = await library.importFile(`file://${path}`);
        expect(duplicate.duplicate).assertTrue();
        expect(library.books.length).assertEqual(count);
        const document = await library.readBook(result.book.id);
        const anchor = document.paragraphs[document.chapters[1].paragraphIndex].offset;
        await library.savePosition(result.book.id, anchor, false);
        const assets = `${context.filesDir}/epub_test_library_v1/${result.book.id}-assets`;
        if (fs.accessSync(assets)) { await fs.rmdir(assets); }
        const restored = new LibraryStore();
        await restored.initialize(context, 'epub_test_library_v1');
        expect(restored.error).assertEqual('');
        expect(restored.find(result.book.id)?.readOffset).assertEqual(anchor);
        expect(restored.find(result.book.id)?.coverPath).assertEqual(result.book.coverPath);
        expect(fs.accessSync(result.book.coverPath.slice(7))).assertTrue();
        const reopened = await restored.readBook(result.book.id);
        expect(reopened.paragraphs[reopened.paragraphAt(anchor)].text).assertEqual('章内小节');
        // Opt-in fixture for manual UI verification; ordinary tests use a separate library namespace.
        if (abilityDelegatorRegistry.getArguments().parameters['-s seed_ui'] === 'true') {
          const delegator = abilityDelegatorRegistry.getAbilityDelegator();
          const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
          await delegator.addAbilityMonitor(monitor);
          await delegator.startAbility({ bundleName: 'com.origox.harmonyos', moduleName: 'entry', abilityName: 'EntryAbility' });
          const ability = await delegator.waitAbilityMonitor(monitor, 10000);
          const uiContext = ability.context;
          EpubTestContext.uiContext = uiContext;
          const uiLibrary = new LibraryStore();
          await uiLibrary.initialize(uiContext);
          await uiLibrary.importFile(`file://${path}`);
          // Opt-in multi-row collection for large-window, scrolling and rotation checks.
          if (abilityDelegatorRegistry.getArguments().parameters['-s seed_large_ui'] === 'true') {
            const titles = ['春日手记', '山间来信', '灯下读书', '海边的风', '时间的纹理', '远行与归来', '漫长的下午',
              '留白', '雨后的花园', '月光与纸页', '山河之间', '小城记事', '慢慢生活', '一日一页', '窗边的树'];
            for (const title of titles) {
              const text = `${title}\n第一章 春日\n` +
                '窗外的光落在书页上，风轻轻翻动树叶。这是一段用于阅读排版验收的文字。'.repeat(80) +
                '\n第二章 山间\n' + '慢慢读，留一点时间给自己。'.repeat(100);
              const temporary = `${uiContext.cacheDir}/large-layout.txt`;
              const bytes = new util.TextEncoder().encode(text);
              const file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
              try { await fs.write(file.fd, bytes.buffer as ArrayBuffer); } finally { await fs.close(file); }
              try { await uiLibrary.importFile(`file://${temporary}`, title, '布局验收'); }
              finally { await fs.unlink(temporary); }
            }
          }
          await delegator.removeAbilityMonitor(monitor);
        }
      } finally { await fs.unlink(path); }
    });

    it('corruptImportDoesNotLeaveABookOrPrivateFiles', 0, async () => {
      const context = EpubTestContext.current();
      const resources = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry_test').resourceManager;
      const fixture = await resources.getRawFileContent('reader-epub3.epub');
      // The mimetype is stored without compression. Changing its bytes invalidates its CRC.
      fixture[40] ^= 1;
      const path = `${context.cacheDir}/corrupt.epub`;
      const file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try { await fs.write(file.fd, fixture.buffer.slice(fixture.byteOffset, fixture.byteOffset + fixture.byteLength) as ArrayBuffer); }
      finally { await fs.close(file); }
      try {
        const library = new LibraryStore();
        await library.initialize(context, 'epub_test_library_v1');
        const count = library.books.length;
        const directory = `${context.filesDir}/epub_test_library_v1`;
        const before = (await fs.listFile(directory)).length;
        let rejected: boolean = false;
        try { await library.importFile(`file://${path}`); }
        catch (_error) { rejected = true; }
        expect(rejected).assertTrue();
        expect(library.books.length).assertEqual(count);
        expect((await fs.listFile(directory)).length).assertEqual(before);
      } finally { await fs.unlink(path); }
    });
  });
}
