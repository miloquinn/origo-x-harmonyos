const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function fixture(failure) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets/core/library/StarterBook.ets'), 'utf8')
    .replace(/^import.*;\n/gm, '').replace(/^export /gm, '');
  const files = new Map();
  const imported = [];
  const context = { cacheDir: '/cache', resourceManager: { getRawFileContent: async name => {
    assert.equal(name, 'starter-book.txt');
    if (failure === 'resource') throw new Error('resource failed');
    // A view into a larger buffer must not leak unrelated bytes into the book.
    return new Uint8Array([99, 1, 2, 3, 99]).subarray(1, 4);
  } } };
  const dependencies = {
    fs: { accessSync: path => files.has(path), unlink: async path => files.delete(path) },
    fileUri: { getUriFromPath: path => `file://${path}` },
    LocalFiles: { write: async (path, bytes) => {
      files.set(path, [...new Uint8Array(bytes)]);
      if (failure === 'write') throw new Error('write failed');
    } },
    LibraryStore: { shared: { importFile: async (uri, title, author) => {
      imported.push({ uri, title, author, bytes: files.get(uri.slice(7)) });
      if (failure === 'import') throw new Error('import failed');
      return { book: { id: 'existing-or-new-book-id' }, duplicate: true };
    } } }
  };
  const StarterBook = new Function(...Object.keys(dependencies), stripTypeScriptTypes(source) + '\nreturn StarterBook;')
    (...Object.values(dependencies));
  return { StarterBook, files, imported, context };
}

test('sample imports bounded resource bytes through the regular library and returns its identity', async () => {
  const f = fixture();
  assert.equal(await f.StarterBook.open(f.context), 'existing-or-new-book-id');
  assert.deepEqual(f.imported[0].bytes, [1, 2, 3]);
  assert.equal(f.imported[0].title, '元知 · 初次相遇');
  assert.equal(f.imported[0].author, '元知');
  assert.equal(f.files.size, 0);
});

for (const stage of ['resource', 'write', 'import']) {
  test(`sample propagates ${stage} failure and cleans any temporary file`, async () => {
    const f = fixture(stage);
    await assert.rejects(f.StarterBook.open(f.context), new RegExp(`${stage} failed`));
    assert.equal(f.files.size, 0);
    assert.equal(f.imported.length, stage === 'import' ? 1 : 0);
  });
}
