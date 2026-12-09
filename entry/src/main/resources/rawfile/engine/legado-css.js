(function (root) {
  'use strict';

  // Legado CSS rule parsing, kept out of the legacy interpreter so it stops growing.
  //
  // Semantics follow Reader legado AnalyzeByJSoup.ElementsSingle.findIndexSet:
  //   tag.div.0      keep only the 0th match (negative counts from the end)
  //   tag.div!0      exclude the 0th match
  //   tag.div.0:3    keep indexes 0..3, ':' separates a range, an optional third part is a step
  //   tag.div[-1,3]  bracket form; '!' before the list switches to exclusion
  //   a||b           alternative rules, first non-empty result wins
  //
  // Nothing here depends on a source name, URL or site: it is pure selector grammar.

  /** Splits a rule on top-level `||`, respecting quotes and brackets. */
  function alternatives(rule) {
    const parts = [];
    let depth = 0;
    let quote = '';
    let start = 0;
    for (let i = 0; i < rule.length; i++) {
      const char = rule[i];
      if (quote) { if (char === quote && rule[i - 1] !== '\\') { quote = ''; } continue; }
      if (char === '"' || char === "'") { quote = char; continue; }
      if (char === '[' || char === '(') { depth++; continue; }
      if (char === ']' || char === ')') { depth = Math.max(0, depth - 1); continue; }
      if (char === '|' && rule[i + 1] === '|' && depth === 0) {
        parts.push(rule.slice(start, i));
        start = i + 2;
        i++;
      }
    }
    parts.push(rule.slice(start));
    return parts.map(part => part.trim()).filter(Boolean);
  }

  /**
   * Parses the trailing index grammar of one selector token.
   * Returns { selector, indexes, exclude } where indexes are integers or [start,end,step].
   */
  function parseIndex(token) {
    const text = String(token).trim();
    if (!text) { return { selector: '', indexes: [], exclude: false }; }

    // Bracket form: tag.div[-1, 3:-2, 2] or tag.div[!1,3]
    const bracket = /^(.*?)\[\s*(!?)([^\]]*)\]$/.exec(text);
    if (bracket && /[-\d]/.test(bracket[3])) {
      const selector = bracket[1];
      const exclude = bracket[2] === '!';
      const indexes = [];
      for (const part of bracket[3].split(',')) {
        const trimmed = part.trim();
        if (!trimmed) { continue; }
        if (trimmed.includes(':')) {
          const pieces = trimmed.split(':').map(piece => piece.trim());
          if (pieces.length < 2 || pieces.length > 3) { continue; }
          const numbers = pieces.map(piece => piece === '' ? null : Number(piece));
          if (numbers.some(number => number !== null && !Number.isFinite(number))) { continue; }
          indexes.push([numbers[0], numbers[1], numbers[2] == null ? 1 : numbers[2]]);
        } else if (/^-?\d+$/.test(trimmed)) {
          indexes.push(Number(trimmed));
        } else {
          // Not an index list after all: it is a real CSS attribute/pseudo selector.
          return { selector: text, indexes: [], exclude: false };
        }
      }
      return { selector, indexes, exclude };
    }

    // Legacy form: tag.div.0 / tag.div!0 / tag.div.0:3 / tag.div.-1
    // The index part must start with a digit or a minus sign followed by a digit.
    // Attribute names like `data-kind` or `og:image` are not indexes.
    const legacy = /^(.*?)([.!])((?:-?\d+)(?::(?:-?\d+)?(?::(?:-?\d+)?)?)?)$/.exec(text);
    if (legacy) {
      const selector = legacy[1];
      const exclude = legacy[2] === '!';
      const parts = legacy[3].split(':');
      if (parts.length === 1) { return { selector, indexes: [Number(parts[0])], exclude }; }
      const numbers = parts.map(part => part === '' ? null : Number(part));
      return { selector, indexes: [[numbers[0], numbers[1], numbers[2] == null ? 1 : numbers[2]]], exclude };
    }
    return { selector: text, indexes: [], exclude: false };
  }

  /** Applies Legado index semantics to a selected node list. */
  function applyIndexes(nodes, parsed) {
    if (!parsed.indexes.length) { return nodes; }
    const length = nodes.length;
    const picked = new Set();
    const resolve = value => value == null ? null : value < 0 ? length + value : value;

    for (const entry of parsed.indexes) {
      if (typeof entry === 'number') {
        const index = resolve(entry);
        if (index != null && index >= 0 && index < length) { picked.add(index); }
        continue;
      }
      const [startRaw, endRaw, stepRaw] = entry;
      let start = startRaw == null ? 0 : resolve(startRaw);
      let end = endRaw == null ? length - 1 : resolve(endRaw);
      const step = stepRaw || 1;
      if (start == null || end == null) { continue; }
      // Same-side out-of-range ranges are invalid, exactly as in AnalyzeByJSoup.
      if ((start < 0 && end < 0) || (start >= length && end >= length)) { continue; }
      start = Math.min(Math.max(start, 0), length - 1);
      end = Math.min(Math.max(end, 0), length - 1);
      if (length === 0) { continue; }
      if (start === end) { picked.add(start); continue; }
      const direction = end >= start ? Math.abs(step) : -Math.abs(step);
      for (let index = start; direction > 0 ? index <= end : index >= end; index += direction) {
        picked.add(index);
      }
    }

    const result = [];
    for (let index = 0; index < length; index++) {
      const selected = picked.has(index);
      if (parsed.exclude ? !selected : selected) { result.push(nodes[index]); }
    }
    return result;
  }

  /** Legacy `class.name` / `tag.a` / `id.meta` prefixes become real CSS selectors. */
  function legacySelector(token) {
    const match = /^(class|tag|id|text)\.([^\s]+)$/i.exec(token);
    if (!match) { return { selector: token, containingText: '' }; }
    const kind = match[1].toLowerCase();
    const name = match[2];
    if (kind === 'class') { return { selector: '.' + name.split('.').join('.'), containingText: '' }; }
    if (kind === 'id') { return { selector: '#' + name, containingText: '' }; }
    if (kind === 'text') { return { selector: '*', containingText: name }; }
    return { selector: name, containingText: '' };
  }

  /** Resolves a selector chain against DOM nodes; list=false returns the first value. */
  const EXTRACTIONS = new Set(['text', 'textNodes', 'ownText', 'html', 'outerHtml', 'all',
    'href', 'src', 'title', 'alt', 'value', 'id', 'class']);

  function parseChain(rule) {
    // @css:/@xpath: prefixes are rule-mode markers, never selector tokens.
    const trimmed = String(rule).trim().replace(/^@css:/i, '').replace(/^@xpath:/i, '');
    let extraction = '';
    let body = trimmed;
    const cssAttr = /^(.*?)::attr\(([\w:-]+)\)$/.exec(body);
    if (cssAttr) { body = cssAttr[1]; extraction = cssAttr[2]; }
    else if (/::text$/.test(body)) { body = body.slice(0, -6); extraction = 'text'; }

    const tokens = body.split('@').map(part => part.trim()).filter(Boolean);
    if (!extraction && tokens.length > 1) {
      const last = tokens[tokens.length - 1];
      // The trailing segment is an extraction only when it is a known extraction name
      // or a data-*/attribute form. Legacy selectors (tag.a.0, class.x, id.y) are never
      // mistaken for extraction, and neither is a plain tag name such as `a` or `p`.
      const legacy = /^(class|tag|id|text)\./i.test(last);
      const indexed = parseIndex(last);
      const hasIndex = indexed.selector !== last;
      const attribute = /^data-[\w-]+$/.test(last) || /^[\w-]+:\S+/.test(last);
      // data-* and known extraction names win over the plain-tag heuristic; a bare tag
      // name such as `a`, `p`, `li` stays a selector.
      const tagName = /^[a-zA-Z][\w-]*$/.test(last) && !EXTRACTIONS.has(last) && !attribute;
      if (!legacy && !hasIndex && !tagName && (EXTRACTIONS.has(last) || attribute)) {
        extraction = tokens.pop();
      }
    }
    return {
      tokens: tokens.length ? tokens : ['body'],
      extraction
    };
  }

  /** Resolves a selector chain against DOM nodes; list=false returns the first value. */
  function selectChain(context, rule, list) {
    const parsed = parseChain(rule);
    let nodes = [context];
    for (const token of parsed.tokens) {
      const indexed = parseIndex(token);
      const legacy = legacySelector(indexed.selector);
      let selected = [];
      for (const node of nodes) {
        if (!node || typeof node.querySelectorAll !== 'function') { continue; }
        let found;
        try { found = Array.from(node.querySelectorAll(legacy.selector || '*')); }
        catch (_) { found = []; }
        if (legacy.containingText) {
          found = found.filter(item => (item.textContent || '').includes(legacy.containingText));
        }
        selected.push.apply(selected, found);
      }
      nodes = applyIndexes(selected, indexed);
    }
    if (list && !parsed.extraction) { return decorate(nodes.map(node => decorateElement(node))); }
    const mapped = nodes.map(node => {
      const extraction = parsed.extraction;
      if (!extraction || extraction === 'text' || extraction === 'textNodes') { return node.textContent || ''; }
      if (extraction === 'ownText') {
        return Array.from(node.childNodes || [])
          .filter(child => child.nodeType === 3).map(child => child.textContent).join('').trim();
      }
      if (extraction === 'html') { return node.innerHTML || ''; }
      if (extraction === 'outerHtml' || extraction === 'all') { return node.outerHTML || ''; }
      return node.getAttribute(extraction) || '';
    });
    return list ? mapped : mapped[0] || '';
  }

  /** Public entry: handles `||` alternatives and returns list or scalar form. */
  function evaluate(context, rule, list) {
    const options = alternatives(String(rule));
    if (options.length === 0) { return list ? [] : ''; }
    for (const option of options) {
      const result = selectChain(context, option, list);
      if (list ? result.length > 0 : String(result == null ? '' : result).trim() !== '') {
        // Node results must carry Jsoup helpers before a @js: rule sees them.
        return list ? decorate(result.map(node => decorateElement(node))) : result;
      }
    }
    return list ? [] : '';
  }

  // ---- Jsoup element helpers -------------------------------------------------
  // 129 sources call .select()/.hasClass()/... on DOM nodes inside @js: rules.
  // Without these, `result.select('em')` throws "is not a function" and the whole rule
  // fails. Only the subset that the corpus actually uses is provided; anything else must
  // fail loudly rather than pretend to work.

  function toArray(value) {
    if (!value) { return []; }
    return Array.isArray(value) ? value : Array.from(value);
  }

  function textOf(node) {
    return node && node.textContent ? String(node.textContent) : '';
  }

  /** Jsoup Elements/Element helpers, applied to a node or a node list. */
  function decorate(value) {
    if (value == null) { return value; }
    if (Array.isArray(value)) {
      const list = value;
      // Every element must carry the helpers too: `result.select('a').text()` calls a
      // method on the Elements list, but `select('a')[0].attr()` calls it on the node.
      for (const node of list) { decorateElement(node); }
      if (!list.select) {
        Object.defineProperty(list, 'select', { value: (selector) => decorate(selectAll(list, selector)), enumerable: false });
      }
      if (!list.first) {
        Object.defineProperty(list, 'first', { value: () => decorate(list[0] || null), enumerable: false });
      }
      // Jsoup Elements.text() joins child text; rules rely on it for list values.
      if (!list.text) {
        Object.defineProperty(list, 'text', {
          value: () => list.map(node => textOf(node)).join(' ').trim(), enumerable: false });
      }
      if (!list.attr) {
        Object.defineProperty(list, 'attr', {
          value: (name, fallback) => (list[0] ? decorateElement(list[0]).attr(name, fallback) : (fallback === undefined ? '' : fallback)),
          enumerable: false });
      }
      if (!list.hasClass) {
        Object.defineProperty(list, 'hasClass', {
          value: (name) => list.some(node => decorateElement(node).hasClass(name)), enumerable: false });
      }
      if (!list.size) {
        Object.defineProperty(list, 'size', { value: () => list.length, enumerable: false });
      }
      return list;
    }
    return decorateElement(value);
  }

  function selectAll(nodes, selector) {
    const found = [];
    for (const node of toArray(nodes)) {
      if (!node || typeof node.querySelectorAll !== 'function') { continue; }
      try { found.push.apply(found, Array.from(node.querySelectorAll(String(selector)))); }
      catch (_) { /* an invalid selector yields no nodes, like Jsoup */ }
    }
    return found;
  }

  /**
   * Installs Jsoup-compatible members on a DOM element in place. Called by the runtime
   * for every node handed to a rule, so `result.select()` works without the rule author
   * changing anything.
   */
  function decorateElement(node) {
    if (!node || node.__legadoJsoup) { return node; }
    const define = (name, fn) => {
      if (typeof node[name] === 'function') { return; }
      Object.defineProperty(node, name, { value: fn, enumerable: false, configurable: true });
    };
    define('select', (selector) => decorate(selectAll([node], selector)));
    define('selectFirst', (selector) => decorate(selectAll([node], selector)[0] || null));
    define('text', () => textOf(node));
    define('ownText', () => Array.from(node.childNodes || [])
      .filter(child => child.nodeType === 3).map(child => child.textContent).join('').trim());
    define('html', () => node.innerHTML || '');
    define('outerHtml', () => node.outerHTML || '');
    define('attr', (name, fallback) => {
      const value = node.getAttribute(String(name));
      return value == null ? (fallback === undefined ? '' : fallback) : value;
    });
    define('hasAttr', (name) => node.hasAttribute(String(name)));
    define('hasClass', (name) => node.classList ? node.classList.contains(String(name)) : false);
    define('classNames', () => Array.from(node.classList || []));
    define('id', () => node.id || '');
    // `tagName` is a native DOM *property* (a string), but Jsoup exposes it as a method.
    // Redefining it keeps `element.tagName()` working like the rules expect.
    Object.defineProperty(node, 'tagName', {
      value: () => String(node.nodeName || '').toLowerCase(), enumerable: false, configurable: true });
    define('toString', () => textOf(node));
    Object.defineProperty(node, '__legadoJsoup', { value: true, enumerable: false });
    return node;
  }

  root.LegadoCss = Object.freeze({ evaluate, parseIndex, applyIndexes, alternatives, parseChain,
    decorate, decorateElement, selectAll });
})(globalThis);
