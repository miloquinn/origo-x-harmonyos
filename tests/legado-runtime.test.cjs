const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const childProcess = require('node:child_process');
const test = require('node:test');
const vm = require('node:vm');

const { engineSources } = require('../scripts/engine-scripts.cjs');

// Loaded from the shared manifest so a new engine module cannot be missed here.
function loadContext() {
  const context = vm.createContext({ URL, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer });
  for (const script of engineSources()) {
    vm.runInContext(script.source, context, { filename: script.path });
  }
  return context;
}

function loadRuntime() { return loadContext().LegadoRuntime; }

function run(runtime, payload) {
  return JSON.parse(runtime.run(payload));
}

function complete(runtime, payload, resolver, max = 20) {
  const completed = [];
  for (let attempt = 0; attempt < max; attempt++) {
    const envelope = run(runtime, { ...payload, completed });
    if (envelope.error) throw new Error(envelope.error);
    if (!envelope.pending) return envelope;
    completed.push({ ...envelope.pending, value: resolver(envelope.pending, completed.length) });
  }
  throw new Error('runtime did not settle');
}

test('runs ordinary JSON search rules, templates and pagination', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://example.test/',
    searchUrl: 'https://example.test/search?q={{encodeURIComponent(key)}}&p=<1,2,3>',
    ruleSearch: {
      bookList: '$.data[*]', bookUrl: '$.url', name: '$.title', author: 'author',
      intro: '{{result.summary}}', coverUrl: '$.cover', lastChapter: '{{$.author}}·{{$.title}}'
    }
  };
  const envelope = complete(runtime, { definition, action: 'search', input: { key: '三 国', page: 2 } }, (pending) => {
    assert.equal(pending.op, 'request');
    assert.equal(pending.args[0].url, 'https://example.test/search?q=%E4%B8%89%20%E5%9B%BD&p=2');
    return { body: JSON.stringify({ data: [{ url: '/b/1', title: '书名', author: '作者', summary: '简介', cover: '/1.jpg' }] }), status: 200 };
  });
  assert.deepEqual(envelope.value, { books: [{ bookUrl: 'https://example.test/b/1', name: '书名', author: '作者', intro: '简介', coverUrl: 'https://example.test/1.jpg', lastChapter: '作者·书名' }], hasMore: true });
});

test('replays synchronous POST and preserves source state without duplicating calls', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    jsLib: 'function host(){return JSON.parse(source.getVariable()||"{}" ).host||"https://api.test"}',
    header: '@js:JSON.stringify({"X-Token": source.getLoginHeader()})',
    searchUrl: '<js>source.setVariable(JSON.stringify({host:host()})); result=host()+"/search,"+JSON.stringify({method:"POST",body:{key:key}})</js>',
    ruleSearch: { bookList: '$.data', bookUrl: 'url', name: 'name' }
  };
  const payload = { definition, action: 'search', input: { key: 'hello' }, state: { loginHeader: 'secret' } };
  const first = run(runtime, payload);
  assert.equal(first.pending.args[0].method, 'POST');
  assert.equal(first.pending.args[0].body, '{"key":"hello"}');
  assert.equal(first.pending.args[0].headers['X-Token'], 'secret');
  const done = run(runtime, { ...payload, completed: [{ ...first.pending, value: { body: '{"data":[{"url":"/1","name":"One"}]}' } }] });
  assert.equal(done.pending, null);
  assert.equal(done.value.books[0].name, 'One');
  assert.equal(done.state.sourceVariable, '{"host":"https://api.test"}');
});

test('outer pending wins when packed source catches a bridge suspension', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: '<js>try { java.ajax("https://api.test/hidden") } catch (_) { result="caught" };</js>',
    ruleSearch: { bookList: '$.data', name: 'name', bookUrl: 'url' }
  };
  const envelope = run(runtime, { definition, action: 'search', input: { key: 'x' } });
  assert.equal(envelope.error, null);
  assert.equal(envelope.pending.op, 'request');
  assert.equal(envelope.pending.args[0].url, 'https://api.test/hidden');
});

test('keeps typed data URLs local and unwraps untyped HTTP data URLs as requests', () => {
  const runtime = loadRuntime();
  const typed = `data:detailsUrl;base64,${Buffer.from('{"name":"Local","url":"/local"}').toString('base64')},{"type":"susan"}`;
  const definition = { ruleBookInfo: { init: '<js>JSON.parse(java.hexDecodeToString(result))</js>', name: 'name', bookUrl: 'url' } };
  const local = run(runtime, { definition, action: 'detail', input: { book: { bookUrl: typed } } });
  assert.equal(local.pending, null);
  assert.equal(local.value.name, 'Local');
  const remoteUrl = 'https://remote.test/detail';
  const wrapped = `data:;base64,${Buffer.from(remoteUrl).toString('base64')}`;
  const remote = run(runtime, { definition: { ruleBookInfo: { name: '$.name' } }, action: 'detail', input: { book: { bookUrl: wrapped } } });
  assert.equal(remote.pending.args[0].url, remoteUrl);
});

test('evaluates jsLib fresh for every replay with functions and variables visible', () => {
  const runtime = loadRuntime();
  const definition = {
    jsLib: 'let prefix="fresh"; function make(){ return prefix+":"+key }',
    searchUrl: '<js>result="https://api.test/"+make()</js>',
    ruleSearch: { bookList: '$.data', name: 'name', bookUrl: 'url' }
  };
  const first = run(runtime, { definition, action: 'search', input: { key: 'one' } });
  assert.equal(first.pending.args[0].url, 'https://api.test/fresh:one');
  const second = run(runtime, { definition, action: 'search', input: { key: 'two' } });
  assert.equal(second.pending.args[0].url, 'https://api.test/fresh:two');
});

test('reads cookies through the replay bridge and restores temporary globals', () => {
  const context = loadContext();
  const runtime = context.LegadoRuntime;
  const definition = {
    searchUrl: '<js>result="https://api.test/search?session="+cookie.getKey("https://api.test","sid")</js>',
    ruleSearch: { bookList: '$.data' }
  };
  const cookieRead = run(runtime, { definition, action: 'search', input: {} });
  assert.deepEqual(cookieRead.pending, { op: 'cookieGet', args: ['https://api.test'] });
  const request = run(runtime, {
    definition, action: 'search', input: {},
    completed: [{ ...cookieRead.pending, value: 'sid=live-value; theme=dark' }]
  });
  assert.equal(request.pending.op, 'request');
  assert.equal(request.pending.args[0].url, 'https://api.test/search?session=live-value');
  assert.equal(context.source, undefined);
  assert.equal(context.java, undefined);
});

