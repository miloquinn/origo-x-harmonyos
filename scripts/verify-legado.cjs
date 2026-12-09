// Runs the shipped interpreter against an external, unchanged source definition.
// Node is only the verification host; the app supplies HTTP/crypto through ArkTS.
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFile } = require('node:child_process');
const { engineSources } = require('./engine-scripts.cjs');
const { promisify } = require('node:util');
const runFile = promisify(execFile);

function argument(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : fallback;
}
const sourcePath = argument('--source');
if (!sourcePath) throw new Error('Usage: node scripts/verify-legado.cjs --source original.json --query 书名 [--pick 来源] [--chapters 2] [--explore N] [--explore-page P] [--login-info-stdin]');
// Device codes must look like real devices: sources run anti-forgery checks on
// the id and a literal test string gets the account flagged (2026-10-15).
// Keep one stable, properly formatted id per machine in ~/.origo/.
function stableDeviceId() {
  const os = require('node:os');
  const dir = path.join(os.homedir(), '.origo');
  const file = path.join(dir, 'verify-device-id');
  try {
    const existing = fs.readFileSync(file, 'utf8').trim();
    if (/^[0-9a-f]{16}$/.test(existing)) return existing;
  } catch (_) {}
  const generated = crypto.randomBytes(8).toString('hex');
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(file, generated, { mode: 0o600 });
  return generated;
}
const verifyDeviceId = stableDeviceId();
const sourceBytes = fs.readFileSync(sourcePath);
const imported = JSON.parse(sourceBytes.toString('utf8').replace(/^\uFEFF/, ''));
const definition = Array.isArray(imported) ? imported[0] : imported;
const context = vm.createContext({ URL, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer });
// Shared manifest: a hardcoded list here once ran without the java module, which made
// every java.* call report "not a function" during live verification.
for (const script of engineSources()) {
  vm.runInContext(script.source, context, { filename: script.path });
}
let state = {};
const calls = [];
let privateValues = [];
function safeError(message) {
  return privateValues.reduce((text, value) => value ? text.split(value).join('[redacted]') : text, String(message));
}

