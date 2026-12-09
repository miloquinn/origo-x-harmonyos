import { common } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { LocalFiles } from '../files/LocalFiles';
import { LibraryStore } from './LibraryStore';

/** A small bundled original book; import through the normal deduplicating library path. */
export class StarterBook {
  static async open(context: common.Context): Promise<string> {
    const path = `${context.cacheDir}/starter-${Date.now()}.txt`;
    try {
      const bytes = await context.resourceManager.getRawFileContent('starter-book.txt');
      await LocalFiles.write(path, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
      const result = await LibraryStore.shared.importFile(fileUri.getUriFromPath(path), '元知 · 初次相遇', '元知');
      return result.book.id;
    } finally {
      if (fs.accessSync(path)) { await fs.unlink(path); }
    }
  }
}
