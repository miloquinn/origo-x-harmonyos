const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function deferred() {
  let resolvePromise;
  let rejectPromise;
  const promise = new Promise((resolve, reject) => {
    resolvePromise = resolve;
    rejectPromise = reject;
  });
  return { promise, resolve: resolvePromise, reject: rejectPromise };
}

async function eventually(assertion, timeout = 250) {
  const started = Date.now();
  while (true) {
    try { return assertion(); }
    catch (error) {
      if (Date.now() - started >= timeout) throw error;
      await new Promise(resolvePromise => setTimeout(resolvePromise, 2));
    }
  }
}

function fixture(initialSession) {
  const nativeSetTimeout = setTimeout;
  const nativeClearTimeout = clearTimeout;
  const nativeSetInterval = setInterval;
  const nativeClearInterval = clearInterval;
  const writes = [];
  const records = new Map();
  const transports = [];
  const loadUrls = [];
  const actions = [];
  const sessionKey = 'source-session';
  let writeHook = async () => {};
  let handler = async payload => ({ value: payload.action, state: payload.state });
  let arkWebStringResult = false;

  if (initialSession) records.set(sessionKey, JSON.stringify(initialSession));

  class MockCookies {
    constructor() { this.values = {}; }
    restore(raw) {
      const parsed = JSON.parse(raw || '{}');
      this.values = { ...parsed };
    }
    serialize() { return JSON.stringify(this.values); }
    get() { return Object.entries(this.values).map(([key, value]) => `${key}=${value}`).join('; '); }
    set(_location, raw) {
      const separator = raw.indexOf('=');
      if (separator > 0) this.values[raw.slice(0, separator)] = raw.slice(separator + 1).split(';')[0];
    }
    remove() { this.values = {}; }
  }

  class MockTransport {
    constructor(cookies) { this.cookies = cookies; this.cancelled = false; transports.push(this); }
    cancel() { this.cancelled = true; }
    async request(input) { return { body: '', url: input.url, headers: {}, status: 200 }; }
  }

  class MockSessionStore {
    async initialize() {}
    async read(key) { return records.get(key); }
    async remove(key) { records.delete(key); }
    async write(key, state) {
      const parsed = JSON.parse(state);
      writes.push(parsed);
      await writeHook(parsed, writes.length);
      records.set(key, state);
    }
  }

  const util = { generateRandomUUID: () => '01234567-89ab-cdef-0123-456789abcdef' };
  const LegadoCrypto = {
    async digest(algorithm, value) {
      assert.equal(algorithm, 'SHA256');
      assert.equal(typeof value, 'string');
      return value === '书山聚合' ? sessionKey : `session:${value}`;
    },
    async run() { return ''; }
  };
  // Compress production timeouts, but keep the two-minute timer well clear of the
  // test's own await/poll work: at 35ms a loaded machine can trip the timeout
  // before the cancellation under test is observed, which is not a product bug.
  const acceleratedSetTimeout = (callback, milliseconds) => nativeSetTimeout(callback,
    milliseconds >= 12000 ? (milliseconds >= 120000 ? 400 : 20) : milliseconds);
  const acceleratedSetInterval = (callback, _milliseconds) => nativeSetInterval(callback, 2);
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/sources/LegadoRuntime.ets'), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export /gm, '');
  const { LegadoRuntime } = new Function('util', 'LegadoTransport', 'LegadoCookies', 'LegadoCrypto',
    'LegadoSessionStore', '$rawfile', 'setTimeout', 'clearTimeout', 'setInterval', 'clearInterval',
    stripTypeScriptTypes(source) + '\nreturn { LegadoRuntime };')(
      util, MockTransport, MockCookies, LegadoCrypto, MockSessionStore,
      name => name, acceleratedSetTimeout, nativeClearTimeout, acceleratedSetInterval, nativeClearInterval);

  const runtime = LegadoRuntime.shared;
  const controller = {
    loadUrl(location) { loadUrls.push(location); queueMicrotask(() => runtime.ready()); },
    getUserAgent() { return 'Runtime Host Test'; },
    async runJavaScript(script) {
      const prefix = 'globalThis.LegadoRuntime.run(';
      assert.equal(script.startsWith(prefix), true);
      const payload = JSON.parse(script.slice(prefix.length, -1));
      actions.push(payload.action);
      const envelope = await handler(payload);
      const result = JSON.stringify(envelope);
      return arkWebStringResult ? JSON.stringify(result) : result;
    }
  };
  runtime.initialize({});
  runtime.attach(controller);
  runtime.ready();
  const definition = JSON.stringify({ bookSourceUrl: '书山聚合' });
  const execute = (action, check = () => {}) => runtime.execute(definition, action, '{}', check);

  return {
    runtime, execute, writes, records, transports, loadUrls, actions, sessionKey,
    setHandler(next) { handler = next; },
    setWriteHook(next) { writeHook = next; },
    useArkWebStringResult() { arkWebStringResult = true; },
    saved() { const raw = records.get(sessionKey); return raw ? JSON.parse(raw) : undefined; }
  };
}

