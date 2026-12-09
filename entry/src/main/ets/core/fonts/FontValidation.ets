/** Validate a bounded standalone SFNT before passing untrusted data to the native font loader. */
export class FontValidation {
  static readonly maxBytes: number = 32 * 1024 * 1024;
  static validate(buffer: ArrayBuffer): void {
    if (buffer.byteLength < 12 || buffer.byteLength > FontValidation.maxBytes) { throw new Error('字体文件为空或超过 32 MB'); }
    const view = new DataView(buffer);
    const magic = view.getUint32(0);
    if (magic !== 0x00010000 && magic !== 0x4F54544F) { throw new Error('请选择有效的 TTF 或 OTF 字体'); }
    const count = view.getUint16(4);
    if (count === 0 || count > 256 || 12 + count * 16 > buffer.byteLength) { throw new Error('字体文件已损坏'); }
    const tables: Set<number> = new Set();
    for (let index = 0; index < count; index++) {
      const at = 12 + index * 16;
      const tag = view.getUint32(at);
      const offset = view.getUint32(at + 8);
      const length = view.getUint32(at + 12);
      if (tables.has(tag) || offset < 12 + count * 16 || offset + length > buffer.byteLength) { throw new Error('字体文件已损坏'); }
      tables.add(tag);
    }
    // cmap, head, hhea, hmtx, maxp, name; true type outlines or OpenType CFF outlines.
    for (const tag of [0x636D6170, 0x68656164, 0x68686561, 0x686D7478, 0x6D617870, 0x6E616D65]) {
      if (!tables.has(tag)) { throw new Error('字体文件不完整，无法使用'); }
    }
    if (!tables.has(0x676C7966) && !tables.has(0x43464620) && !tables.has(0x43464632)) { throw new Error('字体文件不完整，无法使用'); }
  }
}
