const http = require('node:http');
const fs = require('node:fs');

function createFixture(sourcePath) {
  return http.createServer((request, response) => {
    const target = new URL(request.url, 'http://localhost');
    response.setHeader('Content-Type', 'application/json; charset=utf-8');
    if (target.pathname === '/original.json' && sourcePath) {
      response.end(fs.readFileSync(sourcePath)); return;
    }
    if (request.headers['x-native-legado'] !== 'fixture') {
      response.writeHead(403); response.end(JSON.stringify({ error: 'missing fixture header' })); return;
    }
    if (target.pathname === '/legado/html-search') {
      response.setHeader('Content-Type', 'text/html; charset=utf-8');
      response.end('<article class="book"><a href="/book/7"><span class="name">原生 HTML 书籍</span></a><i class="author">开元阅读</i></article>'); return;
    }
    let body = '';
    request.on('data', chunk => { body += chunk; if (body.length > 8192) request.destroy(); });
    request.on('end', () => {
      let data;
      if (target.pathname === '/legado/login') {
        try {
          const credentials = JSON.parse(body);
          data = credentials.user === 'fixture-user' && credentials.password === 'fixture-password' ?
            { session: 'fixture-session', message: '测试登录成功' } : { message: '测试账号或密码错误' };
        } catch (_) { data = { message: '测试登录数据无效' }; }
      }
      if (target.pathname === '/legado/probe') data = { ok: true };
      if (target.pathname === '/legado/search') data = { data: [{ id: 'native', title: '原生通用书源验收', author: '开元阅读' }] };
      if (target.pathname === '/legado/kinds') data = { notice: '原生发现提示', categories: ['本周最热', '完本精选'] };
      if (target.pathname === '/legado/explore') data = { data: [{ id: 'explore', title: '原生发现书籍', author: '开元阅读' }] };
      if (target.pathname === '/legado/details') data = { data: { id: 'native', title: '原生通用书源验收', author: '开元阅读', intro: 'NetworkKit详情' } };
      if (target.pathname === '/legado/catalog') data = { data: [{ id: 'c1', title: '第一章 原生桥' }, { id: 'c2', title: '第二章 离线阅读' }] };
      if (!data) { response.writeHead(404); data = { error: 'unknown fixture endpoint' }; }
      response.end(JSON.stringify(data));
    });
  });
}
if (require.main === module) {
  const sourcePath = process.argv[2];
  createFixture(sourcePath).listen(8788, '127.0.0.1', () => console.log('Legado native fixture ready on 127.0.0.1:8788'));
}
module.exports = { createFixture };
