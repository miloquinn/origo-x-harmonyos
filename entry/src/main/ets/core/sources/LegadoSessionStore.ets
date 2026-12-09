import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

interface EncryptedSession {
  version: number;
  iv: string;
  ciphertext: string;
}

interface KeyResolution {
  bytes: Uint8Array;
  rotated: boolean;
}

/** Source sessions are encrypted independently from account credentials and portable backups. */
export class LegadoSessionStore {
  private static readonly maximum: number = 256 * 1024;
  private static readonly sandboxKeyFile: string = '.origo_sources_key_v1.bin';
  private static readonly sandboxDeviceFile: string = '.origo_sources_device_v1';
  private alias: Uint8Array = new util.TextEncoder().encodeInto('origo.sources.key.v1');
  private prefs: preferences.Preferences | undefined = undefined;
  private secret: cryptoFramework.SymKey | undefined = undefined;
  private cache: Map<string, string> = new Map();
  private queue: Promise<void> = Promise.resolve();
  deviceId: string = '';

  async initialize(context: common.Context): Promise<void> {
    this.prefs = undefined; this.secret = undefined; this.cache.clear(); this.queue = Promise.resolve();
    const resolved = await this.loadOrCreateKey(context);
    this.deviceId = await this.loadOrCreateDeviceId(context);
    try {
      this.secret = await cryptoFramework.createSymKeyGenerator('AES256').convertKey({ data: resolved.bytes });
      this.prefs = await preferences.getPreferences(context, { name: 'legado_sessions_v1' });
      if (resolved.rotated) {
        await this.prefs.clear();
        await this.prefs.flush();
      }
    } catch (_) { throw new Error('书源登录存储初始化失败，请重试'); }
  }

