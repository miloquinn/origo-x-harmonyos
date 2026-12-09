const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const { createHash } = require('node:crypto');
const { runInNewContext } = require('node:vm');
const { checkRules } = require('../scripts/release-contracts.cjs');
const root = resolve(__dirname, '..');
const catalog = JSON.parse(readFileSync(resolve(root, 'entry/src/main/resources/rawfile/legal/documents.json'), 'utf8'));
const source = file => readFileSync(resolve(root, 'entry/src/main/ets', file), 'utf8');
test('release obfuscation preserves legal, account and persisted JSON contracts', () => { checkRules(); });
function load(file, name, dependencies = {}) {
  const text = source(file).replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace /g, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(text, { mode: 'transform' }) + `\nreturn ${name};`)(...Object.values(dependencies));
}
function fixture(raw = '', custom = structuredClone(catalog)) {
  const values = new Map([['acceptance', raw]]);
  const prefs = { get: async (k, d) => values.get(k) ?? d, put: async (k, v) => values.set(k, v), flush: async () => {} };
  const context = { resourceManager: { getRawFileContent: async () => Buffer.from(JSON.stringify(custom)) } };
  const cryptoFramework = { createMd: () => {
    const md = createHash('sha256'); return { update: async ({ data }) => md.update(data), digest: async () => ({ data: md.digest() }) };
  } };
  const Store = load('core/legal/LegalStore.ets', 'LegalStore', {
    preferences: { getPreferences: async () => prefs },
    util: { TextDecoder: class { decodeToString(b) { return Buffer.from(b).toString('utf8'); } },
      TextEncoder: class { encodeInto(t) { return Buffer.from(t); } } }, cryptoFramework, hilog: { error: () => {} }
  });
  return { store: new Store(), Store, prefs, context, values, custom };
}
test('six offline open-source documents include required consent, repo link and complete font licenses', () => {
  assert.deepEqual(catalog.documents.map(d => d.id), ['terms', 'privacy', 'sources', 'privacyChoices', 'third-party-services', 'licenses']);
  assert.deepEqual(catalog.documents.filter(d => d.requiresAcceptance).map(d => d.id), ['terms', 'privacy', 'sources']);
  assert.equal(catalog.contact, 'https://github.com/miloquinn/origo-x-harmonyos/issues');
  assert.equal(catalog.provider, 'Origo X Contributors');
  assert.equal(catalog.bundleVersion, '2026-12-09.1');
  assert.equal(catalog.documents.every(d => d.revision === catalog.bundleVersion && d.effectiveDate === '2026-12-09' &&
    d.updatedAt === '2026-12-09'), true);
  const privacy = catalog.documents.find(d => d.id === 'privacy');
  const privacyText = privacy.sections.flatMap(s => s.paragraphs).join('\n');
  assert.match(privacyText, /ORSP \/ Legado 纯文本书源/);
  assert.match(privacyText, /AES-256-GCM/);
  assert.match(privacyText, /WebDAV/);
  for (const doc of catalog.documents) {
    assert.equal(new Set(doc.sections.map(s => s.id)).size, doc.sections.length);
    assert.match(doc.revision, /^2026-12-09\.1$/);
    assert.ok(doc.sections.every(s => s.paragraphs.length && s.paragraphs.every(p => typeof p === 'string' && p.length > 0)));
  }
  assert.equal(catalog.documents.find(d => d.id === 'licenses').sections.filter(s => s.id.startsWith('font-')).length, 5);
});
test('first launch reads local resources only and waits for explicit durable consent', async () => {
  const f = fixture(); await f.store.initialize(f.context);
  assert.equal(f.store.loaded, true); assert.equal(f.store.accepted, false);
  assert.equal(f.values.get('acceptance'), '');
  await f.store.accept();
  const saved = JSON.parse(f.values.get('acceptance'));
  assert.equal(saved.contentHash.length, 64); assert.ok(saved.acceptedAt); assert.equal(saved.documentVersions.length, 3);
  await f.store.initialize(f.context); assert.equal(f.store.accepted, true);
});
test('failed persistence keeps consent closed and restores the previous cache', async () => {
  const f = fixture(); await f.store.initialize(f.context);
  f.prefs.flush = async () => { throw Error('disk full'); };
  await assert.rejects(f.store.accept(), /保存失败/);
  assert.equal(f.store.accepted, false); assert.equal(f.store.busy, false);
  assert.equal(f.values.get('acceptance'), '');
});
test('failed preference read clears the busy state without accepting', async () => {
  const f = fixture(); await f.store.initialize(f.context);
  f.prefs.get = async () => { throw Error('read failure'); };
  await assert.rejects(f.store.accept()); assert.equal(f.store.busy, false); assert.equal(f.store.accepted, false);
});
test('corrupt or mismatched consent never unlocks startup', async () => {
  for (const raw of ['true', '{}', 'null', 'broken', '{"version":1}']) {
    const f = fixture(raw); await f.store.initialize(f.context); assert.equal(f.store.accepted, false);
  }
  const f = fixture(); await f.store.initialize(f.context); await f.store.accept();
  f.custom.documents.find(d => d.id === 'privacy').sections[0].paragraphs.push('Important change');
  await f.store.initialize(f.context); assert.equal(f.store.accepted, false);
});
test('reference-only license changes preserve consent', async () => {
  const f = fixture(); await f.store.initialize(f.context); await f.store.accept();
  f.custom.documents.find(d => d.id === 'licenses').sections[0].paragraphs.push('License notice');
  await f.store.initialize(f.context); assert.equal(f.store.accepted, true);
});
test('withdrawal is durable and failed withdrawal preserves previous consent', async () => {
  const f = fixture(); await f.store.initialize(f.context); await f.store.accept();
  const previous = f.values.get('acceptance'); const flush = f.prefs.flush;
  f.prefs.flush = async () => { throw Error('disk full'); };
  await assert.rejects(f.store.revoke(), /操作失败/);
  assert.equal(f.store.accepted, true); assert.equal(f.values.get('acceptance'), previous);
  f.prefs.flush = flush; await f.store.revoke();
  await f.store.initialize(f.context); assert.equal(f.store.accepted, false);
});
test('resource errors and incomplete catalogs fail closed', async () => {
  const f = fixture(); f.context.resourceManager.getRawFileContent = async () => { throw Error('missing'); };
  await f.store.initialize(f.context); assert.equal(f.store.loaded, false); assert.equal(f.store.accepted, false);
  const bad = fixture(); bad.custom.documents = bad.custom.documents.filter(d => d.id !== 'privacy');
  await bad.store.initialize(bad.context); assert.equal(bad.store.loaded, false);
});
test('startup defers business stores until consent is accepted', async () => {
  const calls = []; const legal = { accepted: false, initialize: async () => calls.push('legal') };
  const dependencies = {
    LegalStore: { shared: legal }, AppInfo: { versionName: 'test-version' }
  };
  for (const name of ['FontStore', 'LibraryStore', 'ReadingStore', 'SourceStore', 'SourceReadingStore',
    'SourceHealthStore', 'WelcomeLetterStore', 'LegadoRuntime']) {
    dependencies[name] = { shared: { initialize: async () => calls.push(name), attachUI: () => calls.push('ui') } };
  }
  const Startup = load('app/AppStartup.ets', 'AppStartup', dependencies); const startup = new Startup();
  await startup.initialize({}); await startup.start(); assert.deepEqual(calls, ['legal']); assert.equal(startup.ready, false);
  legal.accepted = true; await startup.start(); assert.equal(startup.ready, true);
  assert.deepEqual(calls, ['legal', 'FontStore', 'LibraryStore', 'ReadingStore', 'SourceStore', 'SourceReadingStore',
    'SourceHealthStore', 'WelcomeLetterStore', 'LegadoRuntime']);
});
test('version metadata, open-source links and entry gate remain aligned', () => {
  const info = load('app/AppInfo.ets', 'AppInfo'); const app = JSON.parse(readFileSync(resolve(root, 'AppScope/app.json5'), 'utf8')).app;
  assert.equal(info.versionName, app.versionName); assert.equal(info.versionCode, app.versionCode);
  assert.equal(info.openSourceRepoUrl, 'https://github.com/miloquinn/origo-x-harmonyos');
  assert.equal(info.openSourceIssuesUrl, catalog.contact);
  assert.match(source('pages/Index.ets'), /if \(!this\.legal\.accepted\)/);
  assert.match(source('features/help/AboutSupportPage.ets'), /AppInfo\.openSourceRepoUrl/);
  assert.match(source('features/mine/MinePage.ets'), /AppInfo\.openSourceRepoUrl/);
});