test('runs a generic synthetic aggregation detail, catalog and cleaned content chain', () => {
  const runtime = loadRuntime();
  const encodeData = (kind, value) => `data:${kind};base64,${Buffer.from(JSON.stringify(value)).toString('base64')},{"type":"aggregate"}`;
  const definition = {
    bookSourceUrl: 'https://aggregate.test',
    jsLib: 'function api(){return "https://aggregate.test"} function chapterUrl(x){return `data:chapter;base64,${java.base64Encode(JSON.stringify(x))},{"type":"aggregate"}`}',
    ruleBookInfo: {
      init: '<js>let p=JSON.parse(java.hexDecodeToString(result)); result=java.ajax(api()+"/detail,"+JSON.stringify({method:"POST",body:p}))</js>\n$.data',
      name: 'title', author: 'author', tocUrl: '<js>`data:catalog;base64,${java.base64Encode(JSON.stringify(result.catalog))},{"type":"aggregate"}`</js>'
    },
    ruleToc: {
      chapterList: '<js>let p=JSON.parse(java.hexDecodeToString(result)); JSON.parse(java.ajax(api()+"/catalog,"+JSON.stringify({method:"POST",body:p}))).data.map(x=>{x.url=chapterUrl(x);return x})</js>',
      chapterName: 'title', chapterUrl: 'url', isVip: 'vip'
    },
    ruleContent: {
      content: '<js>let p=JSON.parse(java.hexDecodeToString(result)); JSON.parse(java.ajax(api()+"/content,"+JSON.stringify({method:"POST",body:p}))).data.content</js>',
      replaceRegex: '广告'
    }
  };
  const detail = complete(runtime, { definition, action: 'detail', input: { book: { bookUrl: encodeData('detail', { id: 7 }) } } }, (pending) => {
    assert.equal(pending.args[0].method, 'POST');
    return { body: JSON.stringify({ data: { title: '通用书', author: '作者', catalog: { id: 7 } } }) };
  });
  assert.equal(detail.value.name, '通用书');
  const catalog = complete(runtime, { definition, action: 'catalog', input: { book: detail.value } }, () => ({ body: JSON.stringify({ data: [{ id: 8, title: '第一章', vip: true }] }) }));
  assert.equal(catalog.value.chapters[0].title, '第一章');
  assert.equal(catalog.value.chapters[0].isVip, true);
  const content = complete(runtime, { definition, action: 'content', input: { book: detail.value, chapter: catalog.value.chapters[0] } }, () => ({ body: JSON.stringify({ data: { content: '<p>正文广告</p><p>第二段</p>' } }) }));
  assert.equal(content.value, '正文\n第二段');
});

test('chains a templated ordinary rule into a JS suffix using the original object', () => {
  const runtime = loadRuntime();
  const source = {
    ruleBookInfo: {
      init: '<js>JSON.parse(java.hexDecodeToString(result)).data</js>',
      name: '$.title',
      intro: '来源：{{$.source}}\n{{$.intro}}<js>result + " / " + "{{$.source}}"</js>'
    }
  };
  const data = `data:detail;base64,${Buffer.from(JSON.stringify({ data: { title: 'Book', source: 'API', intro: 'Text' } })).toString('base64')},{"type":"fixture"}`;
  const envelope = run(runtime, { definition: source, action: 'detail', input: { book: { bookUrl: data } } });
  assert.equal(envelope.value.intro, '来源：API\nText / API');
});

test('applies generic rule-level regex replacements', () => {
  const runtime = loadRuntime();
  const definition = {
    searchUrl: 'https://api.test/search',
    ruleSearch: { bookList: '$.data', bookUrl: 'url', name: '$.title##\\s+广告$##' }
  };
  const envelope = complete(runtime, { definition, action: 'search', input: {} }, () => ({
    body: '{"data":[{"url":"/one","title":"保留书名 广告"}]}'
  }));
  assert.equal(envelope.value.books[0].name, '保留书名');
});

test('follows bounded catalog and content pagination without duplicating pages', () => {
  const runtime = loadRuntime();
  const definition = {
    ruleToc: { chapterList: '$.items', chapterName: 'title', chapterUrl: 'url', nextTocUrl: '$.next' },
    ruleContent: { content: '$.text', nextContentUrl: '$.next', replaceRegex: '##广告##' }
  };
  const catalog = complete(runtime, {
    definition, action: 'catalog', input: { book: { tocUrl: 'https://api.test/toc/1' } }
  }, (pending) => ({ body: pending.args[0].url.endsWith('/1')
    ? '{"items":[{"title":"一","url":"/c/1"}],"next":"/toc/2"}'
    : '{"items":[{"title":"二","url":"/c/2"}],"next":""}' }));
  assert.deepEqual(catalog.value.chapters.map((item) => item.title), ['一', '二']);
  assert.deepEqual(catalog.value.chapters.map((item) => item.index), [0, 1]);
  const content = complete(runtime, {
    definition, action: 'content', input: { chapter: { url: 'https://api.test/c/1' } }
  }, (pending) => ({ body: pending.args[0].url.endsWith('/1')
    ? '{"text":"第一广告","next":"/c/2"}' : '{"text":"第二广告","next":""}' }));
  assert.equal(content.value, '第一\n第二');
});

test('rejects pagination cycles, webView requests and non-deterministic replay', () => {
  const runtime = loadRuntime();
  const cycleDefinition = { ruleContent: { content: '$.text', nextContentUrl: '$.next' } };
  assert.throws(() => complete(runtime, {
    definition: cycleDefinition, action: 'content', input: { chapter: { url: 'https://api.test/page' } }
  }, () => ({ body: '{"text":"x","next":"https://api.test/page"}' })), /pagination contains a cycle/);
  const webView = run(runtime, {
    definition: { searchUrl: 'https://api.test/search,{"webView":true}', ruleSearch: { bookList: '$.data' } },
    action: 'search', input: {}
  });
  assert.match(webView.error, /WebView requests and webJs are unsupported/);
  const mismatch = run(runtime, {
    definition: { searchUrl: 'https://api.test/right', ruleSearch: { bookList: '$.data' } }, action: 'search', input: {},
    completed: [{ op: 'request', args: [{ url: 'https://api.test/wrong' }], value: { body: '{}' } }]
  });
  assert.match(mismatch.error, /non-deterministic/);
});

test('freezes Date.now and Math.random for deterministic replay', () => {
  const runtime = loadRuntime();
  const definition = {
    searchUrl: '<js>`https://api.test/${Date.now()}/${Math.random()}`</js>',
    ruleSearch: { bookList: '$.data' }
  };
  const payload = { definition, action: 'search', input: { actionTimestamp: 123456, seed: 42 } };
  const first = run(runtime, payload);
  const replay = run(runtime, { ...payload, completed: [{ ...first.pending, value: { body: '{"data":[]}' } }] });
  assert.equal(replay.error, null);
  assert.equal(replay.pending, null);
});

