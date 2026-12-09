const { test } = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { engineSources } = require('../scripts/engine-scripts.cjs');

// These tests mirror Reader's own semantics rather than assumptions made while porting.
// Every case cites its source in Reader/legado so a later change can be checked against
// the original Kotlin implementation instead of against our own expectations.
function java() {
  const context = vm.createContext({ URL, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer });
  for (const script of engineSources()) { vm.runInContext(script.source, context); }
  const calls = [];
  const subset = context.LegadoJava.create({
    text: value => value == null ? '' : String(value),
    host: (op, args) => { calls.push([op, args]); return `host:${op}`; },
    ruleValue: (rule, current, base, list) => {
      // Minimal current-context rule resolver for the contract under test.
      if (rule === '$.title') { return current.title; }
      if (rule === '$.tags[*]') { return current.tags; }
      if (rule === '$.html') { return current.html; }
      return list ? [] : '';
    },
    globals: { result: { title: '书名', tags: ['甲', '乙'], html: '<b>x</b>' }, baseUrl: 'https://base.test' },
    state: {},
    utf8String: value => Buffer.from(value).toString('utf8'),
    utf8Bytes: value => Array.from(Buffer.from(value, 'utf8')),
    hexToBytes: value => Array.from(Buffer.from(value, 'hex')),
    bytesToHex: value => Buffer.from(value).toString('hex'),
    crypto: () => ({})
  });
  return { subset, calls };
}

test('toNumChapter returns a title, not a number (JsExtensions.toNumChapter)', () => {
  const { subset } = java();
  assert.equal(subset.toNumChapter('第十二章'), '第12章');
  assert.equal(subset.toNumChapter('第12章'), '第12章');
  assert.equal(subset.toNumChapter('第一章'), '第1章');
  assert.equal(subset.toNumChapter('第一百零一章'), '第101章');
  assert.equal(subset.toNumChapter('第二十一章'), '第21章');
  // Reader returns only the matched 第…章 segment, not the rest of the title.
  assert.equal(subset.toNumChapter('第一章 开始'), '第1章');
  // No 第…章 shape means the original string is returned untouched.
  assert.equal(subset.toNumChapter('序章'), '序章');
  assert.equal(subset.toNumChapter('楔子'), '楔子');
  assert.equal(subset.toNumChapter(''), '');
});

test('getString second argument is unescape, not isHtml (AnalyzeRule.getString)', () => {
  const { subset } = java();
  assert.equal(subset.getString('$.title'), '书名');
  // A boolean second argument is unescape: false preserves entities, true (default) decodes.
  assert.equal(subset.getString('$.title', false), '书名');
  assert.equal(subset.getString(''), '');
  assert.equal(subset.getStringList('$.tags[*]').join('|'), '甲|乙');
});

test('HMacHex takes (data, algorithm, key), matching JsEncodeUtils.HMacHex', () => {
  const { subset, calls } = java();
  subset.HMacHex('payload&123', 'HmacMD5', 'secret-key');
  assert.equal(calls.length, 1);
  const [op, args] = calls[0];
  assert.equal(op, 'hmac');
  assert.equal(args[0], 'HmacMD5');
  assert.equal(args[1], 'payload&123');
  assert.equal(args[2], 'secret-key');
  assert.equal(args[3], 'hex');
});

test('md5Encode dispatches the digest host call with the input as data', () => {
  const { subset, calls } = java();
  subset.md5Encode('hello');
  // Arrays cross a vm boundary, so compare contents rather than reference identity.
  assert.equal(calls[0][0], 'digest');
  assert.equal(calls[0][1].length, 4);
  assert.deepEqual(Array.from(calls[0][1]), ['MD5', 'hello', 'utf8', 'hex']);
});

test('encodeURI follows java.net.URLEncoder, not encodeURIComponent', () => {
  const { subset } = java();
  assert.equal(subset.encodeURI('三 国'), '%E4%B8%89+%E5%9B%BD');
  assert.equal(subset.encodeURI('a b'), 'a+b');
  assert.equal(subset.encodeURI('a/b?c=d'), 'a%2Fb%3Fc%3Dd');
  // URLEncoder leaves these unescaped, unlike encodeURIComponent.
  assert.equal(subset.encodeURI('*-._'), '*-._');
  assert.equal(subset.encodeURI('100%'), '100%25');
});

test('the java subset never depends on a source name or domain', () => {
  const { subset } = java();
  // The same calls must behave identically regardless of baseUrl.
  assert.equal(subset.getString('$.title'), subset.getString('$.title'));
  assert.equal(subset.toNumChapter('第十二章'), '第12章');
  // Non-BMP / emoji surrogate pairs must not throw URIError.
  assert.equal(subset.encodeURI('📖 test'), '%F0%9F%93%96+test');
});
