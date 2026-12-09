const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

// ArkTS string enums are not supported by Node's type stripping; project them to the
// same name -> value table the runtime uses.
function decodeEnums(source) {
  return source.replace(/\benum (\w+) \{([\s\S]*?)\n\}/g, (match, name, body) => {
    const entries = body.split(',').map(item => item.trim()).filter(Boolean).map(item => {
      const [key, value] = item.split('=').map(part => part.trim());
      return `${key}: ${value}`;
    });
    return `const ${name} = {${entries.join(', ')}};`;
  });
}

function load(file, names) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export \{.*\} from .*;\r?\n/gm, '')
    .replace(/^export /gm, '');
  return new Function(stripTypeScriptTypes(decodeEnums(source)) + `\nreturn {${names.join(',')}};`)();
}

const health = load('core/sources/SourceHealth.ets',
  ['SourceHealth', 'SourceHealthStage', 'SourceHealthRecord', 'SourceHealthPolicy']);
const { SourceHealth, SourceHealthStage, SourceHealthRecord, SourceHealthPolicy } = health;

const DAY = 24 * 60 * 60 * 1000;

test('an unused source is unknown, never presented as working', () => {
  const record = SourceHealthRecord.unknown();
  assert.equal(record.state, SourceHealth.unknown);
  assert.equal(record.known, false);
  assert.equal(SourceHealthPolicy.label(record), '尚未使用');
  assert.equal(record.isStale(Date.now()), true, 'unknown counts as needing a check');
});

test('stable reason labels map to health states', () => {
  assert.equal(SourceHealthPolicy.fromReason('ok'), SourceHealth.healthy);
  assert.equal(SourceHealthPolicy.fromReason('empty:books'), SourceHealth.empty);
  assert.equal(SourceHealthPolicy.fromReason('empty:unusable-books'), SourceHealth.empty);
  assert.equal(SourceHealthPolicy.fromReason('no-chapters'), SourceHealth.empty);
  assert.equal(SourceHealthPolicy.fromReason('unsupported:webView'), SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromReason('missing:domparser'), SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromReason('missing:javaImporter'), SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromReason('tls'), SourceHealth.unreachable);
  assert.equal(SourceHealthPolicy.fromReason('timeout'), SourceHealth.unreachable);
  assert.equal(SourceHealthPolicy.fromReason('http-403'), SourceHealth.unreachable);
  assert.equal(SourceHealthPolicy.fromReason('empty-reply'), SourceHealth.unreachable);
});

test('error messages classify as unsupported before transport', () => {
  // "not a function" arrives together with "规则执行失败": the unsupported check must win,
  // otherwise the user is told the site is down when the truth is the app cannot run it.
  assert.equal(SourceHealthPolicy.fromError('java.md5Encode is not a function'), SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromError('WebView requests are unsupported'), SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromError('书源脚本执行失败：result.select is not a function'),
    SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromError('连接失败，请重试'), SourceHealth.unreachable);
  assert.equal(SourceHealthPolicy.fromError('请求超时'), SourceHealth.unreachable);
  assert.equal(SourceHealthPolicy.fromError(''), SourceHealth.unreachable);
});

test('healthy sources rank first, unknown stays neutral, broken sinks', () => {
  const now = 10 * DAY;
  const fresh = new SourceHealthRecord(SourceHealth.healthy, SourceHealthStage.content, now, 'ok');
  const stale = new SourceHealthRecord(SourceHealth.healthy, SourceHealthStage.content, 0, 'ok');
  const unknown = SourceHealthRecord.unknown();
  const empty = new SourceHealthRecord(SourceHealth.empty, SourceHealthStage.catalog, now, 'empty:chapters');
  const down = new SourceHealthRecord(SourceHealth.unreachable, SourceHealthStage.search, now, 'tls');
  const refused = new SourceHealthRecord(SourceHealth.unsupported, SourceHealthStage.search, now,
    'unsupported:webView');

  assert.ok(SourceHealthPolicy.rank(fresh, now) < SourceHealthPolicy.rank(unknown, now),
    'a fresh success is better than unknown');
  assert.equal(SourceHealthPolicy.rank(unknown, now), SourceHealthPolicy.rank(stale, now),
    'a stale success is no better than unknown, because it says nothing about today');
  assert.ok(SourceHealthPolicy.rank(unknown, now) < SourceHealthPolicy.rank(empty, now));
  assert.ok(SourceHealthPolicy.rank(empty, now) < SourceHealthPolicy.rank(down, now));
  assert.ok(SourceHealthPolicy.rank(down, now) < SourceHealthPolicy.rank(refused, now));
});

