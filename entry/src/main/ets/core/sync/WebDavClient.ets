import { asset } from '@kit.AssetStoreKit';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { LibraryBackup, RestoreResult } from '../backup/LibraryBackup';
import { LocalFiles } from '../files/LocalFiles';

export interface WebDavConfig {
  serverUrl: string;
  username: string;
  remoteDir: string;
}

export interface WebDavBackupFile {
  name: string;
  href: string;
  size: number;
  lastModified: string;
}

const WEBDAV_CONFIG_PREFS: string = 'webdav_config_v1';
const WEBDAV_SECRET_FALLBACK_PREFS: string = 'webdav_secret_fallback_v1';
const WEBDAV_SECRET_ALIAS: string = 'origo.webdav.secret.v1';

export class WebDavClient {
  private static instance: WebDavClient | undefined = undefined;
  static get shared(): WebDavClient {
    if (!WebDavClient.instance) { WebDavClient.instance = new WebDavClient(); }
    return WebDavClient.instance;
  }

  private configPrefs: preferences.Preferences | undefined = undefined;
  private secretPrefs: preferences.Preferences | undefined = undefined;

  async initialize(context: common.Context): Promise<void> {
    if (!this.configPrefs) {
      this.configPrefs = await preferences.getPreferences(context, { name: WEBDAV_CONFIG_PREFS });
    }
    if (!this.secretPrefs) {
      this.secretPrefs = await preferences.getPreferences(context, { name: WEBDAV_SECRET_FALLBACK_PREFS });
    }
  }

  async loadConfig(context: common.Context): Promise<WebDavConfig> {
    await this.initialize(context);
    if (!this.configPrefs) { return { serverUrl: '', username: '', remoteDir: 'OrigoX' }; }
    const serverUrl = String(await this.configPrefs.get('server_url', ''));
    const username = String(await this.configPrefs.get('username', ''));
    const remoteDir = String(await this.configPrefs.get('remote_dir', 'OrigoX')) || 'OrigoX';
    return { serverUrl, username, remoteDir };
  }

  async saveConfig(context: common.Context, config: WebDavConfig, password: string): Promise<void> {
    await this.initialize(context);
    const normalizedUrl = WebDavClient.validateServerUrl(config.serverUrl);
    const cleanDir = WebDavClient.normalizeRemoteDir(config.remoteDir);
    if (this.configPrefs) {
      await this.configPrefs.put('server_url', normalizedUrl);
      await this.configPrefs.put('username', config.username.trim());
      await this.configPrefs.put('remote_dir', cleanDir);
      await this.configPrefs.flush();
    }
    await this.savePassword(password);
  }

