import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

/** Bounded picker I/O. All transfer loops handle short reads and writes. */
export class LocalFiles {
  static async read(path: string, maximum: number): Promise<ArrayBuffer> {
    const file = await fs.open(path, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      if (size <= 0) { throw new Error('文件为空，请重新选择'); }
      if (size > maximum) { throw new Error('文件过大，无法读取'); }
      const result = new ArrayBuffer(size);
      let offset = 0;
      while (offset < size) {
        const chunk = new ArrayBuffer(Math.min(256 * 1024, size - offset));
        const count = await fs.read(file.fd, chunk, { offset, length: chunk.byteLength });
        if (count <= 0) { throw new Error('文件读取失败，请重试'); }
        new Uint8Array(result).set(new Uint8Array(chunk, 0, count), offset); offset += count;
      }
      return result;
    } finally { await fs.close(file); }
  }
  static async write(path: string, bytes: ArrayBuffer, create: boolean = true): Promise<void> {
    const file = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC | (create ? fs.OpenMode.CREATE : 0));
    try {
      let offset = 0;
      while (offset < bytes.byteLength) {
        const count = await fs.write(file.fd, bytes.slice(offset, Math.min(bytes.byteLength, offset + 256 * 1024)));
        if (count <= 0) { throw new Error('文件保存失败，请检查存储空间'); } offset += count;
      }
      await fs.fsync(file.fd);
    } finally { await fs.close(file); }
  }
  static encode(text: string): ArrayBuffer {
    const bytes = new util.TextEncoder().encodeInto(text);
    return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
  }
  static decode(bytes: ArrayBuffer): string { return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes)); }
}
