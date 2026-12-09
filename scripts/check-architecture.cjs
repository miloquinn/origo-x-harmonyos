// Executable architecture contract: imports, source-domain budgets and single entrypoints.
// Baselines live in scripts/architecture-baseline.json and may only shrink.
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..');
const ETS_ROOT = path.join(ROOT, 'entry/src/main/ets');
const CONFIG = JSON.parse(fs.readFileSync(path.join(__dirname, 'architecture-baseline.json'), 'utf8'));
const CONTROL = new Set(['if', 'for', 'while', 'switch', 'catch', 'with', 'return', 'throw', 'new', 'await', 'else', 'do', 'try', 'finally']);

function walk(target, extension, output = []) {
  if (!fs.existsSync(target)) return output;
  const stat = fs.statSync(target);
  if (stat.isFile()) {
    if (target.endsWith(extension)) output.push(target);
    return output;
  }
  if (!stat.isDirectory()) return output;
  for (const entry of fs.readdirSync(target, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    if (!entry.name.startsWith('.')) walk(path.join(target, entry.name), extension, output);
  }
  return output;
}

function relative(file) {
  return path.relative(ROOT, file).split(path.sep).join('/');
}

function lineCount(text) {
  return text.trimEnd().split(/\r?\n/).length;
}

function zoneOf(file) {
  const parts = relative(file).split('/');
  const index = parts.indexOf('ets');
  const local = index >= 0 ? parts.slice(index + 1) : parts;
  if (local[0] === 'core') return 'core';
  if (local[0] === 'features') return `feature:${local[1]}`;
  return local[0];
}

function resolveRelative(from, specifier) {
  if (!specifier.startsWith('.')) return null;
  const base = path.resolve(path.dirname(from), specifier);
  for (const candidate of [base, `${base}.ets`, `${base}.ts`, path.join(base, 'Index.ets')]) {
    if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) return candidate;
  }
  return null;
}

