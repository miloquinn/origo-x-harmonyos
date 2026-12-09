import { image } from '@kit.ImageKit';
import { LocalFiles } from '../files/LocalFiles';

/** Decode before committing; store a bounded, portable JPEG rather than an expiring picker URI. */
export class CoverStore {
  static readonly maximum: number = 10 * 1024 * 1024;

  static async normalize(bytes: ArrayBuffer): Promise<ArrayBuffer> {
    if (bytes.byteLength === 0 || bytes.byteLength > CoverStore.maximum) { throw new Error('请选择 10 MB 以内的封面图片'); }
    const source = image.createImageSource(bytes);
    if (!source) { throw new Error('这张图片无法读取，请选择其他图片'); }
    try {
      const info = await source.getImageInfo();
      const width = info.size.width;
      const height = info.size.height;
      if (width <= 0 || height <= 0 || width * height > 32 * 1024 * 1024) { throw new Error('图片尺寸过大，请换一张小一点的图片'); }
      const scale = Math.min(1, 960 / Math.max(width, height));
      const pixels = await source.createPixelMap({ desiredSize: {
        width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale))
      } });
      const packer = image.createImagePacker();
      try { return await packer.packing(pixels, { format: 'image/jpeg', quality: 90 }); }
      finally { await packer.release(); await pixels.release(); }
    } catch (error) { throw new Error((error as Error).message || '这张图片无法读取，请选择其他图片'); }
    finally { await source.release(); }
  }

  static async read(uri: string): Promise<ArrayBuffer> {
    return CoverStore.normalize(await LocalFiles.read(uri, CoverStore.maximum));
  }
}
