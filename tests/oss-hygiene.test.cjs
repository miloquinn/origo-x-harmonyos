const { test } = require('node:test');
const assert = require('node:assert/strict');
const { checkOssHygiene } = require('../scripts/check-oss-hygiene.cjs');

test('open-source repository contains no secrets, signing materials, or private backend details', () => {
  const result = checkOssHygiene();
  assert.deepEqual(result.violations, []);
  assert.ok(result.filesScanned > 50);
});
