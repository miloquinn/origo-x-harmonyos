const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const { resolve } = require('node:path');
const { inflateRawSync } = require('node:zlib');
const { zip, publication } = require('./epub-fixtures.cjs');

function load(file, names, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source, { mode: 'transform' }) + `\nreturn {${names}};`)(...Object.values(dependencies));
}
const { TextDocument, TextParagraph, TextChapter } = load('core/library/TextDocument.ets', 'TextDocument, TextParagraph, TextChapter');
const { EpubXml } = load('core/library/EpubXml.ets', 'EpubXml');
const { EpubDocument } = load('core/library/EpubDocument.ets', 'EpubDocument', { EpubXml, TextDocument, TextParagraph, TextChapter });
const util = { TextDecoder: { create: (encoding, options) => ({ decodeToString: bytes => new TextDecoder(encoding, options).decode(bytes) }) } };
// Native zlib is additionally exercised on the emulator. This adapter tests ZIP indexing/size/CRC contracts.
const zlib = { ReturnStatus: { OK: 0, STREAM_END: 1 }, CompressFlushMode: { FINISH: 4 }, createZip: async () => {
  let state;
  return {
  getZStream: async () => state,
  inflateInit2: async () => 0, inflateEnd: async () => 0,
  inflate: async stream => {
    const output = inflateRawSync(Buffer.from(stream.nextIn));
    state = { ...stream };
    if (output.length > stream.nextOut.byteLength) return -5;
    new Uint8Array(state.nextOut).set(output); state.totalOut = output.length; state.totalIn = stream.nextIn.byteLength; return 1;
  }
}; } };
const { EpubZip } = load('core/library/EpubZip.ets', 'EpubZip', { util, zlib });
const { ReaderType } = load('core/theme/ReaderTokens.ets', 'ReaderType');
const { Spacing } = load('core/theme/Metrics.ets', 'Spacing');
const { ReaderPagination } = load('features/reader/ReaderPagination.ets', 'ReaderPagination', { ReaderType, Spacing });
const buffer = data => data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength);
async function parse(files) {
  const archive = new EpubZip(buffer(zip(files)));
  return EpubDocument.parse(path => archive.text(path), path => archive.entries.has(path));
}

for (const version of [2, 3]) {
  test(`EPUB ${version} respects spine order, metadata, nested TOC fragments and local images`, async () => {
    const book = await parse(publication(version));
    assert.equal(book.title, `EPUB ${version} 阅读验证`);
    assert.equal(book.author, '开元阅读');
    assert.equal(book.cover, 'OPS/images/cover.png');
    assert.deepEqual(book.document.chapters.map(c => c.title), ['开始阅读', '章内跳转', '最后一章']);
    assert.equal(book.document.paragraphs[0].text, '第一章 春日');
    const text = book.document.paragraphs.map(p => p.text).join('');
    assert.ok(text.includes('English & emoji 😀'));
    assert.ok(!text.includes('不要'));
    assert.ok(book.document.paragraphs.some(p => p.image === book.cover));
    for (const p of book.document.paragraphs) assert.ok(p.text.length <= 400);
    assert.ok(book.characterCount > book.document.paragraphs.at(-1).offset);
    for (const c of book.document.chapters) assert.equal(book.document.paragraphAt(book.document.paragraphs[c.paragraphIndex].offset), c.paragraphIndex);
  });
}

