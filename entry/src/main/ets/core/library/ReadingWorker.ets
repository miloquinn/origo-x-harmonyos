import { taskpool } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { LocalFiles } from '../files/LocalFiles';
import { TextDocument, TextDocumentSnapshot, DownloadTextSnapshot } from './TextDocument';

export interface ReadingTextSnapshot { encoding: string; characterCount: number; document?: TextDocumentSnapshot; }

@Concurrent
async function readTextFile(path: string, index: boolean): Promise<ReadingTextSnapshot> {
  const size = (await fs.stat(path)).size;
  if (size > 20 * 1024 * 1024) { throw new Error('这本书超过 20 MB，请先拆分后再导入'); }
  if (size <= 0) { throw new Error('文件为空，请重新选择'); }
  const decoded = TextDocument.decode(await LocalFiles.read(path, 20 * 1024 * 1024));
  return { encoding: decoded.encoding, characterCount: decoded.text.length,
    document: index ? new TextDocument(decoded.text).snapshot() : undefined };
}

@Concurrent
function indexOnlineText(text: string, title: string): TextDocumentSnapshot {
  return TextDocument.onlineSnapshot(text, title);
}

@Concurrent
function prepareDownloadText(text: string, title: string, index: number, offset: number): DownloadTextSnapshot {
  return TextDocument.downloadSnapshot(text, title, index, offset);
}

export class ReadingWorker {
  static async inspectFile(path: string): Promise<ReadingTextSnapshot> {
    return await taskpool.execute(readTextFile, path, false) as ReadingTextSnapshot;
  }
  static async openFile(path: string): Promise<TextDocument> {
    const result = await taskpool.execute(readTextFile, path, true) as ReadingTextSnapshot;
    if (!result.document) { throw new Error('无法打开这本书，请重试'); }
    return TextDocument.restore(result.document);
  }
  static async online(text: string, title: string): Promise<TextDocument> {
    return TextDocument.restore(await taskpool.execute(indexOnlineText, text, title) as TextDocumentSnapshot);
  }
  static async download(text: string, title: string, index: number, offset: number): Promise<DownloadTextSnapshot> {
    return await taskpool.execute(prepareDownloadText, text, title, index, offset) as DownloadTextSnapshot;
  }
}
