// The runtime page loads a fixed set of engine scripts in a fixed order.
// Every host (ArkWeb page, Node tests, verification CLI, corpus tooling) must load the
// same list, otherwise a new engine module works in one host and silently breaks in
// another. Keeping the list here makes that impossible to forget.
//
// Order matters: java helpers and the explore/login extensions must be defined before
// legado-runtime.js builds its java surface.
const fs = require('node:fs');
const path = require('node:path');

const RAWFILE = path.resolve(__dirname, '../entry/src/main/resources/rawfile');

const ENGINE_SCRIPTS = [
  'engine/legado-css.js',
  'engine/legado-json.js',
  'engine/legado-rules.js',
  'engine/legado-jsoup.js',
  'engine/legado-java.js',
  'engine/legado-explore.js',
  'engine/legado-login.js',
  'legado-runtime.js'
];

function enginePath(relative) {
  return path.join(RAWFILE, relative);
}

function engineSources() {
  return ENGINE_SCRIPTS.map(relative => ({ relative, path: enginePath(relative), source: fs.readFileSync(enginePath(relative), 'utf8') }));
}

module.exports = { RAWFILE, ENGINE_SCRIPTS, engineSources };
