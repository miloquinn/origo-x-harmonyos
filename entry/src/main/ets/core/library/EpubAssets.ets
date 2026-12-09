import { fileIo as fs } from '@kit.CoreFileKit';
import { EpubZip } from './EpubZip';
import { EpubDocument, EpubPublication } from './EpubDocument';
import { TextParagraph } from './TextDocument';

export class EpubAssets {
  static async open(bytes: ArrayBuffer, directory: string): Promise<EpubPublication> {
    const archive = new EpubZip(bytes);
    const publication = await EpubDocument.parse((path: string) => archive.text(path), (path: string) => archive.entries.has(path));
    if (!fs.accessSync(directory)) { await fs.mkdir(directory); }
    const images: Map<string, string> = new Map();
    for (let index: number = 0; index < publication.images.length; index++) {
      const source = publication.images[index];
      const extension = /\.(jpe?g|png|gif|webp|bmp)$/i.exec(source)?.[1] ?? 'image';
      const destination = `${directory}/image-${index}.${extension}`;
      const data = await archive.read(source);
      if (!fs.accessSync(destination) || (await fs.stat(destination)).size !== data.byteLength) {
        const temporary = `${destination}.tmp`;
        const file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          let offset: number = 0;
          while (offset < data.byteLength) {
            const written = await fs.write(file.fd, data.slice(offset));
            if (written <= 0) { throw new Error('书籍插图保存失败，请检查设备存储空间'); }
            offset += written;
          }
          await fs.fsync(file.fd);
        } finally { await fs.close(file); }
        if (fs.accessSync(destination)) { await fs.unlink(destination); }
        await fs.rename(temporary, destination);
      }
      images.set(source, `file://${destination}`);
    }
    const paragraphs = publication.document.paragraphs;
    for (let index: number = 0; index < paragraphs.length; index++) {
      const paragraph = paragraphs[index];
      if (paragraph.image) {
        paragraphs[index] = new TextParagraph(paragraph.offset, paragraph.text, paragraph.heading, images.get(paragraph.image) ?? '');
      }
    }
    return new EpubPublication(publication.title, publication.author, images.get(publication.cover) ?? '',
      publication.document, publication.characterCount, publication.images);
  }
}
