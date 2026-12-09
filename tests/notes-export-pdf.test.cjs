const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function loadCombined(files, exports) {
  const combined = files.map((file) => readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?from\s+['"][^'"]+['"];\r?\n/gm, '')
    .replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '')
    .replace(/@Trace /g, '')
    .replace(/^\s*@Computed\r?\n/gm, '')).join('\n\n');
  return new Function(stripTypeScriptTypes(combined, { mode: 'transform' }) + `\nreturn { ${exports} };`)();
}

const {
  BookItem,
  ReadingBookmark,
  ReadingNote,
  ReadingNoteCatalog,
  ReadingExportService,
  normalizeNoteType,
  normalizeNoteColor,
  formatBookFormat,
  formatDurationMinutes
} = loadCombined(
  [
    'core/library/BookItem.ets',
    'core/library/ReadingBookmark.ets',
    'core/reading/ReadingNoteModels.ets',
    'core/backup/ReadingExportService.ets'
  ],
  'BookItem, ReadingBookmark, ReadingNote, ReadingNoteCatalog, ReadingExportService, normalizeNoteType, normalizeNoteColor, formatBookFormat, formatDurationMinutes'
);

test('ReadingNote 规范化类型、颜色并支持序列化往返', () => {
  assert.equal(normalizeNoteType('underline'), 'underline');
  assert.equal(normalizeNoteType('note'), 'note');
  assert.equal(normalizeNoteType('unknown'), 'highlight');
  assert.equal(normalizeNoteColor('8fd3a8'), '#8FD3A8');
  assert.equal(normalizeNoteColor('invalid'), '#F6D365');

  const original = new ReadingNote('n1', 'book-a', '百年孤独', '第一章', '多年以后', '经典开头', 'highlight', '8cc5f8', 120, 1000, 2000);
  const restored = ReadingNote.fromRecord(original.toRecord());
  assert.ok(restored);
  assert.equal(restored.id, 'n1');
  assert.equal(restored.color, '#8CC5F8');
  assert.equal(restored.note, '经典开头');

  const edited = restored.withEdit('更新后的批注', 'note', '#C3A6F5', 3000);
  assert.equal(edited.type, 'note');
  assert.equal(edited.note, '更新后的批注');
  assert.equal(edited.updatedAt, 3000);
});