test('native pagination traverses all EPUB chapters and images in both directions, and restores an anchor after reflow', async () => {
  const book = await parse(publication());
  const measure = text => Math.ceil(Array.from(text).length / 18) * 24;
  const paginator = new ReaderPagination(book.document, 320, measure);
  const pages = [await paginator.locate(0)];
  for (;;) {
    const next = await paginator.neighbour(pages.at(-1), 1);
    if (!next) break;
    assert.ok(next.offset > pages.at(-1).offset); pages.push(next);
    assert.ok(pages.length < 100);
  }
  assert.equal(pages.flatMap(p => p.fragments).map(f => f.text).join(''), book.document.paragraphs.map(p => p.text).join(''));
  for (const page of pages) assert.ok(page.fragments.reduce((sum, f) => sum + f.height + f.top + f.bottom, 0) + (page.fragments.length - 1) * ReaderType.paragraphGap <= 320);
  const imagePage = pages.find(p => p.fragments.some(f => f.image));
  assert.ok(imagePage);
  for (let i = pages.length - 1; i > 0; i--) assert.equal((await paginator.neighbour(pages[i], -1)).offset, pages[i - 1].offset);
  const offset = pages[Math.floor(pages.length / 2)].offset + 2;
  const reflowed = await new ReaderPagination(book.document, 400, measure).locate(offset);
  assert.ok(reflowed.offset <= offset && reflowed.endOffset > offset);
});

test('missing or malformed optional TOC falls back to nonempty spine chapters', async () => {
  const files = publication(); delete files['OPS/nav.xhtml']; delete files['OPS/toc.ncx'];
  const book = await parse(files);
  assert.deepEqual(book.document.chapters.map(c => c.title), ['第一章 春日', '第二章 回家']);
});

test('EPUB guide and XHTML/SVG wrappers resolve their declared raster cover', async () => {
  for (const wrapper of ['<img src="images/cover.png"/>', '<svg><image xlink:href="images/cover.png"/></svg>']) {
    const files = publication(2);
    files['OPS/package.opf'] = files['OPS/package.opf'].replace('<meta name="cover" content="cover"/>', '')
      .replace(' properties="cover-image"', '').replace('</manifest>', '<item id="cover-page" href="cover.xhtml" media-type="application/xhtml+xml"/></manifest>')
      .replace('</package>', '<guide><reference type="cover" href="cover.xhtml#front"/></guide></package>');
    files['OPS/cover.xhtml'] = `<html><body>${wrapper}</body></html>`;
    const book = await parse(files);
    assert.equal(book.cover, 'OPS/images/cover.png');
    assert.ok(book.images.includes(book.cover));
  }
});

test('a missing declared cover falls through to a valid guide; broken optional covers leave readable text', async () => {
  const files = publication();
  files['OPS/package.opf'] = files['OPS/package.opf'].replace('<meta name="cover" content="cover"/>', '<meta name="cover" content="missing"/>')
    .replace(' properties="cover-image"', '').replace('</manifest>', '<item id="missing" href="missing.png" media-type="image/png"/></manifest>')
    .replace('</package>', '<guide><reference type="cover" href="images/cover.png"/></guide></package>');
  assert.equal((await parse(files)).cover, 'OPS/images/cover.png');
  files['OPS/package.opf'] = files['OPS/package.opf'].replace('href="images/cover.png"/></guide>', 'href="https://example.test/cover.png"/></guide>');
  const book = await parse(files);
  assert.equal(book.cover, '');
  assert.ok(book.characterCount > 0);
});

test('empty spine files and end-of-file anchors never alias the next chapter', async () => {
  const files = publication();
  files['OPS/package.opf'] = files['OPS/package.opf'].replace('</manifest>', '<item id="empty" href="empty.xhtml" media-type="application/xhtml+xml"/></manifest>')
    .replace('<spine toc="ncx">', '<spine toc="ncx"><itemref idref="empty"/>');
  files['OPS/empty.xhtml'] = '<html><body><p id="empty"/></body></html>';
  files['OPS/text/one.xhtml'] = files['OPS/text/one.xhtml'].replace('</body>', '<p id="trailing"/></body>');
  files['OPS/nav.xhtml'] = files['OPS/nav.xhtml'].replace('<ol>', '<ol><li><a href="empty.xhtml#empty">空白文件</a></li><li><a href="text/one.xhtml#trailing">空白锚点</a></li>');
  const book = await parse(files);
  assert.deepEqual(book.document.chapters.map(c => c.title), ['开始阅读', '章内跳转', '最后一章']);
});

