const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const { randomBytes, createCipheriv, createDecipheriv } = require('node:crypto');

function load(file, names, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export /gm, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source) + `\nreturn {${names.join(',')}};`)
    (...Object.values(dependencies));
}

function environment(options = {}) {
  const aliases = new Map();
  const files = new Map();
  const tags = { ALIAS: 'alias', SECRET: 'secret', RETURN_TYPE: 'return', ACCESSIBILITY: 'accessibility',
    AUTH_TYPE: 'auth', SYNC_TYPE: 'sync', CONFLICT_RESOLUTION: 'conflict' };
  const notFound = () => Object.assign(new Error('not found'), { code: 404 });
  const cryptoFail = () => Object.assign(new Error('huks init failed'), { code: 24000009 });
  const asset = {
    Tag: tags, ReturnType: { ALL: 1 }, ErrorCode: { NOT_FOUND: 404 }, Accessibility: { DEVICE_FIRST_UNLOCKED: 1 },
    AuthType: { NONE: 0 }, SyncType: { NEVER: 0 }, ConflictResolution: { OVERWRITE: 1 },
    async query(query) {
      if (options.assetQueryFail) { throw cryptoFail(); }
      const id = Buffer.from(query.get(tags.ALIAS)).toString('hex');
      if (!aliases.has(id)) throw notFound();
      return [aliases.get(id)];
    },
    async add(record) {
      if (options.assetAddFail) { throw cryptoFail(); }
      aliases.set(Buffer.from(record.get(tags.ALIAS)).toString('hex'), new Map(record));
    },
    async remove(query) { aliases.delete(Buffer.from(query.get(tags.ALIAS)).toString('hex')); }
  };
  let nextFd = 1;
  const openFds = new Map();
  const fs = {
    OpenMode: { READ_ONLY: 1, WRITE_ONLY: 2, TRUNC: 4, CREATE: 8 },
    async open(path, mode) {
      if (mode === 1 && !files.has(path)) { throw new Error('ENOENT'); }
      if ((mode & 2) && (mode & 4)) { files.set(path, Buffer.alloc(0)); }
      const fd = nextFd++; openFds.set(fd, path); return { fd };
    },
    async read(fd, buffer, opts) {
      const data = files.get(openFds.get(fd)) || Buffer.alloc(0);
      const slice = data.subarray(opts.offset, opts.offset + opts.length);
      new Uint8Array(buffer).set(slice); return slice.length;
    },
    async write(fd, data) {
      const path = openFds.get(fd);
      const buf = Buffer.from(data); files.set(path, buf); return buf.length;
    },
    async fsync() {},
    async close(file) { openFds.delete(file.fd); }
  };
  let uuidCounter = 0;
  const NativeEncoder = TextEncoder;
  const NativeDecoder = TextDecoder;
  const util = {
    generateRandomUUID: () => `${(++uuidCounter).toString(16).padStart(8, '0')}-1111-4222-8333-444455556666`,
    TextEncoder: class { encodeInto(value) { return new NativeEncoder().encode(value); } },
    TextDecoder: class { constructor(_encoding, options) { this.decoder = new NativeDecoder('utf-8', options); } decodeToString(value) { return this.decoder.decode(value); } },
    Base64Helper: class {
      encodeToStringSync(value) { return Buffer.from(value).toString('base64'); }
      decodeSync(value) { return new Uint8Array(Buffer.from(value, 'base64')); }
    }
  };
  const cryptoFramework = {
    CryptoMode: { ENCRYPT_MODE: 1, DECRYPT_MODE: 2 },
    createRandom: () => ({ generateRandom: async length => ({ data: new Uint8Array(randomBytes(length)) }) }),
    createSymKeyGenerator: algorithm => {
      assert.equal(algorithm, 'AES256');
      return { convertKey: async blob => ({ data: new Uint8Array(blob.data) }) };
    },
    createCipher: algorithm => {
      assert.equal(algorithm, 'AES256|GCM|NoPadding');
      let mode; let key; let params;
      return {
        async init(nextMode, nextKey, nextParams) { mode = nextMode; key = nextKey.data; params = nextParams; },
        async doFinal(blob) {
          if (mode === 1) {
            const cipher = createCipheriv('aes-256-gcm', Buffer.from(key), Buffer.from(params.iv.data));
            cipher.setAAD(Buffer.from(params.aad.data));
            const encrypted = Buffer.concat([cipher.update(Buffer.from(blob.data)), cipher.final(), cipher.getAuthTag()]);
            return { data: new Uint8Array(encrypted) };
          }
          const decipher = createDecipheriv('aes-256-gcm', Buffer.from(key), Buffer.from(params.iv.data));
          decipher.setAAD(Buffer.from(params.aad.data)); decipher.setAuthTag(Buffer.from(params.authTag.data));
          return { data: new Uint8Array(Buffer.concat([decipher.update(Buffer.from(blob.data)), decipher.final()])) };
        }
      };
    }
  };
  let memory = {}, disk = {}, fail = false;
  const prefs = {
    async get(key, fallback) { return Object.hasOwn(memory, key) ? memory[key] : fallback; },
    async has(key) { return Object.hasOwn(memory, key); },
    async put(key, value) { memory[key] = value; }, async delete(key) { delete memory[key]; },
    async clear() { memory = {}; },
    async flush() { if (fail) { fail = false; throw new Error('disk full'); } disk = { ...memory }; }
  };
  const preferences = { getPreferences: async (_context, options) => { assert.equal(options.name, 'legado_sessions_v1'); return prefs; } };
  const { LegadoSessionStore } = load('core/sources/LegadoSessionStore.ets', ['LegadoSessionStore'],
    { asset, util, cryptoFramework, preferences, fs });
  return { LegadoSessionStore, asset, aliases, files, prefs, disk: () => disk, memory: () => memory,
    fail: () => { fail = true; }, replace: values => { memory = { ...values }; disk = { ...values }; } };
}

