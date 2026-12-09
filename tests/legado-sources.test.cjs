const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const { createHash } = require('node:crypto');
const NativeTextEncoder = TextEncoder;

function load(file, names, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export \{.*\} from .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace |@Computed\s*/g, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source) + `\nreturn {${names.join(',')}};`)
    (...Object.values(dependencies));
}

const loginRules = load('core/sources/SourceLoginRules.ets',
  ['SourceLoginControl', 'SourceLoginForm', 'parseLoginControls', 'loginValues', 'loginInitialValues',
    'loginActionLabel', 'isPrimaryLoginAction', 'loginActionKind', 'isBrowserLoginAction', 'loginBlocks']);
const models = load('core/sources/SourceModels.ets',
  ['BookSource', 'SourceBook', 'SourceSelection', 'SourcePage', 'SourceLoginControl', 'SourceExploreKind',
    'SourceExploreControl', 'SourceExploreOption', 'SourceSummary', 'httpUrl', 'manifestUrl', 'sourceId', 'wireId'], {
    ...loginRules,
    url: { URL }, util: { TextEncoder: class { encodeInto(value) { return new NativeTextEncoder().encode(value); } } }, cryptoFramework: { createMd: () => {
      const chunks = [];
      return { updateSync: input => chunks.push(Buffer.from(input.data)),
        digestSync: () => ({ data: new Uint8Array(createHash('sha256').update(Buffer.concat(chunks)).digest()) }) };
    } }
  });
const parser = load('core/sources/SourceImportParser.ets', ['SourceImportParser'], models);
const exploreRules = load('core/sources/SourceExploreRules.ets',
  ['parseExploreCatalog', 'parseExploreRequests', 'parseSourceMessages', 'sanitizeExploreValues'], models);
const importerModels = load('core/sources/SourceImporter.ets', ['SourceImporter'], {
  ...models, SourceImportParser: parser.SourceImportParser, SourceApi: class {}, SourceStore: class {}
});
function loadStore(LegadoRuntime) {
  return load('core/sources/SourceStore.ets', ['SourceStore'], {
    ...models, LegadoRuntime, RdbSourceRepository: class {}, SourceRepository: {}
  }).SourceStore;
}

function legadoDefinition(name = '书山聚合', sourceUrl = '书山聚合') {
  return {
    bookSourceName: name, bookSourceUrl: sourceUrl, bookSourceComment: '原始注释', enabled: true,
    searchUrl: 'https://source.test/search?q={{key}}',
    ruleSearch: { bookList: '$.data', name: '$.name', bookUrl: '$.url' },
    ruleBookInfo: { name: '$.name', tocUrl: '$.toc' },
    ruleToc: { chapterList: '$.chapters', chapterName: '$.title', chapterUrl: '$.url' },
    ruleContent: { content: '$.content' },
    loginUrl: '/* retained script */'
  };
}

const manifest = { protocol: 'open-reading-source', protocolVersion: '1.5', id: 'org.origo.test',
  name: 'ORSP', apiBaseUrl: 'https://orsp.test/api/', capabilities: ['search', 'detail', 'catalog', 'content'] };

function apiWithRuntime(execute, networkRequest, clearLogin = async () => {}) {
  const LegadoRuntime = { shared: { execute, clearLogin } };
  const { SourceApi } = load('core/sources/SourceApi.ets', ['SourceApi'], {
    ...models, ...exploreRules, ...loginRules, LegadoRuntime,
    http: { RequestMethod: { GET: 'GET' }, HttpDataType: { STRING: 'STRING', ARRAY_BUFFER: 'ARRAY_BUFFER' },
      createHttp: () => ({ destroy() {}, async request(location, options) {
        if (!networkRequest) { throw new Error('network should not be used'); }
        return await networkRequest(location, options);
      } }) }
  });
  return new SourceApi();
}

