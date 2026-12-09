(function (root) {
  'use strict';

  // Generic Legado 3.0 rule combinators and variable directives:
  //   @put:{k:rule} / @get:{k}
  //   a||b (fallback), a&&b (concat), a%%b (interleave)
  //   rule##pattern##replacement (global) and rule##pattern##replacement### (first match only)
  // Kept out of legado-runtime.js so rule combinator grammar has one auditable owner.

  const text = (value) => value == null ? '' : String(value);

  /** Splits `rule` by a 2-char operator (`||`, `&&`, `%%`) outside quotes, brackets and <js> blocks. */
  function splitTopLevel(rule, op) {
    const input = text(rule);
    if (!input.includes(op)) { return [input]; }
    if (/^\s*@js:/i.test(input)) { return [input]; }
    const parts = [];
    let start = 0;
    let quote = '';
    let paren = 0;
    let bracket = 0;
    let brace = 0;
    let inJs = false;
    for (let i = 0; i < input.length; i++) {
      if (inJs) {
        if (input.slice(i, i + 5).toLowerCase() === '</js>') { inJs = false; i += 4; }
        continue;
      }
      if (!quote && input.slice(i, i + 4).toLowerCase() === '<js>') { inJs = true; i += 3; continue; }
      const ch = input[i];
      if (quote) { if (ch === quote && input[i - 1] !== '\\') { quote = ''; } continue; }
      if (ch === '"' || ch === "'") { quote = ch; continue; }
      if (ch === '(') { paren++; continue; }
      if (ch === ')') { paren = Math.max(0, paren - 1); continue; }
      if (ch === '[') { bracket++; continue; }
      if (ch === ']') { bracket = Math.max(0, bracket - 1); continue; }
      if (ch === '{') { brace++; continue; }
      if (ch === '}') { brace = Math.max(0, brace - 1); continue; }
      if (paren === 0 && bracket === 0 && brace === 0 && input[i] === op[0] && input[i + 1] === op[1]) {
        parts.push(input.slice(start, i));
        start = i + 2;
        i++;
      }
    }
    if (parts.length === 0) { return [input]; }
    parts.push(input.slice(start));
    return parts.map((item) => item.trim()).filter(Boolean);
  }

  /** Finds matching closing `}` for `{` at `openIndex`, respecting quotes and escapes. */
  function findMatchingBrace(input, openIndex) {
    let depth = 0;
    let quote = '';
    for (let i = openIndex; i < input.length; i++) {
      const ch = input[i];
      if (quote) {
        if (ch === quote && input[i - 1] !== '\\') { quote = ''; }
        continue;
      }
      if (ch === '"' || ch === "'") { quote = ch; continue; }
      if (ch === '{') { depth++; continue; }
      if (ch === '}') {
        depth--;
        if (depth === 0) { return i; }
      }
    }
    return -1;
  }

  /** Splits comma-separated `k:v` entries at top level without breaking nested braces/brackets/quotes. */
  function splitTopLevelCommas(body) {
    const items = [];
    let start = 0;
    let quote = '';
    let paren = 0;
    let bracket = 0;
    let brace = 0;
    for (let i = 0; i < body.length; i++) {
      const ch = body[i];
      if (quote) {
        if (ch === quote && body[i - 1] !== '\\') { quote = ''; }
        continue;
      }
      if (ch === '"' || ch === "'") { quote = ch; continue; }
      if (ch === '(') { paren++; continue; }
      if (ch === ')') { paren = Math.max(0, paren - 1); continue; }
      if (ch === '[') { bracket++; continue; }
      if (ch === ']') { bracket = Math.max(0, bracket - 1); continue; }
      if (ch === '{') { brace++; continue; }
      if (ch === '}') { brace = Math.max(0, brace - 1); continue; }
      if (ch === ',' && paren === 0 && bracket === 0 && brace === 0) {
        items.push(body.slice(start, i));
        start = i + 1;
      }
    }
    items.push(body.slice(start));
    return items.map((item) => item.trim()).filter(Boolean);
  }

  /** Parses `@put:{...}` blocks, evaluates their inner rules, writes variables and strips the directive. */
  function applyPut(rule, evalExpr, putVar) {
    let remaining = text(rule);
    if (!/@put:\s*\{/i.test(remaining) || /^\s*@js:/i.test(remaining)) { return remaining; }
    let out = '';
    let cursor = 0;
    while (cursor < remaining.length) {
      const slice = remaining.slice(cursor);
      const match = /@put:\s*\{/i.exec(slice);
      if (!match) { out += slice; break; }
      const openIndex = cursor + match.index + match[0].length - 1;
      const closeIndex = findMatchingBrace(remaining, openIndex);
      if (closeIndex < 0) { out += slice; break; }
      out += remaining.slice(cursor, cursor + match.index);
      const rawObj = remaining.slice(openIndex, closeIndex + 1);
      let entries = null;
      try { entries = JSON.parse(rawObj); } catch (_) {
        entries = {};
        const body = rawObj.slice(1, -1).trim();
        for (const pair of splitTopLevelCommas(body)) {
          const colon = pair.indexOf(':');
          if (colon <= 0) { continue; }
          const k = pair.slice(0, colon).trim().replace(/^["']|["']$/g, '');
          const v = pair.slice(colon + 1).trim().replace(/^["']|["']$/g, '');
          if (k) { entries[k] = v; }
        }
      }
      if (entries && typeof entries === 'object') {
        for (const key of Object.keys(entries)) {
          const val = evalExpr(text(entries[key]));
          putVar(key, Array.isArray(val) ? val.map(text).join('\n') : text(val));
        }
      }
      cursor = closeIndex + 1;
    }
    return out.trim();
  }

  /** Matches a standalone `@get:{key}` rule so its value is returned literally, not re-parsed as CSS. */
  function exactGet(rule, getVar) {
    const match = /^@get:\s*\{([^{}]+)\}$/i.exec(text(rule).trim());
    if (!match) { return null; }
    return { value: text(getVar(match[1].trim().replace(/^["']|["']$/g, ''))) };
  }

  /** Substitutes embedded `@get:{key}` placeholders inside a larger string or template. */
  function applyGet(rule, getVar) {
    const input = text(rule);
    if (!/@get:\s*\{/i.test(input)) { return input; }
    return input.replace(/@get:\s*\{([^{}]+)\}/ig, (_, key) => text(getVar(key.trim().replace(/^["']|["']$/g, ''))));
  }

  /** Splits `baseRule##pattern##replacement` (and trailing `###` for first-only replace) outside JS blocks. */
  function splitRegex(rule) {
    const input = text(rule);
    if (!input.includes('##') || /^\s*@js:/i.test(input) || /<js>[\s\S]*?<\/js>/i.test(input)) { return null; }
    const parts = input.split('##');
    if (parts.length < 2) { return null; }
    const baseRule = parts[0].trim();
    const pattern = parts[1] || '';
    let rest = parts.slice(2).join('##');
    let firstOnly = false;
    if (parts.length >= 4 && parts[parts.length - 1] === '' && parts[parts.length - 2].endsWith('#')) {
      firstOnly = true;
      rest = parts.slice(2, -1).join('##').slice(0, -1);
    } else if (rest.endsWith('###')) {
      firstOnly = true;
      rest = rest.slice(0, -3);
    } else if (parts.length === 3 && rest === '#') {
      firstOnly = true;
      rest = '';
    }
    return { baseRule, pattern, replacement: rest, firstOnly };
  }

  function applyRegex(selected, spec) {
    const flags = spec.firstOnly ? '' : 'g';
    const replaceOne = (value) => {
      try { return text(value).replace(new RegExp(spec.pattern, flags), spec.replacement); }
      catch (_) {
        const str = text(value);
        return spec.firstOnly ? str.replace(spec.pattern, spec.replacement) : str.split(spec.pattern).join(spec.replacement);
      }
    };
    return Array.isArray(selected) ? selected.map(replaceOne) : replaceOne(selected);
  }

  function isNonEmpty(value) {
    if (value == null || value === '') { return false; }
    if (Array.isArray(value)) { return value.length > 0; }
    return true;
  }

  /** Combines top-level `||`, `&&` or `%%` rule branches. Returns `{ matched, value }`. */
  function combine(raw, evalPart, list) {
    const orParts = splitTopLevel(raw, '||');
    if (orParts.length > 1) {
      let lastError = null;
      for (const part of orParts) {
        try {
          const value = evalPart(part);
          if (isNonEmpty(value)) { return { matched: true, value }; }
        } catch (err) {
          if (err && err.__legadoPending) { throw err; }
          lastError = err;
        }
      }
      if (lastError) { throw lastError; }
      return { matched: true, value: list ? [] : '' };
    }
    const modParts = splitTopLevel(raw, '%%');
    if (modParts.length > 1) {
      const lists = modParts.map((part) => {
        const value = evalPart(part);
        return Array.isArray(value) ? value : (isNonEmpty(value) ? [value] : []);
      });
      const max = lists.reduce((acc, item) => Math.max(acc, item.length), 0);
      const interleaved = [];
      for (let i = 0; i < max; i++) {
        for (const group of lists) { if (i < group.length) { interleaved.push(group[i]); } }
      }
      return { matched: true, value: list ? interleaved : interleaved.map(text).join('\n') };
    }
    const andParts = splitTopLevel(raw, '&&');
    if (andParts.length > 1) {
      const collected = [];
      for (const part of andParts) {
        const value = evalPart(part);
        if (Array.isArray(value)) { collected.push.apply(collected, value); }
        else if (isNonEmpty(value)) { collected.push(value); }
      }
      return { matched: true, value: list ? collected : collected.map(text).join('\n') };
    }
    return { matched: false, value: undefined };
  }

  function putCache(cacheObj, key, value, maxEntries, maxBytes) {
    const name = text(key);
    if (Object.prototype.hasOwnProperty.call(cacheObj, name)) { delete cacheObj[name]; }
    cacheObj[name] = value;
    const entryLimit = maxEntries || 256;
    const byteLimit = maxBytes || 128 * 1024;
    const keys = Object.keys(cacheObj);
    for (let i = 0; i < keys.length - entryLimit; i++) { delete cacheObj[keys[i]]; }
    try {
      while (Object.keys(cacheObj).length > 0 && JSON.stringify(cacheObj).length > byteLimit) {
        delete cacheObj[Object.keys(cacheObj)[0]];
      }
    } catch (_) { delete cacheObj[name]; }
    return value;
  }

  root.LegadoRules = Object.freeze({ splitTopLevel, applyPut, exactGet, applyGet, splitRegex, applyRegex, combine, putCache });
})(globalThis);