test('a success becomes stale after the policy window', () => {
  const now = 30 * DAY;
  const record = new SourceHealthRecord(SourceHealth.healthy, SourceHealthStage.content, now, 'ok');
  assert.equal(record.isStale(now), false);
  assert.equal(record.isStale(now + SourceHealthPolicy.staleAfterMs - 1), false);
  assert.equal(record.isStale(now + SourceHealthPolicy.staleAfterMs + 1), true);
});

test('labels name the failing stage without exposing raw errors', () => {
  const searchDown = new SourceHealthRecord(SourceHealth.unreachable, SourceHealthStage.search, 1, 'tls');
  assert.equal(SourceHealthPolicy.label(searchDown), '搜索连接失败');
  const emptyCatalog = new SourceHealthRecord(SourceHealth.empty, SourceHealthStage.catalog, 1, 'empty:chapters');
  assert.equal(SourceHealthPolicy.label(emptyCatalog), '目录为空');
  const contentDown = new SourceHealthRecord(SourceHealth.unreachable, SourceHealthStage.content, 1, 'timeout');
  assert.equal(SourceHealthPolicy.label(contentDown), '正文连接失败');
  // No label may leak the underlying reason string.
  for (const record of [searchDown, emptyCatalog, contentDown]) {
    assert.equal(SourceHealthPolicy.label(record).includes('tls'), false);
    assert.equal(SourceHealthPolicy.label(record).includes('timeout'), false);
  }
});

// ---- Store behaviour ------------------------------------------------------
// The store owns persistence; these tests use an in-memory Preferences stand-in so the
// failure paths (corrupt snapshot, flush rejection, capacity) are exercised for real.

function preferenceStub(initial = {}) {
  let memory = { ...initial };
  let disk = { ...initial };
  let failNextFlush = false;
  const prefs = {
    get: async (key, fallback) => memory[key] ?? fallback,
    put: async (key, value) => { memory[key] = value; },
    flush: async () => {
      if (failNextFlush) { failNextFlush = false; throw new Error('disk full'); }
      disk = { ...memory };
    }
  };
  return { prefs, disk: () => disk, failNextFlush: () => { failNextFlush = true; } };
}

function loadStore(storage) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/sources/SourceHealthStore.ets'), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/@ObservedV2\r?\n/gm, '').replace(/@Trace /g, '');
  const { SourceHealthStore } = new Function('preferences', 'SourceHealth', 'SourceHealthRecord',
    'SourceHealthStage', stripTypeScriptTypes(source) + '\nreturn { SourceHealthStore };')(
    { getPreferences: async () => storage.prefs }, SourceHealth, SourceHealthRecord, SourceHealthStage);
  return SourceHealthStore;
}

test('a recorded observation survives a restart', async () => {
  const storage = preferenceStub();
  const Store = loadStore(storage);
  const store = new Store();
  await store.initialize({}, 'health_test');
  await store.record('legado|a', SourceHealth.healthy, SourceHealthStage.content, 'ok', 1000);
  assert.equal(store.get('legado|a').state, SourceHealth.healthy);

  const reloaded = new Store();
  await reloaded.initialize({}, 'health_test');
  assert.equal(reloaded.get('legado|a').state, SourceHealth.healthy);
  assert.equal(reloaded.get('legado|a').checkedAt, 1000);
});

test('a corrupt snapshot never blocks source usage', async () => {
  const storage = preferenceStub({ health: '{not json' });
  const Store = loadStore(storage);
  const store = new Store();
  await store.initialize({}, 'health_test');
  assert.equal(store.get('anything').state, SourceHealth.unknown);
});

test('malformed records are dropped instead of trusted', async () => {
  const storage = preferenceStub({ health: JSON.stringify({
    good: { state: 'healthy', stage: 'content', at: 5, reason: 'ok' },
    badState: { state: 'definitely-not-a-state', stage: 'search', at: 5 },
    badAt: { state: 'healthy', stage: 'content', at: 'yesterday' },
    notObject: 'nope'
  }) });
  const Store = loadStore(storage);
  const store = new Store();
  await store.initialize({}, 'health_test');
  assert.equal(store.get('good').state, SourceHealth.healthy);
  assert.equal(store.get('badState').state, SourceHealth.unknown);
  assert.equal(store.get('badAt').checkedAt, 0);
  assert.equal(store.get('notObject').state, SourceHealth.unknown);
});

