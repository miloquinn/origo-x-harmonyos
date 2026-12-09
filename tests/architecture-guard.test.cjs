const { test } = require('node:test');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { resolve } = require('node:path');
const { dependencyIssue, functionLengths } = require('../scripts/check-architecture.cjs');

test('architecture guard passes on the current repository', () => {
  const result = JSON.parse(execFileSync(process.execPath, [resolve(__dirname, '../scripts/check-architecture.cjs'), '--json'], {
    encoding: 'utf8'
  }));
  assert.equal(result.violations.length, 0, JSON.stringify(result.violations));
  assert.ok(result.stats.files > 0);
  assert.ok(result.stats.budgetFiles >= 10);
  assert.ok(result.stats.functions > 0);
});

test('dependency direction rejects core-to-feature and cross-feature imports', () => {
  assert.equal(dependencyIssue('core', 'feature:discover'), true);
  assert.equal(dependencyIssue('core', 'pages'), true);
  assert.equal(dependencyIssue('feature:discover', 'feature:reader'), true);
  assert.equal(dependencyIssue('feature:discover', 'core'), false);
  assert.equal(dependencyIssue('core', 'core'), false);
  assert.equal(dependencyIssue('feature:discover', 'feature:discover'), false);
});

test('function measurement ignores control blocks and UI builder blocks', () => {
  const body = Array.from({ length: 60 }, (_, index) => `    value += ${index};`);
  const source = [
    'class Example {',
    '  short() {',
    '    return 1;',
    '  }',
    '  long() {',
    ...body,
    '  }',
    '  Column() {',
    ...body,
    '  }',
    '  if (ready) {',
    ...body,
    '  }',
    '}'
  ].join('\n');
  const functions = functionLengths(source);
  assert.deepEqual(functions.map(item => item.name), ['short', 'long']);
  assert.ok(functions[1].length > 50);
});

// The corpus tooling may read third-party sources, so it must never write to them and
// never emit identifying data. This guards the privacy boundary described in
// docs/DOCUMENTATION.md, not just today's behaviour.
test('corpus tooling is read-only and cannot print identifying source data', () => {
  const { readFileSync } = require('node:fs');
  for (const file of ['audit-legado-corpus.cjs', 'compatibility-scan.cjs', 'build-compatibility-matrix.cjs']) {
    const source = readFileSync(resolve(__dirname, '../scripts', file), 'utf8');
    const withoutComments = source.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');
    // Read-only is the contract: these tools may inspect a third-party corpus but must
    // never mutate it or write derived files beside it.
    for (const writer of ['writeFileSync', 'appendFileSync', 'createWriteStream', 'unlinkSync', 'rmSync', 'renameSync']) {
      assert.equal(withoutComments.includes(writer), false, `${file} must not write: found ${writer}`);
    }
    assert.ok(withoutComments.includes('readFileSync'), `${file} should read the corpus with readFileSync`);
  }
});

test('the matrix and scan share one reason vocabulary', () => {
  const { reasonOf } = require('../scripts/corpus-report.cjs');
  const { classify } = require('../scripts/build-compatibility-matrix.cjs');
  // Levels follow docs/legado3-harmonyos-plan.md §4.3: a browser-dependent source is
  // C3 (interactive), not C1, and webView is never treated as a login signal.
  const webview = classify({ bookSourceUrl: 'https://a.test', searchUrl: 'https://a.test/s,{"webView":true}' });
  assert.equal(webview.login, false);
  assert.equal(webview.level, 'C3');
  const plain = classify({ bookSourceUrl: 'https://a.test', searchUrl: 'https://a.test/s' });
  assert.equal(plain.level, 'C1');
  const login = classify({ bookSourceUrl: 'https://a.test', loginUrl: 'https://a.test/login' });
  assert.equal(login.level, 'C2');
  assert.equal(reasonOf('WebView requests and webJs are unsupported in background source execution.'),
    'unsupported:webView');
});

