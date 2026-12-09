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
    'SourceSummary', 'httpUrl', 'manifestUrl', 'sourceId', 'wireId'], {
    ...loginRules,
    url: { URL }, util: { TextEncoder: class { encodeInto(value) { return new NativeTextEncoder().encode(value); } } }, cryptoFramework: { createMd: () => {
      const chunks = [];
      return { updateSync: input => chunks.push(Buffer.from(input.data)),
        digestSync: () => ({ data: new Uint8Array(createHash('sha256').update(Buffer.concat(chunks)).digest()) }) };
    } }
  });
const repositoryModels = load('core/sources/SourceRepository.ets',
  ['parseLegacySnapshot', 'sourceKeyForSelection'], models);

const manifest = { protocol: 'open-reading-source', protocolVersion: '1.5', id: 'org.origo.test',
  name: 'ORSP', apiBaseUrl: 'https://orsp.test/api/', capabilities: ['search', 'detail', 'catalog', 'content'] };

const fullColumns = ['source_key', 'kind', 'name', 'description', 'source_group', 'source_type', 'custom_order',
  'enabled', 'manifest_url', 'capabilities', 'login_controls', 'login_browser', 'updated_at', 'last_login_at',
  'definition_json'];
const v1Columns = ['source_key', 'kind', 'name', 'enabled', 'manifest_url', 'definition_json', 'updated_at'];

function legadoDefinition(name = '聚合书源', sourceUrl = '聚合书源') {
  return {
    bookSourceName: name, bookSourceUrl: sourceUrl, enabled: true,
    searchUrl: 'https://source.test/search?q={{key}}',
    ruleSearch: { bookList: '$.data', name: '$.name', bookUrl: '$.url' },
    ruleBookInfo: { name: '$.name', tocUrl: '$.toc' },
    ruleToc: { chapterList: '$.chapters', chapterName: '$.title', chapterUrl: '$.url' },
    ruleContent: { content: '$.content' }
  };
}

function resultSet(rows = []) {
  let index = -1;
  return {
    goToFirstRow() { index = 0; return rows.length > 0; },
    goToNextRow() { index += 1; return index < rows.length; },
    getString(column) { const value = rows[index][column]; return typeof value === 'string' ? value : ''; },
    getLong(column) { return Number(rows[index][column] ?? 0); },
    getColumnIndex(name) { return name; },
    close() {}
  };
}

function fakeRdb(options = {}) {
  let version = options.version ?? 0;
  let marker = false;
  let failure = options.failAt ?? -1;
  let writes = 0;
  let rollbacks = 0;
  const executed = [];
  const committed = [];
  const columns = options.columns ?? fullColumns;
  const summaryRows = options.summaryRows ?? [];
  const findRows = options.findRows ?? [];
  const upgradeRows = options.upgradeRows ?? [];
  const store = {
    get version() { return version; },
    set version(value) { version = value; },
    async executeSql(sql, args = []) { executed.push({ sql, args }); },
    async querySql(sql) {
      if (sql.includes('PRAGMA table_info')) { return resultSet(columns.map(name => ({ name }))); }
      if (sql.includes('source_meta')) { return resultSet(marker ? [{ meta_value: '1' }] : []); }
      if (sql.includes('definition_json, enabled, updated_at FROM book_sources')) { return resultSet(upgradeRows); }
      if (sql.includes('FROM book_sources WHERE')) { return resultSet(findRows); }
      if (sql.includes('FROM book_sources')) { return resultSet(summaryRows); }
      return resultSet([]);
    },
    async createTransaction() {
      const pending = [];
      return {
        async execute(sql, args = []) {
          if (writes++ === failure) { throw new Error('disk full'); }
          pending.push({ sql, args });
        },
        async commit() {
          committed.push(...pending);
          if (pending.some(item => item.sql.includes('source_meta'))) { marker = true; }
        },
        async rollback() { rollbacks += 1; pending.length = 0; }
      };
    }
  };
  return { store, executed, committed,
    get marker() { return marker; }, get rollbacks() { return rollbacks; },
    set failure(value) { failure = value; } };
}

function fakePreferences(data) {
  const calls = [];
  return {
    calls,
    module: { getPreferences: async (context, options) => {
      calls.push(options.name);
      return { get: async (key, fallback) => Object.hasOwn(data, key) ? data[key] : fallback };
    } }
  };
}

