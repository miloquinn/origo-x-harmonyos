const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

// ArkTS enums are not supported by Node's type stripping; a string-valued enum
// projects to the same name -> value table the display layer reads at runtime.
function decodeEnums(source) {
  return source.replace(/\benum (\w+) \{([\s\S]*?)\n\}/g, (match, name, body) => {
    const entries = body.split(',').map(item => item.trim()).filter(Boolean).map(item => {
      const [key, value] = item.split('=').map(part => part.trim());
      return `${key}: ${value}`;
    });
    return `const ${name} = {${entries.join(', ')}};`;
  });
}

function load(file, names) {
  const source = readFileSync(resolve(__dirname, '../entry/src/main/ets', file), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '').replace(/^export \{.*\} from .*;\r?\n/gm, '')
    .replace(/^export /gm, '').replace(/^@ObservedV2\r?\n/gm, '').replace(/@Trace |@Computed\s*/g, '');
  return new Function(stripTypeScriptTypes(decodeEnums(source)) + `\nreturn {${names.join(',')}};`)();
}

const presentation = load('core/sources/SourceBookPresentation.ets',
  ['SourceBookPresentation', 'SourceDetailField', 'normalizeSourceIntro']);

// Only fields read by the projection are supplied; the class never needs a full book.
function detail(description, author = '未知作者') {
  return new presentation.SourceBookPresentation({ description, author, title: '测试书' });
}
const field = presentation.SourceDetailField;

test('plain prose stays verbatim and produces no metadata', () => {
  const raw = '这是一段普通简介，没有字段。\n\n第二段继续，含冒号：但只是正文。';
  const view = detail(raw);
  assert.equal(view.synopsis, raw);
  assert.equal(view.supplement, '');
  assert.equal(view.original, raw);
  assert.equal(view.fields.size, 0);
});

test('labelled intro lines project into detail fields while the raw text survives', () => {
  const raw = '书名：测试书\n作者：张三\n字数：12万字\n状态：连载中\n简介：这是一个故事。\n第二段。';
  const view = detail(raw, '张三');
  assert.equal(view.value(field.author), '张三');
  assert.equal(view.value(field.wordCount), '12万字');
  assert.equal(view.value(field.status), '连载中');
  assert.equal(view.synopsis, '这是一个故事。\n第二段。');
  assert.match(view.supplement, /书名：测试书/);
  assert.equal(view.value(field.synopsis), '');
  assert.equal(view.original, raw);
});

test('HTML, named and numeric entities decode once for display', () => {
  const view = detail('<p>简介：<b>故事</b>&hellip;</p><p>版权：&copy; 2026&mdash;某站</p>');
  assert.equal(view.synopsis, '故事…');
  assert.equal(view.value(field.copyright), '© 2026—某站');
  assert.equal(presentation.normalizeSourceIntro('&#x4E2D;文 &#x1F600;'), '中文 😀');
  assert.equal(presentation.normalizeSourceIntro('&ldquo;引号&rdquo; a&nbsp;b'), '“引号” a b');
  assert.equal(presentation.normalizeSourceIntro('&lt;不是标签&gt;'), '<不是标签>');
  assert.equal(presentation.normalizeSourceIntro('&#8203;隐形'), '隐形');
});

test('double-escaped markup becomes line breaks and literal angle brackets survive', () => {
  assert.equal(presentation.normalizeSourceIntro('上行&amp;lt;br&amp;gt;下行'), '上行\n下行');
  assert.equal(presentation.normalizeSourceIntro('a &lt;br&gt; b'), 'a\nb');
  assert.equal(presentation.normalizeSourceIntro('1 < 2 > 0'), '1 < 2 > 0');
  assert.equal(presentation.normalizeSourceIntro('a < b > c'), 'a < b > c');
  assert.equal(presentation.normalizeSourceIntro('<3 收藏'), '<3 收藏');
  assert.equal(presentation.normalizeSourceIntro('<!-- 注释 -->正文'), '正文');
  assert.equal(presentation.normalizeSourceIntro('a<script>x</script>b'), 'axb');
});

test('conflicting labels keep the first value and move the rest into the supplement', () => {
  const view = detail('作者：A\n作者：B\n简介：故事');
  assert.equal(view.value(field.author), 'A');
  assert.match(view.supplement, /作者：B/);
  assert.equal(view.synopsis, '故事');

  const mismatch = detail('作者：别人的名字\n简介：故事', '真实作者');
  assert.equal(mismatch.value(field.author), '别人的名字');
  assert.match(mismatch.supplement, /作者：别人的名字/);
});

test('metadata-looking template debris never becomes a field', () => {
  const view = detail('{{""}}\n状态：连载中\n简介：真实内容');
  assert.equal(view.value(field.status), '连载中');
  assert.equal(view.synopsis, '真实内容');
  assert.doesNotMatch(view.supplement, /\{\{/);
});

test('reader counts are abbreviated exactly like the Flutter detail page shows them', () => {
  const readers = presentation.SourceBookPresentation.readers;
  assert.equal(readers('1,234,567人'), '123.5万');
  assert.equal(readers('20000'), '2万');
  assert.equal(readers('9,999'), '9,999');
  assert.equal(readers('1234 人阅读'), '1,234');
  assert.equal(readers('很多'), '很多');
});

test('normalization is bounded and never throws on adversarial markup', () => {
  // Assert output properties only: wall-clock assertions turn this into a flaky
  // test under machine load, and termination is already what these cases prove.
  assert.doesNotThrow(() => presentation.normalizeSourceIntro('<'.repeat(10000)));
  assert.doesNotThrow(() => presentation.normalizeSourceIntro('&'.repeat(10000)));
  assert.doesNotThrow(() => presentation.normalizeSourceIntro('&#x110000;&#0;&#xD800;&#99999999;'));
  assert.equal(presentation.normalizeSourceIntro('   '), '');
  assert.equal(presentation.normalizeSourceIntro('&'.repeat(10000)).length, 10000);
  assert.equal(presentation.normalizeSourceIntro('&#x110000;&#0;&#xD800;&#99999999;'), '');
  assert.equal(presentation.normalizeSourceIntro('字'.repeat(10000)).length, 10000);
  assert.equal(presentation.normalizeSourceIntro('\u200B'.repeat(5000)), '');
});