function memoryRepository(sources = [], saved = {}) {
  const state = { sources: [...sources], saved: { ...saved }, writes: [], logins: {}, updates: {}, orders: {},
    failRemove: false, failUpsert: false };
  const summary = item => models.SourceSummary.of(item, state.updates[item.key] ?? 1,
    state.logins[item.key] ?? 0).withOrder(state.orders[item.key] ?? item.customOrder);
  const repository = {
    initialize: async () => {},
    migrateFromPreferences: async () => { throw new Error('injected repositories own their migration'); },
    summaries: async () => [...state.sources].sort((a, b) => {
      const first = state.orders[a.key] ?? a.customOrder;
      const second = state.orders[b.key] ?? b.customOrder;
      return first !== second ? first - second : (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
    }).map(summary),
    find: async key => state.sources.find(item => item.key === key),
    savedBooks: async () => ({ ...state.saved }),
    upsert: async values => {
      if (state.failUpsert) { state.failUpsert = false; throw new Error('写盘失败'); }
      state.writes.push(['upsert', values.map(value => value.key)]);
      for (const value of values) {
        const index = state.sources.findIndex(item => item.key === value.key);
        if (index >= 0) { state.sources[index] = value; } else { state.sources.push(value); }
        state.updates[value.key] = 2;
      }
    },
    setEnabledMany: async (keys, enabled) => {
      state.writes.push(['enableMany', keys, enabled]);
      state.sources = state.sources.map(item => keys.includes(item.key) ? item.withEnabled(enabled) : item);
    },
    setOrders: async orders => {
      state.writes.push(['orders', orders.map(order => [order.key, order.order])]);
      for (const order of orders) { state.orders[order.key] = order.order; }
    },
    noteLogin: async (key, at) => {
      state.writes.push(['login', key, at]);
      state.logins[key] = at;
    },
    clearLogin: async key => {
      state.writes.push(['clearLogin', key]);
      state.logins[key] = 0;
    },
    removeMany: async keys => {
      if (state.failRemove) { state.failRemove = false; throw new Error('disk full'); }
      state.writes.push(['removeMany', keys]);
      state.sources = state.sources.filter(item => !keys.includes(item.key));
      for (const selection of Object.keys(state.saved)) {
        if (keys.some(key => selection.startsWith(`${key}|`))) { delete state.saved[selection]; }
      }
    },
    saveBook: async (selectionKey, sourceKey, bookId) => {
      state.writes.push(['save', selectionKey, sourceKey, bookId]);
      state.saved[selectionKey] = bookId;
    }
  };
  return { repository, state };
}

async function parseRecords(raw, location = '') {
  const plan = parser.SourceImportParser.plan(raw);
  const sources = [];
  const parsed = await parser.SourceImportParser.parse(raw, plan, location, async batch => { sources.push(...batch); });
  return { plan, sources, parsed };
}

class FakeSourceApi {
  constructor(documents = {}) { this.documents = documents; this.requests = []; this.cancelled = false; }
  cancel() { this.cancelled = true; }
  async fetchSourceList(input) {
    if (this.cancelled) { throw new Error('操作已取消'); }
    this.requests.push(input);
    if (!Object.hasOwn(this.documents, input)) { throw new Error('文档不存在'); }
    return { text: this.documents[input], location: input };
  }
}

test('single Legado import preserves the complete original definition and stable bounded identity', async () => {
  const raw = `\n  ${JSON.stringify(legadoDefinition(), null, 2)}  \n`;
  const { plan, sources, parsed } = await parseRecords(raw);
  const source = sources[0];
  assert.equal(plan.single, true);
  assert.equal(parsed.accepted, 1);
  assert.equal(source.kind, 'legado');
  assert.equal(source.definition, raw.trim());
  assert.equal(source.name, '书山聚合');
  assert.match(source.id, /^[a-f0-9]{64}$/);
  assert.equal(source.key, `legado|${source.id}`);
  assert.equal(models.BookSource.legado(source.definition).key, source.key);
  const renamed = { ...legadoDefinition('改名后', '书山聚合'), bookSourceComment: '另一段说明' };
  assert.equal(models.BookSource.legado(JSON.stringify(renamed)).key, source.key);
});

test('Reader 3.0 metadata is normalized while the raw definition remains the only stored carrier', () => {
  const definition = {
    ...legadoDefinition(), bookSourceGroup: '都市, 玄幻；精选,都市', bookSourceType: 0, customOrder: 7,
    enabledExplore: false, exploreUrl: 'https://source.test/explore', variableComment: '自定义变量',
    header: '{"User-Agent":"reader"}', jsLib: 'function helper() {}', loginCheckJs: 'check()',
    ruleReview: { reviewList: '$.reviews' }, xUnknown: { nested: true }
  };
  const raw = JSON.stringify(definition, null, 2);
  const source = models.BookSource.legado(raw);
  assert.equal(source.definition, raw);
  assert.deepEqual(source.groups, ['都市', '玄幻', '精选']);
  assert.equal(source.sourceType, 0);
  assert.equal(source.customOrder, 7);
  assert.equal(source.hasSearch, true);
  assert.equal(source.exploreEnabled, false);
  assert.equal(source.hasExplore, false);
  assert.equal(source.canRead, true);
  assert.deepEqual(source.capabilities, ['search', 'detail', 'catalog', 'content']);
  assert.deepEqual(JSON.parse(source.definition).xUnknown, { nested: true });
  assert.equal(JSON.parse(source.definition).header, '{"User-Agent":"reader"}');

  const exploreOnly = models.BookSource.legado(JSON.stringify({
    bookSourceName: '只看发现', bookSourceUrl: 'explore-only', exploreUrl: '/explore', ruleExplore: {}
  }));
  assert.equal(exploreOnly.hasSearch, false);
  assert.equal(exploreOnly.hasExplore, true);
  assert.equal(exploreOnly.exploreEnabled, true);
  assert.equal(exploreOnly.canRead, false);
  assert.deepEqual(exploreOnly.capabilities, []);

  const audio = models.BookSource.legado(JSON.stringify({
    ...legadoDefinition('音频源', 'audio-source'), bookSourceType: 1
  }));
  assert.equal(audio.sourceType, 1);
  assert.equal(audio.canRead, false);
  const invalidType = models.BookSource.legado(JSON.stringify({
    ...legadoDefinition('类型异常', 'invalid-type'), bookSourceType: 99
  }));
  assert.equal(invalidType.sourceType, 0);

  const orsp = new models.BookSource(manifest, 'https://orsp.test/source.json');
  assert.equal(orsp.hasSearch, true);
  assert.equal(orsp.canRead, true);
  assert.equal(orsp.exploreEnabled, false);
  assert.deepEqual(orsp.groups, []);
});

test('legacy Preferences snapshots keep source identity, enabled state and saved mappings without rewriting raw definitions', () => {
  const repositoryModels = load('core/sources/SourceRepository.ets',
    ['parseLegacySnapshot', 'sourceKeyForSelection'], models);
  const legado = models.BookSource.legado(JSON.stringify(legadoDefinition()), false);
  const orsp = new models.BookSource(manifest, 'https://orsp.test/source.json', false);
  const bookId = 'b'.repeat(64);
  const selection = `${legado.key}|${bookId}`;
  const snapshot = repositoryModels.parseLegacySnapshot(JSON.stringify([
    JSON.parse(JSON.stringify(legado)), JSON.parse(JSON.stringify(orsp)),
    { kind: 'legado', definition: '{broken', enabled: true }
  ]), JSON.stringify({ [selection]: bookId, bad: 'nope', short: 'a'.repeat(64) }));
  assert.deepEqual(snapshot.sources.map(source => source.key), [legado.key, orsp.key]);
  assert.deepEqual(snapshot.sources.map(source => source.enabled), [false, false]);
  assert.equal(snapshot.sources[0].definition, legado.definition);
  assert.equal(snapshot.skipped, 1);
  assert.deepEqual(snapshot.savedBooks, { [selection]: bookId, short: 'a'.repeat(64) });
  assert.equal(repositoryModels.sourceKeyForSelection(selection, snapshot.sources), legado.key);
  assert.equal(repositoryModels.sourceKeyForSelection(`${orsp.key}|${bookId}`, snapshot.sources), orsp.key);
  assert.equal(repositoryModels.sourceKeyForSelection(`missing|${bookId}`, snapshot.sources), '');
  assert.throws(() => repositoryModels.parseLegacySnapshot('{broken', '{}'), /旧书源数据无法读取/);
  assert.throws(() => repositoryModels.parseLegacySnapshot('{}', '{}'), /格式有误/);
  assert.throws(() => repositoryModels.parseLegacySnapshot(JSON.stringify(Array.from({ length: 65 }, () => ({}))), '{}'), /格式有误/);
  assert.throws(() => repositoryModels.parseLegacySnapshot('[]', '{broken'), /旧书库记录无法读取/);
});

test('streaming import handles arrays, wrappers, URL lists, record failures and the 10,000 record cap', async () => {
  assert.throws(() => parser.SourceImportParser.plan('{broken'), /文件不完整/);
  await assert.rejects(parseRecords(JSON.stringify({ bookSourceName: 'missing url' })), /书源缺少名称或地址/);
  const valid = { ...legadoDefinition('可用书源', 'valid-source'), xExtra: '保留' };
  const batch = await parseRecords(JSON.stringify([
    { bookSourceName: '缺地址' }, 'garbage',
    { bookSourceName: '坏规则', bookSourceUrl: 'bad-rule', ruleSearch: 'not-an-object' }, valid
  ]));
  assert.equal(batch.sources.length, 1);
  assert.equal(batch.sources[0].name, '可用书源');
  assert.equal(batch.parsed.rejected, 3);
  assert.equal(batch.parsed.issues.length, 3);
  assert.match(batch.parsed.issues[0], /^第 1 条/);
  assert.match(batch.parsed.issues[2], /格式有误/);
  assert.equal(JSON.parse(batch.sources[0].definition).xExtra, '保留');

  const mixed = await parseRecords(JSON.stringify([manifest, legadoDefinition()]), 'https://sources.test/list.json');
  assert.deepEqual(mixed.sources.map(source => source.kind), ['orsp', 'legado']);
  assert.equal(mixed.sources[0].manifestUrl, 'https://sources.test/list.json');
  assert.equal(mixed.parsed.rejected, 0);

  for (const key of ['bookSourceList', 'sources', 'data']) {
    const wrapped = await parseRecords(JSON.stringify({ [key]: [
      legadoDefinition('包装一', 'wrapped-1'), legadoDefinition('包装二', 'wrapped-2')] }));
    assert.equal(wrapped.plan.count, 2);
    assert.deepEqual(wrapped.sources.map(source => source.name), ['包装一', '包装二']);
  }
  const urls = parser.SourceImportParser.plan(JSON.stringify({
    sourceUrls: ['https://a.test/source.json', 'https://b.test/list.json'] }));
  assert.equal(urls.kind, 'urls');
  assert.deepEqual(urls.urls, ['https://a.test/source.json', 'https://b.test/list.json']);
  assert.throws(() => parser.SourceImportParser.plan(JSON.stringify({ sourceUrls: ['https://a.test/source.json'] }), false),
    /从网址导入/);

  const duplicate = await parseRecords(JSON.stringify([
    legadoDefinition('重复一', 'same-source'), legadoDefinition('重复二', 'same-source')]));
  assert.equal(duplicate.sources.length, 1);
  assert.equal(duplicate.sources[0].name, '重复一');
  assert.equal(duplicate.parsed.duplicates, 1);

  assert.throws(() => parser.SourceImportParser.plan(JSON.stringify([legadoDefinition()]) + ' trailing'), /格式有误/);
  assert.throws(() => parser.SourceImportParser.plan('[]'), /列表为空/);

  const many = Array.from({ length: 10000 }, (_, index) => legadoDefinition(`源 ${index}`, `bulk-${index}`));
  const manyRaw = JSON.stringify(many);
  assert.equal(parser.SourceImportParser.plan(manyRaw).count, 10000);
  const imported = await parseRecords(manyRaw);
  assert.equal(imported.sources.length, 10000);
  assert.equal(imported.parsed.rejected, 0);
  assert.throws(() => parser.SourceImportParser.plan(JSON.stringify([...many, legadoDefinition('超出一', 'bulk-extra')])),
    /一次最多导入 10000/);
});

test('Legado login UI keeps declaration order, headings and every declared action', () => {
  const definition = legadoDefinition();
  definition.loginUi = JSON.stringify([
    { name: '邮箱', type: 'text' },
    { name: '密码', type: 'password', default: 'declared-default' },
    { name: '备注', type: 'text', default: { unsafe: true } },
    { name: '账号操作', type: 'button', action: '' },
    { name: '登录', type: 'button', action: 'login(true)' },
    { name: '登录后字段', type: 'text', default: 'after-login' },
    { name: '注册', type: 'button', action: 'register()' },
    { name: '退出', type: 'button', action: 'logout()' },
    { name: '查看', type: 'button', action: 'checkStatus()' },
    { name: '超出', type: 'button', action: 'fifthAction()' },
    { name: '不支持', type: 'select', action: 'unsupported()' }
  ]);
  const source = models.BookSource.legado(JSON.stringify(definition));
  assert.deepEqual(source.loginControls.map(control => ({ name: control.name, type: control.type, action: control.action })), [
    { name: '邮箱', type: 'text', action: '' },
    { name: '密码', type: 'password', action: '' },
    { name: '备注', type: 'text', action: '' },
    { name: '账号操作', type: 'button', action: '' },
    { name: '登录', type: 'button', action: 'login(true)' },
    { name: '登录后字段', type: 'text', action: '' },
    { name: '注册', type: 'button', action: 'register()' },
    { name: '退出', type: 'button', action: 'logout()' },
    { name: '查看', type: 'button', action: 'checkStatus()' },
    { name: '超出', type: 'button', action: 'fifthAction()' },
    { name: '不支持', type: 'text', action: '' }
  ]);
  assert.equal(source.loginControls[1].defaultValue, 'declared-default');
  assert.equal(source.loginControls[2].defaultValue, '');
  assert.equal(source.loginControls[3].isHeading, true);
  assert.equal(source.loginDeclared, true);
  assert.equal(source.loginRequiresBrowser, false);

  definition.loginUrl = 'https://source.test/login';
  const browserSource = models.BookSource.legado(JSON.stringify(definition));
  assert.equal(browserSource.loginControls.length, 11);
  assert.equal(browserSource.loginRequiresBrowser, true);
  assert.equal(browserSource.loginDeclared, true);

  const dynamic = legadoDefinition('动态表单', 'dynamic-form');
  dynamic.loginUrl = '<js>function login() {}</js>';
  dynamic.loginUi = 'result = [{name:"账号",type:"text"}]';
  const dynamicSource = models.BookSource.legado(JSON.stringify(dynamic));
  assert.deepEqual(dynamicSource.loginControls, []);
  assert.equal(dynamicSource.loginDeclared, true);
  assert.equal(dynamicSource.loginRequiresBrowser, false);
  assert.equal(models.SourceSummary.of(dynamicSource, 1).loginControlCount, 1);
});

test('login rules group declarations, promote only unambiguous actions and restore values', () => {
  const controls = loginRules.parseLoginControls([
    { name: '模式', type: 'text', chars: ['邮箱', '手机'] },
    { name: '邮箱', type: 'text' },
    { name: '密码', type: 'password' },
    { name: '记住', type: 'toggle', default: 'true' },
    { name: '账号操作', type: 'button' },
    { name: '🔑 账号登录', type: 'button', action: 'login()' },
    { name: '注册', type: 'button', action: 'register()' },
    { name: '⭕\u200b退出登录', type: 'button', action: 'logout()' }
  ]);
  assert.deepEqual(loginRules.loginBlocks(controls).map(block => block.kind + ':' + block.controls.length),
    ['fields:4', 'heading:1', 'primary:1', 'actions:2']);
  assert.equal(loginRules.loginActionLabel(controls[5]), '账号登录');
  assert.equal(loginRules.isPrimaryLoginAction(controls[5]), true);
  assert.equal(loginRules.loginActionKind(controls[7]), 'logout');
  assert.equal(loginRules.loginActionLabel(controls[7]), '退出登录');
  const values = loginRules.loginInitialValues(controls,
    { '模式': '手机', '邮箱': 'saved@example.test', '密码': 'saved-pass', '记住': 'false', unknown: 'drop' });
  assert.deepEqual(values, { '模式': '手机', '邮箱': 'saved@example.test', '密码': 'saved-pass', '记住': 'false' });
  assert.deepEqual(loginRules.loginInitialValues(controls, { '模式': '未知', '邮箱': '', '记住': 'true' }),
    { '模式': '邮箱', '邮箱': '', '密码': '', '记住': 'true' });
});

test('source list fetching reads explicit paths and queries directly while bare domains retain ORSP discovery', async () => {
  const requested = [];
  const api = apiWithRuntime(async () => '', async location => {
    requested.push(location);
    const body = location.endsWith('/.well-known/open-reading-source.json') ? manifest : legadoDefinition();
    return { responseCode: 200, result: JSON.stringify(body) };
  });
  const pathDocument = await api.fetchSourceList('https://sources.test/share/source');
  const queryDocument = await api.fetchSourceList('https://sources.test/?id=7');
  const domainDocument = await api.fetchSourceList('sources.test');
  assert.equal(pathDocument.location, 'https://sources.test/share/source');
  assert.equal(JSON.parse(pathDocument.text).bookSourceName, '书山聚合');
  assert.equal(queryDocument.location, 'https://sources.test/?id=7');
  assert.equal(domainDocument.location, 'https://sources.test/.well-known/open-reading-source.json');
  assert.equal(JSON.parse(domainDocument.text).protocol, 'open-reading-source');
  assert.deepEqual(requested, [
    'https://sources.test/share/source',
    'https://sources.test/?id=7',
    'https://sources.test/.well-known/open-reading-source.json'
  ]);
});

test('source persistence stores summaries, loads definitions lazily and updates keep the existing enabled state', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const first = models.BookSource.legado(JSON.stringify(legadoDefinition()), false);
  const store = new SourceStore(storage.repository); await store.initialize({});
  const initial = await store.addMany([first, first]);
  assert.deepEqual(initial, { added: 1, updated: 0, duplicates: 1 });
  assert.deepEqual(storage.state.writes, [['upsert', [first.key]]]);
  assert.equal(store.sources.length, 1);
  assert.equal(store.sources[0].definition, undefined);
  assert.equal(store.definitions.size, 0);
  const changed = legadoDefinition(); changed.bookSourceComment = '新注释';
  const update = await store.addMany([models.BookSource.legado(JSON.stringify(changed), true)]);
  assert.deepEqual(update, { added: 0, updated: 1, duplicates: 0 });
  assert.equal(store.sources[0].enabled, false);
  assert.match(store.sources[0].description, /新注释/);
  assert.equal(storage.state.sources[0].enabled, false);
  assert.match(storage.state.sources[0].definition, /新注释/);
  const loaded = await store.source(first.key);
  assert.match(loaded.definition, /新注释/);
  assert.equal(store.definitions.size, 1);
  const restored = new SourceStore(storage.repository); await restored.initialize({});
  assert.equal(restored.sources.length, 1);
  assert.equal(restored.sources[0].kind, 'legado');
  assert.equal(restored.sources[0].enabled, false);
  assert.equal((await restored.source(first.key)).definition, loaded.definition);
  assert.deepEqual(restored.savedBooks, {});
});