function importsIn(text) {
  const clean = text.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');
  const found = new Set();
  for (const pattern of [
    /\bfrom\s+['"]([^'"]+)['"]/g,
    /(?:^|\n)\s*import\s+['"]([^'"]+)['"]/g,
    /\bimport\s*\(\s*['"]([^'"]+)['"]/g
  ]) {
    for (const match of clean.matchAll(pattern)) found.add(match[1]);
  }
  return [...found];
}

function dependencyIssue(fromZone, toZone) {
  if (fromZone === 'core' && (toZone.startsWith('feature:') || ['app', 'entryability', 'pages'].includes(toZone))) return true;
  return fromZone.startsWith('feature:') && toZone.startsWith('feature:') && fromZone !== toZone;
}

function dependencyViolations(files) {
  const violations = [];
  for (const file of files) {
    for (const specifier of importsIn(fs.readFileSync(file, 'utf8'))) {
      if (!specifier.startsWith('.')) continue;
      const target = resolveRelative(file, specifier);
      if (!target) {
        violations.push({ rule: 'unresolved-import', file: relative(file), detail: specifier });
        continue;
      }
      const fromZone = zoneOf(file);
      const toZone = zoneOf(target);
      if (dependencyIssue(fromZone, toZone)) {
        violations.push({ rule: 'dependency-direction', file: relative(file), detail: `${fromZone} -> ${toZone} (${specifier})` });
      }
    }
  }
  return violations;
}

function stripCode(text) {
  let output = '';
  let state = 'code';
  for (let index = 0; index < text.length; index++) {
    const char = text[index];
    const next = text[index + 1];
    if (state === 'code') {
      if (char === '/' && next === '/') { output += '  '; index++; state = 'line'; continue; }
      if (char === '/' && next === '*') { output += '  '; index++; state = 'block'; continue; }
      if (char === '"' || char === "'" || char === '`') { output += ' '; state = char; continue; }
      output += char; continue;
    }
    if (state === 'line') {
      output += char === '\n' ? '\n' : ' ';
      if (char === '\n') state = 'code';
      continue;
    }
    if (state === 'block') {
      if (char === '*' && next === '/') { output += '  '; index++; state = 'code'; }
      else output += char === '\n' ? '\n' : ' ';
      continue;
    }
    if (char === '\\') {
      output += next === '\n' ? '\n' : '  ';
      if (next !== undefined) index++;
      continue;
    }
    if (char === state) { output += ' '; state = 'code'; continue; }
    output += char === '\n' ? '\n' : ' ';
  }
  return output;
}

function functionLengths(text) {
  const stripped = stripCode(text);
  const lines = stripped.split('\n');
  const offsets = [];
  let offset = 0;
  for (const line of lines) { offsets.push(offset); offset += line.length + 1; }
  const declarations = /^\s*(?:export\s+(?:default\s+)?)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)\s*\(/;
  const methods = /^\s{2,}(?:(?:public|private|protected|static|async|override|readonly|get|set)\s+)*([a-z_$][\w$]*)\s*\([^)]*\)\s*(?::\s*[^{]+)?\{\s*$/;
  const functions = [];
  for (let line = 0; line < lines.length; line++) {
    const declaration = lines[line].match(declarations);
    const method = lines[line].match(methods);
    const name = declaration?.[1] || method?.[1];
    if (!name || CONTROL.has(name) || /^[A-Z]/.test(name)) continue;
    let depth = 0;
    let opened = false;
    let end = -1;
    for (let cursor = offsets[line]; cursor < stripped.length; cursor++) {
      if (stripped[cursor] === '{') { depth++; opened = true; }
      if (stripped[cursor] === '}' && opened && --depth === 0) { end = cursor; break; }
    }
    if (end < 0) continue;
    const endLine = stripped.slice(0, end).split('\n').length;
    functions.push({ name, line: line + 1, length: endLine - line });
  }
  return functions;
}

function budgetViolations() {
  const violations = [];
  const notes = [];
  const scope = CONFIG.fileBudget.scope.flatMap(item => walk(path.resolve(ROOT, item), '.ets').concat(walk(path.resolve(ROOT, item), '.js')));
  const files = [...new Set(scope)];
  let baselined = 0;
  for (const file of files) {
    const key = relative(file);
    const lines = lineCount(fs.readFileSync(file, 'utf8'));
    const override = CONFIG.fileBudget.overrides[key];
    if (override) {
      baselined++;
      if (lines > override.lines) violations.push({ rule: 'file-budget', file: key, detail: `${lines} lines exceeds baseline ${override.lines}; ${override.reason}` });
      else if (lines < override.lines) notes.push(`${key}: ${lines} lines, lower baseline from ${override.lines}`);
    } else if (lines > CONFIG.fileBudget.default) {
      violations.push({ rule: 'file-budget', file: key, detail: `${lines} lines exceeds ${CONFIG.fileBudget.default}` });
    }
  }
  for (const [key, override] of Object.entries(CONFIG.fileBudget.overrides)) {
    if (!files.some(file => relative(file) === key)) violations.push({ rule: 'stale-baseline', file: key, detail: 'baseline entry no longer exists; remove it' });
  }
  return { violations, notes, files: files.length, baselined };
}

function functionBudgetViolations() {
  const violations = [];
  const files = [...new Set(CONFIG.functionBudget.scope.flatMap(item => walk(path.resolve(ROOT, item), '.ets')))];
  let max = 0;
  let total = 0;
  for (const file of files) {
    for (const fn of functionLengths(fs.readFileSync(file, 'utf8'))) {
      total++;
      max = Math.max(max, fn.length);
      if (fn.length > CONFIG.functionBudget.max) {
        violations.push({ rule: 'function-budget', file: relative(file), detail: `${fn.name} has ${fn.length} lines (max ${CONFIG.functionBudget.max})` });
      }
    }
  }
  return { violations, files: files.length, total, max };
}

function entranceViolations() {
  const violations = [];
  const files = walk(path.join(ETS_ROOT, 'core/sources'), '.ets').concat(walk(path.join(ETS_ROOT, 'features/discover'), '.ets'));
  for (const file of files) {
    const key = relative(file);
    const text = fs.readFileSync(file, 'utf8');
    if (text.includes('http.createHttp(') && !CONFIG.networkEntrances.includes(key)) {
      violations.push({ rule: 'network-entrance', file: key, detail: 'source domain must use SourceGateway/Transport' });
    }
    if (text.includes('globalThis.LegadoRuntime.run') && !CONFIG.runtimeEntrances.includes(key)) {
      violations.push({ rule: 'runtime-entrance', file: key, detail: 'only LegadoRuntime may enter the sandbox' });
    }
    if (text.includes('LegadoRuntime.shared.execute(') && !CONFIG.executeEntrances.includes(key)) {
      violations.push({ rule: 'execute-entrance', file: key, detail: 'only SourceApi may dispatch rule actions' });
    }
  }
  return violations;
}

function checkArchitecture() {
  const files = walk(ETS_ROOT, '.ets');
  const dependency = dependencyViolations(files);
  const budgets = budgetViolations();
  const functions = functionBudgetViolations();
  const entrances = entranceViolations();
  return {
    stats: { files: files.length, budgetFiles: budgets.files, baselinedFiles: budgets.baselined, functions: functions.total, maxFunction: functions.max },
    violations: [...dependency, ...budgets.violations, ...functions.violations, ...entrances],
    notes: budgets.notes
  };
}

if (require.main === module) {
  const result = checkArchitecture();
  if (process.argv.includes('--json')) {
    console.log(JSON.stringify(result, null, 2));
  } else {
    console.log(`Architecture guard: ${result.stats.files} ETS files, ${result.stats.functions} source functions (max ${result.stats.maxFunction} lines)`);
    if (result.violations.length) {
      for (const violation of result.violations) console.log(`FAIL ${violation.rule}: ${violation.file} — ${violation.detail}`);
    } else {
      console.log(`PASS imports and entrypoints; file budgets ${result.stats.budgetFiles} files (${result.stats.baselinedFiles} baselined)`);
    }
    for (const note of result.notes) console.log(`NOTE ${note}`);
  }
  if (result.violations.length) process.exitCode = 1;
}

module.exports = { checkArchitecture, dependencyIssue, functionLengths, importsIn, lineCount, zoneOf };