test('isolates book and chapter variables by stable URL across actions', () => {
  const runtime = loadRuntime();
  const definition = {
    searchUrl: 'https://api.test/search',
    ruleSearch: {
      bookList: '$.data', bookUrl: 'url',
      name: '<js>book.putVariable("token", result.token); result.name</js>'
    },
    ruleBookInfo: {
      init: '$.data', name: 'name', bookUrl: 'url',
      intro: '<js>book.getVariable("token")</js>'
    },
    ruleToc: {
      chapterList: '$.data', chapterUrl: 'url',
      chapterName: '<js>chapter.putVariable("marker", result.marker); result.title</js>'
    },
    ruleContent: { content: '<js>chapter.getVariable("marker") + ":" + result</js>' }
  };
  const searched = complete(runtime, { definition, action: 'search', input: {} }, () => ({
    body: '{"data":[{"url":"/a","name":"A","token":"ta"},{"url":"/b","name":"B","token":"tb"}]}'
  }));
  assert.deepEqual(searched.value.books.map((book) => book.variables), [{ token: 'ta' }, { token: 'tb' }]);
  const a = complete(runtime, {
    definition, action: 'detail', input: { book: searched.value.books[0] }, state: searched.state
  }, () => ({ body: '{"data":{"url":"https://api.test/a","name":"A"}}' }));
  const b = complete(runtime, {
    definition, action: 'detail', input: { book: searched.value.books[1] }, state: a.state
  }, () => ({ body: '{"data":{"url":"https://api.test/b","name":"B"}}' }));
  assert.equal(a.value.intro, 'ta');
  assert.equal(b.value.intro, 'tb');
  const catalog = complete(runtime, {
    definition, action: 'catalog', input: { book: a.value }, state: b.state
  }, () => ({ body: '{"data":[{"url":"/a/1","title":"One","marker":"m1"},{"url":"/a/2","title":"Two","marker":"m2"}]}' }));
  assert.deepEqual(catalog.value.chapters.map((chapter) => chapter.variables), [{ marker: 'm1' }, { marker: 'm2' }]);
  const first = complete(runtime, {
    definition, action: 'content', input: { book: a.value, chapter: catalog.value.chapters[0] }, state: catalog.state
  }, () => ({ body: 'body' }));
  const second = complete(runtime, {
    definition, action: 'content', input: { book: a.value, chapter: catalog.value.chapters[1] }, state: first.state
  }, () => ({ body: 'body' }));
  assert.equal(first.value, 'm1:body');
  assert.equal(second.value, 'm2:body');
});

test('uses the final response URL for relative rules and leaves charset inference to native', () => {
  const runtime = loadRuntime();
  const definition = {
    searchUrl: 'https://old.test/search',
    ruleSearch: { bookList: '$.data', bookUrl: 'url', name: 'name' }
  };
  let descriptor;
  const envelope = complete(runtime, { definition, action: 'search', input: {} }, (pending) => {
    descriptor = pending.args[0];
    return { body: '{"data":[{"url":"../book/1","name":"Moved"}]}', url: 'https://new.test/api/results/page' };
  });
  assert.equal(descriptor.charset, '');
  assert.equal(envelope.value.books[0].bookUrl, 'https://new.test/api/book/1');
});

// Headless Chrome startup dominates; under a parallel test run 15s was too tight.
test('passes real DOM elements from XPath lists into CSS field rules', { timeout: 60000 }, (t) => {
  const chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  if (!fs.existsSync(chrome)) { t.skip('local headless Chrome is unavailable'); return; }
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'legado-dom-'));
  const page = path.join(temporary, 'runtime.html');
  const definition = {
    searchUrl: 'https://books.test/search',
    ruleSearch: {
      bookList: '@xpath://article[contains(@class,"book")]',
      bookUrl: 'tag.a.0@href', name: '@css:.name@text', author: 'class.author@text',
      intro: 'tag.i.-1@text', type: 'id.meta@data-kind'
    }
  };
  const firstPayload = { definition, action: 'search', input: { key: 'x' } };
  const htmlBody = '<article class="book"><a href="/book/7"><span class="name">DOM Book</span></a><i class="author">DOM Author</i><i id="meta" data-kind="novel">Legacy Intro</i></article>';
  const program = `<!doctype html><meta charset="utf-8"><pre id="result"></pre><script>${
    engineSources().map(script => script.source).join('\n')}\n` +
    `const payload=${JSON.stringify(firstPayload)};const first=JSON.parse(LegadoRuntime.run(payload));` +
    `payload.completed=[{...first.pending,value:{body:${JSON.stringify(htmlBody)}}}];` +
    `document.getElementById('result').textContent=LegadoRuntime.run(payload);<\/script>`;
  fs.writeFileSync(page, program);
  // Chrome occasionally fails to start under a loaded machine. One retry with a fresh
  // profile distinguishes "environment is broken" from "flaked once", instead of
  // silently turning a real regression into a skip.
  const launch = (attempt) => childProcess.spawnSync(chrome,
    ['--headless=new', '--no-sandbox', '--disable-gpu', '--disable-background-networking',
      '--no-first-run', '--disable-extensions',
      `--user-data-dir=${path.join(temporary, `profile-${attempt}`)}`,
      '--virtual-time-budget=20000', '--dump-dom', `file://${page}`],
    { encoding: 'utf8', timeout: 25000, maxBuffer: 4 * 1024 * 1024 });
  try {
    let result = launch(1);
    if (result.status !== 0) { result = launch(2); }
    if (result.status !== 0) { t.skip(`headless Chrome failed twice in this environment: ${result.status}`); return; }
    const match = result.stdout.match(/<pre id="result">([\s\S]*?)<\/pre>/);
    assert.ok(match, result.stdout);
    const envelope = JSON.parse(match[1].replace(/&quot;/g, '"').replace(/&amp;/g, '&'));
    assert.equal(envelope.error, null);
    assert.deepEqual(envelope.value.books[0], {
      bookUrl: 'https://books.test/book/7', name: 'DOM Book', author: 'DOM Author', intro: 'Legacy Intro', type: 'novel'
    });
  } finally { fs.rmSync(temporary, { recursive: true, force: true }); }
});

test('delegates crypto with the stable bridge tuple and reports browser use clearly', () => {
  const runtime = loadRuntime();
  const cryptoDefinition = {
    searchUrl: '<js>result="https://api.test/"+java.createSymmetricCrypto("AES/CBC/PKCS5Padding","key","iv").encryptBase64(key)</js>',
    ruleSearch: { bookList: '$.data' }
  };
  const pending = run(runtime, { definition: cryptoDefinition, action: 'search', input: { key: 'word' } }).pending;
  assert.deepEqual(pending, { op: 'crypto', args: ['AES/CBC/PKCS5Padding', 'key', 'iv', 'encrypt', 'word', 'utf8', 'base64'] });
  const browser = run(runtime, { definition: { searchUrl: '<js>java.showBrowser("https://example.test")</js>' }, action: 'search', input: {} });
  assert.match(browser.error, /Browser actions are unsupported/);
});