test('source store moves, batch-enables, timestamps logins and removes sources together with their mappings', async () => {
  let cleared = 0;
  const SourceStore = loadStore({ shared: { forget: async () => {}, clearLogin: async () => { cleared++; } } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  const first = models.BookSource.legado(JSON.stringify({ ...legadoDefinition('书源甲', 'move-a'), customOrder: 1 }), false);
  const second = models.BookSource.legado(JSON.stringify({ ...legadoDefinition('书源乙', 'move-b'), customOrder: 2 }), false);
  const third = models.BookSource.legado(JSON.stringify({ ...legadoDefinition('书源丙', 'move-c'), customOrder: 3 }), false);
  await store.addMany([first, second, third]);
  assert.deepEqual(store.sources.map(source => source.name), ['书源甲', '书源乙', '书源丙']);

  await store.enableMany([first.key, third.key], true);
  assert.deepEqual(store.sources.map(source => source.enabled), [true, false, true]);
  await store.noteLogin(first.key);
  assert.equal(store.summary(first.key).lastLoginAt > 0, true);
  await store.clearLogin(first.key);
  assert.equal(cleared, 1);
  assert.equal(store.summary(first.key).lastLoginAt, 0);
  await store.noteLogin(first.key);
  const loginAt = store.summary(first.key).lastLoginAt;
  await store.move(first.key, 1);
  assert.deepEqual(store.sources.map(source => source.name), ['书源乙', '书源甲', '书源丙']);

  const bookId = 'd'.repeat(64);
  await store.remember(`${third.key}|${bookId}`, third.key, bookId);
  const reloaded = new SourceStore(storage.repository); await reloaded.initialize({});
  assert.deepEqual(reloaded.sources.map(source => source.name), ['书源乙', '书源甲', '书源丙']);
  assert.equal(reloaded.summary(first.key).lastLoginAt, loginAt);

  await store.removeMany([first.key, third.key]);
  assert.deepEqual(store.sources.map(source => source.name), ['书源乙']);
  assert.equal(store.savedBooks[`${third.key}|${bookId}`], undefined);
  assert.equal(storage.state.sources.some(source => source.key === first.key), false);
  assert.equal(storage.state.saved[`${third.key}|${bookId}`], undefined);
});

test('a small import enables new sources while a large batch disables only new sources and preserves existing state', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  let active;
  const importer = new importerModels.SourceImporter(store, () => (active = new FakeSourceApi()));

  const smallProgress = [];
  const existing = legadoDefinition('既有源', 'existing-source');
  const small = await importer.importText(JSON.stringify(existing), (done, total) => smallProgress.push([done, total]));
  assert.equal(small.added, 1);
  assert.equal(small.updated, 0);
  assert.equal(small.warning, '');
  assert.deepEqual(smallProgress, [[0, 1], [1, 1]]);
  assert.equal(store.sources.find(source => source.name === '既有源').enabled, true);

  const changed = { ...existing, bookSourceComment: '批量更新注释' };
  const bulk = [changed, ...Array.from({ length: 64 }, (_, index) => legadoDefinition(`批量 ${index}`, `bulk-${index}`))];
  const bulkProgress = [];
  const outcome = await importer.importText(JSON.stringify(bulk), (done, total) => bulkProgress.push([done, total]));
  assert.deepEqual({ added: outcome.added, updated: outcome.updated, rejected: outcome.rejected },
    { added: 64, updated: 1, rejected: 0 });
  assert.match(outcome.warning, /默认关闭/);
  assert.deepEqual(bulkProgress, [[0, 65], [65, 65]]);
  const retained = store.sources.find(source => source.name === '既有源');
  assert.equal(retained.enabled, true);
  assert.match(retained.description, /批量更新注释/);
  assert.equal(store.sources.filter(source => source.name.startsWith('批量 ')).every(source => !source.enabled), true);

  const update = await importer.importText(JSON.stringify({ ...existing, bookSourceComment: '再次更新' }));
  assert.equal(update.updated, 1);
  assert.equal(store.sources.find(source => source.name === '既有源').enabled, true);
  assert.equal(active.cancelled, false);
});

test('URL list imports report per-address progress, keep importing after bad addresses and apply the bulk threshold per document', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  const documents = {
    'https://sources.test/list.json': JSON.stringify({ sourceUrls: [
      'https://sources.test/nested.json', 'https://sources.test/broken.json', 'https://sources.test/many.json'
    ] }),
    'https://sources.test/one.json': JSON.stringify(legadoDefinition('网址单源', 'url-single')),
    'https://sources.test/broken.json': '{broken',
    'https://sources.test/nested.json': JSON.stringify({ sourceUrls: [
      'https://sources.test/one.json', 'https://sources.test/list.json'
    ] }),
    'https://sources.test/many.json': JSON.stringify(
      Array.from({ length: 65 }, (_, index) => legadoDefinition(`网址批量 ${index}`, `url-bulk-${index}`)))
  };
  let active;
  const importer = new importerModels.SourceImporter(store, () => (active = new FakeSourceApi(documents)));
  const progress = [];
  const outcome = await importer.importAddress('https://sources.test/list.json',
    (done, total) => progress.push([done, total]));
  assert.deepEqual({ added: outcome.added, rejected: outcome.rejected }, { added: 66, rejected: 0 });
  assert.equal(outcome.issues.length, 1);
  assert.match(outcome.issues[0], /^第 2 个链接/);
  assert.equal(outcome.warning.includes('默认关闭'), true);
  assert.deepEqual(progress, [[0, 3], [1, 3], [2, 3], [3, 3]]);
  assert.deepEqual(active.requests, [
    'https://sources.test/list.json', 'https://sources.test/nested.json', 'https://sources.test/one.json',
    'https://sources.test/broken.json', 'https://sources.test/many.json'
  ]);
  assert.equal(store.sources.find(source => source.name === '网址单源').enabled, true);
  assert.equal(store.sources.filter(source => source.name.startsWith('网址批量')).every(source => !source.enabled), true);
});