test('a failed flush keeps the previous published state', async () => {
  const storage = preferenceStub();
  const Store = loadStore(storage);
  const store = new Store();
  await store.initialize({}, 'health_test');
  await store.record('legado|a', SourceHealth.healthy, SourceHealthStage.search, 'ok', 1);
  storage.failNextFlush();
  await assert.rejects(store.record('legado|a', SourceHealth.unreachable, SourceHealthStage.search, 'tls', 2));
  assert.equal(store.get('legado|a').state, SourceHealth.healthy,
    'in-memory state must not advance past a failed write');
});

test('forget removes a single observation and forgetMany removes several', async () => {
  const storage = preferenceStub();
  const Store = loadStore(storage);
  const store = new Store();
  await store.initialize({}, 'health_test');
  await store.record('a', SourceHealth.healthy, SourceHealthStage.search, 'ok', 1);
  await store.record('b', SourceHealth.healthy, SourceHealthStage.search, 'ok', 1);
  await store.forget('a');
  assert.equal(store.get('a').state, SourceHealth.unknown);
  assert.equal(store.get('b').state, SourceHealth.healthy);
  await store.forgetMany(['b']);
  assert.equal(store.get('b').state, SourceHealth.unknown);
});

test('writes are serialized so concurrent records cannot lose updates', async () => {
  const storage = preferenceStub();
  const Store = loadStore(storage);
  const store = new Store();
  await store.initialize({}, 'health_test');
  await Promise.all([
    store.record('a', SourceHealth.healthy, SourceHealthStage.search, 'ok', 1),
    store.record('b', SourceHealth.empty, SourceHealthStage.catalog, 'empty:chapters', 2),
    store.record('c', SourceHealth.unreachable, SourceHealthStage.search, 'tls', 3)
  ]);
  const reloaded = new Store();
  await reloaded.initialize({}, 'health_test');
  assert.equal(reloaded.get('a').state, SourceHealth.healthy);
  assert.equal(reloaded.get('b').state, SourceHealth.empty);
  assert.equal(reloaded.get('c').state, SourceHealth.unreachable);
});

test('sorting puts healthy first, keeps unknown in the middle and preserves every item', () => {
  const now = 10 * DAY;
  const records = new Map([
    ['healthy', new SourceHealthRecord(SourceHealth.healthy, SourceHealthStage.search, now, 'ok')],
    ['stale', new SourceHealthRecord(SourceHealth.healthy, SourceHealthStage.search, 0, 'ok')],
    ['empty', new SourceHealthRecord(SourceHealth.empty, SourceHealthStage.catalog, now, 'empty:chapters')],
    ['down', new SourceHealthRecord(SourceHealth.unreachable, SourceHealthStage.search, now, 'tls')]
  ]);
  const items = ['down', 'stale', 'empty', 'healthy', 'never-used'];
  const sorted = SourceHealthPolicy.sort(items, key => key,
    key => records.get(key) || SourceHealthRecord.unknown(), now);
  assert.equal(sorted.length, items.length, 'sorting never drops a source');
  assert.deepEqual(sorted.slice().sort(), items.slice().sort(), 'sorting never adds or loses items');
  assert.equal(sorted[0], 'healthy', 'a fresh success comes first');
  assert.equal(sorted[sorted.length - 1], 'down', 'an unreachable source sinks');
  assert.ok(sorted.indexOf('never-used') < sorted.indexOf('empty'),
    'an unchecked source is tried before a known-empty one');
});

// These exact strings were observed in live runs; each one previously mapped to a
// misleading state, so they are pinned here as regression cases.
test('live-observed failures map to the state a user would act on', () => {
  // A JSON rule receiving an HTML interstitial: the site answered, but not with data.
  assert.equal(SourceHealthPolicy.fromError('Unexpected token \'<\', "<!DOCTYPE "... is not valid JSON'),
    SourceHealth.unreachable);
  assert.equal(SourceHealthPolicy.fromError('Unexpected end of JSON input'), SourceHealth.unreachable);
  // An engine gap: the site works, the app cannot run the rule.
  assert.equal(SourceHealthPolicy.fromError('result.select is not a function'), SourceHealth.unsupported);
  assert.equal(SourceHealthPolicy.fromError(
    'WebView requests and webJs are unsupported in background source execution.'), SourceHealth.unsupported);
  // A genuinely unusable ID from a parsed source is not a site problem.
  assert.equal(SourceHealthPolicy.fromError('书源返回了无效的书籍或章节标识'), SourceHealth.empty);
});