  private async loadOrCreateKey(context: common.Context): Promise<KeyResolution> {
    let assetError = false;
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.alias); query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const rows = await asset.query(query);
      if (rows.length > 0) {
        const value = rows[0].get(asset.Tag.SECRET) as Uint8Array;
        if (value instanceof Uint8Array && value.byteLength === 32) { return { bytes: value, rotated: false }; }
        assetError = true;
      }
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) { assetError = true; }
    }
    const fallback = await this.readSandboxKey(context);
    if (fallback) {
      if (!assetError) { await this.saveAssetKey(fallback); }
      return { bytes: fallback, rotated: false };
    }
    if (assetError) { await this.removeAssetKey(); }
    const key = (await cryptoFramework.createRandom().generateRandom(32)).data;
    if (await this.saveAssetKey(key)) { return { bytes: key, rotated: true }; }
    await this.writeSandboxKey(context, key);
    return { bytes: key, rotated: true };
  }

  private async saveAssetKey(key: Uint8Array): Promise<boolean> {
    const record: asset.AssetMap = new Map();
    record.set(asset.Tag.ALIAS, this.alias); record.set(asset.Tag.SECRET, key);
    record.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    record.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE); record.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    record.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try { await asset.add(record); return true; }
    catch (_) { return false; }
  }

  private async removeAssetKey(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.alias);
    try { await asset.remove(query); } catch (_) {}
  }

  private sandboxKeyPath(context: common.Context): string {
    const dir = context?.filesDir;
    return typeof dir === 'string' && dir.length > 0 ? `${dir}/${LegadoSessionStore.sandboxKeyFile}` : '';
  }

  private async readSandboxKey(context: common.Context): Promise<Uint8Array | undefined> {
    const path = this.sandboxKeyPath(context);
    if (!path) { return undefined; }
    try {
      const file = await fs.open(path, fs.OpenMode.READ_ONLY);
      try {
        const buffer = new ArrayBuffer(32);
        const count = await fs.read(file.fd, buffer, { offset: 0, length: 32 });
        return count === 32 ? new Uint8Array(buffer) : undefined;
      } finally { await fs.close(file); }
    } catch (_) { return undefined; }
  }

  private async writeSandboxKey(context: common.Context, key: Uint8Array): Promise<void> {
    const path = this.sandboxKeyPath(context);
    if (!path) { return; }
    try {
      const file = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC | fs.OpenMode.CREATE);
      try {
        await fs.write(file.fd, key.buffer.slice(key.byteOffset, key.byteOffset + key.byteLength));
        await fs.fsync(file.fd);
      } finally { await fs.close(file); }
    } catch (_) {}
  }

  private async loadOrCreateDeviceId(context: common.Context): Promise<string> {
    const dir = context?.filesDir;
    const path = typeof dir === 'string' && dir.length > 0 ? `${dir}/${LegadoSessionStore.sandboxDeviceFile}` : '';
    if (path) {
      try {
        const file = await fs.open(path, fs.OpenMode.READ_ONLY);
        try {
          const buf = new ArrayBuffer(64);
          const count = await fs.read(file.fd, buf, { offset: 0, length: 64 });
          const existing = new util.TextDecoder('utf-8').decodeToString(new Uint8Array(buf, 0, count)).trim();
          if (/^[a-f0-9]{16,32}$/i.test(existing)) { return existing; }
        } finally { await fs.close(file); }
      } catch (_) {}
    }
    const generated = util.generateRandomUUID().replace(/-/g, '').slice(0, 16);
    if (path) {
      try {
        const bytes = new util.TextEncoder().encodeInto(generated);
        const file = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC | fs.OpenMode.CREATE);
        try { await fs.write(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)); }
        finally { await fs.close(file); }
      } catch (_) {}
    }
    return generated;
  }

  private validateKey(key: string): void {
    if (!/^[a-f0-9]{64}$/.test(key)) { throw new Error('书源登录信息无效'); }
  }
  private aad(key: string): Uint8Array { return new util.TextEncoder().encodeInto(`origo.sources.session.v1:${key.toLowerCase()}`); }
  private encode(bytes: Uint8Array): string { return new util.Base64Helper().encodeToStringSync(bytes); }
  private decode(value: string): Uint8Array { return new util.Base64Helper().decodeSync(value); }

  private async encrypt(key: string, state: Uint8Array): Promise<string> {
    if (!this.secret) { throw new Error('书源登录服务未就绪'); }
    const iv = (await cryptoFramework.createRandom().generateRandom(12)).data;
    const params: cryptoFramework.GcmParamsSpec = { algName: 'GcmParamsSpec', iv: { data: iv },
      aad: { data: this.aad(key) }, authTag: { data: new Uint8Array(16) } };
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, this.secret, params);
    const output = (await cipher.doFinal({ data: state })).data;
    const record: EncryptedSession = { version: 1, iv: this.encode(iv), ciphertext: this.encode(output) };
    return JSON.stringify(record);
  }

  private async decrypt(key: string, raw: string): Promise<string> {
    if (!this.secret) { throw new Error('书源登录服务未就绪'); }
    try {
      const record = JSON.parse(raw) as EncryptedSession;
      if (!record || record.version !== 1 || typeof record.iv !== 'string' || typeof record.ciphertext !== 'string') {
        throw new Error('invalid envelope');
      }
      const iv = this.decode(record.iv); const combined = this.decode(record.ciphertext);
      if (iv.byteLength !== 12 || combined.byteLength <= 16 || combined.byteLength > LegadoSessionStore.maximum + 16) {
        throw new Error('invalid bounds');
      }
      const ciphertext = combined.slice(0, combined.byteLength - 16);
      const authTag = combined.slice(combined.byteLength - 16);
      const params: cryptoFramework.GcmParamsSpec = { algName: 'GcmParamsSpec', iv: { data: iv },
        aad: { data: this.aad(key) }, authTag: { data: authTag } };
      const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, this.secret, params);
      const plain = (await cipher.doFinal({ data: ciphertext })).data;
      if (plain.byteLength > LegadoSessionStore.maximum) { throw new Error('invalid bounds'); }
      const state = new util.TextDecoder('utf-8', { fatal: true }).decodeToString(plain);
      JSON.parse(state);
      return state;
    } catch (_) { throw new Error('书源登录状态已失效，请重新登录'); }
  }

  async read(key: string): Promise<string | undefined> {
    this.validateKey(key); await this.queue;
    if (this.cache.has(key)) { return this.cache.get(key); }
    if (!this.prefs) { throw new Error('书源登录服务未就绪'); }
    const raw = await this.prefs.get(key, '');
    if (raw === '') { return undefined; }
    if (typeof raw !== 'string') { throw new Error('书源登录状态已失效，请重新登录'); }
    const state = await this.decrypt(key, raw); this.cache.set(key, state); return state;
  }

  remove(key: string): Promise<void> {
    this.validateKey(key);
    const pending = this.queue.then(async () => {
      if (!this.prefs) { throw new Error('书源登录服务未就绪'); }
      const existed = await this.prefs.has(key); const previous = await this.prefs.get(key, '');
      try {
        await this.prefs.delete(key); await this.prefs.flush(); this.cache.delete(key);
      } catch (_) {
        try {
          if (existed) { await this.prefs.put(key, previous); } else { await this.prefs.delete(key); }
          await this.prefs.flush();
        } catch (_) {}
        throw new Error('书源登录状态未能清除，请重试');
      }
    });
    this.queue = pending.catch(() => {}); return pending;
  }

  write(key: string, state: string): Promise<void> {
    this.validateKey(key);
    const bytes = new util.TextEncoder().encodeInto(state);
    if (bytes.byteLength > LegadoSessionStore.maximum) { throw new Error('书源登录数据过大，无法保存'); }
    try { JSON.parse(state); } catch (_) { throw new Error('书源登录数据格式有误'); }
    const pending = this.queue.then(async () => {
      if (!this.prefs) { throw new Error('书源登录服务未就绪'); }
      const encrypted = await this.encrypt(key, bytes);
      const existed = await this.prefs.has(key); const previous = await this.prefs.get(key, '');
      try {
        await this.prefs.put(key, encrypted); await this.prefs.flush(); this.cache.set(key, state);
      } catch (_) {
        try {
          if (existed) { await this.prefs.put(key, previous); } else { await this.prefs.delete(key); }
          await this.prefs.flush();
        } catch (_) { /* Reads stay on the last committed in-memory value. */ }
        throw new Error('书源登录状态保存失败，请检查剩余空间后重试');
      }
    });
    this.queue = pending.catch(() => {}); return pending;
  }
}