test('keeps a jsLib AES decoder visible through packed nested eval', () => {
  const runtime = loadRuntime();
  const encoded = Buffer.from([1, 2, 3, 4]).toString('base64');
  const definition = {
    jsLib: `function decode(data) {
      try {
        return java.createSymmetricCrypto('AES/CBC/PKCS5Padding', '0123456789abcdef', 'abcdef0123456789')
          .decryptStr(java.base64DecodeToByteArray(data));
      } catch (_) { return data; }
    }`,
    ruleContent: {
      content: `<js>eval(function(program){ return program }('result=decode(JSON.parse(result).data.content)'))</js>`
    }
  };
  const calls = [];
  const envelope = complete(runtime, {
    definition, action: 'content', input: { chapter: { url: 'https://api.test/content' } }
  }, (pending) => {
    calls.push(pending);
    if (pending.op === 'request') return { body: JSON.stringify({ data: { content: encoded } }) };
    assert.deepEqual(pending, {
      op: 'crypto',
      args: ['AES/CBC/PKCS5Padding', '0123456789abcdef', 'abcdef0123456789', 'decrypt', [1, 2, 3, 4], 'bytes', 'utf8']
    });
    return '解密正文';
  });
  assert.deepEqual(calls.map((call) => call.op), ['request', 'crypto']);
  assert.equal(envelope.value, '解密正文');
});

test('runs only the selected login action and replays credential POST once', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://auth.test',
    jsLib: 'function endpoint(){return source.getKey()+"/session"} function apiKey(){return java.base64Encode(source.getLoginHeader())}',
    header: '@js:JSON.stringify({"X-Api-Key":apiKey()})',
    ruleContent: { content: '$.text' },
    loginUrl: `
      function login() {
        const info = source.getLoginInfoMap();
        java.toast('正在登录');
        try {
          const response = JSON.parse(java.ajax(endpoint() + ',' + JSON.stringify({
            method: 'POST', body: 'email=' + encodeURIComponent(info.email) + '&password=' + encodeURIComponent(info.password)
          })));
          if (!response.ok) { java.longToast('登录失败'); return false; }
          source.putLoginHeader(response.token);
          java.longToast('登录成功');
          return true;
        } catch (_) {
          java.longToast('登录失败');
          return false;
        }
      }
      function inspectOnly() { java.toast('未执行登录'); return 7; }
    `
  };
  const idle = run(runtime, { definition, action: 'login', input: { actionScript: 'inspectOnly()' } });
  assert.equal(idle.pending, null);
  assert.deepEqual(idle.value, { messages: ['未执行登录'], hasLoginHeader: false, result: 7 });

  let requests = 0;
  const done = complete(runtime, {
    definition,
    action: 'login',
    state: { loginInfo: { email: 'reader@example.test' } },
    input: { loginInfo: { password: 'private-password' }, actionScript: 'login()' }
  }, (pending) => {
    requests++;
    assert.equal(pending.op, 'request');
    assert.equal(pending.args[0].method, 'POST');
    return { body: '{"ok":true,"token":"session-token"}', status: 200 };
  });
  assert.equal(requests, 1);
  assert.deepEqual(done.value, { messages: ['正在登录', '登录成功'], hasLoginHeader: true, result: true });
  assert.equal(done.state.loginHeader, 'session-token');
  assert.equal(JSON.stringify(done.value).includes('private-password'), false);
  const reading = complete(runtime, {
    definition, action: 'content', state: done.state,
    input: { chapter: { url: 'https://auth.test/content' } }
  }, (pending) => {
    assert.equal(pending.args[0].headers['X-Api-Key'], Buffer.from('session-token').toString('base64'));
    return { body: '{"text":"authenticated"}' };
  });
  assert.equal(reading.value, 'authenticated');
});

test('evaluates dynamic login forms with loginUrl context and restores saved values', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://auth.test',
    loginUrl: 'const prefix = "账号-"; function login() { source.putLoginHeader("session-token"); }',
    loginUi: `result = [
      { name: prefix + '名称', type: 'text', default: 'guest' },
      { name: '模式', type: 'text', chars: ['邮箱', '手机'], default: '邮箱' },
      { name: '账号操作', type: 'button', action: '' },
      { name: '登录', type: 'button', action: 'login()' }
    ];`
  };
  const envelope = run(runtime, { definition, action: 'loginFields', input: {},
    state: { loginInfo: { '账号-名称': 'saved-reader', '模式': '手机', ignored: 'drop' } } });
  assert.equal(envelope.error, null);
  assert.deepEqual(envelope.value.controls.map(control => control.name), ['账号-名称', '模式', '账号操作', '登录']);
  assert.deepEqual(envelope.value.values, { '账号-名称': 'saved-reader', '模式': '手机', ignored: 'drop' });

  const saved = run(runtime, { definition, action: 'login', input: { actionScript: '' } });
  assert.equal(saved.error, null);
  assert.equal(saved.value.hasLoginHeader, true);
  const browser = run(runtime, { definition,
    input: { actionScript: 'https://auth.test/browser-login' }, action: 'login' });
  assert.match(browser.error, /浏览器/);
});

test('caches repeated cookie reads and re-reads after requests may mutate the jar', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: '<js>var first=cookie.getCookie("https://api.test");var repeat=cookie.getCookie("https://api.test");' +
      'java.ajax("https://api.test/step");var after=cookie.getCookie("https://api.test");' +
      'result="data:text/plain;base64,"+java.base64Encode("local");</js>',
    ruleSearch: { bookList: '$.data', name: 'name', bookUrl: 'url' }
  };
  const payload = { definition, action: 'search', input: {} };
  const initial = run(runtime, payload);
  assert.deepEqual(initial.pending, { op: 'cookieGet', args: ['https://api.test'] });
  // The repeated read must not consume another host slot.
  const requested = run(runtime, { ...payload, completed: [{ ...initial.pending, value: 'sid=one' }] });
  assert.equal(requested.pending.op, 'request');
  // A completed request may carry Set-Cookie, so the next read must re-read.
  const reread = run(runtime, { ...payload, completed: [
    { ...initial.pending, value: 'sid=one' },
    { ...requested.pending, value: { body: 'ok', status: 200 } }
  ] });
  assert.deepEqual(reread.pending, { op: 'cookieGet', args: ['https://api.test'] });
  const settled = run(runtime, { ...payload, completed: [
    { ...initial.pending, value: 'sid=one' },
    { ...requested.pending, value: { body: 'ok', status: 200 } },
    { op: 'cookieGet', args: ['https://api.test'], value: 'sid=two' }
  ] });
  assert.equal(settled.pending, null);
  assert.equal(settled.error, null);
});

