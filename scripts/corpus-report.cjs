// Shared vocabulary for corpus tooling.
//
// Every compatibility script must report failures with the SAME labels, otherwise the same
// engine refusal appears under different names depending on which script produced the
// report, and trends across dates become meaningless. This file is that single source.
//
// Labels describe what is missing, never which source produced it.

const crypto = require('node:crypto');

/** Ordered from most specific to least; first match wins. */
const REASONS = [
  ['webview requests and webjs are unsupported', 'unsupported:webView'],
  ['browser actions are unsupported', 'unsupported:browser'],
  ['xpath rules are unsupported', 'unsupported:xpath'],
  ['html/css/xpath rules require', 'missing:domparser'],
  ['deviceid is unsupported', 'unsupported:deviceID'],
  ['invalid legado data url', 'invalid:dataUrl'],
  ['non-deterministic during host-call replay', 'invalid:nondeterministic'],
  ['pagination contains a cycle', 'invalid:paginationCycle'],
  ['pagination exceeds', 'invalid:paginationLimit'],
  ['unsupported legado action', 'unsupported:action'],
  ['javaimporter is not defined', 'missing:javaImporter'],
  ['org is not defined', 'missing:orgPackage'],
  ['java.encodeuri is not a function', 'missing:java.encodeURI'],
  ['java.post is not a function', 'missing:java.post'],
  ['java.connect is not a function', 'missing:java.connect'],
  ['java.webview is not a function', 'unsupported:java.webView'],
  ['source.getloginheadermap is not a function', 'missing:getLoginHeaderMap'],
  ['is not a function', 'missing:javaMember'],
  ['is not defined', 'missing:identifier']
];

/** Reasons that mean "this host cannot measure it", not "the source failed". */
const ENVIRONMENT_ONLY = ['missing:domparser', 'unsupported:xpath'];

/** Maps an engine refusal message to a stable label; unknown ones keep a short hash. */
function reasonOf(message) {
  const text = String(message || '').trim().split('\n')[0];
  const lower = text.toLowerCase();
  for (const [needle, label] of REASONS) {
    if (lower.includes(needle)) { return label; }
  }
  return `unknown:${crypto.createHash('sha256').update(text).digest('hex').slice(0, 8)}`;
}

/**
 * A pass requires usable output, not merely a returned value. Empty lists and records
 * without identity fields mean the fixed fixture did not match the source's selectors.
 */
function classifyOutput(action, value) {
  if (value === null || value === undefined) { return 'empty'; }
  if (action === 'search') {
    if (!Array.isArray(value.books)) { return 'no-books'; }
    if (value.books.length === 0) { return 'empty:books'; }
    const usable = value.books.some(book => book && String(book.name || '').trim() &&
      String(book.bookUrl || '').trim());
    return usable ? 'ok' : 'empty:unusable-books';
  }
  if (action === 'catalog') {
    if (!Array.isArray(value.chapters)) { return 'no-chapters'; }
    if (value.chapters.length === 0) { return 'empty:chapters'; }
    const usable = value.chapters.some(chapter => chapter && String(chapter.title || '').trim() &&
      String(chapter.url || '').trim());
    return usable ? 'ok' : 'empty:unusable-chapters';
  }
  if (action === 'content') { return typeof value === 'string' && value.trim() ? 'ok' : 'empty:content'; }
  return 'ok';
}

/** Extracts the JSON payload a headless-Chrome page writes into <pre id="out">. */
function decodePre(html) {
  const match = String(html || '').match(/<pre id="out">([\s\S]*?)<\/pre>/);
  if (!match) { return undefined; }
  const text = match[1].replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
  try { return JSON.parse(text); } catch (_) { return undefined; }
}

/** Summarizes reason counters into counts plus an explicit environment-blocked split. */
function summarize(outcomes, scanned, perLevel) {
  const blocked = ENVIRONMENT_ONLY.reduce((sum, reason) => sum + (outcomes[reason] || 0), 0);
  const measurable = scanned - blocked;
  const passed = outcomes.ok || 0;
  return {
    ok: passed,
    environmentBlocked: blocked,
    measurable,
    passRateOfMeasurable: measurable === 0 ? 0 : Number((passed / measurable * 100).toFixed(2)),
    passRateOfAll: scanned === 0 ? 0 : Number((passed / scanned * 100).toFixed(2)),
    perLevel
  };
}

module.exports = { REASONS, ENVIRONMENT_ONLY, reasonOf, classifyOutput, decodePre, summarize };