function bytes(value, encoding) {
  return Buffer.from(value, encoding === 'bytes' ? undefined : encoding === 'utf8' ? 'utf8' : encoding);
}
function encoded(value, encoding) { return encoding === 'bytes' ? Array.from(value) : value.toString(encoding); }
async function host(call) {
  const args = call.args;
  if (call.op === 'cookieGet') return '';
  if (call.op === 'cookieSet' || call.op === 'cookieRemove') return true;
  if (call.op === 'digest') return crypto.createHash(String(args[0]).toLowerCase().replace(/-/g, '')).update(bytes(args[1], args[2] || 'utf8')).digest(args[3] || 'hex');
  if (call.op === 'hmac') {
    const name = String(args[0]).replace(/^hmac/i, '').replace(/-/g, '').toLowerCase();
    return crypto.createHmac(name, bytes(args[2], Array.isArray(args[2]) ? 'bytes' : 'utf8'))
      .update(bytes(args[1], 'utf8')).digest(args[3] || 'hex');
  }
  if (call.op === 'crypto') {
    const [transformation, keyText, ivText, mode, value, inputEncoding, outputEncoding, tagBits] = args;
    const key = bytes(keyText, Array.isArray(keyText) ? 'bytes' : 'utf8');
    const iv = ivText == null || ivText === '' ? null : bytes(ivText, Array.isArray(ivText) ? 'bytes' : 'utf8');
    const [family, blockMode, padding] = transformation.toLowerCase().split('/');
    if (family !== 'aes') throw new Error(`Verification host does not support ${family}`);
    const algorithm = `aes-${key.length * 8}-${blockMode}`;
    if (blockMode === 'gcm') {
      const tagLen = tagBits ? Math.max(4, Math.floor(Number(tagBits) / 8)) : 16;
      const raw = bytes(value, inputEncoding);
      if (mode === 'encrypt') {
        const cipher = crypto.createCipheriv(algorithm, key, iv, { authTagLength: tagLen });
        const enc = Buffer.concat([cipher.update(raw), cipher.final()]);
        return encoded(Buffer.concat([enc, cipher.getAuthTag()]), outputEncoding);
      }
      const decipher = crypto.createDecipheriv(algorithm, key, iv, { authTagLength: tagLen });
      decipher.setAuthTag(raw.subarray(raw.length - tagLen));
      return encoded(Buffer.concat([decipher.update(raw.subarray(0, raw.length - tagLen)), decipher.final()]), outputEncoding);
    }
    const cipher = (mode === 'encrypt' ? crypto.createCipheriv : crypto.createDecipheriv)(algorithm, key, blockMode === 'ecb' ? null : iv);
    cipher.setAutoPadding(padding !== 'nopadding');
    return encoded(Buffer.concat([cipher.update(bytes(value, inputEncoding)), cipher.final()]), outputEncoding);
  }
  if (call.op !== 'request') throw new Error(`Unsupported verification call ${call.op}`);
  const request = args[0];
  const target = new URL(request.url);
  const argv = ['--silent', '--show-error', '--max-time', '25', '--request', request.method || 'GET', '--dump-header', '-'];
  for (const [key, value] of Object.entries(request.headers || {})) argv.push('--header', `${key}: ${value}`);
  if (request.body != null) argv.push('--data-binary', request.body);
  argv.push(request.url);
  let result;
  try { result = await runFile('curl', argv, { maxBuffer: 10 * 1024 * 1024, encoding: 'buffer' }); }
  catch (_) { throw new Error('Verification HTTP request failed'); }
  const separator = result.stdout.indexOf('\r\n\r\n');
  if (separator < 0) throw new Error('Missing HTTP response headers');
  const head = result.stdout.subarray(0, separator).toString();
  const status = Number(head.match(/HTTP\/[\d.]+ (\d+)/)?.[1]);
  const headers = {};
  for (const line of head.split('\r\n').slice(1)) {
    const split = line.indexOf(':');
    if (split > 0) headers[line.slice(0, split).toLowerCase()] = line.slice(split + 1).trim();
  }
  const body = new TextDecoder(request.charset || 'utf-8').decode(result.stdout.subarray(separator + 4));
  calls.push({ method: request.method, endpoint: target.origin + target.pathname, status, bytes: Buffer.byteLength(body) });
  return { body, status, headers, url: request.url };
}
async function execute(action, input) {
  const completed = [];
  const started = Date.now();
  const payload = { definition, action, input: { ...input, actionTimestamp: started, androidId: verifyDeviceId, userAgent: 'OrigoX HarmonyOS' }, state, completed };
  for (let round = 0; round < 512; round++) {
    const envelope = JSON.parse(context.LegadoRuntime.run(payload));
    if (envelope.pending) {
      const entry = { ...envelope.pending };
      try { entry.value = await host(entry); } catch (error) {
        entry.error = error.message;
        if (entry.op === 'crypto') console.log(JSON.stringify({ stage: 'crypto', failed: true, error: safeError(error.message) }));
      }
      completed.push(entry); continue;
    }
    if (envelope.error) throw new Error(`${action}: ${envelope.error}`);
    state = envelope.state;
    return envelope.value;
  }
  throw new Error(`${action}: exceeded bridge call limit`);
}

