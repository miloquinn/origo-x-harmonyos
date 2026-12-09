// Open-source hygiene guard: ensures no private backend URLs, secrets, signing artifacts,
// personal credentials, or local workstation paths remain in the public repository.
const { execFileSync } = require('node:child_process');
const { existsSync, readdirSync, readFileSync, statSync } = require('node:fs');
const { join, relative, resolve } = require('node:path');

const ROOT = resolve(__dirname, '..');

const FORBIDDEN_FILENAMES = [
  /\.p12$/i,
  /\.p7b$/i,
  /\.cer$/i,
  /\.csr$/i,
  /\.jks$/i,
  /\.keystore$/i,
  /\.pem$/i,
  /\.key$/i,
  /\.hap$/i,
  /\.hsp$/i,
  /\.app$/i,
  /(^|\/)\.env(\.|$)/i,
  /signing\.json$/i,
  /^local\.properties$/i,
  /^log\.md$/i,
  /^Project\.md$/i,
  /^progress\.txt$/i,
  /^AGENTS\.md$/i,
  /^release\//i,
  /^archive\//i
];

const FORBIDDEN_DIRS = [
  'entry/src/main/ets/core/account',
  'entry/src/main/ets/core/market',
  'entry/src/main/ets/core/support',
  'entry/src/main/ets/features/account'
];

const FORBIDDEN_PATTERNS = [
  { name: 'private API domain', regex: /api\.origox\.site/i },
  { name: 'private site domain', regex: /\borigox\.site\b/i },
  { name: 'legacy domain', regex: /xxread\.top/i },
  { name: 'private bundleName', regex: /com\.niki\.xxread/i },
  { name: 'AGC client_id', regex: /6917618491253460180/ },
  { name: 'aliyun ops host', regex: /aliyun-prod/i },
  { name: 'server deploy path', regex: /\/srv\/open-reading/i },
  { name: 'workstation home path', regex: /\/Users\/origo/i },
  { name: 'release cert developer id', regex: /developer-30086000797949303/ },
  { name: 'R2 storage domain', regex: /r2\.cloudflarestorage\.com/i },
  { name: 'personal email', regex: /xorigo@outlook\.com/i },
  { name: 'personal legal name', regex: /谢旺涛/ },
  { name: 'release keychain prefix', regex: /origo-x-release-/ },
  { name: 'sync device header', regex: /X-Origo-Sync-/ },
  { name: 'reader key header', regex: /X-Origo-Reader-Key/ },
  { name: 'sync v3 endpoint', regex: /\/api\/v3\/sync\// },
  { name: 'cloud files endpoint', regex: /\/api\/v1\/files\/reading\// },
  { name: 'auth endpoint', regex: /\/api\/v1\/auth/ },
  { name: 'DPAPI password file', regex: /password\.dpapi\.xml/i },
  { name: 'backend internal comment', regex: /app\/support\/models\.py/ },
  { name: 'non-empty signingConfigs', regex: /"signingConfigs"\s*:\s*\[\s*\{/ }
];

const IGNORED_DIRS = new Set(['.git', 'node_modules', 'oh_modules', 'build', '.hvigor', '.idea']);
const SELF_FILES = new Set(['scripts/check-oss-hygiene.cjs', 'tests/oss-hygiene.test.cjs']);

function walkRepo(dir, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    if (IGNORED_DIRS.has(entry.name)) { continue; }
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      walkRepo(full, out);
    } else if (entry.isFile()) {
      out.push(relative(ROOT, full).replace(/\\/g, '/'));
    }
  }
  return out;
}

function candidateFiles() {
  if (existsSync(join(ROOT, '.git'))) {
    const out = execFileSync('git', ['ls-files', '-z'], { cwd: ROOT });
    return out.toString('utf8').split('\0').filter(Boolean);
  }
  return walkRepo(ROOT);
}

function isBinary(buf) {
  const sample = buf.subarray(0, Math.min(buf.length, 4096));
  return sample.includes(0);
}

function checkOssHygiene() {
  const violations = [];
  for (const dir of FORBIDDEN_DIRS) {
    if (existsSync(join(ROOT, dir))) {
      violations.push({ file: dir, rule: 'forbidden private backend directory exists' });
    }
  }

  const files = candidateFiles();
  for (const rel of files) {
    if (SELF_FILES.has(rel)) { continue; }
    for (const pat of FORBIDDEN_FILENAMES) {
      if (pat.test(rel)) {
        violations.push({ file: rel, rule: `forbidden filename (${pat})` });
      }
    }
    const full = join(ROOT, rel);
    if (!existsSync(full) || !statSync(full).isFile()) { continue; }
    const buf = readFileSync(full);
    if (isBinary(buf)) { continue; }
    const text = buf.toString('utf8');
    for (const { name, regex } of FORBIDDEN_PATTERNS) {
      if (regex.test(text)) {
        violations.push({ file: rel, rule: `forbidden content: ${name}` });
      }
    }
  }
  return { filesScanned: files.length, violations };
}

if (require.main === module) {
  const result = checkOssHygiene();
  if (result.violations.length > 0) {
    for (const v of result.violations) {
      console.error(`FAIL [oss-hygiene] ${v.file}: ${v.rule}`);
    }
    process.exitCode = 1;
  } else {
    console.log(`PASS [oss-hygiene]: scanned ${result.filesScanned} files, 0 violations.`);
  }
}

module.exports = { checkOssHygiene };