const firstKey = 'a'.repeat(64);
const secondKey = 'b'.repeat(64);

test('sessions restore through a device-local AES-256-GCM key without plaintext tokens in Preferences', async () => {
  const env = environment();
  const first = new env.LegadoSessionStore(); await first.initialize({});
  const state = JSON.stringify({ variables: { token: 'private-token' }, cookies: ['sid=secret'] });
  await first.write(firstKey, state);
  const persisted = env.disk()[firstKey];
  assert.equal(typeof persisted, 'string'); assert.doesNotMatch(persisted, /private-token|sid=secret/);
  const envelope = JSON.parse(persisted);
  assert.deepEqual(Object.keys(envelope).sort(), ['ciphertext', 'iv', 'version']);
  const keyRecord = [...env.aliases.values()][0];
  assert.equal(keyRecord.get(env.asset.Tag.SECRET).byteLength, 32);
  assert.equal(keyRecord.get(env.asset.Tag.SYNC_TYPE), env.asset.SyncType.NEVER);
  const restored = new env.LegadoSessionStore(); await restored.initialize({});
  assert.equal(await restored.read(firstKey), state);
  assert.equal(await restored.read(secondKey), undefined);
});

test('tampered ciphertext reports an integrity failure and is not silently removed', async () => {
  const env = environment(); const store = new env.LegadoSessionStore(); await store.initialize({});
  await store.write(firstKey, JSON.stringify({ token: 'secret' }));
  const values = env.disk(); const record = JSON.parse(values[firstKey]);
  const ciphertext = Buffer.from(record.ciphertext, 'base64'); ciphertext[0] ^= 0xff;
  record.ciphertext = ciphertext.toString('base64'); values[firstKey] = JSON.stringify(record); env.replace(values);
  const restored = new env.LegadoSessionStore(); await restored.initialize({});
  await assert.rejects(restored.read(firstKey), /登录状态已失效/);
  assert.equal(env.disk()[firstKey], values[firstKey]);
});

test('failed preference flush rolls back storage and leaves the committed session cache readable', async () => {
  const env = environment(); const store = new env.LegadoSessionStore(); await store.initialize({});
  const oldState = JSON.stringify({ token: 'old' }); const newState = JSON.stringify({ token: 'new' });
  await store.write(firstKey, oldState); const committed = env.disk()[firstKey];
  env.fail(); await assert.rejects(store.write(firstKey, newState), /保存失败/);
  assert.equal(env.disk()[firstKey], committed);
  assert.equal(await store.read(firstKey), oldState);
  const restored = new env.LegadoSessionStore(); await restored.initialize({});
  assert.equal(await restored.read(firstKey), oldState);
});

test('AAD isolates source sessions even when encrypted records are swapped', async () => {
  const env = environment(); const store = new env.LegadoSessionStore(); await store.initialize({});
  await store.write(firstKey, JSON.stringify({ source: 'first' }));
  await store.write(secondKey, JSON.stringify({ source: 'second' }));
  assert.notEqual(env.disk()[firstKey], env.disk()[secondKey]);
  const swapped = env.disk(); swapped[secondKey] = swapped[firstKey]; env.replace(swapped);
  const restored = new env.LegadoSessionStore(); await restored.initialize({});
  await assert.rejects(restored.read(secondKey), /登录状态已失效/);
});

