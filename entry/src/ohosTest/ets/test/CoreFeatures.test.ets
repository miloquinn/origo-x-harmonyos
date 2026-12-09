import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
import { EpubZip } from '../../../main/ets/core/library/EpubZip';
import { EpubTestContext } from './Epub.test';
import { LibraryStore } from '../../../main/ets/core/library/LibraryStore';
import { ReadingBookmark } from '../../../main/ets/core/library/ReadingBookmark';
import { TextSearch } from '../../../main/ets/core/library/TextSearch';
import { ReadingStore } from '../../../main/ets/core/reading/ReadingStore';
import { LibraryBackup } from '../../../main/ets/core/backup/LibraryBackup';
import { LocalFiles } from '../../../main/ets/core/files/LocalFiles';
import { SourceApi } from '../../../main/ets/core/sources/SourceApi';
import { SourceDownload } from '../../../main/ets/core/sources/SourceDownload';
import { SourceStore } from '../../../main/ets/core/sources/SourceStore';
import { SourceImporter } from '../../../main/ets/core/sources/SourceImporter';
import { TestSourceRepository } from './TestSourceRepository';
import { SourceReadingStore } from '../../../main/ets/core/sources/SourceReadingStore';

export default function coreFeaturesTest(): void {
  describe('CoreLocalReadingIntegration', () => {
    it('nativeImportBookmarksSearchAndBackupRoundTrip', 0, async () => {
      const context = EpubTestContext.current();
      const library = new LibraryStore(); await library.initialize(context, 'core_reading_test_v1');
      const reading = new ReadingStore(); await reading.initialize(context, 'core_activity_test_v1');
      const text = `前言\n把好书留在身边。\n第一章 春日\n${'书页中的风景。'.repeat(50000)}\n第二章 归途\n这是一句要搜索的正文。\n`;
      const path = `${context.cacheDir}/core-reading.txt`;
      let archive = '';
      const target = new LibraryStore();
      let targetInitialized = false;
      try {
        await LocalFiles.write(path, LocalFiles.encode(text));
        const result = await library.importFile(`file://${path}`);
        const document = await library.readBook(result.book.id);
        const matches = await TextSearch.find(document, '要搜索');
        expect(matches.length).assertEqual(1);
        expect(matches[0].offset).assertEqual(text.indexOf('要搜索'));
        await library.savePosition(result.book.id, matches[0].offset, false);
        await library.addBookmark(new ReadingBookmark(result.book.id, matches[0].offset, '第二章 归途', '要搜索的正文'));
        await library.editBook(result.book.id, '原生书库验收', '开元阅读');
        await library.resetCover(result.book.id);
        const resources = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry_test').resourceManager;
        const fixture = await resources.getRawFileContent('reader-epub3.epub');
        const zip = new EpubZip(fixture.buffer.slice(fixture.byteOffset, fixture.byteOffset + fixture.byteLength) as ArrayBuffer);
        const coverBytes = await zip.read('OPS/images/cover.png');
        await library.setCoverBytes(result.book.id, coverBytes, false);
        await library.setCoverBytes(result.book.id, coverBytes);
        const custom = library.find(result.book.id)?.customCoverPath ?? '';
        expect(custom.startsWith('file://')).assertTrue();
        const source = image.createImageSource(custom.slice(7));
        try { expect((await source.getImageInfo()).size.width).assertEqual(120); }
        finally { await source.release(); }
        let rejected = false;
        try { await library.setCoverBytes(result.book.id, LocalFiles.encode('not an image')); }
        catch (_) { rejected = true; }
        expect(rejected).assertTrue();
        expect(library.find(result.book.id)?.customCoverPath).assertEqual(custom);
        archive = await LibraryBackup.create(context, library, reading);
        const bytes = await LocalFiles.read(archive, LibraryBackup.maximum);
        targetInitialized = true;
        await target.initialize(context, 'core_restore_test_v1');
        // Use a clean isolated target on every run, preserving the real app library.
        for (const book of target.books.slice()) { await target.removeBook(book.id); }
        const restoredReading = new ReadingStore(); await restoredReading.initialize(context, 'core_restore_activity_test_v1');
        const restore = await LibraryBackup.restore(context, bytes, target, restoredReading);
        expect(restore.added > 0).assertTrue();
        expect(target.find(result.book.id)?.title).assertEqual('原生书库验收');
        expect(target.find(result.book.id)?.readOffset).assertEqual(matches[0].offset);
        expect(target.bookmarksFor(result.book.id).length).assertEqual(1);
        const restoredCover = target.find(result.book.id)?.customCoverPath ?? '';
        const restoredOriginal = target.find(result.book.id)?.coverPath ?? '';
        expect(restoredCover !== custom && restoredCover.startsWith('file://')).assertTrue();
        const restoredImage = image.createImageSource(restoredCover.slice(7));
        try { expect((await restoredImage.getImageInfo()).size.width).assertEqual(120); }
        finally { await restoredImage.release(); }
        const restoredDocument = await target.readBook(result.book.id);
        expect((await TextSearch.find(restoredDocument, '要搜索'))[0].offset).assertEqual(matches[0].offset);
        const repeat = await LibraryBackup.restore(context, bytes, target, restoredReading);
        expect(repeat.added).assertEqual(0);
        const reloaded = new LibraryStore(); await reloaded.initialize(context, 'core_restore_test_v1');
        expect(reloaded.bookmarksFor(result.book.id)[0].offset).assertEqual(matches[0].offset);
        expect(reloaded.find(result.book.id)?.customCoverPath).assertEqual(restoredCover);
        await reloaded.resetCover(result.book.id);
        expect(reloaded.find(result.book.id)?.customCoverPath).assertEqual('');
        expect(reloaded.find(result.book.id)?.coverPath).assertEqual(restoredOriginal);
        expect(!fs.accessSync(restoredCover.slice(7))).assertTrue();
        await reloaded.setCompleted(result.book.id, true);
        expect(reloaded.find(result.book.id)?.progress).assertEqual(1);
        await reloaded.removeBook(result.book.id);
        expect(reloaded.find(result.book.id) === undefined).assertTrue();
        expect(reloaded.bookmarksFor(result.book.id).length).assertEqual(0);
        expect(!fs.accessSync(restoredOriginal.slice(7))).assertTrue();
      } finally {
        try {
          for (const book of library.books.slice()) { await library.removeBook(book.id); }
        } finally {
          try {
            if (targetInitialized) {
              await target.initialize(context, 'core_restore_test_v1');
              for (const book of target.books.slice()) { await target.removeBook(book.id); }
            }
          } finally {
            try { if (fs.accessSync(path)) { await fs.unlink(path); } }
            finally { if (archive && fs.accessSync(archive)) { await fs.unlink(archive); } }
          }
        }
      }
    });
  });
  if (abilityDelegatorRegistry.getArguments().parameters['-s source_test'] === 'true') {
    describe('CoreSourceIntegration', () => {
      it('realHttpSourceSearchPaginatedCatalogOnlineTextAndOfflineImport', 0, async () => {
        const context = EpubTestContext.current();
        const api = new SourceApi();
        const store = new SourceStore(new TestSourceRepository()); await store.initialize(context);
        const outcome = await new SourceImporter(store).importAddress('http://127.0.0.1:8787');
        expect(outcome.added).assertEqual(1);
        expect(store.sources.length).assertEqual(1);
        const source = await store.source(store.sources[0].key);
        const library = new LibraryStore(); await library.initialize(context, 'core_source_library_v1');
        for (const book of library.books.slice()) { await library.removeBook(book.id); }
        await SourceReadingStore.shared.initialize(context, 'core_source_reading_test_v1');
        try {
          await store.enable(source.key, false); expect(store.enabled.length).assertEqual(0);
          await store.enable(source.key, true); expect(store.enabled.length).assertEqual(1);
          const page = await api.search(source, '春日');
          expect(page.books.length).assertEqual(1);
          const selection = page.books[0];
          expect((await api.detail(selection)).title).assertEqual('春日阅读 · 原生验证');
          const chapters = await api.catalog(selection); expect(chapters.length).assertEqual(3);
          const secondContent = await api.content(selection, chapters[1]);
          const resumeOffset = secondContent.indexOf('书签让我们记住此刻') - secondContent.indexOf('\n') - 1;
          expect(resumeOffset > 0).assertTrue();
          await SourceReadingStore.shared.save(selection.key, chapters[1].id, 1, resumeOffset, chapters[1].title);
          const saved = await SourceDownload.save(context, api, selection, chapters, () => {}, library);
          expect(saved.book.title).assertEqual(selection.book.title);
          expect(saved.warning).assertEqual('');
          expect(saved.book.coverPath.startsWith('file://')).assertTrue();
          const sourceCover = image.createImageSource(saved.book.coverPath.slice(7));
          try { expect((await sourceCover.getImageInfo()).size.width).assertEqual(120); }
          finally { await sourceCover.release(); }
          const offline = await library.readBook(saved.book.id);
          const resumed = offline.paragraphs[offline.paragraphAt(saved.book.readOffset)];
          expect(resumed.text.slice(saved.book.readOffset - resumed.offset).startsWith('书签让我们记住此刻')).assertTrue();
          expect(offline.chapters.length).assertEqual(3);
          expect(offline.chapters.some((chapter) => chapter.title.includes('夜读'))).assertTrue();
          expect((await TextSearch.find(offline, '新的风景')).length > 0).assertTrue();
          await store.remove(source.key); expect(store.sources.length).assertEqual(0);
        } finally {
          try { api.cancel(); }
          finally {
            try { for (const book of library.books.slice()) { await library.removeBook(book.id); } }
            finally { await SourceReadingStore.shared.initialize(context); }
          }
        }
      });
    });
  }
}
