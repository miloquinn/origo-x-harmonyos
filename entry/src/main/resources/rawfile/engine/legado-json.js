(function (root) {
  'use strict';

  // JSONPath subset used by Legado rules, kept separate from the interpreter so each
  // rule language has one owner and one contract test file.
  //
  // Supported shapes (Reader AnalyzeByJSonPath):
  //   $.a.b[0].c       direct paths and array indexes
  //   $.list[*]        array expansion
  //   $..key           recursive descent
  //   $..key[*]        recursive descent + expansion
  //   a||b             first non-empty alternative
  //   a&&b             concatenation in declaration order
  //
  // Filter expressions ($..[?(...)]) are NOT implemented: sources that need them must
  // report a clear gap instead of silently returning wrong data.

  function isObject(value) {
    return value !== null && typeof value === 'object';
  }

  /** `$..key` collects matching descendants, with a depth cap against pathological data. */
  function recursiveValues(value, key, expand) {
    const found = [];
    const visit = (node, depth) => {
      if (depth > 64 || !isObject(node)) { return; }
      if (Array.isArray(node)) {
        for (const item of node) { visit(item, depth + 1); }
        return;
      }
      for (const name of Object.keys(node)) {
        const child = node[name];
        if (name === key && child != null) {
          if (expand && Array.isArray(child)) { found.push.apply(found, child); }
          else { found.push(child); }
        }
        visit(child, depth + 1);
      }
    };
    visit(value, 0);
    return found;
  }

  function directPath(value, path) {
    let values = [value];
    const tokens = path.replace(/^\$\.?/, '').match(/(?:[^.[\]]+)|(?:\[(?:\*|\d+)\])/g) || [];
    for (const token of tokens) {
      const next = [];
      if (token === '[*]') {
        for (const item of values) { if (Array.isArray(item)) { next.push.apply(next, item); } }
      } else if (/^\[\d+\]$/.test(token)) {
        const index = Number(token.slice(1, -1));
        for (const item of values) { if (item != null && item[index] != null) { next.push(item[index]); } }
      } else {
        for (const item of values) {
          if (item != null && Object.prototype.hasOwnProperty.call(Object(item), token) && item[token] != null) {
            next.push(item[token]);
          }
        }
      }
      values = next;
    }
    return values;
  }

  function collapse(values) {
    if (!values.length) { return ''; }
    return values.length === 1 ? values[0] : values;
  }

  /** Evaluates one JSONPath expression, returning '' when nothing matches. */
  function evaluate(value, rule) {
    const path = String(rule == null ? '' : rule).trim();
    if (!path || path === '$') { return value; }
    if (path.includes('&&')) {
      const parts = path.split('&&').map(part => part.trim()).filter(Boolean);
      const collected = [];
      for (const part of parts) {
        const result = evaluate(value, part);
        if (Array.isArray(result)) { collected.push.apply(collected, result); }
        else if (result !== '' && result != null) { collected.push(result); }
      }
      return collapse(collected);
    }
    if (path.includes('..')) {
      const match = /^\$?\.\.([^[]+)(\[\*\])?$/.exec(path);
      if (!match) { return ''; }
      return collapse(recursiveValues(value, match[1].replace(/\.$/, ''), match[2] === '[*]'));
    }
    return collapse(directPath(value, path));
  }

  /** `a||b` returns the first alternative with any result. */
  function firstMatch(value, rule) {
    for (const alternative of String(rule).split('||')) {
      const result = evaluate(value, alternative);
      if (Array.isArray(result) ? result.length > 0 : result !== '' && result != null) { return result; }
    }
    return '';
  }

  root.LegadoJson = Object.freeze({ evaluate, firstMatch });
})(globalThis);