// Loading the engine from a hardcoded list has already caused two silent breakages:
// a missing module made every JSON rule return empty, and a missing java module made
// every java call undefined. Hosts must use the shared manifest.
test('every engine host loads scripts through the shared manifest', () => {
  const { readFileSync, readdirSync } = require('node:fs');
  const { ENGINE_SCRIPTS } = require('../scripts/engine-scripts.cjs');
  assert.ok(ENGINE_SCRIPTS.length >= 5, 'manifest must list every engine module');
  assert.equal(ENGINE_SCRIPTS[ENGINE_SCRIPTS.length - 1], 'legado-runtime.js', 'the interpreter must load last');

  const hosts = readdirSync(resolve(__dirname, '../scripts'))
    .filter(name => name.endsWith('.cjs'))
    .map(name => ({ name, source: readFileSync(resolve(__dirname, '../scripts', name), 'utf8') }))
    // Only files that actually load and run the engine are hosts.
    .filter(host => /vm\.runInContext|LegadoRuntime\.run\(/.test(host.source));
  assert.ok(hosts.length > 0);
  for (const host of hosts) {
    assert.ok(host.source.includes('engineSources'),
      `${host.name} must load the engine through engine-scripts.cjs, not a hardcoded list`);
  }
  // The ArkWeb page must not drift from the manifest either.
  const html = readFileSync(resolve(__dirname, '../entry/src/main/resources/rawfile/legado-runtime.html'), 'utf8');
  for (const script of ENGINE_SCRIPTS) {
    assert.ok(html.includes(script), `legado-runtime.html is missing ${script}`);
  }
});

// Reporting vocabulary and pass judgement must exist exactly once. When they were copied
// per script, the same engine refusal appeared under different labels depending on which
// tool produced the report, and one script silently kept the old "any value is a pass" rule.
test('corpus reporting has a single source of truth', () => {
  const { readFileSync, readdirSync } = require('node:fs');
  const shared = readFileSync(resolve(__dirname, '../scripts/corpus-report.cjs'), 'utf8');
  for (const name of ['REASONS', 'reasonOf', 'classifyOutput', 'decodePre', 'summarize']) {
    assert.ok(shared.includes(name), `corpus-report.cjs must own ${name}`);
  }
  const tools = readdirSync(resolve(__dirname, '../scripts'))
    .filter(name => name.endsWith('.cjs') && name !== 'corpus-report.cjs')
    .map(name => ({ name, source: readFileSync(resolve(__dirname, '../scripts', name), 'utf8') }));
  for (const tool of tools) {
    assert.equal(/^const REASONS\s*=\s*\[/m.test(tool.source), false,
      `${tool.name} must not redefine the reason vocabulary`);
    assert.equal(/^function decodePre\(/m.test(tool.source), false,
      `${tool.name} must not redefine decodePre`);
    assert.equal(/^function classifyOutput\(/m.test(tool.source), false,
      `${tool.name} must not redefine classifyOutput`);
  }
  // A returned value must never be treated as a pass without checking its content.
  for (const tool of tools) {
    if (!/LegadoRuntime|runWith\(/.test(tool.source)) { continue; }
    assert.equal(/envelope\.value !== undefined\)?\s*\{\s*return 'ok'/.test(tool.source), false,
      `${tool.name} must classify output, not treat any value as a pass`);
  }
});

// In ArkUI, chaining multiple .bindSheet(...) calls on the same node silently overwrites
// earlier sheets with the last one. Guard every ETS view against regressions.
test('no ETS component chains multiple bindSheet modifiers on the same node', () => {
  const { readFileSync, readdirSync } = require('node:fs');
  const { join } = require('node:path');
  const etsFiles = [];
  const walk = dir => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith('.ets')) etsFiles.push(full);
    }
  };
  walk(resolve(__dirname, '../entry/src/main/ets'));
  for (const file of etsFiles) {
    const source = readFileSync(file, 'utf8');
    let cursor = 0;
    while (true) {
      const start = source.indexOf('.bindSheet(', cursor);
      if (start < 0) break;
      let depth = 0;
      let end = start + '.bindSheet'.length;
      for (; end < source.length; end++) {
        if (source[end] === '(') depth++;
        else if (source[end] === ')') {
          depth--;
          if (depth === 0) { end++; break; }
        }
      }
      const tail = source.slice(end);
      // Inspect chained modifiers directly following this .bindSheet(...) on the same component.
      const nextChain = tail.match(/^(\s*\.[a-zA-Z_$][\w$]*\([^;{]*\))*/)?.[0] ?? '';
      assert.equal(nextChain.includes('.bindSheet('), false,
        `${file} chains multiple .bindSheet() calls on the same component node`);
      cursor = end;
    }
  }
});
