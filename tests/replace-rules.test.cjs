const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function load(file, exports) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace /g, '').replace(/^\s*@Computed\r?\n/gm, '');
  return new Function(stripTypeScriptTypes(source, { mode: 'transform' })
    + `\nreturn { ${exports} };`)();
}
const { applyReplaceRules, defaultReplaceRules, rulesForScope, ReplaceScope, MAX_REPLACE_RULES, MAX_PATTERN_LENGTH } =
  load('core/content/ReplaceRulesStore.ets',
    'applyReplaceRules, defaultReplaceRules, rulesForScope, ReplaceScope, MAX_REPLACE_RULES, MAX_PATTERN_LENGTH');

function rule(overrides = {}) {
  return {
    id: 'r1', name: '规则', pattern: '', replacement: '',
    isRegex: false, enabled: true, scope: ReplaceScope.Reader, ...overrides
  };
}

test('普通文本替换按字面量删除与改写', () => {
  const rules = [rule({ pattern: '请收藏本站', replacement: '' })];
  assert.equal(applyReplaceRules('请收藏本站，本章未完', rules), '，本章未完');
  assert.equal(applyReplaceRules('元知 元知', [rule({ pattern: '元知', replacement: '元知阅读' })]), '元知阅读 元知阅读');
});

test('普通文本替换不解释 $ 占位符', () => {
  assert.equal(applyReplaceRules('a', [rule({ pattern: 'a', replacement: '$&$&' })]), '$&$&');
});

test('正则规则按全局匹配替换', () => {
  const rules = [rule({ pattern: '\\d{4}', replacement: '****', isRegex: true })];
  assert.equal(applyReplaceRules('2024 与 2025', rules), '**** 与 ****');
});

test('禁用规则被跳过', () => {
  const rules = [rule({ pattern: '广告', replacement: '', enabled: false })];
  assert.equal(applyReplaceRules('这是广告内容', rules), '这是广告内容');
});

test('非法正则安全降级，不抛异常也不影响后续规则', () => {
  const rules = [
    rule({ id: 'bad', pattern: '(未闭合', replacement: '', isRegex: true }),
    rule({ id: 'good', pattern: '广告', replacement: '', isRegex: false })
  ];
  assert.equal(applyReplaceRules('广告(未闭合', rules), '(未闭合');
});

test('规则按顺序链式应用', () => {
  const rules = [
    rule({ id: 'a', pattern: '甲', replacement: '乙' }),
    rule({ id: 'b', pattern: '乙', replacement: '丙' })
  ];
  assert.equal(applyReplaceRules('甲', rules), '丙');
});

test('空匹配模式被跳过', () => {
  assert.equal(applyReplaceRules('原文', [rule({ pattern: '', replacement: 'X' })]), '原文');
});

test('超长模式被跳过，避免异常规则拖慢渲染', () => {
  const long = 'x'.repeat(MAX_PATTERN_LENGTH + 1);
  const rules = [rule({ pattern: long, replacement: 'y' })];
  assert.equal(applyReplaceRules(long, rules), long);
});

test('超出最大规则数的规则不再应用', () => {
  const token = (prefix, index) => `${prefix}${String(index).padStart(3, '0')}`;
  const text = Array.from({ length: MAX_REPLACE_RULES + 1 }, (_, index) => token('k', index)).join(' ');
  const rules = Array.from({ length: MAX_REPLACE_RULES + 1 }, (_, index) =>
    rule({ id: `r${index}`, pattern: token('k', index), replacement: token('v', index) }));
  const output = applyReplaceRules(text, rules);
  assert.ok(output.startsWith(`${token('v', 0)} `));
  assert.ok(output.includes(token('k', MAX_REPLACE_RULES)), 'over-limit rule must not run');
  assert.ok(!output.includes(token('v', MAX_REPLACE_RULES)));
});

test('内置示例默认全部关闭', () => {
  const rules = defaultReplaceRules();
  assert.ok(rules.length >= 3);
  assert.ok(rules.every(item => item.enabled === false));
  assert.ok(rules.every(item => typeof item.id === 'string' && item.id.length > 0));
});

test('作用域过滤保留通用规则与目标范围规则', () => {
  const rules = [
    rule({ id: 'all', scope: ReplaceScope.All }),
    rule({ id: 'reader', scope: ReplaceScope.Reader })
  ];
  assert.deepEqual(rulesForScope(rules, ReplaceScope.Reader).map(item => item.id), ['all', 'reader']);
});

test('空输入与空规则集直接返回原文', () => {
  assert.equal(applyReplaceRules('', [rule({ pattern: 'x', replacement: 'y' })]), '');
  assert.equal(applyReplaceRules('原文', []), '原文');
});
