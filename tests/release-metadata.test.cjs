const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync, readdirSync, existsSync } = require('node:fs');
const { resolve } = require('node:path');
const { checkRules, contractNames } = require('../scripts/release-contracts.cjs');

const root = resolve(__dirname, '..');

function resourceValue(path, name) {
  const resources = JSON.parse(readFileSync(resolve(root, path), 'utf8'));
  return resources.string.find(item => item.name === name)?.value;
}

test('application and localized launcher labels use the established application name', () => {
  const name = resourceValue('entry/src/main/resources/base/element/string.json', 'EntryAbility_label');
  assert.equal(name, '元知');
  assert.equal(resourceValue('AppScope/resources/base/element/string.json', 'app_name'), name);
  const resources = 'entry/src/main/resources';
  for (const locale of readdirSync(resolve(root, resources), { withFileTypes: true })) {
    if (locale.name !== 'base' && !/^[a-z]{2}_[A-Z]{2}$/.test(locale.name)) continue;
    assert.equal(resourceValue(`${resources}/${locale.name}/element/string.json`, 'EntryAbility_label'), name,
      `launcher name in ${locale.name}`);
  }
});

test('application and entry ability use layered icon and clean entry media directory', () => {
  const appJson = JSON.parse(readFileSync(resolve(root, 'AppScope/app.json5'), 'utf8'));
  assert.equal(appJson.app.icon, '$media:layered_image');

  const moduleJson = JSON.parse(readFileSync(resolve(root, 'entry/src/main/module.json5'), 'utf8'));
  const entryAbility = moduleJson.module.abilities.find(a => a.name === 'EntryAbility');
  assert.ok(entryAbility, 'EntryAbility must be declared');
  assert.equal(entryAbility.icon, '$media:layered_image');
  assert.equal(entryAbility.startWindowIcon, '$media:app_icon');

  for (const file of ['layered_image.json', 'foreground.png', 'background.png', 'app_icon.png']) {
    assert.equal(existsSync(resolve(root, 'AppScope/resources/base/media', file)), true, `missing AppScope media ${file}`);
  }
  const layered = JSON.parse(readFileSync(resolve(root, 'AppScope/resources/base/media/layered_image.json'), 'utf8'));
  assert.deepEqual(layered['layered-image'], {
    background: '$media:background',
    foreground: '$media:foreground'
  });

  for (const legacy of ['layered_image.json', 'foreground.png', 'background.png', 'startIcon.png']) {
    assert.equal(existsSync(resolve(root, 'entry/src/main/resources/base/media', legacy)), false,
      `legacy template media ${legacy} should be removed`);
  }
});

test('about sheet and legal documents expose the same open-source attribution', () => {
  const appInfo = readFileSync(resolve(root, 'entry/src/main/ets/app/AppInfo.ets'), 'utf8');
  const developerMatch = appInfo.match(/developerName:\s*string\s*=\s*'([^']+)'/);
  assert.ok(developerMatch, 'AppInfo.developerName must be declared');
  const developerName = developerMatch[1];
  assert.equal(developerName, 'Origo X Contributors');

  const minePage = readFileSync(resolve(root, 'entry/src/main/ets/features/mine/MinePage.ets'), 'utf8');
  assert.match(minePage, /\$\{AppInfo\.developerName\}/);
  assert.match(minePage, /AppInfo\.openSourceRepoUrl/);

  const legal = JSON.parse(readFileSync(resolve(root, 'entry/src/main/resources/rawfile/legal/documents.json'), 'utf8'));
  assert.equal(legal.provider, developerName);
});

test('release obfuscation rules keep all @Monitor path segments including reader seek triggers', () => {
  checkRules();
  const names = new Set(contractNames());
  for (const required of ['seekRevision', 'documentRevision', 'layoutRevision', 'chapterLoading', 'chapterError']) {
    assert.ok(names.has(required), `expected ${required} in release contract keep list`);
  }
});