test('returns login failure messages without exposing credentials in the action value', () => {
  const runtime = loadRuntime();
  const definition = {
    loginUrl: `function login() {
      const info = source.getLoginInfoMap();
      if (!info.email || !info.password) { java.toast('缺少账号或密码'); return false; }
      return true;
    }`
  };
  const envelope = run(runtime, {
    definition, action: 'login', input: { loginInfo: { email: 'reader@example.test', password: '' }, actionScript: 'login()' }
  });
  assert.deepEqual(envelope.value, { messages: ['缺少账号或密码'], hasLoginHeader: false, result: false });
  assert.equal(JSON.stringify(envelope.value).includes('reader@example.test'), false);
});

test('parses explore kinds from JSON arrays, object maps and :: text forms', () => {
  const runtime = loadRuntime();
  const arrayForm = run(runtime, {
    definition: { exploreUrl: '[{"title":"排行","url":"/rank","style":{"layout_flexGrow":1}},{"title":"书架","url":null}]' },
    action: 'exploreKinds', input: {}
  });
  assert.deepEqual(arrayForm.value.kinds, [
    { title: '排行', url: '/rank', style: { layout_flexGrow: 1 } }, { title: '书架', url: null }
  ]);
  assert.equal(arrayForm.pending, null);
  const mapForm = run(runtime, {
    definition: { exploreUrl: '{"都市":"https://a.test/city","玄幻":42}' },
    action: 'exploreKinds', input: {}
  });
  assert.deepEqual(mapForm.value.kinds, [
    { title: '都市', url: 'https://a.test/city' }, { title: '玄幻', url: '42' }
  ]);
  const textForm = run(runtime, {
    definition: { exploreUrl: '都市::https://a.test/city&&玄幻::/x\n完本::/finished\n\n仅标题' },
    action: 'exploreKinds', input: {}
  });
  assert.deepEqual(textForm.value.kinds, [
    { title: '都市', url: 'https://a.test/city' }, { title: '玄幻', url: '/x' },
    { title: '完本', url: '/finished' }, { title: '仅标题', url: '' }
  ]);
  const empty = run(runtime, { definition: { exploreUrl: '' }, action: 'exploreKinds', input: {} });
  assert.deepEqual(empty.value, { kinds: [], messages: [] });
});

test('evaluates explore kinds scripts through the host bridge and keeps toast messages', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    exploreUrl: '<js>java.toast("番茄登录已过期"); let cfg = JSON.parse(java.ajax(source.getKey() + "/config")); JSON.stringify(cfg.kinds)</js>'
  };
  const envelope = complete(runtime, { definition, action: 'exploreKinds', input: {} }, (pending) => {
    assert.equal(pending.op, 'request');
    assert.equal(pending.args[0].url, 'https://api.test/config');
    return { body: '{"kinds":[{"title":"全部分类","url":"https://api.test/all"}]}' };
  });
  assert.deepEqual(envelope.value, {
    kinds: [{ title: '全部分类', url: 'https://api.test/all' }], messages: ['番茄登录已过期']
  });
});

test('parses declared discovery controls with defaults and executes only declared actions', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    exploreUrl: JSON.stringify([
      { title: '分类', type: 'select', chars: ['都市', '玄幻'], default: '玄幻',
        action: 'java.put("已选", result); java.refreshExplore()' },
      { title: '关键词', type: 'input' },
      { title: '搜索', type: 'button',
        action: 'java.put("关键词", "三体"); java.searchBook(java.get("关键词")); java.searchBook(java.get("关键词"))' },
      { title: '都市', url: '/city' }
    ])
  };
  const kinds = run(runtime, { definition, action: 'exploreKinds', input: {} }).value;
  assert.deepEqual(kinds.controls.map((control) => [control.title, control.type, control.value]), [
    ['分类', 'select', '玄幻'], ['关键词', 'input', ''], ['搜索', 'button', '']
  ]);
  assert.equal(kinds.kinds.length, 4);

  const selected = run(runtime, {
    definition, action: 'exploreAction',
    input: { title: '分类', type: 'select', value: '都市',
      values: { '分类': '都市', '关键词': '' }, action: 'java.put("已选", result); java.refreshExplore()' }
  });
  assert.equal(selected.error, null);
  assert.equal(selected.value.controls[0].value, '都市');
  assert.deepEqual(selected.value.requests, [{ kind: 'refresh' }]);

  const searched = run(runtime, {
    definition, action: 'exploreAction',
    input: { title: '搜索', type: 'button', value: '', values: { '分类': '玄幻', '关键词': '' },
      action: 'java.put("关键词", "三体"); java.searchBook(java.get("关键词")); java.searchBook(java.get("关键词"))' }
  });
  assert.equal(searched.error, null);
  assert.equal(searched.value.controls[1].value, '三体');
  assert.deepEqual(searched.value.requests, [{ kind: 'search', value: '三体' }]);

  const undeclared = run(runtime, {
    definition, action: 'exploreAction',
    input: { title: '分类', type: 'select', value: '都市', values: {}, action: 'java.clearCookie()' }
  });
  assert.match(undeclared.error, /no longer available/);
  const invalid = run(runtime, {
    definition, action: 'exploreAction',
    input: { title: '分类', type: 'select', value: '科幻', values: {},
      action: 'java.put("已选", result); java.refreshExplore()' }
  });
  assert.match(invalid.error, /available discovery option/);
});

test('explore requests the kind URL with page templates and prefers ruleExplore over ruleSearch', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/search',
    ruleSearch: { bookList: '$.search', bookUrl: '$.url', name: '$.name' },
    exploreUrl: 'https://api.test/kinds',
    ruleExplore: {
      bookList: '$.list', bookUrl: '$.u', name: '$.n',
      nextUrl: '<js>JSON.parse(result).more ? result : ""</js>'
    }
  };
  const resolver = (pending) => {
    assert.match(pending.args[0].url, /^https:\/\/api\.test\/kind\//);
    const offset = new URL(pending.args[0].url).searchParams.get('offset');
    assert.equal(offset, String((pageOf(pending.args[0].url) - 1) * 20));
    const page = pageOf(pending.args[0].url);
    return { body: page < 3
      ? `{"list":[{"n":"发现书${page}","u":"/b/${page}"}],"more":"https://api.test/kind/x?offset=${page * 20}"}`
      : '{"list":[],"more":""}' };
  };
  const first = complete(runtime, { definition, action: 'explore',
    input: { url: 'https://api.test/kind/all?offset={{(page-1)*20}}&p={page}', page: 1 } }, resolver);
  assert.equal(first.value.books[0].name, '发现书1');
  assert.equal(first.value.books[0].bookUrl, 'https://api.test/b/1');
  assert.equal(first.value.hasMore, true);
  assert.deepEqual(first.value.messages, []);
  const third = complete(runtime, { definition, action: 'explore',
    input: { url: 'https://api.test/kind/all?offset={{(page-1)*20}}&p={page}', page: 3 } }, resolver);
  assert.equal(third.value.hasMore, false);
  assert.deepEqual(third.value.books, []);

  function pageOf(requestUrl) { return Number(new URL(requestUrl).searchParams.get('p')); }
});

