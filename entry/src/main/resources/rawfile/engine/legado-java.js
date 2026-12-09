(function (root) {
  'use strict';

  // Java compatibility subset for Legado source rules.
  //
  // This file exists so the legacy interpreter (legado-runtime.js) does not grow every
  // time a missing java.* member is found. The runtime injects the helpers it already
  // owns (text, host, ruleValue, globals, state) and this module supplies only the
  // Java-shaped surface, keeping the growing compatibility work in one auditable place.
  //
  // Semantics follow Reader's AnalyzeRule/JsExtensions: rules are evaluated against the
  // current parse context, never against a source name or domain.
  function decodeEntities(value) {
    return (value == null ? '' : String(value))
      .replace(/&nbsp;/gi, ' ')
      .replace(/&lrm;|&rlm;|&zwnj;|&zwj;/gi, '')
      .replace(/&#x([0-9a-f]+);/gi, (m, hex) => {
        const cp = Number.parseInt(hex, 16);
        return cp > 0 && cp <= 0x10ffff ? String.fromCodePoint(cp) : m;
      })
      .replace(/&#(\d+);/g, (m, dec) => {
        const cp = Number.parseInt(dec, 10);
        return cp > 0 && cp <= 0x10ffff ? String.fromCodePoint(cp) : m;
      })
      .replace(/&lt;/gi, '<').replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"').replace(/&#39;|&apos;/gi, "'")
      .replace(/&amp;/gi, '&');
  }

  function create(deps) {
    const text = deps.text;
    const host = deps.host;
    const ruleValue = deps.ruleValue;
    const globals = deps.globals;
    const own = (obj, key) => Object.prototype.hasOwnProperty.call(obj, key);

    function javaList(items) {
      const list = Array.from(items || []);
      Object.defineProperties(list, {
        size: { enumerable: false, value: () => list.length },
        isEmpty: { enumerable: false, value: () => list.length === 0 },
        get: { enumerable: false, value: (index) => list[Number(index)] },
        toArray: { enumerable: false, value: () => list.slice() }
      });
      return list;
    }

    function splitSetCookies(raw) {
      if (Array.isArray(raw)) { return raw.map(text).filter(Boolean); }
      const value = text(raw).trim();
      if (!value) { return []; }
      if (value.includes('\n')) { return value.split('\n').map((s) => s.trim()).filter(Boolean); }
      return value.split(/,(?=\s*[^;,=]+=[^;,]*)/).map((s) => s.trim()).filter(Boolean);
    }

    function responseWrap(res) {
      const rawHeaders = (res && res.headers && typeof res.headers === 'object') ? res.headers : {};
      const lower = {};
      for (const key of Object.keys(rawHeaders)) { lower[key.toLowerCase()] = text(rawHeaders[key]); }
      const setCookies = Array.isArray(res && res.setCookies) && res.setCookies.length
        ? res.setCookies.map(text)
        : splitSetCookies(lower['set-cookie']);
      const cookieMap = {};
      for (const item of setCookies) {
        const pair = item.split(';')[0] || '';
        const eq = pair.indexOf('=');
        if (eq > 0) { cookieMap[pair.slice(0, eq).trim()] = pair.slice(eq + 1).trim(); }
      }
      return {
        body: () => text(res && res.body),
        url: () => text(res && res.url),
        statusCode: () => Number((res && res.status) || 0),
        code: () => Number((res && res.status) || 0),
        header: (name) => lower[text(name).toLowerCase()] || '',
        headers: (name) => {
          if (name === undefined) { return deps.javaMap ? deps.javaMap(lower) : Object.assign({}, lower); }
          const key = text(name).toLowerCase();
          if (key === 'set-cookie') { return javaList(setCookies); }
          return own(lower, key) ? javaList([lower[key]]) : javaList([]);
        },
        cookies: () => deps.javaMap ? deps.javaMap(cookieMap) : Object.assign({}, cookieMap)
      };
    }

    function parseHeaderObj(headers) {
      if (!headers) { return {}; }
      if (typeof headers === 'string') {
        try { return Object.assign({}, JSON.parse(headers) || {}); } catch (_) { return {}; }
      }
      if (typeof headers === 'object') {
        const out = {};
        for (const key of Object.keys(headers)) { out[key] = text(headers[key]); }
        return out;
      }
      return {};
    }

    function sendHttp(method, url, body, headers) {
      if (typeof deps.httpRequest === 'function') {
        const opts = { method, headers: parseHeaderObj(headers) };
        if (body !== undefined && body !== null) { opts.body = body; }
        return responseWrap(deps.httpRequest(url, opts));
      }
      return responseWrap(deps.requestResult ? deps.requestResult(url, globals.baseUrl) : {});
    }

    function formatDate(date, format) {
      const pad = (value) => String(value).padStart(2, '0');
      return text(format || 'yyyy/MM/dd HH:mm').replace(/yyyy|MM|dd|HH|mm|ss/g, (part) => ({
        yyyy: date.getFullYear(), MM: pad(date.getMonth() + 1), dd: pad(date.getDate()),
        HH: pad(date.getHours()), mm: pad(date.getMinutes()), ss: pad(date.getSeconds())
      })[part]);
    }

    const members = {
      // AnalyzeRule.getString(ruleStr, unescape): the second argument controls entity
      // unescaping, NOT raw HTML. isHtml semantics were an incorrect assumption.
      getString: (rule, unescape) => {
        const raw = text(rule).trim();
        if (!raw) { return ''; }
        const value = ruleValue(raw, globals.result, globals.baseUrl, false);
        const joined = Array.isArray(value) ? value.map((item) => text(item)).join('\n') : text(value);
        if (unescape === false) { return joined; }
        return decodeEntities(joined);
      },
      getStringList: (rule) => {
        const raw = text(rule).trim();
        if (!raw) { return []; }
        const value = ruleValue(raw, globals.result, globals.baseUrl, true);
        if (Array.isArray(value)) { return value.map((item) => text(item)); }
        return value === '' || value == null ? [] : [text(value)];
      },
      getElement: (rule) => ruleValue(text(rule).trim(), globals.result, globals.baseUrl, false),
      getElements: (rule) => ruleValue(text(rule).trim(), globals.result, globals.baseUrl, true),
      setContent: (content, baseUrl) => {
        globals.result = content;
        if (baseUrl != null) { globals.baseUrl = text(baseUrl); }
        if (typeof deps.onSetContent === 'function') { deps.onSetContent(); }
        return globals.java;
      },
      getSource: () => globals.source,
      connect: (url, headers) => sendHttp('GET', url, undefined, headers),
      post: (url, body, headers) => sendHttp('POST', url, body, headers),
      head: (url, headers) => sendHttp('HEAD', url, undefined, headers),
      get: function (urlOrKey, headers) {
        if (arguments.length >= 2) { return sendHttp('GET', urlOrKey, undefined, headers); }
        return deps.getVar ? deps.getVar(urlOrKey) : '';
      },
      toURL: (url, base) => {
        const raw = text(url).trim();
        if (!raw) { return ''; }
        try { return new URL(raw, text(base || globals.baseUrl) || undefined).toString(); }
        catch (_) { return raw; }
      },
      htmlFormat: (value) => decodeEntities(
        text(value)
          .replace(/<\s*br\s*\/?>/gi, '\n').replace(/<\/(?:p|div|li|h[1-6])\s*>/gi, '\n')
          .replace(/<[^>]+>/g, '')
      ).trim(),
      hexDecodeToString: (value) => deps.utf8String(deps.hexToBytes(value)),
      hexDecodeToByteArray: (value) => deps.hexToBytes(value),
      hexEncode: (value) => deps.bytesToHex(typeof value === 'string' ? deps.utf8Bytes(value) : value),
      hexEncodeToString: (value) => deps.bytesToHex(typeof value === 'string' ? deps.utf8Bytes(value) : value),
      strToBytes: (value) => deps.utf8Bytes(value),
      bytesToStr: (value) => deps.utf8String(value),
      createSymmetricCrypto: (...args) => deps.crypto(...args),
      aesBase64DecodeToString: (value, key, transformation, iv) =>
        deps.crypto(transformation || 'AES/ECB/PKCS5Padding', key, iv || '').decryptStr(text(value)),
      aesDecodeToString: (value, key, transformation, iv) =>
        deps.crypto(transformation || 'AES/ECB/PKCS5Padding', key, iv || '').decryptStr(value),
      aesDecodeToByteArray: (value, key, transformation, iv) =>
        deps.crypto(transformation || 'AES/ECB/PKCS5Padding', key, iv || '').decrypt(value),
      aesEncodeToBase64String: (value, key, transformation, iv) =>
        deps.crypto(transformation || 'AES/ECB/PKCS5Padding', key, iv || '').encryptBase64(value),
      aesEncodeToString: (value, key, transformation, iv) =>
        deps.crypto(transformation || 'AES/ECB/PKCS5Padding', key, iv || '').encryptStr(value),
      digestHex: (algorithm, value) => host('digest', [text(algorithm), value, 'utf8', 'hex']),
      digestBase64: (algorithm, value) => host('digest', [text(algorithm), value, 'utf8', 'base64']),
      md5Encode: (value) => host('digest', ['MD5', value == null ? '' : value, 'utf8', 'hex']),
      md5Encode16: (value) => text(host('digest', ['MD5', value == null ? '' : value, 'utf8', 'hex'])).slice(8, 24),
      HMacHex: (data, algorithm, key) => host('hmac',
        [text(algorithm || 'HmacMD5'), data == null ? '' : data, key == null ? '' : key, 'hex']),
      // Reader uses java.net.URLEncoder, not JS encodeURIComponent: spaces become "+",
      // and "*-._" stay unescaped. Getting this wrong changes signed query strings.
      encodeURI: (value) => text(value).replace(/[^A-Za-z0-9*\-._]/gu, (char) => {
        if (char === ' ') { return '+'; }
        return encodeURIComponent(char);
      }),
      /** Legado's timeFormat: replaces the tokens Legado supports in one pass. */
      timeFormat: (time, format) => formatDate(new Date(Number(time)), format),
      timeFormatUTC: (time, format, sh) => {
        const offsetHours = Number.isFinite(Number(sh)) ? Number(sh) : 0;
        const shifted = new Date(Number(time) + offsetHours * 3600000);
        const pad = (value) => String(value).padStart(2, '0');
        return text(format || 'yyyy/MM/dd HH:mm').replace(/yyyy|MM|dd|HH|mm|ss/g, (part) => ({
          yyyy: shifted.getUTCFullYear(), MM: pad(shifted.getUTCMonth() + 1), dd: pad(shifted.getUTCDate()),
          HH: pad(shifted.getUTCHours()), mm: pad(shifted.getUTCMinutes()), ss: pad(shifted.getUTCSeconds())
        })[part]);
      },
      toNumChapter: (value) => toNumChapter(text(value)),
      t2s: (value) => text(value),
      s2t: (value) => text(value),
      upLoginData: (map) => {
        if (globals.source && typeof globals.source.putLoginInfo === 'function') {
          globals.source.putLoginInfo(map);
        }
        return true;
      },
      reLoginView: () => true,
      lang: { Thread: { sleep: () => {} } },
      responseWrap
    };

    return members;
  }

  const digits = { 零: 0, 一: 1, 二: 2, 两: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9 };
  const units = { 十: 10, 百: 100, 千: 1000 };

  /**
   * Mirrors JsExtensions.toNumChapter: only the text between 第 and 章 is replaced,
   * using the same prefix/number/suffix shape. No number is returned.
   */
  function toNumChapter(value) {
    if (!value) { return value; }
    const match = /(第)(.+?)(章)/.exec(value);
    if (!match) { return value; }
    return `${match[1]}${stringToInt(match[2])}${match[3]}`;
  }

  /** Reader StringUtils.stringToInt: Arabic digits pass through, Chinese numerals convert. */
  function stringToInt(value) {
    const normalized = String(value).replace(/[\s　]/g, '').trim();
    if (/^-?\d+$/.test(normalized)) { return Number.parseInt(normalized, 10); }
    if (!normalized) { return -1; }
    let total = 0;
    let current = 0;
    let seen = false;
    for (const char of normalized) {
      if (Object.prototype.hasOwnProperty.call(digits, char)) { current = digits[char]; seen = true; continue; }
      if (Object.prototype.hasOwnProperty.call(units, char)) {
        total += (current || 1) * units[char];
        current = 0;
        seen = true;
        continue;
      }
      return -1;
    }
    return seen ? total + current : -1;
  }

  const _text = (v) => v == null ? '' : String(v);
  function utf8Bytes(value) {
    const encoded = unescape(encodeURIComponent(_text(value)));
    const bytes = [];
    for (let i = 0; i < encoded.length; i++) bytes.push(encoded.charCodeAt(i));
    return bytes;
  }
  function utf8String(bytes) {
    let encoded = '';
    for (let i = 0; i < bytes.length; i++) encoded += String.fromCharCode(bytes[i] & 255);
    try { return decodeURIComponent(escape(encoded)); } catch (_) { return encoded; }
  }
  function base64Encode(value) {
    const bytes = Array.isArray(value) || ArrayBuffer.isView(value) ? Array.from(value) : utf8Bytes(value);
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    let output = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const bits = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
      output += alphabet[(bits >>> 18) & 63] + alphabet[(bits >>> 12) & 63];
      output += i + 1 < bytes.length ? alphabet[(bits >>> 6) & 63] : '=';
      output += i + 2 < bytes.length ? alphabet[bits & 63] : '=';
    }
    return output;
  }
  function base64Bytes(value) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const input = _text(value).replace(/[-_]/g, (c) => c === '-' ? '+' : '/').replace(/\s/g, '');
    const bytes = [];
    let bits = 0;
    let count = 0;
    for (let i = 0; i < input.length; i++) {
      if (input[i] === '=') break;
      const digit = alphabet.indexOf(input[i]);
      if (digit < 0) continue;
      bits = (bits << 6) | digit;
      count += 6;
      if (count >= 8) { count -= 8; bytes.push((bits >>> count) & 255); }
    }
    return bytes;
  }
  function bytesToHex(bytes) {
    return Array.from(bytes || []).map((item) => (item & 255).toString(16).padStart(2, '0')).join('');
  }
  function hexToBytes(value) {
    const input = _text(value).replace(/\s/g, '');
    const bytes = [];
    for (let i = 0; i + 1 < input.length; i += 2) bytes.push(parseInt(input.slice(i, i + 2), 16));
    return bytes;
  }

  function createPackages(deps) {
    const host = deps.host;
    const toBytes = (v) => (Array.isArray(v) || ArrayBuffer.isView(v)) ? Array.from(v) : utf8Bytes(v);
    function JavaString(value) {
      const str = (Array.isArray(value) || ArrayBuffer.isView(value)) ? utf8String(value) : _text(value);
      if (!(this instanceof JavaString)) { return str; }
      this._str = str;
    }
    JavaString.prototype.getBytes = function () { return utf8Bytes(this._str); };
    JavaString.prototype.toString = function () { return this._str; };
    JavaString.prototype.valueOf = function () { return this._str; };
    function SecretKeySpec(key, algorithm) { this.key = toBytes(key); this.algorithm = _text(algorithm || 'AES'); }
    function IvParameterSpec(iv) { this.iv = toBytes(iv); this.tLen = 0; }
    function GCMParameterSpec(tLen, iv) { this.tLen = Number(tLen) || 128; this.iv = toBytes(iv); }
    const Cipher = {
      ENCRYPT_MODE: 1,
      DECRYPT_MODE: 2,
      getInstance: (transformation) => {
        let mode = 'decrypt';
        let keyBytes = [];
        let ivBytes = [];
        let tLen = 128;
        return {
          init: (opMode, keySpec, paramSpec) => {
            mode = Number(opMode) === 1 ? 'encrypt' : 'decrypt';
            keyBytes = keySpec && keySpec.key ? keySpec.key : toBytes(keySpec);
            ivBytes = paramSpec && paramSpec.iv ? paramSpec.iv : [];
            tLen = paramSpec && paramSpec.tLen ? paramSpec.tLen : 128;
          },
          doFinal: (input) => host('crypto', [_text(transformation), keyBytes, ivBytes, mode, toBytes(input), 'bytes', 'bytes', tLen])
        };
      }
    };
    const Arrays = {
      copyOf: (src, len) => {
        const arr = Array.from(src || []);
        const size = Math.max(0, Number(len) || 0);
        const out = new Array(size).fill(0);
        for (let i = 0; i < Math.min(arr.length, size); i++) { out[i] = arr[i]; }
        return out;
      },
      copyOfRange: (src, from, to) => Array.from(src || []).slice(Number(from) || 0, Number(to) || 0)
    };
    const System = {
      arraycopy: (src, srcPos, dest, destPos, length) => {
        const s = Number(srcPos) || 0;
        const d = Number(destPos) || 0;
        const n = Number(length) || 0;
        for (let i = 0; i < n; i++) { dest[d + i] = src[s + i]; }
      },
      currentTimeMillis: () => deps.now ? deps.now() : Date.now(),
      nanoTime: () => (deps.now ? deps.now() : Date.now()) * 1000000
    };
    const Base64 = { encodeToString: (val) => base64Encode(val), decode: (val) => base64Bytes(val) };
    return {
      org: { jsoup: { Jsoup: deps.jsoup } },
      java: { lang: { String: JavaString, System, Thread: { sleep: () => {} } }, util: { Arrays } },
      javax: { crypto: { Cipher, spec: { SecretKeySpec, IvParameterSpec, GCMParameterSpec } } },
      android: { util: { Base64 } }
    };
  }

  root.LegadoJava = Object.freeze({ create, toNumChapter, createPackages, decodeEntities, codec: Object.freeze({ utf8Bytes, utf8String, base64Encode, base64Bytes, bytesToHex, hexToBytes }) });
})(globalThis);