test('nested URL lists stop at the depth bound instead of recursing without limit', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  const documents = {
    'https://sources.test/d0.json': JSON.stringify({ sourceUrls: ['https://sources.test/d1.json'] }),
    'https://sources.test/d1.json': JSON.stringify({ sourceUrls: ['https://sources.test/d2.json'] }),
    'https://sources.test/d2.json': JSON.stringify({ sourceUrls: ['https://sources.test/d3.json'] }),
    'https://sources.test/d3.json': JSON.stringify({ sourceUrls: ['https://sources.test/d4.json'] }),
    'https://sources.test/d4.json': JSON.stringify(legadoDefinition('深层源', 'deep-source'))
  };
  let active;
  const importer = new importerModels.SourceImporter(store, () => (active = new FakeSourceApi(documents)));
  const outcome = await importer.importAddress('https://sources.test/d0.json');
  assert.equal(outcome.added, 0);
  assert.equal(outcome.issues.length, 1);
  assert.match(outcome.issues[0], /链接层级过多/);
  assert.deepEqual(active.requests, [
    'https://sources.test/d0.json', 'https://sources.test/d1.json',
    'https://sources.test/d2.json', 'https://sources.test/d3.json'
  ]);
});

test('cancelling mid-import keeps completed batches, resets cleanly and propagates write failures', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  const importer = new importerModels.SourceImporter(store, () => new FakeSourceApi());
  const many = Array.from({ length: 250 }, (_, index) => legadoDefinition(`取消 ${index}`, `cancel-${index}`));
  await assert.rejects(importer.importText(JSON.stringify(many), done => {
    if (done > 0) { importer.cancel(); }
  }), /已取消/);
  assert.equal(store.sources.length, 100);
  assert.equal(store.sources.every(source => !source.enabled), true);

  const resumed = await importer.importText(JSON.stringify(legadoDefinition('恢复导入', 'resume-source')));
  assert.equal(resumed.added, 1);
  assert.equal(store.sources.length, 101);

  storage.state.failUpsert = true;
  await assert.rejects(importer.importText(JSON.stringify(many.slice(0, 150))), /写盘失败/);
  assert.equal(store.sources.length, 101);
  assert.equal(storage.state.sources.length, 101);
});

