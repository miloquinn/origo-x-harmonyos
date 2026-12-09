(function (root) {
  'use strict';

  const DEFAULT_UA = 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36';
  const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
  const clone = (value) => value == null ? value : JSON.parse(JSON.stringify(value));
  const text = (value) => value == null ? '' : String(value);

  const codec = () => (root.LegadoJava && root.LegadoJava.codec) || {};
  const utf8Bytes = (v) => codec().utf8Bytes ? codec().utf8Bytes(v) : [], utf8String = (v) => codec().utf8String ? codec().utf8String(v) : '';
  const base64Encode = (v) => codec().base64Encode ? codec().base64Encode(v) : '', base64Bytes = (v) => codec().base64Bytes ? codec().base64Bytes(v) : [];
  const bytesToHex = (v) => codec().bytesToHex ? codec().bytesToHex(v) : '', hexToBytes = (v) => codec().hexToBytes ? codec().hexToBytes(v) : [];

  function javaMap(seed) {
    const map = Object.assign({}, seed || {});
    Object.defineProperties(map, {
      get: { enumerable: false, value: (key) => map[text(key)] },
      put: { enumerable: false, value: (key, value) => { const old = map[text(key)]; map[text(key)] = value; return old; } },
      remove: { enumerable: false, value: (key) => { const old = map[text(key)]; delete map[text(key)]; return old; } },
      containsKey: { enumerable: false, value: (key) => own(map, text(key)) },
      isEmpty: { enumerable: false, value: () => Object.keys(map).length === 0 },
      size: { enumerable: false, value: () => Object.keys(map).length }
    });
    return map;
  }

  function normalizedState(initial) {
    const state = clone(initial || {}) || {};
    if (!state.cache || typeof state.cache !== 'object') state.cache = {};
    if (!state.cookies || typeof state.cookies !== 'object') state.cookies = {};
    if (!state.loginInfo || typeof state.loginInfo !== 'object') state.loginInfo = {};
    if (!state.bookVariablesByKey || typeof state.bookVariablesByKey !== 'object') state.bookVariablesByKey = {};
    if (!state.chapterVariablesByKey || typeof state.chapterVariablesByKey !== 'object') state.chapterVariablesByKey = {};
    state.sourceVariable = text(state.sourceVariable);
    state.loginHeader = text(state.loginHeader);
    return state;
  }

  function variableObject(value) {
    if (value && typeof value === 'object') return Object.assign({}, value);
    if (typeof value === 'string' && value.trim()) {
      try { return Object.assign({}, JSON.parse(value) || {}); } catch (_) {}
    }
    return {};
  }

  function trimMap(map, limit) {
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length - limit; i++) delete map[keys[i]];
  }
  const putCache = (cacheObj, key, value) => root.LegadoRules && root.LegadoRules.putCache ? root.LegadoRules.putCache(cacheObj, key, value) : (cacheObj[text(key)] = value);
  const decodeEntities = (value) => root.LegadoJava && root.LegadoJava.decodeEntities ? root.LegadoJava.decodeEntities(value) : text(value);

  function sameCall(a, op, args) {
    if (!a || a.op !== op || !Array.isArray(a.args)) return false;
    try { return JSON.stringify(a.args) === JSON.stringify(args); } catch (_) { return false; }
  }

  function splitRequestOptions(value) {
    const input = text(value).trim();
    if (input.endsWith('}')) {
      for (let i = 0; i < input.length; i++) {
        if (input[i] !== ',') continue;
        let brace = i + 1;
        while (brace < input.length && /\s/.test(input[brace])) brace++;
        if (input[brace] !== '{') continue;
        try {
          const parsed = JSON.parse(input.slice(brace));
          if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
            return { url: input.slice(0, i).trim(), options: parsed };
          }
        } catch (_) {}
      }
    }
    return { url: input, options: {} };
  }

  function absoluteUrl(value, base) {
    const url = text(value).trim();
    if (/^(?:https?|data):/i.test(url)) return url;
    try { return new URL(url, base || undefined).toString(); } catch (_) { return url; }
  }

  function dataPayload(value) {
    const parsed = splitRequestOptions(value);
    if (!/^data:/i.test(parsed.url)) return null;
    const comma = parsed.url.indexOf(',');
    if (comma < 0) throw new Error('Invalid Legado data URL.');
    const metadata = parsed.url.slice(5, comma);
    const raw = parsed.url.slice(comma + 1);
    const bytes = /;base64(?:;|$)/i.test(metadata)
      ? base64Bytes(raw)
      : utf8Bytes(decodeURIComponent(raw));
    const decoded = utf8String(bytes);
    const explicitType = text(parsed.options.type).trim();
    if (!explicitType && /^https?:\/\//i.test(decoded.trim())) {
      return { networkUrl: decoded.trim(), options: parsed.options };
    }
    return { value: bytesToHex(bytes), options: parsed.options };
  }

  function createRuntime(payload) {
    const definition = payload.definition || {};
    const input = payload.input || {};
    const state = normalizedState(payload.state);
    if (input.loginInfo && typeof input.loginInfo === 'object') {
      state.loginInfo = Object.assign({}, state.loginInfo, clone(input.loginInfo));
    }
    const completed = Array.isArray(payload.completed) ? payload.completed : [];
    let callIndex = 0;
    let pending = null;
    const suspension = { __legadoPending: true };

    function host(op, args) {
      if (pending) throw suspension;
      const prior = completed[callIndex++];
      if (sameCall(prior, op, args)) {
        if (op === 'request' || op === 'cookieSet' || op === 'cookieRemove') cookieEpoch++;
        if (prior.error) throw new Error(text(prior.error));
        return clone(prior.value);
      }
      if (prior) throw new Error('Legado script is non-deterministic during host-call replay at call ' + callIndex + '.');
      if (op === 'request' || op === 'cookieSet' || op === 'cookieRemove') cookieEpoch++;
      pending = { op, args: clone(args) };
      throw suspension;
    }

    const source = Object.assign({}, definition, {
      getKey: () => text(definition.bookSourceUrl || definition.bookSourceName),
      getTag: () => text(definition.bookSourceName || definition.bookSourceUrl),
      getVariable: () => state.sourceVariable,
      setVariable: (value) => { state.sourceVariable = text(value); return true; },
      putVariable: (value) => { state.sourceVariable = text(value); return true; },
      get: (key) => own(exploreValues, text(key)) ? exploreValues[text(key)] : state.cache[text(key)],
      put: (key, value) => { const k = text(key); putCache(state.cache, k, value); exploreValues[k] = value; return value; },
      getLoginInfo: () => Object.keys(state.loginInfo || {}).length ? JSON.stringify(state.loginInfo) : '',
      getLoginInfoMap: () => javaMap(state.loginInfo),
      putLoginInfo: (value) => {
        if (typeof value === 'string') { try { state.loginInfo = JSON.parse(value) || {}; } catch (_) { state.loginInfo = {}; } }
        else state.loginInfo = Object.assign({}, value || {});
        return true;
      },
      removeLoginInfo: () => { state.loginInfo = {}; return true; },
      getLoginHeader: () => state.loginHeader,
      getLoginHeaderMap: () => { try { return javaMap(JSON.parse(state.loginHeader || '{}') || {}); } catch (_) { return javaMap({}); } },
      putLoginHeader: (value) => { state.loginHeader = typeof value === 'string' ? value : JSON.stringify(value || {}); return true; },
      removeLoginHeader: () => { state.loginHeader = ''; return true; },
      refreshExplore: () => { discovery.push({ kind: 'refresh' }); return true; }
    });

    const bookKeyOf = (value) => text(value && (value.bookUrl || value.url || value.tocUrl)) || '__book_action__';
    const chapterKeyOf = (value, parentKey) => parentKey + '\n' + (text(value && (value.url || value.chapterUrl)) || '__chapter_action__');
    let activeBookKey = bookKeyOf(input.book);
    let activeChapterKey = chapterKeyOf(input.chapter, activeBookKey);
    if (!state.bookVariablesByKey[activeBookKey]) state.bookVariablesByKey[activeBookKey] = {};
    if (!state.chapterVariablesByKey[activeChapterKey]) state.chapterVariablesByKey[activeChapterKey] = {};
    if (state.bookVariables && typeof state.bookVariables === 'object') {
      Object.assign(state.bookVariablesByKey[activeBookKey], state.bookVariables); delete state.bookVariables;
    }
    if (state.chapterVariables && typeof state.chapterVariables === 'object') {
      Object.assign(state.chapterVariablesByKey[activeChapterKey], state.chapterVariables); delete state.chapterVariables;
    }
    Object.assign(state.bookVariablesByKey[activeBookKey], variableObject(input.book && input.book.variables));
    Object.assign(state.chapterVariablesByKey[activeChapterKey], variableObject(input.chapter && input.chapter.variables));

    function entity(seed, variables) {
      const value = Object.assign({}, seed || {});
      value.getVariable = (key) => text(variables()[text(key)]);
      value.putVariable = (key, item) => {
        const target = variables();
        if (item == null || text(item) === '') delete target[text(key)];
        else target[text(key)] = text(item);
        return item;
      };
      return value;
    }

    const book = entity(input.book, () => state.bookVariablesByKey[activeBookKey]);
    book.origin = book.origin || text(definition.bookSourceUrl);
    if (book.durChapterIndex == null) book.durChapterIndex = 0;
    if (book.durChapterTitle == null) book.durChapterTitle = '';
    book.setReverseToc = (flag) => { book.reverseToc = !!flag; return book; };
    book.setUseReplaceRule = (flag) => { book.useReplaceRule = !!flag; return book; };
    const chapter = entity(input.chapter, () => state.chapterVariablesByKey[activeChapterKey]);
    const cache = {
      get: (k) => state.cache[text(k)], put: (k, v) => putCache(state.cache, k, v),
      delete: (k) => { delete state.cache[text(k)]; }, remove: (k) => { const o = state.cache[text(k)]; delete state.cache[text(k)]; return o; },
      putMemory: (k, v) => putCache(state.cache, k, v), getFromMemory: (k) => state.cache[text(k)],
      deleteMemory: (k) => { delete state.cache[text(k)]; },
      putFile: (k, v) => putCache(state.cache, '__file:' + text(k), text(v)), getFile: (k) => state.cache['__file:' + text(k)] || ''
    };
    const messages = [];
    // Discovery controls share one submit-time value map. Scripts can update it
    // through java.put, and the re-parsed exploreUrl sees the same values.
    const exploreValues = javaMap(input.values || {});
    const discovery = root.LegadoExplore.create({ definition, input, values: exploreValues, messages, evaluate });
    const browserOpens = [];
    const openBrowser = (url, title) => {
      const target = text(url).trim();
      if (payload.action === 'login' && /^https?:\/\//i.test(target)) { browserOpens.push({ url: target, title: text(title) }); return null; }
      throw new Error('Browser actions are unsupported in background source execution.');
    };
    const login = root.LegadoLogin.create({ definition, input, state, messages, browserOpens, evaluate, unwrapJs, clone, text, javaMap });
    // Native jar reads suspend the whole script; sources like per-chapter
    // session lookups would turn thousands of identical reads into thousands
    // of replay rounds. Serve repeats from a cache that every jar mutation
    // (requests with Set-Cookie, explicit set/remove) invalidates, so reads
    // still observe exactly the jar state of their replay position.
    let cookieEpoch = 0;
    let cookieCache = { epoch: -1, values: {} };
    const cookie = {
      getCookie: (url) => {
        const key = text(url);
        if (cookieCache.epoch === cookieEpoch && own(cookieCache.values, key)) { return cookieCache.values[key]; }
        const value = text(host('cookieGet', [key]));
        if (cookieCache.epoch !== cookieEpoch) { cookieCache = { epoch: cookieEpoch, values: {} }; }
        cookieCache.values[key] = value;
        return value;
      },
      getKey: (url, key) => {
        const found = cookie.getCookie(url).match(new RegExp('(?:^|;\\s*)' + text(key).replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '=([^;]*)'));
        return found ? found[1] : '';
      },
      setCookie: (url, value) => host('cookieSet', [text(url), text(value)]),
      replaceCookie: (url, value) => host('cookieSet', [text(url), text(value)]),
      mergeCookies: (...parts) => parts.map(text).filter(Boolean).join('; '),
      removeCookie: (url) => host('cookieRemove', [text(url)])
    };

    function crypto(transformation, key, iv) {
      const call = (mode, value, inputEncoding, outputEncoding) => host('crypto', [
        text(transformation), key, iv == null ? '' : iv, mode, value, inputEncoding, outputEncoding
      ]);
      return {
        encrypt: (value) => call('encrypt', value, 'utf8', 'bytes'),
        decrypt: (value) => call('decrypt', value, 'bytes', 'bytes'),
        encryptBase64: (value) => call('encrypt', value, 'utf8', 'base64'),
        decryptBase64: (value) => call('decrypt', value, 'base64', 'bytes'),
        encryptHex: (value) => call('encrypt', value, 'utf8', 'hex'),
        decryptHex: (value) => call('decrypt', value, 'hex', 'bytes'),
        encryptStr: (value) => call('encrypt', value, 'utf8', 'utf8'),
        decryptStr: (value) => call('decrypt', value, Array.isArray(value) ? 'bytes' : 'base64', 'utf8')
      };
    }

    function requestDescriptor(request, base) {
      const local = dataPayload(request);
      if (local && own(local, 'value')) return { local: local.value };
      const parsed = local ? { url: local.networkUrl, options: local.options } : splitRequestOptions(request);
      const options = parsed.options || {};
      const method = text(options.method || 'GET').toUpperCase();
      let headers = {};
      if (definition.header) {
        const evaluated = evaluate(definition.header, '', base || definition.bookSourceUrl || '', false);
        try { headers = typeof evaluated === 'string' ? JSON.parse(evaluated) : Object.assign({}, evaluated || {}); }
        catch (_) { headers = {}; }
      }
      if (typeof options.headers === 'string') {
        try { Object.assign(headers, JSON.parse(options.headers)); } catch (_) { headers['User-Agent'] = options.headers; }
      } else Object.assign(headers, options.headers || {});
      if (!Object.keys(headers).some((key) => key.toLowerCase() === 'user-agent')) headers['User-Agent'] = DEFAULT_UA;
      let body = options.body;
      if (body != null && typeof body !== 'string') body = JSON.stringify(body);
      if (method === 'POST' && !Object.keys(headers).some((key) => key.toLowerCase() === 'content-type')) {
        headers['Content-Type'] = body && /^[\[{]/.test(body.trim()) ? 'application/json; charset=utf-8' : 'application/x-www-form-urlencoded; charset=utf-8';
      }
      if (options.webView === true || text(options.webView).toLowerCase() === 'true' || options.webJs != null) {
        throw new Error('WebView requests and webJs are unsupported in background source execution.');
      }
      return { descriptor: {
        url: absoluteUrl(parsed.url, base), method, headers, body: body == null ? null : body,
        charset: options.charset == null ? '' : text(options.charset).toLowerCase(), type: options.type == null ? '' : text(options.type),
        timeout: options.timeout == null ? null : Number(options.timeout),
        webView: options.webView === true, webJs: options.webJs == null ? null : text(options.webJs)
      } };
    }

    function requestResult(request, base, extra) {
      const parsed = requestDescriptor(request, base);
      if (own(parsed, 'local')) return { body: parsed.local, url: text(request), headers: {}, setCookies: [], status: 200 };
      if (extra) {
        if (extra.method) parsed.descriptor.method = text(extra.method).toUpperCase();
        if (extra.headers) Object.assign(parsed.descriptor.headers, extra.headers);
        if (extra.body !== undefined) {
          parsed.descriptor.body = typeof extra.body === 'string' ? extra.body : JSON.stringify(extra.body);
          if (parsed.descriptor.method === 'POST' && !Object.keys(parsed.descriptor.headers).some((k) => k.toLowerCase() === 'content-type')) {
            parsed.descriptor.headers['Content-Type'] = /^[\[{]/.test(parsed.descriptor.body.trim())
              ? 'application/json; charset=utf-8' : 'application/x-www-form-urlencoded; charset=utf-8';
          }
        }
      }
      const response = host('request', [parsed.descriptor]);
      if (response && typeof response === 'object' && own(response, 'body')) return {
        body: text(response.body), url: text(response.url || parsed.descriptor.url),
        headers: response.headers || {}, setCookies: Array.isArray(response.setCookies) ? response.setCookies : [],
        status: Number(response.status || 0)
      };
      return { body: text(response), url: parsed.descriptor.url, headers: {}, setCookies: [], status: 0 };
    }

    function ajax(request, base) { return requestResult(request, base).body; }
    const getVar = (key) => own(exploreValues, text(key)) ? exploreValues[text(key)] : state.cache[text(key)];
    const putVar = (key, value) => { const name = text(key); putCache(state.cache, name, value); exploreValues[name] = value; return value; };
    let contentVersion = 0;

    function javaSubset() {
      try {
        return root.LegadoJava.create({ text, host, ruleValue, globals, state, utf8String, utf8Bytes,
          hexToBytes, bytesToHex, crypto, javaMap, getVar, requestResult,
          onSetContent: () => { contentVersion++; },
          httpRequest: (url, opts) => requestResult(url, globals.baseUrl, opts) });
      } catch (error) {
        messages.push('java subset unavailable: ' + (error && error.message ? error.message : error));
        return {};
      }
    }

    const stableId = () => text(input.androidId || state.androidId || 'origo-harmonyos');
    const java = {
      ajax: (value) => ajax(value, globals.baseUrl),
      ajaxAll: (values) => Array.from(values || []).map((value) => {
        const res = requestResult(value, globals.baseUrl);
        return { body: () => res.body, url: () => res.url, headers: () => res.headers };
      }),
      get: getVar, put: putVar,
      refreshExplore: () => { discovery.push({ kind: 'refresh' }); return true; },
      searchBook: (keyword) => { discovery.push({ kind: 'search', value: text(keyword) }); return true; },
      open: (mode, url, title) => { discovery.push({ kind: 'open', mode: text(mode), value: text(url), title: text(title) }); return true; },
      base64Encode, base64Decode: (value) => utf8String(base64Bytes(value)),
      base64DecodeToByteArray: base64Bytes, bytesToStr: utf8String,
      androidId: stableId, deviceID: stableId,
      getWebViewUA: () => text(input.userAgent || DEFAULT_UA),
      toast: (message) => { messages.push(text(message)); return true; },
      longToast: (message) => { messages.push(text(message)); return true; },
      log: () => true,
      showBrowser: () => { throw new Error('Browser actions are unsupported in background source execution.'); },
      showReadingBrowser: () => { throw new Error('Browser actions are unsupported in background source execution.'); },
      startBrowser: openBrowser,
      startBrowserAwait: openBrowser
    };
    const actionTimestamp = Number(input.actionTimestamp || 0);
    function RuntimeDate() {
      const args = Array.from(arguments);
      if (!new.target) return new Date(actionTimestamp).toString();
      return Reflect.construct(Date, args.length ? args : [actionTimestamp], new.target);
    }
    Object.setPrototypeOf(RuntimeDate, Date);
    RuntimeDate.prototype = Date.prototype;
    RuntimeDate.now = () => actionTimestamp;
    let randomState = (Number(input.seed == null ? actionTimestamp : input.seed) >>> 0) || 0x6d2b79f5;
    const runtimeMath = Object.create(Math);
    runtimeMath.random = () => {
      randomState += 0x6d2b79f5;
      let value = randomState;
      value = Math.imul(value ^ value >>> 15, value | 1);
      value ^= value + Math.imul(value ^ value >>> 7, value | 61);
      return ((value ^ value >>> 14) >>> 0) / 4294967296;
    };

    const orgCompat = { jsoup: { Jsoup: root.LegadoJsoup } };
    const packagesCompat = root.LegadoJava && root.LegadoJava.createPackages
      ? root.LegadoJava.createPackages({ host, jsoup: root.LegadoJsoup, now: () => actionTimestamp }) : { org: orgCompat };
    const JavaImporter = (...items) => Object.assign({}, ...items.filter((x) => x && typeof x === 'object'));
    const globals = {
      java, source, cookie, cache, book, chapter, infoMap: exploreValues, org: orgCompat, Packages: packagesCompat, JavaImporter,
      key: text(input.key), page: Math.max(1, Number(input.page || 1)), result: '', baseUrl: '',
      JSON, Math: runtimeMath, Date: RuntimeDate, RegExp, String, Number, Boolean, Array, Object, Promise,
      Uint8Array: root.Uint8Array, ArrayBuffer: root.ArrayBuffer,
      console: { log: () => {}, warn: () => {}, error: () => {} }
    };

    Object.assign(java, javaSubset());

    const globalKeys = ['java', 'source', 'cookie', 'cache', 'book', 'chapter', 'infoMap', 'org', 'Packages', 'JavaImporter', 'key', 'page', 'result', 'baseUrl'];
    function installGlobals() {
      const previous = {};
      for (const key of globalKeys) {
        previous[key] = own(root, key) ? { exists: true, value: root[key] } : { exists: false };
        root[key] = globals[key];
      }
      return () => {
        for (const key of globalKeys) {
          if (previous[key].exists) root[key] = previous[key].value;
          else delete root[key];
        }
      };
    }

    function unwrapJs(rule) {
      const trimmed = text(rule).trim();
      if (trimmed.startsWith('@js:')) return trimmed.slice(4);
      const match = trimmed.match(/^<js>([\s\S]*?)<\/js>$/i);
      return match ? match[1] : null;
    }

    function evaluate(rule, current, baseUrl, forceExpression, detailed) {
      let script = unwrapJs(rule);
      if (script == null && forceExpression) script = text(rule);
      if (script == null) return rule;
      globals.result = current;
      globals.baseUrl = text(baseUrl);
      const restoreGlobals = installGlobals();
      const names = Object.keys(globals);
      const values = names.map((name) => globals[name]);
      const combined = text(definition.jsLib) + '\n' + script;
      const runner = Function.apply(null, names.concat('__code',
        'var __completion = eval(__code); return { completion: __completion, result: result };'));
      try {
        const entryVersion = contentVersion;
        const outcome = runner.apply(root, values.concat(combined));
        if (contentVersion === entryVersion || outcome.result !== current) globals.result = outcome.result;
        if (detailed) return { completion: outcome.completion, result: globals.result };
        return outcome.completion === undefined || (contentVersion !== entryVersion && outcome.completion === globals.java) ? globals.result : outcome.completion;
      } finally {
        restoreGlobals();
      }
    }

    function interpolate(value, current, base) {
      return text(value).replace(/\{\{([\s\S]*?)\}\}/g, (_, expression) => {
        const inner = expression.trim();
        return text(inner.startsWith('$') ? jsonPath(current, inner) : evaluate(inner, current, base, true));
      });
    }

    function replacePages(value) {
      return text(value).replace(/<([^<>]+)>/g, (whole, choices) => {
        const parts = choices.split(',');
        return parts[Math.min(parts.length - 1, Math.max(0, globals.page - 1))].trim();
      });
    }

    // JSONPath is owned by engine/legado-json.js, just like CSS by engine/legado-css.js.
    function jsonPath(value, rule) {
      return root.LegadoJson ? root.LegadoJson.firstMatch(value, rule) : '';
    }

    function domRule(value, rule, list) {
      if (typeof root.DOMParser !== 'function') throw new Error('HTML/CSS/XPath rules require ArkWeb DOMParser.');
      const isNode = value && typeof value === 'object' && typeof value.querySelectorAll === 'function';
      const document = isNode ? value.ownerDocument || value : new root.DOMParser().parseFromString(text(value), 'text/html');
      const context = isNode ? value : document;
      let trimmed = text(rule).trim().replace(/^@css:/i, '').replace(/^@xpath:/i, '');
      if (trimmed.startsWith('//') || trimmed.startsWith('/')) {
        if (!document.evaluate) throw new Error('XPath rules are unsupported by this ArkWeb runtime.');
        const snapshot = document.evaluate(trimmed, context, null, 7, null);
        const values = [];
        for (let i = 0; i < snapshot.snapshotLength; i++) values.push(snapshot.snapshotItem(i));
        if (list) return values;
        const first = values[0];
        return first ? first.nodeType === 2 ? first.value : first.textContent || '' : '';
      }
      // CSS grammar (indexes, exclusions, ranges, alternatives) lives in engine/legado-css.js
      // so it can be verified independently of the interpreter and of ArkWeb.
      if (root.LegadoCss) { return root.LegadoCss.evaluate(context, trimmed, list); }
      return list ? [] : '';
    }

    function ruleValue(rule, current, base, list) {
      if (rule == null || rule === '') return list ? [] : '';
      let raw = text(rule).trim();
      const rulesExt = root.LegadoRules;
      if (rulesExt) {
        raw = rulesExt.applyPut(raw, (expr) => ruleValue(expr, current, base, false), putVar);
        if (!raw) return list ? [] : '';
        const directGet = rulesExt.exactGet(raw, getVar);
        if (directGet) return list ? (directGet.value ? [directGet.value] : []) : directGet.value;
        const combined = rulesExt.combine(raw, (part) => ruleValue(part, current, base, list), list);
        if (combined.matched) return combined.value;
        const regexSpec = rulesExt.splitRegex(raw);
        if (regexSpec) {
          const selected = regexSpec.baseRule ? ruleValue(regexSpec.baseRule, current, base, list) : current;
          return rulesExt.applyRegex(selected, regexSpec);
        }
        raw = rulesExt.applyGet(raw, getVar);
      }
      const jsOnly = unwrapJs(raw);
      if (jsOnly != null) return evaluate(interpolate(raw, current, base), current, base, false);
      if (/<js>[\s\S]*?<\/js>/i.test(raw)) {
        const original = current;
        let value = current;
        let cursor = 0;
        const pattern = /<js>([\s\S]*?)<\/js>/ig;
        let match;
        while ((match = pattern.exec(raw)) !== null) {
          const before = raw.slice(cursor, match.index).trim();
          if (before) value = ruleValue(before, value, base, list);
          value = evaluate(interpolate('<js>' + match[1] + '</js>', original, base), value, base, false);
          cursor = pattern.lastIndex;
        }
        const after = raw.slice(cursor).trim();
        return after ? ruleValue(after, value, base, list) : value;
      }
      if (raw.includes('{{')) return interpolate(raw, current, base);
      let value = current;
      if (typeof value === 'string' && /^[\[{]/.test(value.trim())) {
        try { value = JSON.parse(value); } catch (_) {}
      }
      if (/^@json:/i.test(raw)) return jsonPath(value, raw.replace(/^@json:/i, '').trim());
      if (raw.startsWith('$')) return jsonPath(value, raw);
      if (value && typeof value === 'object' && !Array.isArray(value) && own(value, raw)) return value[raw];
      return domRule(value, raw, list);
    }

    function expandRequest(rule, current, base) {
      let value = text(rule);
      const js = unwrapJs(value);
      if (js != null) value = text(evaluate(value, current, base, false));
      value = replacePages(interpolate(value, current, base));
      return value.replace(/\{key\}/g, encodeURIComponent(globals.key)).replace(/\{page\}/g, text(globals.page));
    }

    function fetchRule(rule, current, base) {
      const request = expandRequest(rule, current, base);
      const response = requestResult(request, base);
      return { request, body: response.body, url: response.url || request };
    }

    function field(rule, item, base, isUrl) {
      let value = ruleValue(rule, item, base, false);
      if (Array.isArray(value)) value = value.map(text).join('\n');
      value = text(value).trim();
      return isUrl && value ? absoluteUrl(value, base) : value;
    }

    let candidateBook = 0;
    function cleanIntro(value) {
      return decodeEntities(text(value).replace(/<\s*br\s*\/?>/gi, '\n')
        .replace(/<\/(?:p|div|li|h[1-6])\s*>/gi, '\n').replace(/<[^>]+>/g, ''))
        .replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
    }
    function rawBook(rules, item, base, seed) {
      const initialKey = seed ? bookKeyOf(seed) : '__book_candidate_' + candidateBook++;
      activeBookKey = initialKey;
      if (!state.bookVariablesByKey[activeBookKey]) state.bookVariablesByKey[activeBookKey] = variableObject(seed && seed.variables);
      const result = Object.assign({}, seed || {});
      const mapping = {
        bookUrl: ['bookUrl', true], name: ['name'], author: ['author'], intro: ['intro'],
        coverUrl: ['coverUrl', true], tocUrl: ['tocUrl', true], type: ['type'], kind: ['kind'],
        lastChapter: ['lastChapter'], wordCount: ['wordCount']
      };
      for (const output of Object.keys(mapping)) {
        const sourceKey = mapping[output][0];
        if (rules && rules[sourceKey] != null) {
          let value = field(rules[sourceKey], item, base, mapping[output][1]);
          if (output === 'intro' && value !== '') value = cleanIntro(value);
          if (value !== '') result[output] = value;
        }
      }
      if (!result.bookUrl && item && typeof item === 'object') result.bookUrl = text(item.bookUrl || item.url);
      if (!result.name && item && typeof item === 'object') result.name = text(item.name || item.title);
      const finalKey = bookKeyOf(result);
      if (finalKey !== initialKey) {
        state.bookVariablesByKey[finalKey] = Object.assign({}, state.bookVariablesByKey[finalKey] || {}, state.bookVariablesByKey[initialKey]);
        delete state.bookVariablesByKey[initialKey];
        activeBookKey = finalKey;
      }
      const variables = state.bookVariablesByKey[activeBookKey];
      if (Object.keys(variables).length) result.variables = clone(variables);
      trimMap(state.bookVariablesByKey, 256);
      return result;
    }

    function listItems(rules, body, url) {
      let rule = text(rules.bookList || '$');
      let reverse = false;
      if (rule.startsWith('-')) { reverse = true; rule = rule.slice(1); }
      else if (rule.startsWith('+')) { rule = rule.slice(1); }
      let items = ruleValue(rule, body, url, true);
      if (!Array.isArray(items)) items = items === '' ? [] : [items];
      if (reverse) items = items.slice().reverse();
      return items;
    }

    function search() {
      const response = fetchRule(definition.searchUrl, '', definition.bookSourceUrl);
      const rules = definition.ruleSearch || {};
      const books = listItems(rules, response.body, response.url).map((item) => rawBook(rules, item, response.url));
      const hasMore = rules.nextUrl ? field(rules.nextUrl, response.body, response.url, true) !== '' : books.length > 0;
      return messages.length ? { books, hasMore, messages: messages.slice() } : { books, hasMore };
    }

    function explore() {
      const response = fetchRule(text(input.url), '', definition.bookSourceUrl);
      const exploreRules = definition.ruleExplore || {};
      const rules = text(exploreRules.bookList || '').trim() ? exploreRules : (definition.ruleSearch || {});
      const books = listItems(rules, response.body, response.url).map((item) => rawBook(rules, item, response.url));
      const hasMore = rules.nextUrl ? field(rules.nextUrl, response.body, response.url, true) !== '' : books.length > 0;
      return { books, hasMore, messages: messages.slice() };
    }

    function detail() {
      const seed = Object.assign({}, input.book || {});
      const response = fetchRule(seed.bookUrl || seed.url, '', seed.bookUrl || definition.bookSourceUrl);
      const rules = definition.ruleBookInfo || {};
      const initialized = rules.init ? ruleValue(rules.init, response.body, response.url, false) : response.body;
      return rawBook(rules, initialized, response.url, seed);
    }

    function catalog() {
      const seed = Object.assign({}, input.book || {});
      const rules = definition.ruleToc || {};
      let next = seed.tocUrl || seed.bookUrl || seed.url;
      const visited = {};
      const chapters = [];
      for (let pageIndex = 0; next && pageIndex < 64; pageIndex++) {
        const key = text(next);
        if (visited[key]) throw new Error('Catalog pagination contains a cycle.');
        visited[key] = true;
        const response = fetchRule(next, '', seed.bookUrl || definition.bookSourceUrl);
        let listRule = text(rules.chapterList || '$');
        let reverseList = false;
        if (listRule.startsWith('-')) { reverseList = true; listRule = listRule.slice(1); }
        else if (listRule.startsWith('+')) { listRule = listRule.slice(1); }
        let items = ruleValue(listRule, response.body, response.url, true);
        if (!Array.isArray(items)) items = items === '' ? [] : [items];
        if (reverseList) items = items.slice().reverse();
        for (const item of items) {
          const initialChapterKey = activeBookKey + '\n__chapter_candidate_' + chapters.length;
          activeChapterKey = initialChapterKey;
          state.chapterVariablesByKey[activeChapterKey] = {};
          const mapped = {
            url: field(rules.chapterUrl || 'url', item, response.url, true),
            title: field(rules.chapterName || 'title', item, response.url, false),
            index: chapters.length,
            isVolume: /^(?:true|1)$/i.test(field(rules.isVolume, item, response.url, false)),
            isVip: /^(?:true|1)$/i.test(field(rules.isVip, item, response.url, false)),
            isPay: /^(?:true|1)$/i.test(field(rules.isPay, item, response.url, false))
          };
          const finalChapterKey = chapterKeyOf(mapped, activeBookKey);
          state.chapterVariablesByKey[finalChapterKey] = Object.assign({}, state.chapterVariablesByKey[finalChapterKey] || {},
            state.chapterVariablesByKey[initialChapterKey]);
          delete state.chapterVariablesByKey[initialChapterKey];
          activeChapterKey = finalChapterKey;
          const variables = state.chapterVariablesByKey[activeChapterKey];
          if (Object.keys(variables).length) mapped.variables = clone(variables);
          chapters.push(mapped);
        }
        trimMap(state.chapterVariablesByKey, 2048);
        next = rules.nextTocUrl ? field(rules.nextTocUrl, response.body, response.url, true) : '';
      }
      if (next) throw new Error('Catalog pagination exceeds 64 pages.');
      if (book.reverseToc) {
        chapters.reverse();
        chapters.forEach((item, idx) => { item.index = idx; });
      }
      const returnedBook = Object.assign(seed, book);
      const bookVariables = state.bookVariablesByKey[activeBookKey] || {};
      if (Object.keys(bookVariables).length) returnedBook.variables = clone(bookVariables);
      return { chapters, book: returnedBook };
    }

    function cleanContent(value) {
      let output = text(value);
      const replace = definition.ruleContent && definition.ruleContent.replaceRegex;
      if (replace) {
        if (text(replace).includes('##')) output = text(ruleValue(replace, output, globals.baseUrl, false));
        else { try { output = output.replace(new RegExp(replace, 'g'), ''); } catch (_) {} }
      }
      output = decodeEntities(output.replace(/<\s*br\s*\/?>/gi, '\n')
        .replace(/<\/(?:p|div|li|h[1-6])\s*>/gi, '\n').replace(/<[^>]+>/g, ''));
      return output.replace(/\r/g, '').replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
    }

    function content() {
      const target = input.chapter || {};
      const rules = definition.ruleContent || {};
      let next = target.url || target.chapterUrl;
      const visited = {};
      const parts = [];
      for (let pageIndex = 0; next && pageIndex < 64; pageIndex++) {
        const key = text(next);
        if (visited[key]) throw new Error('Content pagination contains a cycle.');
        visited[key] = true;
        const response = fetchRule(next, '', target.url || input.book && input.book.bookUrl || definition.bookSourceUrl);
        parts.push(text(ruleValue(rules.content || '$', response.body, response.url, false)));
        next = rules.nextContentUrl ? field(rules.nextContentUrl, response.body, response.url, true) : '';
      }
      if (next) throw new Error('Content pagination exceeds 64 pages.');
      return cleanContent(parts.join('\n'));
    }

    function execute() {
      switch (payload.action) {
        case 'search': return search();
        case 'explore': return explore();
        case 'exploreKinds': return discovery.kinds();
        case 'exploreAction': return discovery.action();
        case 'detail': return detail();
        case 'catalog': return catalog();
        case 'content': return content();
        case 'loginFields': return login.fields();
        case 'login': return login.action();
        default: throw new Error('Unsupported Legado action: ' + text(payload.action));
      }
    }

    function compactState() {
      for (const key of Object.keys(state.bookVariablesByKey)) {
        if (!Object.keys(state.bookVariablesByKey[key] || {}).length) delete state.bookVariablesByKey[key];
      }
      for (const key of Object.keys(state.chapterVariablesByKey)) {
        if (!Object.keys(state.chapterVariablesByKey[key] || {}).length) delete state.chapterVariablesByKey[key];
      }
      return state;
    }
    return { execute, compactState, get pending() { return pending; }, isSuspension: (error) => error === suspension };
  }

  function run(payload) {
    let runtime;
    try {
      runtime = createRuntime(payload || {});
      const value = runtime.execute();
      if (runtime.pending) return JSON.stringify({ value: null, state: runtime.compactState(), pending: runtime.pending, error: null });
      return JSON.stringify({ value, state: runtime.compactState(), pending: null, error: null });
    } catch (error) {
      if (runtime && runtime.pending) return JSON.stringify({ value: null, state: runtime.compactState(), pending: runtime.pending, error: null });
      return JSON.stringify({ value: null, state: runtime ? runtime.compactState() : normalizedState(payload && payload.state), pending: null,
        error: error && error.message ? error.message : text(error) });
    }
  }

  root.LegadoRuntime = Object.freeze({ run });
})(globalThis);