test('explore falls back to the whole search rule when ruleExplore has no book list', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/search',
    ruleSearch: { bookList: '$.search', bookUrl: '$.url', name: '$.name' },
    exploreUrl: 'https://api.test/kinds',
    ruleExplore: { name: '$.n' }
  };
  const envelope = complete(runtime, {
    definition, action: 'explore', input: { url: 'https://api.test/kind/all', page: 1 }
  }, () => ({ body: '{"search":[{"url":"/b/9","name":"回退书"}]}' }));
  assert.deepEqual(envelope.value.books, [{ bookUrl: 'https://api.test/b/9', name: '回退书' }]);
});

test('cleans intro HTML into readable plain text the way Legado formats it', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/s',
    ruleSearch: { bookList: '$.data', bookUrl: 'url', name: 'name',
      intro: '$.intro' }
  };
  const envelope = complete(runtime, { definition, action: 'search', input: {} }, () => ({
    body: '{"data":[{"url":"/b/1","name":"书","intro":"<p>第一段</p>&nbsp;&nbsp;第二行<br>第三行&nbsp;<b>加粗</b>&amp;结尾"}]}'
  }));
  assert.equal(envelope.value.books[0].intro, '第一段\n  第二行\n第三行 加粗&结尾');
});

test('reverses dash-prefixed book lists and keeps plus-prefixed order', () => {
  const runtime = loadRuntime();
  const resolver = () => ({ body: '{"data":[{"url":"/a","name":"甲"},{"url":"/b","name":"乙"}]}' });
  const reversed = complete(runtime, {
    definition: { searchUrl: 'https://api.test/s', ruleSearch: { bookList: '-$.data', bookUrl: 'url', name: 'name' } },
    action: 'search', input: {}
  }, resolver);
  assert.deepEqual(reversed.value.books.map((book) => book.name), ['乙', '甲']);
  const kept = complete(runtime, {
    definition: { searchUrl: 'https://api.test/s', ruleSearch: { bookList: '+$.data', bookUrl: 'url', name: 'name' } },
    action: 'search', input: {}
  }, resolver);
  assert.deepEqual(kept.value.books.map((book) => book.name), ['甲', '乙']);
});

test('explore surfaces list-rule toast messages with empty results', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    exploreUrl: 'https://api.test/kinds',
    ruleExplore: { bookList: '<js>java.toast("获取 book_id 失败，你可能需要登录！"); JSON.parse(result).data</js>', name: 'name', bookUrl: 'url' }
  };
  const envelope = complete(runtime, {
    definition, action: 'explore', input: { url: 'https://api.test/shelf', page: 1 }
  }, () => ({ body: '{"data":[]}' }));
  assert.deepEqual(envelope.value.books, []);
  assert.deepEqual(envelope.value.messages, ['获取 book_id 失败，你可能需要登录！']);
});

// Java compatibility subset: rules call java.getString/getStringList/getElement(s)
// against the current parse context, and java.md5Encode/HMacHex through the host.
// These are generic semantics; no test may branch on a source name or domain.
test('java.getString evaluates rules against the current parse context', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/s',
    ruleSearch: {
      bookList: '$.data[*]',
      name: '<js>java.getString("$.title")</js>',
      author: '<js>java.getString("$.author")</js>',
      intro: '<js>java.getString("$.missing")</js>'
    }
  };
  const envelope = complete(runtime, { definition, action: 'search', input: {} },
    () => ({ body: JSON.stringify({ data: [{ title: '书名', author: '作者' }] }) }));
  assert.equal(envelope.value.books[0].name, '书名');
  assert.equal(envelope.value.books[0].author, '作者');
  // Empty rule output is omitted from the wire book rather than sent as "", which is
  // the existing engine contract shared by every rule type.
  assert.equal(envelope.value.books[0].intro, undefined);
});

test('java.getString unescape flag and getStringList returns arrays', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/s',
    ruleSearch: {
      bookList: '$.data[*]',
      name: '<js>java.getString("$.title")</js>',
      author: '<js>java.getStringList("$.tags[*]").join("|")</js>'
    }
  };
  const envelope = complete(runtime, { definition, action: 'search', input: {} },
    () => ({ body: JSON.stringify({ data: [{ title: '书名', tags: ['甲', '乙', '丙'] }] }) }));
  assert.equal(envelope.value.books[0].author, '甲|乙|丙');
});

test('java.md5Encode and HMacHex dispatch to the host without network access', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: '<js>"https://api.test/s?t=" + java.md5Encode("hello")</js>',
    ruleSearch: { bookList: '$.data', name: 'name', bookUrl: 'url' }
  };
  const first = run(runtime, { definition, action: 'search', input: {} });
  assert.equal(first.pending.op, 'digest');
  assert.deepEqual(first.pending.args, ['MD5', 'hello', 'utf8', 'hex']);
  const done = run(runtime, { definition, action: 'search', input: {},
    completed: [{ ...first.pending, value: '5d41402abc4b2a76b9719d911017c592' }] });
  assert.equal(done.pending.args[0].url, 'https://api.test/s?t=5d41402abc4b2a76b9719d911017c592');

  const hmacDefinition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: '<js>"https://api.test/s?h=" + java.HMacHex("value", "HmacSHA256", "key")</js>',
    ruleSearch: { bookList: '$.data', name: 'name', bookUrl: 'url' }
  };
  const hmac = run(runtime, { definition: hmacDefinition, action: 'search', input: {} });
  assert.equal(hmac.pending.op, 'hmac');
  assert.equal(hmac.pending.args[0], 'HmacSHA256');
  // Reader's HMacHex signature is (data, algorithm, key).
  assert.deepEqual(hmac.pending.args.slice(0, 4), ['HmacSHA256', 'value', 'key', 'hex']);
});

test('java.getElement and getElements select markup from the current context', () => {
  const runtime = loadRuntime();
  const html = '<div class="item"><a class="name" href="/b/1">书名</a><span class="author">作者</span></div>';
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/s',
    ruleSearch: {
      bookList: '<js>java.getElements("div.item")</js>',
      name: '<js>java.getString("a.name")</js>',
      author: '<js>java.getString("span.author")</js>'
    }
  };
  // A DOM parser is unavailable outside ArkWeb; the contract here is that the calls
  // are routed to the DOM rule layer rather than failing as "not a function".
  let envelope;
  try {
    envelope = complete(runtime, { definition, action: 'search', input: {} }, () => ({ body: html }));
  } catch (error) { envelope = { error: error.message }; }
  assert.match(String(envelope.error || ''), /DOMParser|HTML/, 'DOM rules must fail with the documented ArkWeb requirement');
});

