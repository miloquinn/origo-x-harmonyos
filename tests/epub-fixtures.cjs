const { deflateRawSync, deflateSync } = require('node:zlib');
const { writeFileSync } = require('node:fs');
const { join } = require('node:path');

function crc32(data) {
  let crc = 0xffffffff;
  for (const byte of data) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function zip(files, stored = false) {
  const local = [], central = [];
  let offset = 0;
  for (const [name, value] of Object.entries(files)) {
    const text = Buffer.from(name), data = Buffer.isBuffer(value) ? value : Buffer.from(value);
    const method = stored || name === 'mimetype' ? 0 : 8;
    const packed = method ? deflateRawSync(data) : data;
    const header = Buffer.alloc(30);
    header.writeUInt32LE(0x04034b50); header.writeUInt16LE(20, 4);
    header.writeUInt16LE(0x800, 6); header.writeUInt16LE(method, 8);
    header.writeUInt32LE(crc32(data), 14); header.writeUInt32LE(packed.length, 18);
    header.writeUInt32LE(data.length, 22); header.writeUInt16LE(text.length, 26);
    local.push(header, text, packed);
    const record = Buffer.alloc(46);
    record.writeUInt32LE(0x02014b50); record.writeUInt16LE(20, 4); record.writeUInt16LE(20, 6);
    record.writeUInt16LE(0x800, 8); record.writeUInt16LE(method, 10);
    record.writeUInt32LE(crc32(data), 16); record.writeUInt32LE(packed.length, 20);
    record.writeUInt32LE(data.length, 24); record.writeUInt16LE(text.length, 28); record.writeUInt32LE(offset, 42);
    central.push(record, text); offset += header.length + text.length + packed.length;
  }
  const directory = Buffer.concat(central), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50); end.writeUInt16LE(Object.keys(files).length, 8);
  end.writeUInt16LE(Object.keys(files).length, 10); end.writeUInt32LE(directory.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...local, directory, end]);
}

function publication(version = 3) {
  const width = 120, height = 168;
  const pixels = Buffer.alloc((width * 3 + 1) * height);
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
    const index = y * (width * 3 + 1) + 1 + x * 3;
    const rule = x > 18 && x < 102 && (y === 36 || y === 37 || y === 126 || y === 127);
    pixels.set(rule ? [220, 230, 225] : (x < 10 ? [34, 75, 79] : [51 + Math.floor(y / 8), 102, 109]), index);
  }
  function chunk(type, data) {
    const name = Buffer.from(type), size = Buffer.alloc(4), crc = Buffer.alloc(4);
    size.writeUInt32BE(data.length); crc.writeUInt32BE(crc32(Buffer.concat([name, data])));
    return Buffer.concat([size, name, data, crc]);
  }
  const header = Buffer.alloc(13); header.writeUInt32BE(width); header.writeUInt32BE(height, 4); header[8] = 8; header[9] = 2;
  const png = Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]), chunk('IHDR', header), chunk('IDAT', deflateSync(pixels)), chunk('IEND', Buffer.alloc(0))]);
  return {
    mimetype: 'application/epub+zip',
    'META-INF/container.xml': '<?xml version="1.0"?><container><rootfiles><rootfile full-path="OPS/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
    'OPS/package.opf': `<package version="${version}.0" xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc:title>EPUB ${version} 阅读验证</dc:title><dc:creator>开元阅读</dc:creator><meta name="cover" content="cover"/></metadata><manifest><item id="two" href="text/two.xhtml" media-type="application/xhtml+xml"/><item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/><item id="one" href="text/one.xhtml" media-type="application/xhtml+xml"/><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="${version === 3 ? 'nav' : ''}"/><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest><spine toc="ncx"><itemref idref="one"/><itemref idref="two"/></spine></package>`,
    'OPS/nav.xhtml': '<html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol><li><a href="text/one.xhtml#begin">开始阅读</a><ol><li><a href="text/one.xhtml#middle">章内跳转</a></li></ol></li><li><a href="text/two.xhtml#end">最后一章</a></li></ol></nav></body></html>',
    'OPS/toc.ncx': '<ncx><navMap><navPoint><navLabel><text>开始阅读</text></navLabel><content src="text/one.xhtml#begin"/><navPoint><navLabel><text>章内跳转</text></navLabel><content src="text/one.xhtml#middle"/></navPoint></navPoint><navPoint><navLabel><text>最后一章</text></navLabel><content src="text/two.xhtml#end"/></navPoint></navMap></ncx>',
    'OPS/text/one.xhtml': '<html><head><title>第一章</title><style>不要显示样式</style></head><body><h1 id="begin">第一章 春日</h1><p>这是 EPUB 的第一段，中文、English &amp; emoji 😀 都能阅读。</p><p>' + '阅读是一场缓慢而美好的旅行。'.repeat(220) + '</p><h2 id="middle">章内小节</h2><p>目录可以跳到同一个 XHTML 文件内的小节。</p><figure><img src="../images/cover.png" alt="书内插图"/><figcaption>这是一张正文插图。</figcaption></figure><script>不要执行脚本</script></body></html>',
    'OPS/text/two.xhtml': '<html><body><h1 id="end">第二章 回家</h1><p>' + '这一章验证跨章节翻页和重新打开后继续阅读。'.repeat(80) + '</p><p>全文结束。</p></body></html>',
    'OPS/images/cover.png': png
  };
}

module.exports = { crc32, zip, publication };
if (require.main === module) {
  for (const version of [2, 3]) writeFileSync(join(__dirname, `fixtures/reader-epub${version}.epub`), zip(publication(version)));
  writeFileSync(join(__dirname, 'fixtures/broken.epub'), Buffer.from('not a zip'));
}
