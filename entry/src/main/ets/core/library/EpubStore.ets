import { taskpool } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { LocalFiles } from '../files/LocalFiles';
import { EpubAssets } from './EpubAssets';
import { EpubPublication, EpubPublicationSnapshot } from './EpubDocument';
import { TextDocument } from './TextDocument';

@Concurrent
async function openEpub(bytes: ArrayBuffer, path: string, directory: string): Promise<EpubPublicationSnapshot> {
  if (path) {
    const size = (await fs.stat(path)).size;
    if (size > 20 * 1024 * 1024) { throw new Error('这本书超过 20 MB，请先拆分后再导入'); }
    if (size <= 0) { throw new Error('文件为空，请重新选择'); }
  }
  const publication = await EpubAssets.open(path ? await LocalFiles.read(path, 20 * 1024 * 1024) : bytes, directory);
  return { title: publication.title, author: publication.author, cover: publication.cover,
    characterCount: publication.characterCount, images: publication.images, document: publication.document.snapshot() };
}

export class EpubStore {
  static async open(bytes: ArrayBuffer, directory: string): Promise<EpubPublication> {
    const task = new taskpool.Task(openEpub, bytes, '', directory);
    task.setTransferList([]);
    return EpubStore.restore(await taskpool.execute(task) as EpubPublicationSnapshot);
  }
  static async openFile(path: string, directory: string): Promise<EpubPublication> {
    return EpubStore.restore(await taskpool.execute(openEpub, new ArrayBuffer(0), path, directory) as EpubPublicationSnapshot);
  }
  private static restore(snapshot: EpubPublicationSnapshot): EpubPublication {
    return new EpubPublication(snapshot.title, snapshot.author, snapshot.cover,
      TextDocument.restore(snapshot.document), snapshot.characterCount, snapshot.images);
  }
}