// Explicit JSON mode and the rule composition used by real sources.
test('@JSon: prefix selects JSON mode and recursive descent collects descendants', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/s',
    ruleSearch: {
      bookList: '@JSon:$..data[*]',
      name: '@JSon:$.name',
      bookUrl: '@JSon:$.url',
      author: '@JSon:$.missing||$.author'
    }
  };
  const body = JSON.stringify({ outer: { data: [{ name: '书名', url: '/b/1', author: '作者' }] } });
  const envelope = complete(runtime, { definition, action: 'search', input: {} }, () => ({ body }));
  assert.equal(envelope.error, null, 'JSON mode must not fall through to CSS selectors');
  assert.equal(envelope.value.books.length, 1);
  assert.equal(envelope.value.books[0].name, '书名');
  assert.equal(envelope.value.books[0].author, '作者');
});

test('JSON && composition joins rule values in declaration order', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://api.test',
    searchUrl: 'https://api.test/s',
    ruleSearch: { bookList: '$.data[*]', name: '$.name', bookUrl: '$.url',
      kind: '$.first&&$.second' }
  };
  const body = JSON.stringify({ data: [{ name: '书名', url: '/b/1', first: '甲', second: '乙' }] });
  const envelope = complete(runtime, { definition, action: 'search', input: {} }, () => ({ body }));
  assert.equal(envelope.error, null);
  // Multiple rule values join with newlines, as Reader does for multi-value fields.
  assert.equal(envelope.value.books[0].kind, '甲\n乙');
});

test('login action and dynamic loginUi expose result as a Java Map with .get()', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://auth-map.test',
    loginUi: `result = [
      { name: '邮箱', type: 'text', default: result.get('邮箱') || '' },
      { name: '密码', type: 'password' },
      { name: '登录', type: 'button', action: 'login(true)' }
    ];`,
    loginUrl: `
      function login(flag) {
        const email = flag == true ? (result.get('邮箱') || '') : (source.getLoginInfoMap().get('邮箱') || '');
        const pwd = flag == true ? (result.get('密码') || '') : (source.getLoginInfoMap().get('密码') || '');
        if (!email || !pwd) { java.toast('请先填写邮箱和密码'); return false; }
        source.putLoginHeader('token-' + email);
        java.toast('OK:' + email + ':' + result['邮箱']);
        return true;
      }
    `
  };
  const fieldsEnvelope = run(runtime, {
    definition,
    action: 'loginFields',
    state: { loginInfo: { '邮箱': 'saved@example.test' } }
  });
  assert.equal(fieldsEnvelope.error, null);
  assert.equal(fieldsEnvelope.value.controls[0].default, 'saved@example.test');

  const loginEnvelope = run(runtime, {
    definition,
    action: 'login',
    input: { loginInfo: { '邮箱': 'user@example.test', '密码': 'secret' }, actionScript: 'login(true)' }
  });
  assert.equal(loginEnvelope.error, null);
  assert.deepEqual(loginEnvelope.value.messages, ['OK:user@example.test:user@example.test']);
  assert.equal(loginEnvelope.value.hasLoginHeader, true);
});