test('a 10,000-definition import is flushed in bounded batches with new sources disabled by default', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  const importer = new importerModels.SourceImporter(store, () => new FakeSourceApi());
  const records = Array.from({ length: 10000 }, (_, index) => legadoDefinition(`大库 ${index}`, `huge-${index}`));
  let last = [0, 0];
  const outcome = await importer.importText(JSON.stringify(records), (done, total) => { last = [done, total]; });
  assert.deepEqual({ added: outcome.added, rejected: outcome.rejected }, { added: 10000, rejected: 0 });
  assert.equal(store.sources.length, 10000);
  assert.equal(store.sources.every(source => !source.enabled), true);
  assert.deepEqual(last, [10000, 10000]);
  assert.equal(storage.state.writes.filter(write => write[0] === 'upsert').length, 100);
});

test('the definition cache stays bounded and reloads evicted sources on demand', async () => {
  const SourceStore = loadStore({ shared: { forget: async () => {} } });
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  const sources = Array.from({ length: 10 }, (_, index) =>
    models.BookSource.legado(JSON.stringify(legadoDefinition(`缓存 ${index}`, `cache-${index}`)), false));
  await store.addMany(sources);
  for (const source of sources) { await store.source(source.key); }
  assert.equal(store.definitions.size, 8);
  assert.equal(store.definitions.has(sources[0].key), false);
  assert.equal(store.definitions.has(sources[9].key), true);
  assert.equal((await store.source(sources[0].key)).name, '缓存 0');
  assert.equal(store.definitions.size, 8);
});