function loadRepository(rdb, prefs) {
  return load('core/sources/RdbSourceRepository.ets', ['RdbSourceRepository'], {
    ...models,
    ...repositoryModels,
    preferences: prefs.module,
    relationalStore: { SecurityLevel: { S2: 2 }, TransactionType: { IMMEDIATE: 1 }, getRdbStore: async () => rdb.store }
  }).RdbSourceRepository;
}

function legacyPreferences() {
  const legado = models.BookSource.legado(JSON.stringify(legadoDefinition()), false);
  const orsp = new models.BookSource(manifest, 'https://orsp.test/source.json', false);
  const bookId = 'c'.repeat(64);
  return {
    legado, orsp, bookId,
    data: {
      sources: JSON.stringify([JSON.parse(JSON.stringify(legado)), JSON.parse(JSON.stringify(orsp))]),
      saved_books: JSON.stringify({ [`${legado.key}|${bookId}`]: bookId })
    }
  };
}

test('one-time migration writes schema v2 sources, saved mappings and its marker in one committed transaction', async () => {
  const rdb = fakeRdb();
  const prefs = fakePreferences(legacyPreferences().data);
  const RdbSourceRepository = loadRepository(rdb, prefs);
  const repository = new RdbSourceRepository({});
  await repository.initialize();
  assert.equal(rdb.store.version, 2);
  assert.equal(rdb.executed.filter(item => item.sql.startsWith('CREATE TABLE')).length, 3);
  assert.equal(rdb.executed.some(item => item.sql.startsWith('ALTER TABLE')), false);
  await repository.migrateFromPreferences({}, 'book_sources_v1');
  assert.equal(prefs.calls.length, 1);
  assert.equal(rdb.marker, true);
  const { legado, orsp, bookId } = legacyPreferences();
  const sourceRows = rdb.committed.filter(item => item.sql.includes('INSERT INTO book_sources'));
  assert.equal(sourceRows.length, 2);
  assert.match(sourceRows[0].sql, /ON CONFLICT\(source_key\) DO UPDATE/);
  assert.doesNotMatch(sourceRows[0].sql, /last_login_at\s*=\s*excluded/);
  const legadoRow = sourceRows.find(item => item.args[0] === legado.key);
  assert.equal(legadoRow.args[1], 'legado');
  assert.equal(legadoRow.args[2], legado.name);
  assert.equal(legadoRow.args[3], '');
  assert.equal(legadoRow.args[4], '');
  assert.equal(legadoRow.args[5], 0);
  assert.equal(legadoRow.args[6], 0);
  assert.equal(legadoRow.args[7], false);
  assert.equal(legadoRow.args[8], legado.manifestUrl);
  assert.equal(legadoRow.args[9], 'search,detail,catalog,content');
  assert.equal(legadoRow.args[13], legado.definition);
  const orspRow = sourceRows.find(item => item.args[0] === orsp.key);
  assert.equal(orspRow.args[1], 'orsp');
  assert.equal(JSON.parse(orspRow.args[13]).apiBaseUrl, manifest.apiBaseUrl);
  const savedRow = rdb.committed.find(item => item.sql.includes('INSERT INTO source_saved_books'));
  assert.deepEqual(savedRow.args.slice(0, 3), [`${legado.key}|${bookId}`, legado.key, bookId]);
  assert.equal(rdb.committed.some(item => item.sql.includes('source_meta') && item.args[0] === 'preferences_migrated'), true);
  await repository.migrateFromPreferences({}, 'book_sources_v1');
  assert.equal(prefs.calls.length, 1);
  assert.equal(rdb.committed.length, 4);
});

test('a failed migration rolls back without a marker or partial rows and can be retried without touching Preferences', async () => {
  const rdb = fakeRdb({ failAt: 1 });
  const prefs = fakePreferences(legacyPreferences().data);
  const RdbSourceRepository = loadRepository(rdb, prefs);
  const repository = new RdbSourceRepository({});
  await repository.initialize();
  await assert.rejects(repository.migrateFromPreferences({}, 'book_sources_v1'), /disk full/);
  assert.equal(rdb.rollbacks, 1);
  assert.equal(rdb.marker, false);
  assert.equal(rdb.committed.length, 0);
  assert.equal(prefs.calls.length, 1);
  rdb.failure = -1;
  await repository.migrateFromPreferences({}, 'book_sources_v1');
  assert.equal(rdb.marker, true);
  assert.equal(rdb.committed.filter(item => item.sql.includes('INSERT INTO book_sources')).length, 2);
});