test('ReadingNoteCatalog 支持关键词/类型/书籍组合筛选与统计', () => {
  const notes = [
    new ReadingNote('n1', 'b1', '三体', '第一章', '给岁月以文明', '震撼', 'highlight', '#F6D365', 10, 1000, 1000),
    new ReadingNote('n2', 'b1', '三体', '第二章', '弱小和无知不是生存的障碍', '傲慢才是', 'underline', '#8FD3A8', 20, 2000, 3000),
    new ReadingNote('n3', 'b2', '人类简史', '第三章', '想象的共同体', '核心概念', 'note', '#8CC5F8', 30, 1500, 2000)
  ];

  const stats = ReadingNoteCatalog.stats(notes);
  assert.deepEqual(stats, { total: 3, highlights: 1, underlines: 1, notes: 1, books: 2 });

  const byBook = ReadingNoteCatalog.filter(notes, '', 'all', 'b1');
  assert.deepEqual(byBook.map((item) => item.id), ['n2', 'n1']);

  const byType = ReadingNoteCatalog.filter(notes, '', 'underline', '');
  assert.deepEqual(byType.map((item) => item.id), ['n2']);

  const byQuery = ReadingNoteCatalog.filter(notes, '共同体', 'all', '');
  assert.deepEqual(byQuery.map((item) => item.id), ['n3']);

  const md = ReadingNoteCatalog.toMarkdown(notes, '测试笔记');
  assert.match(md, /# 测试笔记/);
  assert.match(md, /## 三体/);
  assert.match(md, /\[下划线\] 第二章/);

  const json = JSON.parse(ReadingNoteCatalog.toJsonExport(notes, '2026-12-08T00:00:00.000Z'));
  assert.equal(json.count, 3);
  assert.equal(json.notes[0].id, 'n2');
});

test('BookItem 正确识别 PDF 为本地电子书并暴露 isPdf()', () => {
  const pdfBook = new BookItem('深入理解计算机系统', 'Bryant', 0.5, '#111', '#222', 'id-pdf', 'id-pdf.pdf', 'pdf', 100, 50);
  const txtBook = new BookItem('普通文本', '作者', 0.2, '#111', '#222', 'id-txt', 'id-txt.txt', 'utf-8', 500, 100);
  assert.equal(pdfBook.mediaType, 'ebook');
  assert.equal(pdfBook.isPdf(), true);
  assert.equal(txtBook.isPdf(), false);
  assert.equal(formatBookFormat('demo.pdf'), 'PDF');
  assert.equal(formatBookFormat('demo.epub'), 'EPUB');
  assert.equal(formatBookFormat('demo.txt'), 'TXT');
  assert.equal(formatDurationMinutes(3900), '1 小时 5 分钟');
});

test('ReadingExportService 生成完整的 Markdown 与 JSON 阅读数据导出', () => {
  const books = [
    new BookItem('三体', '刘慈欣', 0.45, '#111', '#222', 'b1', 'b1.epub', 'epub', 1000, 450),
    new BookItem('设计模式', 'GoF', 0.8, '#111', '#222', 'b2', 'b2.pdf', 'pdf', 200, 160)
  ];
  const bookmarks = [new ReadingBookmark('b1', 450, '第五章', '红岸基地', 1700000000000)];
  const notes = [new ReadingNote('n1', 'b1', '三体', '第一章', '给岁月以文明', '好句', 'highlight', '#F6D365', 100, 1700000000000, 1700000000000)];
  const summary = { totalSeconds: 7260, totalPages: 128, streakDays: 5 };

  const md = ReadingExportService.buildMarkdown(books, bookmarks, notes, summary, '2026-12-08T01:00:00Z');
  assert.match(md, /# 元知阅读数据导出/);
  assert.match(md, /2 小时 1 分钟/);
  assert.match(md, /128 页/);
  assert.match(md, /设计模式.*PDF.*80%/);
  assert.match(md, /## 书签记录/);
  assert.match(md, /## 划线与笔记/);

  const payload = JSON.parse(ReadingExportService.buildJson(books, bookmarks, notes, summary, '2026-12-08T01:00:00Z'));
  assert.equal(payload.books.length, 2);
  assert.equal(payload.books[1].format, 'PDF');
  assert.equal(payload.bookmarks.length, 1);
  assert.equal(payload.notes.length, 1);
});

test('BackupValidation 支持 PDF 书籍与可选划线笔记清单', () => {
  const { BackupValidation } = loadCombined(
    ['core/backup/BackupManifest.ets'],
    'BackupValidation'
  );
  const id = 'a'.repeat(64);
  const pdfBook = {
    id,
    fileName: `${id}.pdf`,
    title: '编译原理',
    author: 'Aho',
    readOffset: 12,
    characterCount: 300,
    customCoverPath: `${id}.cover.jpg`
  };
  const manifest = {
    format: 'origo-harmony-library',
    version: 2,
    createdAt: 1700000000000,
    books: [pdfBook],
    bookmarks: [],
    reading: [],
    notes: [
      {
        id: 'n1',
        bookId: id,
        bookTitle: '编译原理',
        chapter: '第 13 页',
        excerpt: 'PDF 第 13 页',
        note: '词法分析要点',
        type: 'note',
        color: '#F6D365',
        offset: 12,
        createdAt: 1700000000000,
        updatedAt: 1700000000000
      }
    ]
  };
  const parsed = BackupValidation.parse(JSON.stringify(manifest));
  assert.equal(parsed.books[0].fileName, `${id}.pdf`);
  assert.equal(parsed.notes.length, 1);
  assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, notes: 'bad' })));
  assert.throws(() => BackupValidation.parse(JSON.stringify({ ...manifest, books: [{ ...pdfBook, fileName: `${id}.mobi` }] })));
});

test('ReadingNoteStore.mergeRecords 按 id 去重并保留较新修改', async () => {
  let saved = '';
  const prefs = {
    get: async () => saved,
    put: async (_k, v) => { saved = v; },
    flush: async () => {}
  };
  const src = [
    'core/reading/ReadingNoteModels.ets',
    'core/reading/ReadingNoteStore.ets'
  ].map((file) => readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?from\s+['"][^'"]+['"];\r?\n/gm, '')
    .replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '')
    .replace(/@Trace /g, '')).join('\n\n');
  const { ReadingNoteStore, ReadingNote } = new Function(
    'preferences',
    stripTypeScriptTypes(src, { mode: 'transform' }) + '\nreturn { ReadingNoteStore, ReadingNote };'
  )({ getPreferences: async () => prefs });

  const store = new ReadingNoteStore();
  await store.initialize({});
  store.notes = [
    new ReadingNote('n1', 'b1', '三体', '第一章', '旧摘录', '旧批注', 'highlight', '#F6D365', 10, 1000, 2000),
    new ReadingNote('n2', 'b1', '三体', '第二章', '保留较新', '本地更新', 'note', '#8FD3A8', 20, 1000, 5000)
  ];
  const added = await store.mergeRecords([
    { id: 'n1', bookId: 'b1', bookTitle: '三体', chapter: '第一章', excerpt: '旧摘录', note: '远端更新', type: 'note', color: '#8CC5F8', offset: 10, createdAt: 1000, updatedAt: 4000 },
    { id: 'n2', bookId: 'b1', bookTitle: '三体', chapter: '第二章', excerpt: '保留较新', note: '远端旧版', type: 'note', color: '#8FD3A8', offset: 20, createdAt: 1000, updatedAt: 3000 },
    { id: 'n3', bookId: 'b2', bookTitle: '编译原理', chapter: '第 1 页', excerpt: '新增', note: '笔记', type: 'highlight', color: '#F5A9B8', offset: 0, createdAt: 1000, updatedAt: 6000 }
  ]);
  assert.equal(added, 1);
  assert.equal(store.notes.length, 3);
  assert.equal(store.notes.find((n) => n.id === 'n1').note, '远端更新');
  assert.equal(store.notes.find((n) => n.id === 'n2').note, '本地更新');
  assert.equal(store.notes[0].id, 'n3');
});