test('session JSON enforces valid source hashes and a 256 KiB UTF-8 boundary', async () => {
  const env = environment(); const store = new env.LegadoSessionStore(); await store.initialize({});
  assert.throws(() => store.write('not-a-sha', '{}'), /登录信息无效/);
  assert.throws(() => store.write(firstKey, '{broken'), /格式有误/);
  const exact = `{"value":"${'a'.repeat(256 * 1024 - 12)}"}`;
  assert.equal(new TextEncoder().encode(exact).byteLength, 256 * 1024);
  await store.write(firstKey, exact); assert.equal(await store.read(firstKey), exact);
  const oversized = `{"value":"${'a'.repeat(256 * 1024 - 11)}"}`;
  assert.throws(() => store.write(secondKey, oversized), /数据过大/);
});

test('removing one source clears its cached and persisted credentials while preserving others', async () => {
  const env = environment(); const store = new env.LegadoSessionStore(); await store.initialize({});
  await store.write(firstKey, '{"token":"first"}'); await store.write(secondKey, '{"token":"second"}');
  await store.remove(firstKey);
  assert.equal(await store.read(firstKey), undefined);
  assert.equal(await store.read(secondKey), '{"token":"second"}');
  const restored = new env.LegadoSessionStore(); await restored.initialize({});
  assert.equal(await restored.read(firstKey), undefined);
  assert.equal(await restored.read(secondKey), '{"token":"second"}');
});

test('failed removal preserves the committed encrypted session and reports failure', async () => {
  const env = environment(); const store = new env.LegadoSessionStore(); await store.initialize({});
  await store.write(firstKey, '{"token":"retained"}'); const previous = env.disk()[firstKey];
  env.fail(); await assert.rejects(store.remove(firstKey), /未能清除/);
  assert.equal(env.disk()[firstKey], previous); assert.equal(await store.read(firstKey), '{"token":"retained"}');
});

test('falls back to encrypted sandbox key file when AssetStoreKit is unavailable', async () => {
  const env = environment({ assetQueryFail: true, assetAddFail: true });
  const context = { filesDir: '/sandbox/files' };
  const first = new env.LegadoSessionStore(); await first.initialize(context);
  const state = JSON.stringify({ variables: { token: 'emu-secret' }, cookies: ['sid=emu'] });
  await first.write(firstKey, state);
  assert.doesNotMatch(env.disk()[firstKey], /emu-secret|sid=emu/);
  assert.equal(env.files.get('/sandbox/files/.origo_sources_key_v1.bin').length, 32);
  const restored = new env.LegadoSessionStore(); await restored.initialize(context);
  assert.equal(await restored.read(firstKey), state);
});

test('rotates key and clears unreadable sessions when AssetStore key is corrupted', async () => {
  const env = environment();
  const first = new env.LegadoSessionStore(); await first.initialize({});
  await first.write(firstKey, '{"token":"old"}');
  const aliasHex = [...env.aliases.keys()][0];
  env.aliases.get(aliasHex).set(env.asset.Tag.SECRET, new Uint8Array(4));
  const recovered = new env.LegadoSessionStore(); await recovered.initialize({});
  assert.equal(await recovered.read(firstKey), undefined);
  await recovered.write(firstKey, '{"token":"fresh"}');
  assert.equal(await recovered.read(firstKey), '{"token":"fresh"}');
});

test('reuses existing sandbox key even when AssetStoreKit later returns NOT_FOUND', async () => {
  const env = environment({ assetQueryFail: true, assetAddFail: true });
  const context = { filesDir: '/sandbox/files' };
  const first = new env.LegadoSessionStore(); await first.initialize(context);
  const savedKey = Buffer.from(env.files.get('/sandbox/files/.origo_sources_key_v1.bin'));
  const state = JSON.stringify({ variables: { token: 'keep-me' }, cookies: [] });
  await first.write(firstKey, state);

  env.asset.query = async () => { throw Object.assign(new Error('not found'), { code: 404 }); };
  const restarted = new env.LegadoSessionStore(); await restarted.initialize(context);
  assert.deepEqual(Buffer.from(env.files.get('/sandbox/files/.origo_sources_key_v1.bin')), savedKey);
  assert.equal(await restarted.read(firstKey), state);
  assert.equal(restarted.deviceId, first.deviceId);
});