  async loadPassword(context: common.Context): Promise<string> {
    await this.initialize(context);
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto(WEBDAV_SECRET_ALIAS));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const rows = await asset.query(query);
      if (rows.length > 0) {
        const secret = rows[0].get(asset.Tag.SECRET) as Uint8Array;
        return new util.TextDecoder().decodeToString(secret);
      }
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND && this.secretPrefs) {
        return String(await this.secretPrefs.get('password', ''));
      }
    }
    return this.secretPrefs ? String(await this.secretPrefs.get('password', '')) : '';
  }

  private async savePassword(password: string): Promise<void> {
    const alias = new util.TextEncoder().encodeInto(WEBDAV_SECRET_ALIAS);
    if (!password) {
      try {
        const query: asset.AssetMap = new Map();
        query.set(asset.Tag.ALIAS, alias);
        await asset.remove(query);
      } catch (_) {}
      if (this.secretPrefs) {
        await this.secretPrefs.delete('password');
        await this.secretPrefs.flush();
      }
      return;
    }
    try {
      const record: asset.AssetMap = new Map();
      record.set(asset.Tag.ALIAS, alias);
      record.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(password));
      record.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      record.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE);
      record.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
      record.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(record);
    } catch (_) {
      if (this.secretPrefs) {
        await this.secretPrefs.put('password', password);
        await this.secretPrefs.flush();
      }
    }
  }

  static validateServerUrl(raw: string): string {
    const trimmed = raw.trim().replace(/\/+$/, '');
    if (!trimmed) { throw new Error('请输入 WebDAV 服务器地址'); }
    const lower = trimmed.toLowerCase();
    if (!lower.startsWith('https://') && !lower.startsWith('http://')) {
      throw new Error('服务器地址必须以 https:// 或 http:// 开头');
    }
    if (lower.startsWith('http://')) {
      const host = lower.slice('http://'.length).split('/')[0].split(':')[0];
      const isLocal = host === 'localhost' || host === '127.0.0.1' || host.startsWith('192.168.') ||
        host.startsWith('10.') || /^172\.(1[6-9]|2\d|3[01])\./.test(host) || host.endsWith('.local');
      if (!isLocal) {
        throw new Error('公网 WebDAV 服务器请使用 https:// 加密连接');
      }
    }
    return trimmed;
  }

  static normalizeRemoteDir(raw: string): string {
    const segments = raw.split('/').map((part: string) => part.trim())
      .filter((part: string) => part.length > 0 && part !== '.' && part !== '..');
    return segments.length > 0 ? segments.join('/') : 'OrigoX';
  }

  static buildBasicAuth(username: string, password: string): string {
    const bytes = new util.TextEncoder().encodeInto(`${username}:${password}`);
    const encoded = new util.Base64Helper().encodeToStringSync(bytes);
    return `Basic ${encoded}`;
  }

  static collectionUrl(config: WebDavConfig): string {
    const base = WebDavClient.validateServerUrl(config.serverUrl);
    const dir = WebDavClient.normalizeRemoteDir(config.remoteDir);
    const encodedSegments = dir.split('/').map((segment: string) => encodeURIComponent(segment)).join('/');
    return `${base}/${encodedSegments}/`;
  }

  static fileUrl(config: WebDavConfig, fileName: string): string {
    const clean = fileName.trim();
    if (!clean || clean.includes('/') || clean.includes('\\') || clean === '.' || clean === '..') {
      throw new Error('备份文件名无效');
    }
    return `${WebDavClient.collectionUrl(config)}${encodeURIComponent(clean)}`;
  }

  static parsePropfindXml(xml: string, remoteDir: string): WebDavBackupFile[] {
    const files: WebDavBackupFile[] = [];
    const seen = new Set<string>();
    const dirTail = WebDavClient.normalizeRemoteDir(remoteDir).split('/').pop() ?? '';
    const responsePattern = /<(?:[A-Za-z0-9_-]+:)?response\b[^>]*>([\s\S]*?)<\/(?:[A-Za-z0-9_-]+:)?response>/gi;
    let match: RegExpExecArray | null = responsePattern.exec(xml);
    while (match !== null) {
      const block = match[1];
      const href = WebDavClient.readXmlTag(block, 'href');
      const displayName = WebDavClient.readXmlTag(block, 'displayname');
      const lengthText = WebDavClient.readXmlTag(block, 'getcontentlength');
      const modified = WebDavClient.readXmlTag(block, 'getlastmodified');
      const decodedHref = WebDavClient.safeDecodePath(href.replace(/\/+$/, ''));
      const fallbackName = decodedHref.split('/').pop() ?? '';
      const name = (displayName || fallbackName).trim();
      if (name && name !== dirTail && !href.endsWith('/') && name.toLowerCase().endsWith('.zip') && !seen.has(name)) {
        seen.add(name);
        const size = Number(lengthText);
        files.push({
          name,
          href,
          size: Number.isFinite(size) && size >= 0 ? size : 0,
          lastModified: modified
        });
      }
      match = responsePattern.exec(xml);
    }
    return files.sort((a: WebDavBackupFile, b: WebDavBackupFile) => b.name.localeCompare(a.name));
  }

  private static readXmlTag(xml: string, localName: string): string {
    const regex = new RegExp(`<(?:[A-Za-z0-9_-]+:)?${localName}\\b[^>]*>([\\s\\S]*?)<\\/(?:[A-Za-z0-9_-]+:)?${localName}>`, 'i');
    const found = regex.exec(xml);
    return found ? found[1].trim() : '';
  }

  private static safeDecodePath(value: string): string {
    try { return decodeURIComponent(value); } catch (_) { return value; }
  }

  private async sendText(url: string, methodName: string, config: WebDavConfig, password: string,
    extraHeaders?: Record<string, string>, body?: string): Promise<http.HttpResponse> {
    const request = http.createHttp();
    try {
      const headers: Record<string, string> = {
        'Authorization': WebDavClient.buildBasicAuth(config.username.trim(), password)
      };
      if (extraHeaders) {
        for (const key of Object.keys(extraHeaders)) { headers[key] = extraHeaders[key]; }
      }
      return await request.request(url, {
        method: methodName as http.RequestMethod,
        header: headers,
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 30000,
        usingCache: false
      });
    } finally {
      request.destroy();
    }
  }

  async ensureCollection(config: WebDavConfig, password: string): Promise<void> {
    const base = WebDavClient.validateServerUrl(config.serverUrl);
    const segments = WebDavClient.normalizeRemoteDir(config.remoteDir).split('/');
    let current = base;
    for (const segment of segments) {
      current = `${current}/${encodeURIComponent(segment)}`;
      const response = await this.sendText(`${current}/`, 'MKCOL', config, password);
      if (response.responseCode >= 400 && response.responseCode !== 405 && response.responseCode !== 409) {
        if (response.responseCode === 401 || response.responseCode === 403) {
          throw new Error('WebDAV 账号或密码验证失败');
        }
        throw new Error('无法创建备份目录，请检查服务器权限');
      }
    }
  }

  async testConnection(config: WebDavConfig, password: string): Promise<void> {
    const url = WebDavClient.collectionUrl(config);
    let response = await this.sendText(url, 'PROPFIND', config, password, {
      'Depth': '0',
      'Content-Type': 'application/xml; charset=utf-8'
    });
    if (response.responseCode === 404) {
      await this.ensureCollection(config, password);
      response = await this.sendText(url, 'PROPFIND', config, password, { 'Depth': '0' });
    }
    if (response.responseCode === 401 || response.responseCode === 403) {
      throw new Error('WebDAV 用户名或密码不正确');
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error('无法连接到 WebDAV 服务器，请检查地址与网络');
    }
  }

  async listBackups(config: WebDavConfig, password: string): Promise<WebDavBackupFile[]> {
    const url = WebDavClient.collectionUrl(config);
    const response = await this.sendText(url, 'PROPFIND', config, password, {
      'Depth': '1',
      'Content-Type': 'application/xml; charset=utf-8'
    });
    if (response.responseCode === 404) { return []; }
    if (response.responseCode === 401 || response.responseCode === 403) {
      throw new Error('WebDAV 用户名或密码不正确');
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error('无法读取备份列表，请稍后重试');
    }
    const xml = typeof response.result === 'string' ? response.result : '';
    return WebDavClient.parsePropfindXml(xml, config.remoteDir);
  }

  async uploadBackup(context: common.Context, config: WebDavConfig, password: string): Promise<string> {
    await this.ensureCollection(config, password);
    const archive = await LibraryBackup.create(context);
    try {
      const bytes = await LocalFiles.read(archive, LibraryBackup.maximum);
      const stamp = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
      const fileName = `OrigoX-${stamp}.zip`;
      const targetUrl = WebDavClient.fileUrl(config, fileName);
      const request = http.createHttp();
      try {
        const response = await request.request(targetUrl, {
          method: http.RequestMethod.PUT,
          header: {
            'Authorization': WebDavClient.buildBasicAuth(config.username.trim(), password),
            'Content-Type': 'application/zip'
          },
          extraData: bytes,
          expectDataType: http.HttpDataType.STRING,
          connectTimeout: 20000,
          readTimeout: 60000,
          usingCache: false
        });
        if (response.responseCode < 200 || response.responseCode >= 300) {
          throw new Error('上传备份失败，请稍后重试');
        }
      } finally {
        request.destroy();
      }
      return fileName;
    } finally {
      try { if (fs.accessSync(archive)) { await fs.unlink(archive); } } catch (_) {}
    }
  }

  async downloadAndRestore(context: common.Context, config: WebDavConfig, password: string,
    fileName: string): Promise<RestoreResult> {
    const targetUrl = WebDavClient.fileUrl(config, fileName);
    const request = http.createHttp();
    let bytes: ArrayBuffer;
    try {
      const response = await request.request(targetUrl, {
        method: http.RequestMethod.GET,
        header: {
          'Authorization': WebDavClient.buildBasicAuth(config.username.trim(), password)
        },
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 20000,
        readTimeout: 60000,
        usingCache: false
      });
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new Error('下载备份失败，请稍后重试');
      }
      bytes = response.result as ArrayBuffer;
      if (!bytes || bytes.byteLength <= 0 || bytes.byteLength > LibraryBackup.maximum) {
        throw new Error('备份文件无效或超过 200 MB 限制');
      }
    } finally {
      request.destroy();
    }
    return await LibraryBackup.restore(context, bytes);
  }

  async deleteBackup(config: WebDavConfig, password: string, fileName: string): Promise<void> {
    const targetUrl = WebDavClient.fileUrl(config, fileName);
    const response = await this.sendText(targetUrl, 'DELETE', config, password);
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error('删除备份失败，请稍后重试');
    }
  }
}
