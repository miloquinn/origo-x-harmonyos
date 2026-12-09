import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { EpubTestContext } from './Epub.test';
import { LibraryStore } from '../../../main/ets/core/library/LibraryStore';
import { ReadingWorker } from '../../../main/ets/core/library/ReadingWorker';
import { EpubStore } from '../../../main/ets/core/library/EpubStore';

export default function readingWorkerTest(): void {
  describe('ReadingWorkerNativeIntegration', () => {
    it('nearLimitTxtImportAndOpenKeepHeartbeatResponsive', 0, async () => {
      const context = EpubTestContext.current();
      const path = `${context.cacheDir}/reading-worker-large.txt`;
      const library = new LibraryStore();
      await library.initialize(context, 'reading_worker_test_v1');
      expect(library.error).assertEqual('');
      const chunk = new util.TextEncoder().encodeInto('x'.repeat(65535) + '\n');
      let bookId = '';
      let ticks = 0;
      let maximum = 0;
      let previous = Date.now();
      let heartbeat = -1;
      try {
        const file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          for (let index = 0; index < 316; index++) {
            let offset = 0;
            while (offset < chunk.byteLength) {
              const count = await fs.write(file.fd, chunk.buffer.slice(chunk.byteOffset + offset, chunk.byteOffset + chunk.byteLength) as ArrayBuffer);
              if (count <= 0) { throw new Error('fixture write failed'); }
              offset += count;
            }
          }
        } finally { await fs.close(file); }
        previous = Date.now();
        heartbeat = setInterval(() => {
          const now = Date.now();
          maximum = Math.max(maximum, now - previous);
          previous = now;
          ticks++;
        }, 10);
        const imported = await library.importFile(`file://${path}`);
        bookId = imported.book.id;
        expect(imported.book.characterCount).assertEqual(316 * 65536);
        const document = await library.readBook(bookId);
        await new Promise<void>((resolve) => { setTimeout(resolve, 20); });
        const last = document.paragraphs[document.paragraphs.length - 1];
        expect(document.paragraphAt(last.offset)).assertEqual(document.paragraphs.length - 1);
        expect(ticks > 1).assertTrue();
        console.info(`ReadingWorker heartbeat bytes=${316 * 65536} ticks=${ticks} maxGapMs=${maximum}`);
        expect(maximum < 250).assertTrue();
      } finally {
        try { if (heartbeat >= 0) { clearInterval(heartbeat); } }
        finally {
          try { if (bookId) { await library.removeBook(bookId); } }
          finally { if (fs.accessSync(path)) { await fs.unlink(path); } }
        }
      }
    });

    it('epubWorkerRestoresAnchorsMethodsAndPreservesCallerBuffer', 0, async () => {
      const context = EpubTestContext.current();
      const resources = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry_test').resourceManager;
      const fixture = await resources.getRawFileContent('reader-epub3.epub');
      const bytes = fixture.buffer.slice(fixture.byteOffset, fixture.byteOffset + fixture.byteLength) as ArrayBuffer;
      const size = bytes.byteLength;
      const directory = `${context.cacheDir}/reading-worker-epub`;
      try {
        const publication = await EpubStore.open(bytes, directory);
        expect(bytes.byteLength).assertEqual(size);
        const index = publication.document.chapters[1].paragraphIndex;
        const anchor = publication.document.paragraphs[index].offset;
        expect(publication.document.chapters[1].title).assertEqual('章内跳转');
        expect(publication.document.paragraphAt(anchor)).assertEqual(index);
        expect(publication.document.paragraphs[index].text).assertEqual('章内小节');
        expect(publication.cover.startsWith(`file://${directory}/`)).assertTrue();
        const reopened = await EpubStore.open(bytes, directory);
        expect(reopened.document.paragraphAt(anchor)).assertEqual(index);
        const online = await ReadingWorker.online('第一章\n\n正文😀', '第一章');
        expect(online.paragraphs[0].text).assertEqual('正文😀');
        expect(online.paragraphs[0].offset).assertEqual(1);
        expect(online.paragraphAt(1)).assertEqual(0);
      } finally { if (fs.accessSync(directory)) { await fs.rmdir(directory); } }
    });

    it('workerFailureRejectsAndImportCleansPrivateTemporaryFiles', 0, async () => {
      const context = EpubTestContext.current();
      const path = `${context.cacheDir}/reading-worker-invalid.txt`;
      const library = new LibraryStore();
      await library.initialize(context, 'reading_worker_failure_v1');
      const directory = `${context.filesDir}/reading_worker_failure_v1`;
      const before = (await fs.listFile(directory)).length;
      let bookId = '';
      try {
        const file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try { await fs.write(file.fd, new Uint8Array([65, 0, 66]).buffer as ArrayBuffer); }
        finally { await fs.close(file); }
        let message = '';
        try { bookId = (await library.importFile(`file://${path}`)).book.id; }
        catch (error) { message = (error as Error).message; }
        expect(message.includes('纯文本')).assertTrue();
        expect(library.books.length).assertEqual(0);
        expect((await fs.listFile(directory)).length).assertEqual(before);
        let rejected = false;
        try { await ReadingWorker.openFile(`${context.cacheDir}/reading-worker-missing.txt`); }
        catch (_) { rejected = true; }
        expect(rejected).assertTrue();
      } finally {
        try { if (bookId) { await library.removeBook(bookId); } }
        finally { if (fs.accessSync(path)) { await fs.unlink(path); } }
      }
    });
  });
}