test('migration rejects a single source definition beyond the per-record store limit and keeps the transaction empty', async () => {
  const snapshot = legacyPreferences();
  const huge = { ...legadoDefinition('超大书源', 'huge-source'), bookSourceComment: 'x'.repeat(2 * 1024 * 1024) };
  snapshot.data.sources = JSON.stringify([JSON.parse(JSON.stringify(models.BookSource.legado(JSON.stringify(huge))))]);
  snapshot.data.saved_books = '{}';
  const rdb = fakeRdb();
  const prefs = fakePreferences(snapshot.data);
  const RdbSourceRepository = loadRepository(rdb, prefs);
  const repository = new RdbSourceRepository({});
  await repository.initialize();
  await assert.rejects(repository.migrateFromPreferences({}, 'book_sources_v1'), /内容过大/);
  assert.equal(rdb.rollbacks, 1);
  assert.equal(rdb.marker, false);
  assert.equal(rdb.committed.length, 0);
});

test('v1 databases gain every v2 column and backfill metadata from stored definitions', async () => {
  const definition = { ...legadoDefinition('旧库书源', 'old-source'), bookSourceComment: '旧库说明',
    bookSourceGroup: '都市,玄幻', bookSourceType: 0, customOrder: 7 };
  const source = models.BookSource.legado(JSON.stringify(definition), true, 'https://old.test/source.json');
  const rdb = fakeRdb({ version: 1, columns: v1Columns, upgradeRows: [
    { source_key: source.key, kind: 'legado', manifest_url: source.manifestUrl,
      definition_json: source.definition, enabled: 1, updated_at: 123 },
    { source_key: 'legado|broken', kind: 'legado', manifest_url: '', definition_json: '{broken',
      enabled: 1, updated_at: 456 }
  ] });
  const repository = new (loadRepository(rdb, fakePreferences({}))) ({});
  await repository.initialize();
  assert.equal(rdb.store.version, 2);
  const added = rdb.executed.filter(item => item.sql.startsWith('ALTER TABLE')).map(item => item.sql);
  for (const column of ['description', 'source_group', 'source_type', 'custom_order', 'capabilities',
    'login_controls', 'login_browser', 'last_login_at']) {
    assert.equal(added.some(sql => sql.includes(`ADD COLUMN ${column} `)), true, column);
  }
  const updates = rdb.committed.filter(item => item.sql.includes('UPDATE book_sources SET description'));
  assert.equal(updates.length, 1);
  assert.deepEqual(updates[0].args.slice(0, 4), ['旧库说明', '都市,玄幻', 0, 7]);
  assert.equal(updates[0].args[4], 'search,detail,catalog,content');
  assert.equal(updates[0].args[7], source.key);
});

test('read models map v2 summaries and lazy definitions without reading other rows', async () => {
  const definition = { ...legadoDefinition('摘要书源', 'summary-source'), bookSourceGroup: '精选',
    bookSourceComment: '摘要说明', customOrder: 3, loginUrl: 'login()',
    loginUi: JSON.stringify([{ name: '账号', type: 'text' }, { name: '登录', type: 'button', action: 'login()' }]) };
  const source = models.BookSource.legado(JSON.stringify(definition), true, 'https://summary.test/source.json');
  const row = {
    source_key: source.key, kind: 'legado', name: source.name, description: '摘要说明', source_group: '精选',
    source_type: 0, custom_order: 3, enabled: 1, manifest_url: source.manifestUrl,
    capabilities: 'search,detail,catalog,content', login_controls: 1, login_browser: 0,
    updated_at: 111, last_login_at: 222
  };
  const rdb = fakeRdb({ summaryRows: [row], findRows: [
    { kind: 'legado', manifest_url: source.manifestUrl, definition_json: source.definition, enabled: 0 },
    row
  ] });
  const repository = new (loadRepository(rdb, fakePreferences({}))) ({});
  await repository.initialize();
  const summaries = await repository.summaries();
  assert.equal(summaries.length, 1);
  assert.equal(summaries[0].key, source.key);
  assert.deepEqual(summaries[0].groups, ['精选']);
  assert.equal(summaries[0].lastLoginAt, 222);
  assert.equal(summaries[0].hasSearch, true);
  const found = await repository.find(source.key);
  assert.equal(found.name, source.name);
  assert.equal(found.enabled, false);
  assert.equal(found.definition, source.definition);
});