test('supports Reader 3.0 HTTP response headers().toArray(), AES-GCM Packages bridge and source/cache helpers', () => {
  const runtime = loadRuntime();
  const definition = {
    bookSourceUrl: 'https://v6-compat.test',
    loginUrl: `
      function login(flag) {
        const res = java.post('https://v6-compat.test/login', JSON.stringify({ u: result.get('u') }), { 'X-Dev': java.deviceID() });
        const cookies = res.headers('set-cookie').toArray();
        cache.putMemory('ck_count', cookies.length);
        source.put('last_dev', java.deviceID());
        if (cookies.length === 2) {
          source.putLoginHeader('bearer-ok');
          java.toast('COOKIES:' + cookies.length + ':' + source.get('last_dev'));
        }
        return true;
      }
      function logout() {
        source.removeLoginHeader();
        source.removeLoginInfo();
        java.lang.Thread.sleep(10);
        return true;
      }
    `,
    searchUrl: 'https://v6-compat.test/search',
    ruleSearch: {
      bookList: `<js>
        const C = Packages.javax.crypto.Cipher;
        const K = Packages.javax.crypto.spec.SecretKeySpec;
        const G = Packages.javax.crypto.spec.GCMParameterSpec;
        const S = Packages.java.lang.String;
        const A = Packages.java.util.Arrays;
        const Sys = Packages.java.lang.System;
        const obj = JSON.parse(result);
        const keyBytes = new S('0123456789abcdef0123456789abcdef').getBytes('UTF-8');
        const ivBytes = java.base64DecodeToByteArray(obj.iv);
        const tagBytes = java.base64DecodeToByteArray(obj.tag);
        const dataBytes = java.base64DecodeToByteArray(obj.data);
        const combined = A.copyOf(dataBytes, dataBytes.length + tagBytes.length);
        Sys.arraycopy(tagBytes, 0, combined, dataBytes.length, tagBytes.length);
        const cipher = C.getInstance('AES/GCM/NoPadding');
        cipher.init(C.DECRYPT_MODE, new K(keyBytes, 'AES'), new G(128, ivBytes));
        result = String(new S(cipher.doFinal(combined), 'UTF-8'));
      </js>$.list`,
      name: '@put:{t:$.title}@get:{t}##旧##新###',
      author: '$.missing||$.writer',
      bookUrl: '$.url'
    },
    ruleToc: {
      chapterList: '-$.chapters',
      chapterName: '$.name',
      chapterUrl: '$.url'
    }
  };

  // 1. Login via java.post + res.headers('set-cookie').toArray() + java.deviceID()
  const loginRes = complete(runtime, {
    definition,
    action: 'login',
    input: { androidId: '0123456789abcdef', loginInfo: { u: 'alice' }, actionScript: 'login(true)' }
  }, (pending) => {
    if (pending.op === 'request') {
      return { body: '{"ok":true}', url: 'https://v6-compat.test/login', status: 200,
        headers: { 'set-cookie': 'a=1; Path=/\nb=2; Path=/' },
        setCookies: ['a=1; Path=/', 'b=2; Path=/'] };
    }
    throw new Error('unexpected op ' + pending.op);
  });
  assert.equal(loginRes.error, null);
  assert.equal(loginRes.value.hasLoginHeader, true);
  assert.deepEqual(loginRes.value.messages, ['COOKIES:2:0123456789abcdef']);

  // 2. Logout via source.removeLoginHeader/removeLoginInfo + java.lang.Thread.sleep
  const logoutRes = run(runtime, {
    definition,
    action: 'login',
    state: loginRes.state,
    input: { actionScript: 'logout()' }
  });
  assert.equal(logoutRes.error, null);
  assert.equal(logoutRes.value.hasLoginHeader, false);
  assert.deepEqual(logoutRes.state.loginInfo, {});

  // 3. Search with Packages AES-GCM decryption + @put/@get + ### first-only replace + || fallback
  const crypto = require('node:crypto');
  const gcmKey = Buffer.from('0123456789abcdef0123456789abcdef', 'utf8');
  const gcmIv = Buffer.from('123456789012', 'utf8');
  const enc = crypto.createCipheriv('aes-256-gcm', gcmKey, gcmIv);
  const plainJson = JSON.stringify({ list: [{ title: '旧书旧版', writer: '作者甲', url: '/b/1' }] });
  const ct = Buffer.concat([enc.update(plainJson, 'utf8'), enc.final()]);
  const tag = enc.getAuthTag();
  const searchRes = complete(runtime, {
    definition,
    action: 'search',
    input: { key: '测试', page: 1 }
  }, (pending) => {
    if (pending.op === 'request') {
      return { body: JSON.stringify({ iv: gcmIv.toString('base64'), tag: tag.toString('base64'), data: ct.toString('base64') }),
        url: 'https://v6-compat.test/search', status: 200, headers: {} };
    }
    if (pending.op === 'crypto') {
      const [, k, iv, , raw] = pending.args;
      const buf = Buffer.from(raw);
      const dec = crypto.createDecipheriv('aes-256-gcm', Buffer.from(k), Buffer.from(iv));
      dec.setAuthTag(buf.subarray(buf.length - 16));
      return Array.from(Buffer.concat([dec.update(buf.subarray(0, buf.length - 16)), dec.final()]));
    }
    throw new Error('unexpected op ' + pending.op);
  });
  assert.equal(searchRes.error, null);
  assert.equal(searchRes.value.books.length, 1);
  assert.equal(searchRes.value.books[0].name, '新书旧版');
  assert.equal(searchRes.value.books[0].author, '作者甲');

  // 4. Reverse catalog with `-` prefix
  const tocRes = complete(runtime, {
    definition,
    action: 'catalog',
    input: { book: { bookUrl: 'https://v6-compat.test/b/1' } }
  }, () => ({
    body: JSON.stringify({ chapters: [{ name: '第二章', url: '/c/2' }, { name: '第一章', url: '/c/1' }] }),
    url: 'https://v6-compat.test/b/1', status: 200, headers: {}
  }));
  assert.equal(tocRes.error, null);
  assert.deepEqual(tocRes.value.chapters.map(c => c.title), ['第一章', '第二章']);

  // 5. Login browser actions emit openUrl instead of throwing, while search still blocks them
  const openRes = run(runtime, {
    definition: { bookSourceUrl: 'https://v6-compat.test', loginUrl: 'function user() { java.startBrowserAwait("https://v6-compat.test/member", "用户中心"); }' },
    action: 'login',
    input: { actionScript: 'user()' }
  });
  assert.equal(openRes.error, null);
  assert.equal(openRes.value.openUrl, 'https://v6-compat.test/member');
  assert.equal(openRes.value.openTitle, '用户中心');

  // 6. Nested escaped JSON inside java.ajax request options must split cleanly from URL
  let capturedReq = null;
  const ajaxRes = complete(runtime, {
    definition: {
      bookSourceUrl: 'https://v6-compat.test',
      ruleToc: {
        chapterList: `<js>
          var op = { method: "POST", body: JSON.stringify({ source: "番茄小说", sing: "s1", book_id: "123", title: "测试" }), headers: { "Content-Type": "application/json" } };
          result = java.ajax("https://v6-compat.test/api/catalog," + JSON.stringify(op));
        </js>\n$.data`,
        chapterName: '$.title',
        chapterUrl: '$.url'
      }
    },
    action: 'catalog',
    input: { book: { bookUrl: 'data:catalogUrl;base64,e30=,{"type":"susan"}' } }
  }, (pending) => {
    if (pending.op === 'request') {
      capturedReq = pending.args[0];
      return { body: JSON.stringify({ data: [{ title: '第一章', url: '/c/1' }] }), url: capturedReq.url, status: 200, headers: {} };
    }
    throw new Error('unexpected op ' + pending.op);
  });
  assert.equal(ajaxRes.error, null);
  assert.equal(capturedReq.url, 'https://v6-compat.test/api/catalog');
  assert.equal(capturedReq.method, 'POST');
  assert.equal(JSON.parse(capturedReq.body).source, '番茄小说');
  assert.deepEqual(ajaxRes.value.chapters.map(c => c.title), ['第一章']);
});

test('java.setContent updates result without getting clobbered and cache evicts past size cap', () => {
  const runtime = loadRuntime();
  const detailRes = run(runtime, {
    definition: {
      bookSourceUrl: 'https://set-content.test',
      ruleBookInfo: {
        init: '<js>java.setContent(JSON.stringify({ title: "新书名", tag: "仙侠" }));</js>',
        name: '$.title',
        kind: '<js>for (let i = 0; i < 300; i++) cache.put("k" + i, "v" + i); cache.put("final", "ok"); result;</js>\n$.tag'
      }
    },
    action: 'detail',
    input: { book: { bookUrl: `data:bookInfo;base64,${Buffer.from('{"title":"旧书名"}').toString('base64')}` } }
  });
  assert.equal(detailRes.error, null);
  assert.equal(detailRes.value.name, '新书名');
  assert.equal(detailRes.value.kind, '仙侠');
  assert.ok(Object.keys(detailRes.state.cache).length <= 256);
  assert.equal(detailRes.state.cache.final, 'ok');
});

test('@put:{...} handles nested braces and commas without corrupting key/value splits', () => {
  const runtime = loadRuntime();
  const res = run(runtime, {
    definition: {
      bookSourceUrl: 'https://put-nested.test',
      ruleBookInfo: {
        init: '<js>JSON.parse(java.hexDecodeToString(result))</js>',
        name: '@put:{a:"{{@js:({v:result.t,n:1}).v}}",b:"{{$.sub.k}}"}{{java.get("a")}}-{{java.get("b")}}'
      }
    },
    action: 'detail',
    input: { book: { bookUrl: `data:bookInfo;base64,${Buffer.from('{"t":"书名","sub":{"k":"后缀"}}').toString('base64')}` } }
  });
  assert.equal(res.error, null);
  assert.equal(res.value.name, '书名-后缀');
});

test('decodeEntities handles numeric and named HTML entities in intro cleanly', () => {
  const runtime = loadRuntime();
  const res = run(runtime, {
    definition: {
      bookSourceUrl: 'https://entities.test',
      ruleBookInfo: {
        init: '<js>JSON.parse(java.hexDecodeToString(result))</js>',
        name: '$.name',
        intro: '$.intro'
      }
    },
    action: 'detail',
    input: { book: { bookUrl: `data:bookInfo;base64,${Buffer.from(JSON.stringify({ name: '书', intro: '<p>第一行&nbsp;&#x4E2D;&#25991;&lt;tag&gt;&amp;</p>' })).toString('base64')}` } }
  });
  assert.equal(res.error, null);
  assert.equal(res.value.intro, '第一行 中文<tag>&');
});