test('Legado routing carries raw book and chapter session metadata through search, detail, catalog and content', async () => {
  const calls = [];
  const api = apiWithRuntime(async (definition, action, input, check) => {
    check(); calls.push({ definition, action, input: JSON.parse(input) });
    if (action === 'search') return JSON.stringify({ books: [{ bookUrl: 'data:book,opaque', name: '春日', author: '开元', coverUrl: 'https://img.test/cover.jpg' }], hasMore: false });
    if (action === 'detail') return JSON.stringify({ ...JSON.parse(input).book, intro: '一本书', tocUrl: 'data:toc,opaque', variables: { token: '保留' } });
    if (action === 'content') return JSON.stringify('第一章\r\n正文');
    throw new Error('unexpected action');
  });
  const source = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  const page = await api.search(source, '春日', 2);
  const selection = page.books[0];
  assert.match(selection.book.id, /^[a-f0-9]{64}$/);
  assert.deepEqual(JSON.parse(selection.book.metadata), { bookUrl: 'data:book,opaque', name: '春日', author: '开元', coverUrl: 'https://img.test/cover.jpg' });
  const detail = await api.detail(selection);
  assert.equal(detail.description, '一本书');
  const catalogApi = apiWithRuntime(async (definition, action, input, check) => {
    check(); calls.push({ definition, action, input: JSON.parse(input) });
    assert.equal(action, 'catalog');
    assert.equal(JSON.parse(input).book.tocUrl, 'data:toc,opaque');
    return JSON.stringify({ book: JSON.parse(input).book, chapters: [
      { url: '', title: '第一卷', index: 0, isVolume: true },
      { url: 'data:chapter,opaque', title: '第一章', index: 1, isVip: true }
    ] });
  });
  const chapters = await catalogApi.catalog(new models.SourceSelection(source, detail));
  assert.equal(chapters.length, 1);
  assert.equal(chapters[0].title, '第一章');
  assert.equal(chapters[0].isVip, true);
  assert.deepEqual(JSON.parse(chapters[0].metadata), { url: 'data:chapter,opaque', title: '第一章', index: 1, isVip: true });
  assert.equal(JSON.parse(chapters[0].bookMetadata).variables.token, '保留');
  const freshApi = apiWithRuntime(async (_definition, action, input) => {
    assert.equal(action, 'content');
    const context = JSON.parse(input);
    assert.equal(context.book.variables.token, '保留');
    assert.equal(context.chapter.url, 'data:chapter,opaque');
    return JSON.stringify('第一章\r\n正文');
  });
  assert.equal(await freshApi.content(new models.SourceSelection(source, detail), chapters[0]), '第一章\n正文');
  assert.deepEqual(calls.map(call => call.action), ['search', 'detail', 'catalog']);
  assert.deepEqual(calls[0].input, { key: '春日', page: 2 });
});

test('Legado search accepts a bounded 531-result response and rejects results beyond 1000 books', async () => {
  const source = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  const books = Array.from({ length: 531 }, (_, index) => ({ bookUrl: `data:book,${index}`, name: `书 ${index}` }));
  const api = apiWithRuntime(async () => JSON.stringify({ books, hasMore: false }));
  const page = await api.search(source, '书山');
  assert.equal(page.books.length, 531);
  assert.equal(page.books[530].book.title, '书 530');

  const oversized = apiWithRuntime(async () => JSON.stringify({ books: Array.from({ length: 1001 }, (_, index) => (
    { bookUrl: `data:oversized,${index}`, name: `书 ${index}` }
  )), hasMore: false }));
  await assert.rejects(oversized.search(source, '书山'), /搜索结果有误/);
});

test('Legado explore capability is recognized and kinds are validated, deduped and filtered', async () => {
  const plain = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  assert.equal(plain.hasExplore, false);
  const orsp = new models.BookSource(manifest, 'https://orsp.test/source.json');
  assert.equal(orsp.hasExplore, false);

  const exploreDefinition = legadoDefinition();
  exploreDefinition.exploreUrl = '<js>JSON.stringify(kinds())</js>';
  const exploreSource = models.BookSource.legado(JSON.stringify(exploreDefinition));
  assert.equal(exploreSource.hasExplore, true);
  assert.equal(exploreSource.definition.includes('kinds()'), true);

  const api = apiWithRuntime(async () => JSON.stringify({
    kinds: [
      { title: '都市', url: 'https://a.test/city', style: { layout_flexGrow: 1 } },
      { title: '书架', url: null },
      { title: '', url: 'https://a.test/empty' },
      { title: '都市', url: 'https://a.test/city' },
      'garbage',
      { title: '玄幻', url: 42 },
      { title: '超长', url: 'x'.repeat(5000) }
    ],
    messages: ['未登录番茄', 42, '', '提供书架同步']
  }));
  const data = await api.exploreKinds(exploreSource);
  assert.deepEqual(data.kinds.map(kind => ({ title: kind.title, url: kind.url })), [
    { title: '都市', url: 'https://a.test/city' }
  ]);
  assert.deepEqual(data.messages, ['未登录番茄', '提供书架同步']);

  await assert.rejects(api.exploreKinds(orsp), /不支持发现功能/);
  const broken = apiWithRuntime(async () => JSON.stringify({ kinds: 'nope' }));
  await assert.rejects(broken.exploreKinds(exploreSource), /返回的分类有误/);
  const flooded = apiWithRuntime(async () => JSON.stringify({
    kinds: Array.from({ length: 501 }, (_, index) => ({ title: `分类 ${index}`, url: `https://a.test/${index}` }))
  }));
  await assert.rejects(flooded.exploreKinds(exploreSource), /分类过多/);
});

test('Legado source headings become category groups while separators and controls stay out of navigation', async () => {
  const definition = legadoDefinition();
  definition.exploreUrl = '[]';
  const source = models.BookSource.legado(JSON.stringify(definition));
  const api = apiWithRuntime(async () => JSON.stringify({ kinds: [
    { title: '━━━━━━━━━━━━', url: '' },
    { title: '个性推荐', url: '/recommend' },
    { title: '❤️热门标签❤️', url: '' },
    { title: '都市', url: '/city' },
    { title: '筛选', type: 'select', url: '/control' },
    { title: '━━━━', url: '' },
    { title: '玄幻', url: '/fantasy' },
    { title: '主题', type: 'title', url: '/not-a-book-list' },
    { title: '修仙', type: 'url', url: '/cultivation' },
    { title: '都市', url: '/city' }
  ] }));
  const data = await api.exploreKinds(source);
  assert.deepEqual(data.kinds.map(kind => [kind.title, kind.url, kind.group, kind.groupId]), [
    ['个性推荐', '/recommend', '', ''],
    ['都市', '/city', '❤️热门标签❤️', 'section-1'],
    ['玄幻', '/fantasy', '❤️热门标签❤️', 'section-1'],
    ['修仙', '/cultivation', '主题', 'section-2']
  ]);
});