test('entities, CDATA, namespace tags and quotes inside attributes preserve text', () => {
  const tree = EpubXml.parse('<x:root a="x > y &amp; z"><x:p><![CDATA[中文 < hi]]>&#x1F600; &nbsp; &lt;</x:p></x:root>');
  assert.equal(tree.all('root')[0].attr('a'), 'x > y & z');
  assert.equal(tree.all('p')[0].text, '中文 < hi😀 \u00a0 <');
  assert.throws(() => EpubXml.parse('<a><b></a>'), /损坏/);
  assert.throws(() => EpubXml.parse('<!DOCTYPE a [<!ENTITY evil SYSTEM "file:///x">]><a/>'), /损坏/);
});

test('resource references resolve parent directories and encoded names while rejecting external/traversal paths', () => {
  assert.equal(EpubXml.path('OPS/text/chapter.xhtml', '../images/%E5%B0%81%E9%9D%A2.png#x'), 'OPS/images/封面.png');
  for (const href of ['../../../outside', 'https://example.com/x', '/etc/passwd', '..\\x', '%00x']) assert.throws(() => EpubXml.path('OPS/ch.xhtml', href));
});

test('ZIP stored and deflated resources decode identically and corruption is rejected', async () => {
  for (const stored of [true, false]) {
    const archive = new EpubZip(buffer(zip({ '中文.txt': '正文😀' }, stored)));
    assert.equal(await archive.text('中文.txt'), '正文😀');
  }
  const data = zip({ mimetype: 'application/epub+zip' }); data[40] ^= 1;
  await assert.rejects(new EpubZip(buffer(data)).read('mimetype'), /损坏/);
  assert.throws(() => new EpubZip(buffer(Buffer.from('broken'))), /损坏/);
});

test('ZIP traversal, oversized entries, encrypted flags and forged expansion sizes are rejected', async () => {
  for (const name of ['../escape', '/absolute', 'C:/drive', 'a\\b']) assert.throws(() => new EpubZip(buffer(zip({ [name]: 'x' }))));
  const huge = zip({ 'x.txt': 'x' }); const central = huge.indexOf(Buffer.from([0x50, 0x4b, 0x01, 0x02]));
  huge.writeUInt32LE(11 * 1024 * 1024, central + 24);
  assert.throws(() => new EpubZip(buffer(huge)), /过大/);
  const encrypted = zip({ 'x.txt': 'x' }); encrypted.writeUInt16LE(0x801, 6); encrypted.writeUInt16LE(0x801, encrypted.indexOf(Buffer.from([0x50, 0x4b, 0x01, 0x02])) + 8);
  assert.throws(() => new EpubZip(buffer(encrypted)), /加密/);
  const forged = zip({ 'x.txt': 'many bytes' }); forged.writeUInt32LE(1, forged.indexOf(Buffer.from([0x50, 0x4b, 0x01, 0x02])) + 24);
  await assert.rejects(new EpubZip(buffer(forged)).read('x.txt'), /损坏/);
});

test('missing spine content, fixed layouts and encrypted chapters produce actionable errors', async () => {
  const missing = publication(); delete missing['OPS/text/one.xhtml']; await assert.rejects(parse(missing), /损坏/);
  const fixed = publication(); fixed['OPS/package.opf'] = fixed['OPS/package.opf'].replace('</metadata>', '<meta property="rendition:layout">pre-paginated</meta></metadata>');
  await assert.rejects(parse(fixed), /固定排版/);
  const encrypted = publication(); encrypted['META-INF/encryption.xml'] = '<encryption><EncryptedData><CipherData><CipherReference URI="OPS/text/one.xhtml"/></CipherData></EncryptedData></encryption>';
  await assert.rejects(parse(encrypted), /加密保护/);
});