async function main() {
  if (process.argv.includes('--login-info-stdin')) {
    const loginInfo = JSON.parse(fs.readFileSync(0, 'utf8'));
    privateValues = Object.values(loginInfo).filter(value => typeof value === 'string');
    const controls = typeof definition.loginUi === 'string' ? JSON.parse(definition.loginUi) : definition.loginUi;
    const button = (controls || []).find(control => control.type === 'button' && control.action);
    if (!button) throw new Error('Source has no declared login action');
    const login = await execute('login', { loginInfo, actionScript: button.action });
    console.log(JSON.stringify({ stage: 'login', hasLoginHeader: login.hasLoginHeader }));
  }
  const exploreIndex = process.argv.includes('--explore') ? Number(argument('--explore', '0')) : null;
  let candidates = [];
  if (exploreIndex !== null) {
    const kindsResponse = await execute('exploreKinds', {});
    const kinds = (Array.isArray(kindsResponse.kinds) ? kindsResponse.kinds : [])
      .filter(kind => kind && typeof kind.title === 'string' && kind.title.trim() && typeof kind.url === 'string' && kind.url.trim());
    console.log(JSON.stringify({
      stage: 'exploreKinds', count: kinds.length, messages: kindsResponse.messages || [],
      titles: kinds.slice(0, 60).map(kind => `${kinds.indexOf(kind)}:${kind.title}`)
    }));
    const kind = kinds[exploreIndex];
    if (!kind) throw new Error(`explore kind index ${exploreIndex} out of range (${kinds.length})`);
    const explorePage = Number(argument('--explore-page', '1'));
    const listed = await execute('explore', { url: kind.url, page: explorePage });
    candidates = listed.books || [];
    console.log(JSON.stringify({
      stage: 'explore', kind: kind.title, page: explorePage, count: candidates.length, hasMore: listed.hasMore === true,
      messages: listed.messages || [],
      sample: candidates.slice(0, 6).map(book => ({ name: book.name, author: book.author }))
    }));
    if (!candidates.length) throw new Error(`explore kind "${kind.title}" returned no books`);
  }
  const query = argument('--query', '狂人日记');
  const pick = argument('--pick', '');
  if (candidates.length === 0) {
    const searched = await execute('search', { key: query, page: 1 });
    console.log(JSON.stringify({ stage: 'search', sourceSHA256: crypto.createHash('sha256').update(sourceBytes).digest('hex'), query, count: searched.books.length }));
    candidates = searched.books.filter(book => !pick || JSON.stringify(book).includes(pick));
  }
  console.log(JSON.stringify({ candidates: candidates.slice(0, 8).map(book => ({ name: book.name, author: book.author, lastChapter: book.lastChapter })) }));
  const errors = [];
  for (const candidate of candidates.slice(0, 8)) {
    try {
      const book = await execute('detail', { book: candidate });
      console.log(JSON.stringify({ stage: 'detail', name: book.name, author: book.author, hasToc: !!book.tocUrl }));
      const catalog = await execute('catalog', { book });
      const chapters = catalog.chapters.filter(chapter => chapter.url && !chapter.isVolume);
      console.log(JSON.stringify({ stage: 'catalog', count: chapters.length, first: chapters[0]?.title }));
      if (!chapters.length) throw new Error('empty catalog');
      const startChapter = Math.max(0, Number(argument('--start-chapter', '0')));
      const limit = Math.min(chapters.length - startChapter, Number(argument('--chapters', '2')));
      if (limit < 1) throw new Error('No chapters in the selected range');
      let total = 0;
      for (const chapter of chapters.slice(startChapter, startChapter + limit)) {
        const content = await execute('content', { book: catalog.book, chapter });
        if (typeof content !== 'string' || !content.trim()) throw new Error('empty content');
        if (/未登录|请先登录|API\s*请求失败|登录后阅读/.test(content)) throw new Error('source returned a login/error message instead of content');
        const hanCharacters = (content.match(/[\u3400-\u9fff]/g) || []).length;
        if (hanCharacters < Number(argument('--min-han', '100'))) throw new Error(`content failed Chinese plaintext check: ${hanCharacters} Han characters`);
        total += Buffer.byteLength(content);
        console.log(JSON.stringify({ stage: 'content', title: chapter.title, characters: content.length,
          hanCharacters,
          sha256: crypto.createHash('sha256').update(content).digest('hex') }));
      }
      console.log(JSON.stringify({ complete: true, verifiedChapters: limit, totalChapters: chapters.length, contentBytes: total, requests: calls }));
      return;
    } catch (error) { errors.push(safeError(error.message)); console.log(JSON.stringify({ candidateFailed: candidate.name, error: safeError(error.message) })); }
  }
  throw new Error(`No candidate completed: ${errors.join('; ')}`);
}
main().catch(error => { console.error(safeError(error.message)); process.exitCode = 1; });
