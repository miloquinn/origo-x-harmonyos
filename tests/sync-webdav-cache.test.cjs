const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const { resolve } = require('node:path');

function loadClass(relative, name, dependencies = {}) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', relative), 'utf8')
    .replace(/^import .*;\r?\n/gm, '')
    .replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '')
    .replace(/^@Concurrent\r?\n/gm, '')
    .replace(/@Trace /g, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source, { mode: 'transform' }) + `\nreturn ${name};`)
    (...Object.values(dependencies));
}

const fakeUtil = {
  TextEncoder: class {
    encodeInto(text) { return Buffer.from(text, 'utf8'); }
  },
  Base64Helper: class {
    encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
  }
};

test('WebDavClient validates URLs, constructs Basic Auth, and parses PROPFIND XML safely', () => {
  const WebDavClient = loadClass('core/sync/WebDavClient.ets', 'WebDavClient', {
    util: fakeUtil,
    asset: {},
    preferences: {},
    fs: {},
    http: {},
    LibraryBackup: {},
    LocalFiles: {}
  });

  assert.equal(WebDavClient.validateServerUrl('https://dav.example.com/dav/'), 'https://dav.example.com/dav');
  assert.equal(WebDavClient.validateServerUrl('http://192.168.1.10:5244/dav'), 'http://192.168.1.10:5244/dav');
  assert.throws(() => WebDavClient.validateServerUrl('http://public.example.com/dav'), /https:\/\//);
  assert.throws(() => WebDavClient.validateServerUrl('file:///tmp'), /https:\/\//);

  assert.equal(WebDavClient.normalizeRemoteDir('/OrigoX/../backups/'), 'OrigoX/backups');
  assert.equal(
    WebDavClient.fileUrl({ serverUrl: 'https://dav.example.com/dav', username: 'u', remoteDir: 'OrigoX' }, 'OrigoX-2026.zip'),
    'https://dav.example.com/dav/OrigoX/OrigoX-2026.zip'
  );
  assert.throws(
    () => WebDavClient.fileUrl({ serverUrl: 'https://dav.example.com', username: 'u', remoteDir: 'OrigoX' }, '../evil.zip'),
    /无效/
  );
  assert.equal(WebDavClient.buildBasicAuth('alice', 's3cr3t'), `Basic ${Buffer.from('alice:s3cr3t').toString('base64')}`);

  const xml = `<?xml version="1.0" encoding="utf-8"?>
    <D:multistatus xmlns:D="DAV:">
      <D:response>
        <D:href>/dav/OrigoX/</D:href>
        <D:propstat><D:prop><D:displayname>OrigoX</D:displayname></D:prop></D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/OrigoX/OrigoX-2026-12-01.zip</D:href>
        <D:propstat><D:prop><D:getcontentlength>102400</D:getcontentlength><D:getlastmodified>Tue, 01 Dec 2026 08:00:00 GMT</D:getlastmodified></D:prop></D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/OrigoX/OrigoX-2026-12-03.zip</D:href>
        <D:propstat><D:prop><D:getcontentlength>204800</D:getcontentlength></D:prop></D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/OrigoX/readme.txt</D:href>
        <D:propstat><D:prop><D:getcontentlength>128</D:getcontentlength></D:prop></D:propstat>
      </D:response>
    </D:multistatus>`;
  const parsed = WebDavClient.parsePropfindXml(xml, 'OrigoX');
  assert.equal(parsed.length, 2);
  assert.equal(parsed[0].name, 'OrigoX-2026-12-03.zip');
  assert.equal(parsed[0].size, 204800);
  assert.equal(parsed[1].name, 'OrigoX-2026-12-01.zip');
});

test('CacheCleaner formats sizes and strictly protects books, covers, and custom fonts', () => {
  const CacheCleaner = loadClass('core/sync/CacheCleaner.ets', 'CacheCleaner', { fs: {} });
  assert.equal(CacheCleaner.formatBytes(0), '0 KB');
  assert.equal(CacheCleaner.formatBytes(512), '512 B');
  assert.equal(CacheCleaner.formatBytes(2048), '2.0 KB');
  assert.equal(CacheCleaner.formatBytes(3 * 1024 * 1024), '3.0 MB');

  const sha = 'a'.repeat(64);
  // Protected user data must return undefined.
  assert.equal(CacheCleaner.classifyEntry('books', `${sha}.epub`), undefined);
  assert.equal(CacheCleaner.classifyEntry('books', `${sha}.txt`), undefined);
  assert.equal(CacheCleaner.classifyEntry('books', `${sha}-cover-123.jpg`), undefined);
  assert.equal(CacheCleaner.classifyEntry('fonts', `custom_${sha}.ttf`), undefined);
  assert.equal(CacheCleaner.classifyEntry('books', '../escape'), undefined);

  // Safe cleanable entries.
  assert.equal(CacheCleaner.classifyEntry('books', `${sha}-assets`), 'epubAssets');
  assert.equal(CacheCleaner.classifyEntry('fonts', 'source_han_serif.ttf'), 'onlineFonts');
  assert.equal(CacheCleaner.classifyEntry('cache', 'origo-backup-123.zip'), 'tempExports');
  assert.equal(CacheCleaner.classifyEntry('cache', 'font-import-1.tmp'), 'tempExports');
  assert.equal(CacheCleaner.classifyEntry('cache', 'webview_cache'), 'systemCache');
});
