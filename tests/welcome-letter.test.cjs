const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function loadWelcomeLetter(options = {}) {
  const source = readFileSync(
    resolve(__dirname, '../entry/src/main/ets/core/help/WelcomeLetterStore.ets'),
    'utf8'
  )
    .replace(/^import.*;\n/gm, '')
    .replace(/^export /gm, '')
    .replace(/@ObservedV2\s*/g, '')
    .replace(/@Trace\s*/g, '');

  const store = new Map(Object.entries(options.initial || {}));
  let flushes = 0;
  let putCalls = 0;
  const warnings = [];
  const fakePrefs = {
    get: async (key, fallback) => {
      if (options.failGet) throw new Error('get failed');
      return store.has(key) ? store.get(key) : fallback;
    },
    put: async (key, value) => {
      putCalls++;
      if (options.failPut) throw new Error('put failed');
      store.set(key, value);
    },
    flush: async () => {
      flushes++;
      if (options.failFlush) throw new Error('flush failed');
    }
  };
  const dependencies = {
    preferences: {
      getPreferences: async () => {
        if (options.failOpen) throw new Error('open failed');
        return fakePrefs;
      }
    },
    hilog: {
      warn: (_domain, _tag, fmt, arg) => warnings.push(`${fmt}:${arg}`)
    }
  };
  const loaded = new Function(
    ...Object.keys(dependencies),
    stripTypeScriptTypes(source) + '\nreturn { WelcomeLetterCopy, WelcomeLetterStore };'
  )(...Object.values(dependencies));

  return {
    ...loaded,
    store,
    warnings,
    stats: () => ({ flushes, putCalls })
  };
}

test('welcome letter prompts once for unseen version and persists synchronously on dismiss', async () => {
  const f = loadWelcomeLetter();
  const store = new f.WelcomeLetterStore();
  await store.initialize({}, '0.1.0');
  assert.equal(store.pending, true);

  const pendingPersist = store.markSeen();
  assert.equal(store.pending, false);
  await pendingPersist;

  assert.equal(f.store.get('seen_version'), '0.1.0');
  assert.equal(f.stats().flushes, 1);

  const reopened = new f.WelcomeLetterStore();
  f.store.forEach(() => {});
  await reopened.initialize({}, '0.1.0');
  assert.equal(reopened.pending, false);
});

test('welcome letter re-prompts when version advances and serializes concurrent dismisses', async () => {
  const f = loadWelcomeLetter({ initial: { seen_version: '0.0.9' } });
  const store = new f.WelcomeLetterStore();
  await store.initialize({}, '0.1.0');
  assert.equal(store.pending, true);

  await Promise.all([store.markSeen(), store.markSeen()]);
  assert.equal(store.pending, false);
  assert.equal(f.store.get('seen_version'), '0.1.0');
  assert.equal(f.stats().putCalls, 2);
  assert.equal(f.stats().flushes, 2);
});

test('welcome letter degrades safely when preferences fail without blocking startup', async () => {
  for (const mode of ['failOpen', 'failGet']) {
    const f = loadWelcomeLetter({ [mode]: true });
    const store = new f.WelcomeLetterStore();
    await store.initialize({}, '0.1.0');
    assert.equal(store.pending, false);
    assert.equal(f.warnings.length, 1);
  }

  const writeFail = loadWelcomeLetter({ failPut: true });
  const store = new writeFail.WelcomeLetterStore();
  await store.initialize({}, '0.1.0');
  assert.equal(store.pending, true);
  await store.markSeen();
  assert.equal(store.pending, false);
  assert.equal(writeFail.warnings.length, 1);
});

test('welcome letter copy uses unified brand wording without stale demo/0.1.0 caveats', () => {
  const { WelcomeLetterCopy } = loadWelcomeLetter();
  const body = WelcomeLetterCopy.paragraphs.join('\n');
  assert.match(body, /元知/);
  assert.doesNotMatch(body, /Origo X|Demo|0\.1\.0|简陋/);
  assert.match(body, /新起点/);
  assert.match(body, /意见反馈/);
  assert.match(body, /支持/);
});
