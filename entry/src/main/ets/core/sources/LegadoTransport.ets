import { http } from '@kit.NetworkKit';
import { util, url } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

export interface LegadoRequest {
  url: string;
  method?: string;
  headers?: Record<string, string>;
  body?: string;
  charset?: string;
  timeout?: number | null;
}
export interface LegadoResponse {
  body: string;
  url: string;
  headers: Record<string, string>;
  setCookies?: string[];
  status: number;
}
interface SourceCookie {
  name: string;
  value: string;
  domain: string;
  path: string;
  secure: boolean;
  hostOnly: boolean;
  expires: number;
}

/** A jar belongs to one imported source; it never reads the account service or ArkWeb's global jar. */
export class LegadoCookies {
  private entries: SourceCookie[] = [];
  restore(raw: string): void {
    const entries = JSON.parse(raw) as SourceCookie[];
    if (!Array.isArray(entries) || entries.length > 512) { throw new Error('书源登录状态无效'); }
    this.entries = entries.filter((entry: SourceCookie) => entry && typeof entry.name === 'string' &&
      typeof entry.value === 'string' && typeof entry.domain === 'string' && typeof entry.path === 'string' &&
      entry.path.startsWith('/') && typeof entry.secure === 'boolean' && typeof entry.hostOnly === 'boolean' &&
      Number.isFinite(entry.expires) && entry.expires > Date.now());
  }
  serialize(): string { return JSON.stringify(this.entries); }
  get(location: string): string {
    const target = new url.URL(/^[a-z]+:\/\//i.test(location) ? location : `https://${location}`);
    const now = Date.now();
    this.entries = this.entries.filter((cookie: SourceCookie) => cookie.expires > now);
    return this.entries.filter((cookie: SourceCookie) =>
      (cookie.hostOnly ? target.hostname === cookie.domain : target.hostname === cookie.domain || target.hostname.endsWith(`.${cookie.domain}`)) &&
      (target.pathname === cookie.path || target.pathname.startsWith(cookie.path.endsWith('/') ? cookie.path : `${cookie.path}/`)) &&
      (!cookie.secure || target.protocol === 'https:'))
      .sort((a: SourceCookie, b: SourceCookie) => b.path.length - a.path.length)
      .map((cookie: SourceCookie) => `${cookie.name}=${cookie.value}`).join('; ');
  }
  private static readonly cookieAttributes: Set<string> = new Set([
    'domain', 'path', 'secure', 'httponly', 'samesite', 'max-age', 'expires', 'priority', 'partitioned'
  ]);
  set(location: string, raw: string): void {
    const target = new url.URL(/^[a-z]+:\/\//i.test(location) ? location : `https://${location}`);
    const parts = raw.split(';').map((item: string) => item.trim()).filter((item: string) => item.length > 0);
    if (parts.length === 0) { return; }
    const hasAttribute = parts.slice(1).some((part: string) => {
      const split = part.indexOf('=');
      const key = (split < 0 ? part : part.slice(0, split)).trim().toLowerCase();
      return LegadoCookies.cookieAttributes.has(key);
    });
    if (!hasAttribute && parts.length > 1 && parts.every((part: string) => part.indexOf('=') > 0)) {
      for (const pair of parts) { this.setSingle(target, pair); }
      return;
    }
    this.setSingle(target, raw);
  }
  private setSingle(target: url.URL, raw: string): void {
    const parts = raw.split(';');
    const equal = parts[0].indexOf('=');
    if (equal < 1) { return; }
    const path = target.pathname.slice(0, target.pathname.lastIndexOf('/') + 1) || '/';
    const cookie: SourceCookie = { name: parts[0].slice(0, equal).trim(), value: parts[0].slice(equal + 1).trim(),
      domain: target.hostname, path, secure: false, hostOnly: true, expires: Number.MAX_SAFE_INTEGER };
    let maximumAge: number | undefined = undefined;
    for (const part of parts.slice(1)) {
      const split = part.indexOf('=');
      const key = (split < 0 ? part : part.slice(0, split)).trim().toLowerCase();
      const value = split < 0 ? '' : part.slice(split + 1).trim();
      if (key === 'domain') {
        const domain = value.replace(/^\./, '').toLowerCase();
        if (!domain || (target.hostname !== domain && !target.hostname.endsWith(`.${domain}`))) { return; }
        cookie.domain = domain; cookie.hostOnly = false;
      } else if (key === 'path' && value.startsWith('/')) { cookie.path = value; }
      else if (key === 'secure') { cookie.secure = true; }
      else if (key === 'max-age' && /^-?\d+$/.test(value)) { maximumAge = Number(value); }
      else if (key === 'expires' && Number.isFinite(Date.parse(value))) { cookie.expires = Date.parse(value); }
    }
    if (maximumAge !== undefined) { cookie.expires = Date.now() + maximumAge * 1000; }
    this.entries = this.entries.filter((existing: SourceCookie) =>
      existing.name !== cookie.name || existing.domain !== cookie.domain || existing.path !== cookie.path);
    if (cookie.expires > Date.now()) {
      if (this.entries.length >= 512) { this.entries.shift(); }
      this.entries.push(cookie);
    }
  }
  remove(location: string): void {
    const target = new url.URL(/^[a-z]+:\/\//i.test(location) ? location : `https://${location}`);
    this.entries = this.entries.filter((cookie: SourceCookie) =>
      target.hostname !== cookie.domain && !target.hostname.endsWith(`.${cookie.domain}`));
  }
}

export class LegadoTransport {
  private requests: Set<http.HttpRequest> = new Set();
  private cancelled: boolean = false;
  readonly cookies: LegadoCookies;
  constructor(cookies: LegadoCookies = new LegadoCookies()) { this.cookies = cookies; }
  cancel(): void {
    this.cancelled = true; this.requests.forEach((request: http.HttpRequest) => request.destroy()); this.requests.clear();
  }
  private check(): void { if (this.cancelled) { throw new Error('操作已取消'); } }
  private collectHeaders(location: string, values: Record<string, Object>): [Record<string, string>, string[]] {
    const normalized: Record<string, string> = {};
    const setCookies: string[] = [];
    for (const key of Object.keys(values)) {
      const lower = key.toLowerCase();
      const raw = values[key];
      if (lower === 'set-cookie') {
        const cookies = Array.isArray(raw) ? raw as string[] : String(raw).split(/,(?=\s*[^;,=]+=[^;,]*)/);
        for (const item of cookies) {
          this.cookies.set(location, item);
          setCookies.push(item);
        }
        normalized[lower] = setCookies.join('\n');
      } else {
        normalized[lower] = String(raw);
      }
    }
    return [normalized, setCookies];
  }
  async request(input: LegadoRequest): Promise<LegadoResponse> {
    let location = input.url;
    let method = (input.method || 'GET').toUpperCase();
    let body = input.body;
    let headers: Record<string, string> = {};
    const empty: Record<string, string> = {};
    const supplied: Record<string, string> = input.headers || empty;
    for (const key of Object.keys(supplied)) { headers[key] = supplied[key]; }
    for (let redirects = 0; redirects <= 5; redirects++) {
      this.check();
      const target = new url.URL(location);
      if (!['http:', 'https:'].includes(target.protocol) || target.username || target.password) {
        throw new Error('书源链接格式不正确');
      }
      if (!['GET', 'POST', 'PUT', 'DELETE', 'PATCH', 'HEAD', 'OPTIONS'].includes(method)) {
        throw new Error('暂不支持该书源的请求方式');
      }
      const request = http.createHttp(); this.requests.add(request);
      const outgoing: Record<string, string> = {};
      for (const key of Object.keys(headers)) { outgoing[key] = headers[key]; }
      if (body && typeof body === 'string' && !Object.keys(outgoing).some((k: string) => k.toLowerCase() === 'content-type')) {
        const trimmed = body.trim();
        if ((trimmed.startsWith('{') && trimmed.endsWith('}')) || (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
          outgoing['Content-Type'] = 'application/json; charset=utf-8';
        }
      }
      const cookie = this.cookies.get(location);
      if (cookie && !Object.keys(outgoing).some((key: string) => key.toLowerCase() === 'cookie')) { outgoing.Cookie = cookie; }
      const rawTimeout = Number(input.timeout);
      const readTimeout = Number.isFinite(rawTimeout) && rawTimeout >= 1000 ? Math.min(rawTimeout, 300000) : 60000;
      try {
        const response = await request.request(location, { method: method as http.RequestMethod,
          header: outgoing, extraData: body, expectDataType: http.HttpDataType.ARRAY_BUFFER,
          connectTimeout: 15000, readTimeout, maxLimit: 8 * 1024 * 1024, maxRedirects: 0, usingCache: false });
        this.check();
        const headerPair = this.collectHeaders(location, response.header as Record<string, Object>);
        const normalized = headerPair[0];
        const setCookies = headerPair[1];
        if ([301, 302, 303, 307, 308].includes(response.responseCode) && normalized.location) {
          if (redirects === 5) { throw new Error('书源跳转次数过多，暂时无法访问'); }
          const next = new url.URL(normalized.location, location);
          if (next.origin !== target.origin) {
            const retained: Record<string, string> = {};
            for (const key of Object.keys(headers)) {
              if (['accept', 'accept-language', 'user-agent', 'content-type'].includes(key.toLowerCase())) { retained[key] = headers[key]; }
            }
            headers = retained;
          }
          if (response.responseCode === 303 || ([301, 302].includes(response.responseCode) && method === 'POST')) {
            if (method !== 'HEAD') { method = 'GET'; body = undefined; }
          }
          location = next.href; continue;
        }
        if (!(response.result instanceof ArrayBuffer) || response.result.byteLength > 8 * 1024 * 1024) {
          throw new Error('书源返回数据过大或无法读取');
        }
        const charset = input.charset || normalized['content-type']?.match(/charset\s*=\s*["']?([^;\s"']+)/i)?.[1] || 'utf-8';
        const text = new util.TextDecoder(charset).decodeToString(new Uint8Array(response.result));
        return { body: text, url: location, headers: normalized, setCookies, status: response.responseCode };
      } finally { if (this.requests.delete(request)) { request.destroy(); } }
    }
    throw new Error('无法完成书源请求');
  }
}

/** The transformation comes from the source, never from a site/domain branch. */
export class LegadoCrypto {
  static bytes(value: Object, encoding: string): Uint8Array {
    if (encoding === 'bytes') { return new Uint8Array(value as number[]); }
    const text = String(value);
    if (encoding === 'base64') { return new util.Base64Helper().decodeSync(text.replace(/\s/g, '')); }
    if (encoding === 'hex') {
      if (text.length % 2 || !/^[a-f\d]*$/i.test(text)) { throw new Error('书源数据格式有误'); }
      const bytes = new Uint8Array(text.length / 2);
      for (let index = 0; index < bytes.length; index++) { bytes[index] = parseInt(text.slice(index * 2, index * 2 + 2), 16); }
      return bytes;
    }
    return new util.TextEncoder().encodeInto(text);
  }
  static encoded(bytes: Uint8Array, encoding: string): Object {
    if (encoding === 'bytes') { return Array.from(bytes); }
    if (encoding === 'base64') { return new util.Base64Helper().encodeToStringSync(bytes); }
    if (encoding === 'hex') { return Array.from(bytes).map((value: number) => value.toString(16).padStart(2, '0')).join(''); }
    return new util.TextDecoder('utf-8').decodeToString(bytes);
  }
  static async digest(algorithm: string, value: Object, inputEncoding: string = 'utf8', outputEncoding: string = 'hex'): Promise<string> {
    const digest = cryptoFramework.createMd(algorithm.replace(/-/g, '').toUpperCase());
    await digest.update({ data: LegadoCrypto.bytes(value, inputEncoding) });
    return LegadoCrypto.encoded((await digest.digest()).data, outputEncoding) as string;
  }
  /** Legado source rules call java.HMacHex(name, value, key); names arrive as HmacMD5/HmacSHA256. */
  static async hmac(algorithm: string, value: Object, key: Object, outputEncoding: string = 'hex'): Promise<string> {
    const name = algorithm.replace(/^hmac/i, '').replace(/-/g, '').toUpperCase();
    if (!['MD5', 'SHA1', 'SHA224', 'SHA256', 'SHA384', 'SHA512'].includes(name)) {
      throw new Error('暂不支持该书源的校验方式');
    }
    const generator = cryptoFramework.createSymKeyGenerator('HMAC');
    const symKey = await generator.convertKey({ data: LegadoCrypto.bytes(key, Array.isArray(key) ? 'bytes' : 'utf8') });
    const mac = cryptoFramework.createMac(name);
    await mac.init(symKey);
    await mac.update({ data: LegadoCrypto.bytes(value, 'utf8') });
    return LegadoCrypto.encoded((await mac.doFinal()).data, outputEncoding) as string;
  }
  static async run(args: Object[]): Promise<Object> {
    const parts = String(args[0]).toUpperCase().split('/');
    const key = LegadoCrypto.bytes(args[1], Array.isArray(args[1]) ? 'bytes' : 'utf8');
    const family = parts[0];
    if (!['AES', 'DES', 'DESEDE'].includes(family)) { throw new Error('暂不支持该书源的加密方式'); }
    const algorithm = family === 'AES' ? `AES${key.length * 8}` : family === 'DES' ? 'DES64' : '3DES192';
    const mode = parts[1] || 'ECB';
    const padding = parts[2] === 'NOPADDING' || mode === 'GCM' ? 'NoPadding' : family === 'AES' ? 'PKCS7' : 'PKCS5';
    const encrypt = String(args[3]) === 'encrypt';
    const rawData = LegadoCrypto.bytes(args[4], String(args[5]));
    const ivBytes = LegadoCrypto.bytes(args[2], Array.isArray(args[2]) ? 'bytes' : 'utf8');
    const symKey = await cryptoFramework.createSymKeyGenerator(algorithm).convertKey({ data: key });
    const cipher = cryptoFramework.createCipher(`${algorithm}|${mode}|${padding}`);
    if (mode === 'GCM') {
      const tagLen = args[7] ? Math.max(4, Math.floor(Number(args[7]) / 8)) : 16;
      const payload = encrypt ? rawData : rawData.slice(0, Math.max(0, rawData.length - tagLen));
      const authTag = encrypt ? new Uint8Array(tagLen) : rawData.slice(Math.max(0, rawData.length - tagLen));
      const gcm: cryptoFramework.GcmParamsSpec = { algName: 'GcmParamsSpec', iv: { data: ivBytes },
        aad: { data: new Uint8Array(0) }, authTag: { data: authTag } };
      await cipher.init(encrypt ? cryptoFramework.CryptoMode.ENCRYPT_MODE : cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcm);
      const out = await cipher.doFinal(payload.length > 0 ? { data: payload } : null);
      return LegadoCrypto.encoded(out ? out.data : new Uint8Array(0), String(args[6]));
    }
    const iv: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: ivBytes } };
    await cipher.init(encrypt ? cryptoFramework.CryptoMode.ENCRYPT_MODE : cryptoFramework.CryptoMode.DECRYPT_MODE,
      symKey, mode === 'ECB' ? null : iv);
    return LegadoCrypto.encoded((await cipher.doFinal({ data: rawData })).data, String(args[6]));
  }
}