test('forget waits for an in-flight session commit then discards credentials and cookies on reimport', async () => {
  const env = fixture({ state: { loginHeader: 'secret' }, cookies: '{"sid":"private"}' });
  const committed = deferred(); let started = false;
  env.setWriteHook(async () => { started = true; await committed.promise; });
  const active = env.execute('detail');
  await eventually(() => assert.equal(started, true));
  const forgetting = env.runtime.forget(JSON.stringify({ bookSourceUrl: '书山聚合' }));
  committed.resolve(); await active; await forgetting;
  assert.equal(env.records.has(env.sessionKey), false);
  env.setHandler(async payload => {
    assert.equal(payload.state.loginHeader, undefined);
    return { value: 'clean', state: payload.state };
  });
  assert.equal(JSON.parse(await env.execute('search')), 'clean');
  assert.equal(env.transports.at(-1).cookies.get(), '');
});

test('a failed action leaves committed source state and cookies unchanged', async () => {
  const old = { state: { marker: 'old', androidId: 'stable-device' }, cookies: JSON.stringify({ sid: 'old' }) };
  const env = fixture(old);
  env.setHandler(async payload => {
    if (payload.action === 'fail') {
      if (payload.completed.length === 0) {
        return { pending: { op: 'cookieSet', args: ['https://source.test', 'sid=new'] } };
      }
      return { error: 'rule failed', state: { marker: 'new', androidId: 'stable-device' } };
    }
    if (payload.completed.length === 0) {
      return { pending: { op: 'cookieGet', args: ['https://source.test'] } };
    }
    return { value: { marker: payload.state.marker, cookie: payload.completed[0].value }, state: payload.state };
  });

  await assert.rejects(env.execute('fail'), /rule failed/);
  assert.equal(env.writes.length, 0);
  assert.deepEqual(env.saved(), old);

  const restored = JSON.parse(await env.execute('inspect'));
  assert.deepEqual(restored, { marker: 'old', cookie: 'sid=old' });
  assert.equal(env.saved().state.marker, 'old');
  assert.equal(JSON.parse(env.saved().cookies).sid, 'old');
});

test('ArkWeb JSON string literals are normalized for pending and completed runtime envelopes', async () => {
  const old = { state: { marker: 'old', androidId: 'stable-device' }, cookies: JSON.stringify({ sid: 'old' }) };
  const env = fixture(old);
  env.useArkWebStringResult();
  env.setHandler(async payload => {
    if (payload.completed.length === 0) {
      return { pending: { op: 'cookieGet', args: ['https://source.test'] } };
    }
    return { value: { cookie: payload.completed[0].value },
      state: { ...payload.state, marker: 'arkweb' } };
  });

  assert.deepEqual(JSON.parse(await env.execute('arkweb')), { cookie: 'sid=old' });
  assert.deepEqual(env.actions, ['arkweb', 'arkweb']);
  assert.equal(env.saved().state.marker, 'arkweb');
});

test('active and queued cancellation reject promptly without starting the cancelled queued action', async () => {
  const env = fixture();
  const never = deferred();
  env.setHandler(async payload => payload.action === 'active' ? await never.promise :
    ({ value: payload.action, state: payload.state }));
  let cancelActive = false;
  let cancelQueued = false;
  const active = env.execute('active', () => { if (cancelActive) throw new Error('active cancelled'); });
  await eventually(() => assert.deepEqual(env.actions, ['active']));
  const queued = env.execute('queued', () => { if (cancelQueued) throw new Error('queued cancelled'); });
  cancelQueued = true;
  await assert.rejects(queued, /queued cancelled/);
  assert.deepEqual(env.actions, ['active']);

  cancelActive = true;
  await assert.rejects(active, /active cancelled/);
  await eventually(() => assert.equal(env.transports[0].cancelled, true));
  never.resolve({ value: 'late active result', state: { marker: 'late' } });
  await new Promise(resolvePromise => setTimeout(resolvePromise, 0));
  assert.equal(env.writes.length, 0);
  assert.equal(JSON.parse(await env.execute('next')), 'next');
  assert.equal(env.actions.includes('queued'), false);
  assert.equal(env.actions.at(-1), 'next');
});