test('Legado discovery controls keep declared choices and execute bounded sandbox actions', async () => {
  const definition = legadoDefinition();
  definition.exploreUrl = '[]';
  const source = models.BookSource.legado(JSON.stringify(definition));
  const controls = [
    { title: '分类', type: 'select', chars: ['都市', '玄幻', 'x'.repeat(501)], default: '玄幻', id: 'kind',
      action: 'java.put("分类", result)' },
    { title: '关键词', type: 'input', action: 'java.searchBook(result)' },
    { title: 'Text 类型', type: 'text' },
    { title: '搜索', type: 'button', action: 'java.searchBook(java.get("关键词"))' },
    { title: '无效', type: 'color', chars: ['x'] }
  ];
  const calls = [];
  const api = apiWithRuntime(async (_raw, action, input) => {
    calls.push({ action, input: JSON.parse(input) });
    if (action === 'exploreKinds') {
      return JSON.stringify({ kinds: controls, controls, messages: ['示例提示'] });
    }
    return JSON.stringify({ kinds: controls, controls: [{ ...controls[0], value: '都市' }, controls[1], controls[3]],
      messages: ['已切换'], requests: [{ kind: 'search', value: '三体' }, { kind: 'refresh' },
        { kind: 'open', mode: 'login', value: '' }, { kind: 'search', value: '三体' }, { kind: 'bogus', value: 'x' }] });
  });
  const data = await api.exploreKinds(source);
  assert.deepEqual(data.kinds, []);
  assert.deepEqual(data.controls.map(control => [control.id, control.title, control.type, control.options.length,
    control.value, control.canExecute]), [
    ['kind', '分类', 'select', 2, '玄幻', true],
    ['input:关键词:0', '关键词', 'input', 0, '', true],
    ['input:Text 类型:0', 'Text 类型', 'input', 0, '', false],
    ['button:搜索:0', '搜索', 'button', 0, '', true]
  ]);
  assert.deepEqual(data.messages, ['示例提示']);

  const values = { '分类': '都市', '关键词': '三体', '忽略': 'x' };
  const result = await api.exploreAction(source, data.controls[0], '都市', values);
  assert.deepEqual(calls.map(call => call.action), ['exploreKinds', 'exploreAction']);
  assert.deepEqual(calls[1].input, { action: 'java.put("分类", result)', title: '分类', type: 'select',
    value: '都市', values });
  assert.equal(result.controls[0].value, '都市');
  assert.deepEqual(result.requests, [
    { kind: 'search', value: '三体', mode: '', title: '' },
    { kind: 'refresh', value: '', mode: '', title: '' },
    { kind: 'open', value: '', mode: 'login', title: '' }
  ]);
  assert.deepEqual(result.messages, ['已切换']);
  await assert.rejects(api.exploreAction(source, new models.SourceExploreControl('x', '无动作', 'button'),
    '', {}), /暂不支持操作/);
});

test('Legado explore routes the kind URL with the selected page and carries hints into the page', async () => {
  const exploreDefinition = legadoDefinition();
  exploreDefinition.exploreUrl = 'https://source.test/kinds';
  const source = models.BookSource.legado(JSON.stringify(exploreDefinition));
  const calls = [];
  const api = apiWithRuntime(async (_raw, action, input, check) => {
    check(); calls.push({ action, input: JSON.parse(input) });
    return JSON.stringify({ books: [{ bookUrl: 'data:book,explore', name: '发现书', author: '作者' }],
      hasMore: true, messages: ['部分内容需要登录'] });
  });
  const kind = new models.SourceExploreKind('都市', 'https://source.test/city?offset={{(page-1)*20}}');
  const page = await api.explore(source, kind, 3);
  assert.deepEqual(calls, [{ action: 'explore', input: { url: kind.url, page: 3 } }]);
  assert.equal(page.books[0].book.title, '发现书');
  assert.match(page.books[0].key, /^legado\|/);
  assert.equal(page.hasMore, true);
  assert.deepEqual(page.hints, ['部分内容需要登录']);
  await assert.rejects(api.explore(orspSource(), kind), /不支持发现功能/);
  await assert.rejects(api.explore(source, kind, 0), /页码/);

  function orspSource() { return new models.BookSource(manifest, 'https://orsp.test/source.json'); }
});

test('Legado catalog shares one book metadata string without copying it into every chapter', async () => {
  const source = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  const largeIntro = 'large-book-context-'.repeat(5000);
  const detail = new models.SourceBook({ id: models.sourceId('data:book,large'), title: '长书',
    metadata: JSON.stringify({ bookUrl: 'data:book,large', name: '长书', intro: largeIntro }) });
  const api = apiWithRuntime(async () => JSON.stringify({
    book: { bookUrl: 'data:book,large', name: '长书', intro: largeIntro, variables: { catalogToken: '保留' } },
    chapters: Array.from({ length: 200 }, (_, index) => ({ url: `data:chapter,${index}`, title: `第 ${index + 1} 章`, index }))
  }));
  const chapters = await api.catalog(new models.SourceSelection(source, detail));
  assert.equal(chapters.length, 200);
  assert.equal(chapters.every(chapter => chapter.bookMetadata === chapters[0].bookMetadata), true);
  assert.equal(chapters.every(chapter => !chapter.metadata.includes('large-book-context')), true);
  assert.equal(chapters.reduce((total, chapter) => total + chapter.metadata.length, 0) < largeIntro.length, true);
  assert.equal(JSON.parse(chapters[0].bookMetadata).variables.catalogToken, '保留');
});

test('source removal forgets only the selected Legado session and keeps rows and mappings when cleanup fails', async () => {
  const forgotten = [];
  let rejectDefinition = '';
  const LegadoRuntime = { shared: { forget: async definition => {
    forgotten.push(definition);
    if (definition === rejectDefinition) { throw new Error('会话清理失败'); }
  } } };
  const SourceStore = loadStore(LegadoRuntime);
  const first = models.BookSource.legado(JSON.stringify(legadoDefinition('书源一', '源一')));
  const second = models.BookSource.legado(JSON.stringify(legadoDefinition('书源二', '源二')));
  const orsp = new models.BookSource(manifest, 'https://orsp.test/source.json');
  const storage = memoryRepository();
  const store = new SourceStore(storage.repository); await store.initialize({});
  await store.addMany([first, second, orsp]);
  const bookId = 'a'.repeat(64);
  await store.remember(`${first.key}|${bookId}`, first.key, bookId);
  assert.equal(store.savedBooks[`${first.key}|${bookId}`], bookId);

  await store.remove(orsp.key);
  assert.deepEqual(forgotten, []);
  assert.equal(storage.state.sources.some(source => source.key === orsp.key), false);
  await store.remove(first.key);
  assert.deepEqual(forgotten, [first.definition]);
  assert.equal(store.sources.some(source => source.key === second.key), true);
  assert.equal(store.savedBooks[`${first.key}|${bookId}`], undefined);
  assert.equal(storage.state.saved[`${first.key}|${bookId}`], undefined);
  assert.equal(storage.state.sources.some(source => source.key === first.key), false);

  rejectDefinition = second.definition;
  await assert.rejects(store.remove(second.key), /会话清理失败/);
  assert.equal(store.sources.some(source => source.key === second.key), true);
  assert.equal(storage.state.sources.some(source => source.key === second.key), true);
  rejectDefinition = '';
  storage.state.failRemove = true;
  await assert.rejects(store.remove(second.key), /disk full/);
  assert.equal(store.sources.some(source => source.key === second.key), true);
  assert.equal(storage.state.sources.some(source => source.key === second.key), true);
  await store.remove(second.key);
  assert.equal(store.sources.some(source => source.key === second.key), false);
});

