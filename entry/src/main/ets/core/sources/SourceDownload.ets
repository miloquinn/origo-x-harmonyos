import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { LibraryStore, ImportResult } from '../library/LibraryStore';
import { ReadingWorker } from '../library/ReadingWorker';
import { SourceSelection, SourceChapter } from './SourceModels';
import { SourceApi } from './SourceApi';
import { SourceReadingStore } from './SourceReadingStore';

/** Finish a bounded local snapshot before adding it to the shared library. Cancelled downloads leave no shelf item. */
export class SourceDownload {
  static async save(context: common.Context, api: SourceApi, selection: SourceSelection, chapters: SourceChapter[],
    onProgress: (completed: number, total: number) => void, library: LibraryStore = LibraryStore.shared): Promise<ImportResult> {
    const path = `${context.cacheDir}/orsp-${Date.now()}-${Math.random().toString(36).slice(2)}.txt`;
    const mark = SourceReadingStore.shared.mark(selection.key);
    const file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    let size = 0;
    let textLength = 0;
    let savedOffset: number | undefined = undefined;
    try {
      for (let index = 0; index < chapters.length; index++) {
        api.check();
        const original = await api.content(selection, chapters[index]);
        const prepared = await ReadingWorker.download(original, chapters[index].title, index,
          mark && mark.chapterId === chapters[index].id ? (Number.isFinite(mark.offset) ? Math.max(0, mark.offset) : 0) : -1);
        api.check();
        if (prepared.savedOffset >= 0) { savedOffset = textLength + prepared.savedOffset; }
        textLength += prepared.characterCount;
        const bytes = new Uint8Array(prepared.bytes);
        size += bytes.byteLength;
        if (size > LibraryStore.maxFileBytes) { throw new Error('本书内容超过 20 MB，暂无法保存到书库'); }
        let offset = 0;
        while (offset < bytes.byteLength) {
          const count = await fs.write(file.fd, bytes.buffer.slice(bytes.byteOffset + offset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
          if (count <= 0) { throw new Error('正文无法保存，请检查剩余空间'); }
          offset += count;
        }
        onProgress(index + 1, chapters.length);
      }
      // Attribution also keeps equal content from different sources independently identifiable.
      const provenance = new util.TextEncoder().encodeInto(`\n书籍：${selection.book.title}\n作者：${selection.book.author}\n来源：${selection.source.name}\n${selection.source.manifestUrl}\n标识：${selection.book.id}\n`);
      if (size + provenance.byteLength > LibraryStore.maxFileBytes) { throw new Error('本书内容超过 20 MB，暂无法保存到书库'); }
      let tail = 0;
      while (tail < provenance.byteLength) {
        const count = await fs.write(file.fd, provenance.buffer.slice(provenance.byteOffset + tail, provenance.byteOffset + provenance.byteLength) as ArrayBuffer);
        if (count <= 0) { throw new Error('来源信息无法保存'); }
        tail += count;
      }
      await fs.fsync(file.fd);
    } catch (error) {
      await fs.close(file);
      if (fs.accessSync(path)) { await fs.unlink(path); }
      throw new Error((error as Error).message || '正文保存失败');
    }
    await fs.close(file);
    try {
      api.check();
      let cover: ArrayBuffer | undefined = undefined;
      const warnings: string[] = [];
      if (selection.book.coverUrl) {
        try { cover = await api.cover(selection.book.coverUrl); }
        catch (_) { api.check(); warnings.push('封面未能下载，可在书籍详情中更换'); }
      }
      api.check();
      const result = await library.importFile(`file://${path}`, selection.book.title, selection.book.author, 'source');
      if (!result.duplicate && savedOffset !== undefined) {
        try { await library.saveInitialPosition(result.book.id, savedOffset); }
        catch (_) {
          warnings.push('原阅读位置未能保存，可从目录继续阅读');
        }
      }
      if (cover && (!result.duplicate || !result.book.coverPath)) {
        try { await library.setCoverBytes(result.book.id, cover, false); }
        catch (_) {
          warnings.push('封面无法读取，可在书籍详情中更换');
        }
      }
      const warning = warnings.length > 0 ? `正文已保存，${warnings.join('；')}` : '';
      return new ImportResult(library.find(result.book.id) ?? result.book, result.duplicate, warning);
    } finally { if (fs.accessSync(path)) { await fs.unlink(path); } }
  }
}