test('a timed out WebView action reloads the realm and does not block the next queued action', async () => {
  const env = fixture();
  const never = deferred();
  env.setHandler(async payload => payload.action === 'timeout' ? await never.promise :
    ({ value: 'recovered', state: payload.state }));

  await assert.rejects(env.execute('timeout'), /响应超时/);
  assert.ok(env.loadUrls.length >= 2, 'per-action load and timeout recovery must both reload the runtime page');
  never.resolve({ value: 'late timeout result', state: { marker: 'late' } });
  await new Promise(resolvePromise => setTimeout(resolvePromise, 0));
  assert.equal(env.writes.length, 0);
  assert.equal(JSON.parse(await env.execute('after-timeout')), 'recovered');
  assert.equal(env.actions.at(-1), 'after-timeout');
});

test('cancellation during session flush restores the previously committed state and cookies', async () => {
  const old = { state: { marker: 'old', androidId: 'stable-device' }, cookies: JSON.stringify({ sid: 'old' }) };
  const env = fixture(old);
  const flushStarted = deferred();
  const releaseFlush = deferred();
  const rollbackFinished = deferred();
  env.setHandler(async payload => ({ value: 'new value',
    state: { ...payload.state, marker: 'new' } }));
  env.setWriteHook(async (_saved, count) => {
    if (count === 1) { flushStarted.resolve(); await releaseFlush.promise; }
    if (count === 2) rollbackFinished.resolve();
  });
  let cancelled = false;
  const result = env.execute('commit', () => { if (cancelled) throw new Error('cancel during flush'); });
  await flushStarted.promise;
  let publiclySettled = false;
  void result.then(() => { publiclySettled = true; }, () => { publiclySettled = true; });
  cancelled = true;
  await new Promise(resolvePromise => setTimeout(resolvePromise, 8));
  const settledBeforeRollback = publiclySettled;
  releaseFlush.resolve();
  await assert.rejects(result, /cancel during flush/);
  await rollbackFinished.promise;

  assert.equal(settledBeforeRollback, false, 'cancellation must not become visible before rollback finishes');
  assert.equal(env.writes.length, 2);
  assert.equal(env.writes[0].state.marker, 'new');
  assert.equal(env.writes[1].state.marker, 'old');
  assert.deepEqual(env.saved(), old);
});

test('corrupted encrypted session still allows opening loginFields, logging in, and clearLogin', async () => {
  const env = fixture();
  env.records.set(env.sessionKey, '{tampered');
  const origStorage = env.runtime.storage;
  env.runtime.storage.read = async (key) => {
    const raw = env.records.get(key);
    if (raw === '{tampered') { throw new Error('书源会话完整性校验失败，请重新登录该书源'); }
    return raw;
  };
  await assert.rejects(env.execute('exploreKinds'), /完整性校验失败/);
  env.setHandler(async payload => ({ value: { controls: [], values: {} }, state: payload.state }));
  const fields = JSON.parse(await env.execute('loginFields'));
  assert.deepEqual(fields, { controls: [], values: {} });
  assert.equal(env.records.has(env.sessionKey), true);

  env.records.set(env.sessionKey, '{tampered');
  env.runtime.sessions.clear();
  await env.runtime.clearLogin(JSON.stringify({ bookSourceUrl: '书山聚合' }));
  assert.equal(env.records.has(env.sessionKey), false);
  assert.ok(origStorage);
});

test('reuses loaded WebView realm across same-source actions and reloads when switching sources', async () => {
  const env = fixture();
  assert.equal(JSON.parse(await env.execute('detail')), 'detail');
  assert.equal(env.loadUrls.length, 1);
  assert.equal(JSON.parse(await env.execute('catalog')), 'catalog');
  assert.equal(JSON.parse(await env.execute('content')), 'content');
  assert.equal(env.loadUrls.length, 1, 'same-source healthy actions must reuse the warm realm');

  const otherDef = JSON.stringify({ bookSourceUrl: '另一书源' });
  assert.equal(JSON.parse(await env.runtime.execute(otherDef, 'detail', '{}', () => {})), 'detail');
  assert.equal(env.loadUrls.length, 2, 'switching sources must reload a clean realm');
});

test('interactive reader actions preempt queued discovery search actions', async () => {
  const env = fixture();
  const blockFirstSearch = deferred();
  env.setHandler(async payload => {
    if (payload.action === 'search' && env.actions.length === 1) {
      await blockFirstSearch.promise;
    }
    return { value: payload.action, state: payload.state };
  });

  const firstSearch = env.execute('search');
  await eventually(() => assert.deepEqual(env.actions, ['search']));
  const queuedSearch = env.execute('search');
  const interactiveContent = env.execute('content');

  blockFirstSearch.resolve();
  await Promise.all([firstSearch, queuedSearch, interactiveContent]);
  assert.deepEqual(env.actions, ['search', 'content', 'search']);
});