test('generic source login sends the original action without unknown fields and redacts password feedback', async () => {
  const definition = legadoDefinition();
  definition.loginUi = JSON.stringify([
    { name: '邮箱', type: 'text' },
    { name: '密码', type: 'password' },
    { name: '登录', type: 'button', action: 'login(true)' }
  ]);
  const source = models.BookSource.legado(JSON.stringify(definition));
  const calls = [];
  const api = apiWithRuntime(async (_raw, action, input, check) => {
    check(); calls.push({ action, input: JSON.parse(input) });
    const password = JSON.parse(input).loginInfo['密码'];
    return JSON.stringify({ messages: [`源提示：${password}`, '登录完成'], hasLoginHeader: true,
      result: { echoed: password } });
  });
  const result = await api.login(source, { '邮箱': 'reader@example.test', '密码': 'private-secret', ignored: 'drop-me' }, 'login(true)');
  assert.deepEqual(calls, [{ action: 'login', input: {
    loginInfo: { '邮箱': 'reader@example.test', '密码': 'private-secret' }, actionScript: 'login(true)'
  } }]);
  assert.equal(result.hasLoginHeader, true);
  assert.equal(JSON.stringify(result).includes('private-secret'), false);
  assert.match(result.messages[0], /••••/);

  const failed = apiWithRuntime(async () => { throw new Error('登录脚本失败：private-secret'); });
  await assert.rejects(failed.login(source, { '邮箱': 'reader@example.test', '密码': 'private-secret' }, 'login(true)'),
    error => error.message.includes('登录脚本失败') && !error.message.includes('private-secret'));
});

test('dynamic login forms load in the sandbox, cache actions and validate stale operations', async () => {
  const definition = legadoDefinition('动态登录', 'dynamic-login');
  definition.loginUrl = '<js>function login() {}</js>';
  definition.loginUi = '<js>result = [];</js>';
  const source = models.BookSource.legado(JSON.stringify(definition));
  const calls = [];
  let cleared = 0;
  const api = apiWithRuntime(async (_raw, action, input, check) => {
    check();
    const parsed = JSON.parse(input);
    calls.push({ action, input: parsed });
    if (action === 'loginFields') {
      return JSON.stringify({ controls: [
        { name: '账号', type: 'text', default: 'reader' },
        { name: '密码', type: 'password' },
        { name: '登录', type: 'button', action: 'login()' },
        { name: '注册', type: 'button', action: 'register()' }
      ], values: { '账号': 'saved-reader', ignored: 'drop' } });
    }
    return JSON.stringify({ messages: ['已完成'], hasLoginHeader: true });
  }, undefined, async () => { cleared++; });

  const form = await api.loginFields(source);
  assert.deepEqual(form.controls.map(control => control.name), ['账号', '密码', '登录', '注册']);
  assert.deepEqual(form.values, { '账号': 'saved-reader', '密码': '' });
  const result = await api.login(source, { '账号': 'reader', '密码': 'secret', ignored: 'drop' }, 'register()');
  assert.equal(calls.length, 2);
  assert.deepEqual(calls[1], { action: 'login', input: {
    loginInfo: { '账号': 'reader', '密码': 'secret' }, actionScript: 'register()'
  } });
  assert.equal(result.hasLoginHeader, true);
  await assert.rejects(api.login(source, {}, 'unknown()'), /已失效/);
  assert.equal(calls.length, 2);
  await api.login(source, {}, '');
  assert.deepEqual(calls[2], { action: 'login', input: {
    loginInfo: { '账号': '', '密码': '' }, actionScript: ''
  } });
  await api.clearLogin(source);
  assert.equal(cleared, 1);
  await api.login(source, {}, 'register()');
  assert.equal(calls.length, 5);
});

test('Legado content rejects long undecoded blobs without blocking ordinary long English prose', async () => {
  const source = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  const selection = new models.SourceSelection(source, new models.SourceBook({
    id: models.sourceId('data:book,content'), title: '正文测试', metadata: JSON.stringify({ bookUrl: 'data:book,content', name: '正文测试' })
  }));
  const chapter = { id: models.sourceId('data:chapter,content'), title: '第一章', order: 0,
    metadata: JSON.stringify({ url: 'data:chapter,content', title: '第一章', index: 0 }),
    bookMetadata: JSON.stringify({ bookUrl: 'data:book,content', name: '正文测试' }) };
  const prose = 'This is ordinary readable English prose with spaces and punctuation. '.repeat(30);
  const readable = apiWithRuntime(async () => JSON.stringify(prose));
  assert.equal(await readable.content(selection, chapter), prose);

  const encoded = apiWithRuntime(async () => JSON.stringify(`${'Han0+/=_'.repeat(150)}==`));
  await assert.rejects(encoded.content(selection, chapter), /无法读取.*登录书源/);
});

test('Legado content surfaces short server rejection messages instead of rendering them as chapters', async () => {
  const source = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  const selection = new models.SourceSelection(source, new models.SourceBook({
    id: models.sourceId('data:book,reject'), title: '拒绝测试', metadata: JSON.stringify({ bookUrl: 'data:book,reject', name: '拒绝测试' })
  }));
  const chapter = { id: models.sourceId('data:chapter,reject'), title: '第一章', order: 0,
    metadata: JSON.stringify({ url: 'data:chapter,reject', title: '第一章', index: 0 }),
    bookMetadata: JSON.stringify({ bookUrl: 'data:book,reject', name: '拒绝测试' }) };
  const rejections = [
    '伪造设备码，已永久封禁，请联系管理员处理',
    '请先登录后阅读本章',
    '开通会员即可阅读全部章节'
  ];
  for (const message of rejections) {
    const api = apiWithRuntime(async () => JSON.stringify(message));
    await assert.rejects(api.content(selection, chapter), /无法读取正文.*登录状态/);
  }
  // Short legitimate chapters without rejection vocabulary stay readable.
  const shortChapter = apiWithRuntime(async () => JSON.stringify('狂人日记\n\n序\n今天晚上，很好的月光。\n我见了它，不免吃了一惊。'));
  assert.match(await shortChapter.content(selection, chapter), /很好的月光/);
  // A long chapter mentioning a cue word in dialogue must not be rejected.
  const dialogue = '他压低声音说："他们要封禁这座城门。"' + '夜色沉沉，街上的灯一盏一盏熄了，巡逻的脚步声由远及近，又渐渐远去。'.repeat(20);
  const longApi = apiWithRuntime(async () => JSON.stringify(dialogue));
  assert.match(await longApi.content(selection, chapter), /城门/);
});

test('runtime errors and cancellation remain visible instead of becoming empty source results', async () => {
  const source = models.BookSource.legado(JSON.stringify(legadoDefinition()));
  const api = apiWithRuntime(async () => { throw new Error('书山后端未登录'); });
  await assert.rejects(api.search(source, '春日'), /后端未登录/);
  const cancelled = apiWithRuntime(async (_definition, _action, _input, check) => { check(); return JSON.stringify({ books: [], hasMore: false }); });
  cancelled.cancel();
  await assert.rejects(cancelled.search(source, '春日'), /已取消/);
});
