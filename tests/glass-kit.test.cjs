const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

const policySource = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/theme/GlassPolicy.ets'), 'utf8')
  .replace(/^export /gm, '');
const policy = new Function(
  stripTypeScriptTypes(policySource, { mode: 'transform' }) +
  '\nreturn { resolveGlassTier, resolveGlassStyleLevel, resolveFallbackAlpha };'
)();

test('resolveGlassTier applies 3-tier material degradation across API levels and user toggle', () => {
  assert.equal(policy.resolveGlassTier(true, true, true), 'material');
  assert.equal(policy.resolveGlassTier(true, false, true), 'blur');
  assert.equal(policy.resolveGlassTier(false, true, true), 'blur');
  assert.equal(policy.resolveGlassTier(false, false, true), 'blur');
  assert.equal(policy.resolveGlassTier(true, true, false), 'solid');
  assert.equal(policy.resolveGlassTier(false, false, false), 'solid');
});

test('resolveGlassStyleLevel and fallback alpha normalize invalid inputs safely', () => {
  assert.equal(policy.resolveGlassStyleLevel('bar', 'thin'), 'thin');
  assert.equal(policy.resolveGlassStyleLevel('bar', 'regular'), 'regular');
  assert.equal(policy.resolveGlassStyleLevel('bar', 'thick'), 'thick');
  assert.equal(policy.resolveGlassStyleLevel('header', 'unknown'), 'thick');
  assert.equal(policy.resolveGlassStyleLevel('panel', undefined), 'thin');

  assert.equal(policy.resolveFallbackAlpha(undefined), 0.72);
  assert.equal(policy.resolveFallbackAlpha(NaN), 0.72);
  assert.equal(policy.resolveFallbackAlpha(0.1), 0.4);
  assert.equal(policy.resolveFallbackAlpha(1.5), 1);
  assert.equal(policy.resolveFallbackAlpha(0.85), 0.85);
});
