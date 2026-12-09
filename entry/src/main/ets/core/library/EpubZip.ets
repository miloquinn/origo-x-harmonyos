import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';

export class EpubZipEntry {
  readonly name: string;
  readonly method: number;
  readonly size: number;
  readonly compressedSize: number;
  readonly start: number;
  readonly checksum: number;
  constructor(name: string, method: number, size: number, compressedSize: number, start: number, checksum: number) {
    this.name = name; this.method = method; this.size = size;
    this.compressedSize = compressedSize; this.start = start; this.checksum = checksum;
  }
}

/** Validate ZIP structure first; inflate only requested resources into a bounded buffer. */
export class EpubZip {
  private static crcTable: number[] = [];
  static readonly maxEntryBytes: number = 10 * 1024 * 1024;
  static readonly maxExpandedBytes: number = 100 * 1024 * 1024;
  readonly entries: Map<string, EpubZipEntry> = new Map();
  private bytes: ArrayBuffer;
  constructor(bytes: ArrayBuffer, maximumEntry: number = EpubZip.maxEntryBytes, maximumExpanded: number = EpubZip.maxExpandedBytes) {
    this.bytes = bytes;
    const data = new DataView(bytes);
    let eocd: number = bytes.byteLength - 22;
    while (eocd >= Math.max(0, bytes.byteLength - 65557)) {
      if (data.getUint32(eocd, true) === 0x06054B50 && eocd + 22 + data.getUint16(eocd + 20, true) === bytes.byteLength) { break; }
      eocd--;
    }
    if (eocd < Math.max(0, bytes.byteLength - 65557)) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
    const count = data.getUint16(eocd + 10, true);
    const directorySize = data.getUint32(eocd + 12, true);
    let cursor = data.getUint32(eocd + 16, true);
    const directoryStart = cursor;
    if (data.getUint16(eocd + 4, true) !== 0 || data.getUint16(eocd + 6, true) !== 0 ||
      data.getUint16(eocd + 8, true) !== count || count === 0 || count > 4096 || cursor + directorySize !== eocd) {
      throw new Error('这份 EPUB 文件过大或格式不受支持');
    }
    let total: number = 0;
    for (let index: number = 0; index < count; index++) {
      if (cursor + 46 > eocd || data.getUint32(cursor, true) !== 0x02014B50) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
      const flags = data.getUint16(cursor + 8, true);
      const method = data.getUint16(cursor + 10, true);
      const checksum = data.getUint32(cursor + 16, true);
      const compressed = data.getUint32(cursor + 20, true);
      const size = data.getUint32(cursor + 24, true);
      const nameLength = data.getUint16(cursor + 28, true);
      const extraLength = data.getUint16(cursor + 30, true);
      const commentLength = data.getUint16(cursor + 32, true);
      const local = data.getUint32(cursor + 42, true);
      if (cursor + 46 + nameLength + extraLength + commentLength > eocd || local + 30 > directoryStart) {
        throw new Error('这份 EPUB 文件已损坏，无法打开');
      }
      const name = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes, cursor + 46, nameLength));
      if (!name || name.startsWith('/') || /[\\:\u0000-\u001f]/.test(name) || name.split('/').some((part: string) => part === '..' || part === '.') || this.entries.has(name)) {
        throw new Error('这份 EPUB 文件已损坏，无法打开');
      }
      if ((flags & 0x2041) !== 0 || (method !== 0 && method !== 8)) { throw new Error('暂不支持已加密的 EPUB 文件'); }
      total += size;
      if (size > maximumEntry || total > maximumExpanded) { throw new Error('这份 EPUB 文件过大或格式不受支持'); }
      if (data.getUint32(local, true) !== 0x04034B50 || data.getUint16(local + 6, true) !== flags || data.getUint16(local + 8, true) !== method) {
        throw new Error('这份 EPUB 文件已损坏，无法打开');
      }
      const localNameLength = data.getUint16(local + 26, true);
      const start = local + 30 + localNameLength + data.getUint16(local + 28, true);
      if (start + compressed > directoryStart || localNameLength !== nameLength ||
        util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes, local + 30, localNameLength)) !== name ||
        (method === 0 && size !== compressed)) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
      this.entries.set(name, new EpubZipEntry(name, method, size, compressed, start, checksum));
      cursor += 46 + nameLength + extraLength + commentLength;
    }
    if (cursor !== eocd) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
  }

  static crc32(bytes: Uint8Array): number {
    if (EpubZip.crcTable.length === 0) {
      for (let index: number = 0; index < 256; index++) {
        let value: number = index;
        for (let bit: number = 0; bit < 8; bit++) { value = (value >>> 1) ^ ((value & 1) ? 0xEDB88320 : 0); }
        EpubZip.crcTable.push(value >>> 0);
      }
    }
    let crc: number = 0xFFFFFFFF;
    for (const byte of bytes) {
      crc = (crc >>> 8) ^ EpubZip.crcTable[(crc ^ byte) & 0xFF];
    }
    return (crc ^ 0xFFFFFFFF) >>> 0;
  }

  async read(name: string): Promise<ArrayBuffer> {
    const entry = this.entries.get(name);
    if (!entry) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
    const input = this.bytes.slice(entry.start, entry.start + entry.compressedSize);
    let result: ArrayBuffer = input;
    if (entry.method === 8) {
      const zip = await zlib.createZip();
      const output = new ArrayBuffer(entry.size + 1);
      const stream: zlib.ZStream = { nextIn: input, availableIn: input.byteLength,
        nextOut: output, availableOut: output.byteLength };
      const initialized = await zip.inflateInit2(stream, -15);
      if (initialized !== zlib.ReturnStatus.OK) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
      try {
        const status = await zip.inflate(stream, zlib.CompressFlushMode.FINISH);
        // Native zlib owns the counters; the input ZStream object is not updated in place.
        const state = await zip.getZStream();
        if (status !== zlib.ReturnStatus.STREAM_END || state.totalOut !== entry.size || state.totalIn !== input.byteLength) {
          throw new Error('这份 EPUB 文件已损坏，无法打开');
        }
        result = output.slice(0, entry.size);
      } finally { await zip.inflateEnd(stream); }
    }
    if (EpubZip.crc32(new Uint8Array(result)) !== entry.checksum) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
    return result;
  }

  async text(name: string): Promise<string> {
    const bytes = new Uint8Array(await this.read(name));
    let encoding: string = 'utf-8';
    if (bytes[0] === 0xFF && bytes[1] === 0xFE) { encoding = 'utf-16le'; }
    else if (bytes[0] === 0xFE && bytes[1] === 0xFF) { encoding = 'utf-16be'; }
    return util.TextDecoder.create(encoding, { fatal: true }).decodeToString(bytes).replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  }
}
