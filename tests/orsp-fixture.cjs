// Original test content. Run with `node tests/orsp-fixture.cjs`, then hdc rport tcp:8787 tcp:8787.
const http = require('node:http');
const { publication } = require('./epub-fixtures.cjs');
const cover = publication()['OPS/images/cover.png'];
const content = Array.from({ length: 12 }, (_, index) => `第 ${index + 1} 段：春日的光照在书页上。每一页，都有新的风景。书签让我们记住此刻，搜索让我们找回想读的句子。`).join('\n\n');
const chapters = [
  { id: 'spring', title: '第一章 春日', order: 1 },
  { id: 'home', title: '第二章 归途', order: 2 },
  { id: 'night', title: '第三章 夜读', order: 3 }
];
const book = { id: 'spring-reading', title: '春日阅读 · 原生验证', author: 'Origo X 测试书源', coverUrl: '/covers/spring.png', description: '供原生书源、目录、在线阅读与离线保存验收使用的原创测试文本。' };
http.createServer((request, response) => {
  const location = new URL(request.url, 'http://127.0.0.1:8787');
  if (location.pathname === '/covers/spring.png') {
    response.writeHead(200, { 'Content-Type': 'image/png' }); response.end(cover); return;
  }
  let value;
  if (location.pathname === '/.well-known/open-reading-source.json') {
    value = { protocol: 'open-reading-source', protocolVersion: '1.5', id: 'org.origo.native-test', name: 'Origo X 原生测试书源',
      apiBaseUrl: 'http://127.0.0.1:8787/api/', capabilities: ['search', 'detail', 'catalog', 'content'], maxCatalogPageSize: 2 };
  } else if (location.pathname === '/api/v1/search') {
    value = { items: location.searchParams.get('q') ? [book] : [], page: Number(location.searchParams.get('page')), hasMore: false };
  } else if (location.pathname === `/api/v1/books/${book.id}`) {
    value = book;
  } else if (location.pathname === `/api/v1/books/${book.id}/chapters`) {
    const page = Number(location.searchParams.get('page'));
    const pageSize = Number(location.searchParams.get('pageSize'));
    value = { items: chapters.slice((page - 1) * pageSize, page * pageSize), page, hasMore: page * pageSize < chapters.length };
  } else {
    const chapter = chapters.find(chapter => location.pathname === `/api/v1/books/${book.id}/chapters/${chapter.id}`);
    if (chapter) { value = { bookId: book.id, chapterId: chapter.id, contentType: 'text/plain', content: `${chapter.title}\n\n${content}` }; }
  }
  response.writeHead(value ? 200 : 404, { 'Content-Type': 'application/json; charset=utf-8' });
  response.end(JSON.stringify(value ?? { error: { code: 'NOT_FOUND', message: 'not found' } }));
}).listen(8787, '127.0.0.1', () => process.stdout.write('ORSP fixture listening on 127.0.0.1:8787\n'));
