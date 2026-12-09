const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const crypto = require('node:crypto');

const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/sources/LegadoTransport.ets'), 'utf8')
  .replace(/^import.*;\n/gm, '').replace(/^export /gm, '');
function load(handler = () => { throw Error('unexpected network'); }) {
  const requests = [];
  const http = { HttpDataType: { ARRAY_BUFFER: 1 }, createHttp: () => ({
    destroy() {}, async request(location, options) {
      requests.push({ location, options });
      const response = await handler(location, options);
      const bytes = Buffer.from(response.body || '', 'utf8');
      return { responseCode: response.status || 200, header: response.headers || {}, result: bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) };
    }
  }) };
  const framework = {
    CryptoMode: { ENCRYPT_MODE: 0, DECRYPT_MODE: 1 },
    createMd(algorithm) {
      const digest = crypto.createHash(algorithm.toLowerCase());
      return { async update(value) { digest.update(value.data); }, async digest() { return { data: new Uint8Array(digest.digest()) }; } };
    },
    createSymKeyGenerator: () => ({ async convertKey(value) { return value.data; } }),
    createCipher(transformation) {
      const [algorithm, block, padding] = transformation.split('|'); let cipher;
      return {
        async init(mode, key, parameters) {
          const native = `aes-${key.length * 8}-${block.toLowerCase()}`;
          assert.match(algorithm, /^AES/);
          cipher = (mode === 0 ? crypto.createCipheriv : crypto.createDecipheriv)(native, key, block === 'ECB' ? null : parameters.iv.data);
          cipher.setAutoPadding(padding !== 'NoPadding');
        },
        async doFinal(input) { return { data: new Uint8Array(Buffer.concat([cipher.update(input.data), cipher.final()])) }; }
      };
    }
  };
  const util = {
    TextEncoder: class { encodeInto(text) { return new Uint8Array(Buffer.from(text)); } },
    TextDecoder: class { constructor(label) { this.decoder = new TextDecoder(label); } decodeToString(bytes) { return this.decoder.decode(bytes); } },
    Base64Helper: class { decodeSync(text) { return new Uint8Array(Buffer.from(text, 'base64')); } encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } }
  };
  const models = new Function('http', 'url', 'util', 'cryptoFramework', stripTypeScriptTypes(source) + '\nreturn {LegadoCookies,LegadoTransport,LegadoCrypto};')(http, { URL }, util, framework);
  return { ...models, requests };
}

test('source cookies respect host, path, TLS, max-age and source isolation after restore', () => {
  const { LegadoCookies } = load(); const jar = new LegadoCookies();
  jar.set('https://a.test/books/1', 'sid=one; Path=/books; Secure');
  assert.equal(jar.get('https://a.test/books/2'), 'sid=one');
  assert.equal(jar.get('https://a.test/bookstore/2'), '');
  assert.equal(jar.get('http://a.test/books/2'), '');
  assert.equal(jar.get('https://b.test/books/2'), '');
  jar.set('https://a.test/books/1', 'bad=two; Domain=b.test; Path=/');
  assert.equal(jar.get('https://b.test/'), '');
  const restored = new LegadoCookies(); restored.restore(jar.serialize());
  assert.equal(restored.get('https://a.test/books/2'), 'sid=one');
  assert.equal(new LegadoCookies().get('https://a.test/books/2'), '');
  jar.set('https://a.test/', 'sid=deleted; Path=/books; Max-Age=0; Expires=Wed, 21 Oct 2037 07:28:00 GMT');
  assert.equal(jar.get('https://a.test/books/2'), '');
});

test('HTTP POST redirects preserve final URL, scope cookies and remove cross-origin authorization', async () => {
  const fixture = load((location, options) => {
    if (location === 'https://a.test/start') return { status: 302, headers: { Location: 'https://b.test/next', 'Set-Cookie': 'a=one; Path=/' } };
    assert.equal(location, 'https://b.test/next'); assert.equal(options.method, 'GET');
    assert.equal(options.extraData, undefined); assert.equal(options.header.Authorization, undefined);
    assert.equal(options.header.Cookie, undefined);
    assert.equal(options.header['X-Api-Key'], undefined); assert.equal(options.header['X-Token'], undefined);
    return { body: '正文', headers: { 'Content-Type': 'text/plain; charset=utf-8' } };
  });
  const transport = new fixture.LegadoTransport();
  const result = await transport.request({ url: 'https://a.test/start', method: 'POST', body: '{}',
    headers: { Authorization: 'source-token', 'X-Api-Key': 'private', 'X-Token': 'private' } });
  assert.equal(result.url, 'https://b.test/next'); assert.equal(result.body, '正文');
  assert.equal(transport.cookies.get('https://a.test/'), 'a=one');
  assert.equal(fixture.requests.length, 2);
});

test('cancellation and unsupported methods cannot make a network request', async () => {
  const fixture = load(); const transport = new fixture.LegadoTransport();
  await assert.rejects(transport.request({ url: 'file:///tmp/book' }), /链接格式不正确/);
  await assert.rejects(transport.request({ url: 'https://a.test/', method: 'BOGUS' }), /暂不支持/);
  transport.cancel(); await assert.rejects(transport.request({ url: 'https://a.test/' }), /取消/);
  assert.equal(fixture.requests.length, 0);
});

test('native AES bridge preserves Chinese plaintext, bytes, hex and Base64 conventions', async () => {
  const { LegadoCrypto } = load(); const key = '0123456789abcdef'; const iv = 'fedcba9876543210';
  const plain = '中文正文\n第二行 📖';
  const encrypted = await LegadoCrypto.run(['AES/CBC/PKCS5Padding', key, iv, 'encrypt', plain, 'utf8', 'base64']);
  const restored = await LegadoCrypto.run(['AES/CBC/PKCS5Padding', key, iv, 'decrypt', Array.from(Buffer.from(encrypted, 'base64')), 'bytes', 'utf8']);
  assert.equal(restored, plain);
  assert.equal(await LegadoCrypto.digest('SHA-256', plain), crypto.createHash('sha256').update(plain).digest('hex'));
  assert.equal(await LegadoCrypto.digest('MD5', 'YWJj', 'base64', 'base64'), crypto.createHash('md5').update('abc').digest('base64'));
});

test('multi-key script cookies preserve every key and response exposes setCookies list', async () => {
  const fixture = load(() => ({
    body: 'ok',
    headers: { 'Set-Cookie': ['sid=abc; Path=/', 'uid=42; Path=/'] }
  }));
  const transport = new fixture.LegadoTransport();
  transport.cookies.set('https://multi.test/', 'qttoken=tok123; deviceId=dev456');
  const stored = transport.cookies.get('https://multi.test/');
  assert.ok(stored.includes('qttoken=tok123'));
  assert.ok(stored.includes('deviceId=dev456'));

  const res = await transport.request({ url: 'https://multi.test/login', method: 'GET' });
  assert.deepEqual(res.setCookies, ['sid=abc; Path=/', 'uid=42; Path=/']);
});
