import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { LegadoTransport, LegadoRequest, LegadoCookies, LegadoCrypto } from './LegadoTransport';
import { LegadoSessionStore } from './LegadoSessionStore';

interface HostCall { op: string; args: Object[]; }
interface CompletedCall extends HostCall { value?: Object; error?: string; }
interface RuntimeEnvelope { value?: Object; state?: Record<string, Object>; pending?: HostCall; error?: string; }
interface RuntimeInput {
  key?: string;
  page?: number;
  url?: string;
  book?: Object;
  chapter?: Object;
  androidId?: string;
  userAgent?: string;
  actionTimestamp?: number;
  seed?: number;
  loginInfo?: Record<string, string>;
  actionScript?: string;
  action?: string;
  title?: string;
  type?: string;
  value?: string;
  values?: Record<string, string>;
}
interface RuntimePayload {
  definition: Object;
  action: string;
  input: RuntimeInput;
  state: Record<string, Object>;
  completed: CompletedCall[];
}
interface RuntimeDefinition { bookSourceUrl: string; }
interface SavedRuntimeSession { state: Record<string, Object>; cookies: string; }
interface InterpretedResult { value: string; state: Record<string, Object>; }
type ScheduledTask = () => Promise<void>;
class RuntimeSession {
  state: Record<string, Object> = {};
  cookies: LegadoCookies = new LegadoCookies();
}

/** Serial, source-isolated script execution with foreground priority and same-source realm reuse. */
export class LegadoRuntime {
  static readonly shared: LegadoRuntime = new LegadoRuntime();
  private controller: webview.WebviewController | undefined = undefined;
  private loaded: boolean = false;
  private realmSessionId: string = '';
  private highQueue: ScheduledTask[] = [];
  private lowQueue: ScheduledTask[] = [];
  private draining: boolean = false;
  private sessions: Map<string, RuntimeSession> = new Map();
  private readyWaiters: (() => void)[] = [];
  private active: LegadoTransport | undefined = undefined;
  private epoch: number = 0;
  private context: common.Context | undefined = undefined;
  private storage: LegadoSessionStore = new LegadoSessionStore();
  private storageReady: Promise<void> | undefined = undefined;

  private static isLowPriorityAction(action: string): boolean {
    return action === 'search' || action === 'explore' || action === 'exploreKinds';
  }

  initialize(context: common.Context): void {
    this.context = context; this.storageReady = undefined; this.sessions.clear(); this.realmSessionId = '';
  }

  private schedule<T>(highPriority: boolean, work: () => Promise<T>): Promise<T> {
    return new Promise<T>((resolve: (value: T) => void, reject: (error: Error) => void) => {
      const task: ScheduledTask = async (): Promise<void> => {
        try { resolve(await work()); }
        catch (error) { reject(error as Error); }
      };
      if (highPriority) { this.highQueue.push(task); } else { this.lowQueue.push(task); }
      this.drainQueue();
    });
  }

  private drainQueue(): void {
    if (this.draining) { return; }
    const next = this.highQueue.shift() ?? this.lowQueue.shift();
    if (!next) { return; }
    this.draining = true;
    next().finally(() => { this.draining = false; this.drainQueue(); });
  }

  private async ensureStorage(): Promise<void> {
    if (!this.context) { throw new Error('书源服务未就绪，请稍后重试'); }
    if (!this.storageReady) { this.storageReady = this.storage.initialize(this.context); }
    try { await this.storageReady; } catch (error) {
      this.storageReady = undefined; throw new Error((error as Error).message || '书源登录数据初始化失败，请重试');
    }
  }

  forget(definition: string): Promise<void> {
    return this.schedule<void>(true, async () => {
      const source = JSON.parse(definition) as RuntimeDefinition;
      const sessionId = await LegadoCrypto.digest('SHA256', source.bookSourceUrl.trim());
      await this.ensureStorage();
      await this.storage.remove(sessionId); this.sessions.delete(sessionId);
      if (this.realmSessionId === sessionId) { this.realmSessionId = ''; }
    });
  }

  /** Drops credentials and cookies while keeping source variables and caches. */
  clearLogin(definition: string): Promise<void> {
    return this.schedule<void>(true, async () => {
      await this.ensureStorage();
      const source = JSON.parse(definition) as RuntimeDefinition;
      const sessionId = await LegadoCrypto.digest('SHA256', source.bookSourceUrl.trim());
      if (this.realmSessionId === sessionId) { this.realmSessionId = ''; }
      let session = this.sessions.get(sessionId);
      if (!session) {
        let saved: string | undefined = undefined;
        try { saved = await this.storage.read(sessionId); }
        catch (_) { await this.storage.remove(sessionId); return; }
        if (!saved) { return; }
        const record = JSON.parse(saved) as SavedRuntimeSession;
        session = new RuntimeSession();
        session.state = record.state; session.cookies.restore(record.cookies);
      }
      const state: Record<string, Object> = {};
      for (const key of Object.keys(session.state)) {
        if (key !== 'loginInfo' && key !== 'loginHeader' && key !== 'cookies') { state[key] = session.state[key]; }
      }
      const cookies = new LegadoCookies();
      await this.storage.write(sessionId, JSON.stringify({ state: state, cookies: cookies.serialize() }));
      session.state = state; session.cookies = cookies;
      if (this.sessions.size >= 64 && !this.sessions.has(sessionId)) {
        this.sessions.delete(this.sessions.keys().next().value as string);
      }
      this.sessions.set(sessionId, session);
    });
  }

  attach(controller: webview.WebviewController): void {
    this.controller = controller; this.loaded = false; this.realmSessionId = '';
  }
  ready(): void {
    this.loaded = true;
    const waiters = this.readyWaiters.splice(0); waiters.forEach((resolve: () => void) => resolve());
  }
  detach(): void {
    this.controller = undefined; this.loaded = false; this.realmSessionId = ''; this.epoch++; this.active?.cancel();
    const waiters = this.readyWaiters.splice(0); waiters.forEach((resolve: () => void) => resolve());
  }

  private async waitReady(check: () => void): Promise<void> {
    if (this.loaded && this.controller) { return; }
    let complete: () => void = () => {};
    let timeout = 0;
    try {
      await Promise.race([
        new Promise<void>((resolve: () => void) => { complete = resolve; this.readyWaiters.push(resolve); }),
        new Promise<void>((_resolve: () => void, reject: (error: Error) => void) => {
          timeout = setTimeout(() => reject(new Error('书源服务准备超时，请返回重试')), 12000);
        })
      ]);
      check();
      if (!this.controller || !this.loaded) { throw new Error('书源服务暂不可用，请重试'); }
    } finally { clearTimeout(timeout); this.readyWaiters = this.readyWaiters.filter((waiter: () => void) => waiter !== complete); }
  }

  execute(definition: string, action: string, input: string, check: () => void): Promise<string> {
    let resolveResult: (value: string) => void = () => {};
    let rejectResult: (error: Error) => void = () => {};
    const result = new Promise<string>((resolve: (value: string) => void, reject: (error: Error) => void) => {
      resolveResult = resolve; rejectResult = reject;
    });
    let settled = false;
    const watcher = setInterval(() => {
      try { check(); }
      catch (error) {
        if (!settled) { settled = true; clearInterval(watcher); rejectResult(new Error((error as Error).message || '操作已取消')); }
      }
    }, 100);
    const highPriority = !LegadoRuntime.isLowPriorityAction(action);
    void this.schedule<void>(highPriority, async () => {
      if (settled) { return; }
      clearInterval(watcher);
      try {
        check(); const value = await this.run(definition, action, input, check);
        if (!settled) { settled = true; resolveResult(value); }
      } catch (error) {
        if (!settled) { settled = true; rejectResult(new Error((error as Error).message || '书源加载失败，请重试')); }
      } finally { clearInterval(watcher); }
    }).catch(() => {});
    return result;
  }

  private async ensureRealm(sessionId: string, check: () => void): Promise<void> {
    await this.waitReady(check);
    if (!this.loaded || this.realmSessionId !== sessionId) {
      // Switching sources or recovering from Cold/Error state reloads a clean JS realm.
      this.loaded = false; this.realmSessionId = '';
      this.controller?.loadUrl($rawfile('legado-runtime.html'));
      await this.waitReady(check);
      this.realmSessionId = sessionId;
    }
  }

  private async loadOrCreateSession(sessionId: string, action: string): Promise<RuntimeSession> {
    await this.ensureStorage();
    let session = this.sessions.get(sessionId);
    if (session) { return session; }
    session = new RuntimeSession();
    let saved: string | undefined = undefined;
    try { saved = await this.storage.read(sessionId); }
    catch (error) {
      if (action !== 'loginFields' && action !== 'login') { throw new Error((error as Error).message); }
      await this.storage.remove(sessionId);
    }
    if (saved) {
      const record = JSON.parse(saved) as SavedRuntimeSession;
      session.state = record.state; session.cookies.restore(record.cookies);
    }
    if (!session.state.androidId) {
      session.state.androidId = this.storage.deviceId || util.generateRandomUUID().replace(/-/g, '').slice(0, 16);
    }
    if (this.sessions.size >= 64) { this.sessions.delete(this.sessions.keys().next().value as string); }
    this.sessions.set(sessionId, session);
    return session;
  }

  private async run(definition: string, action: string, input: string, check: () => void): Promise<string> {
    if (definition.length > 2 * 1024 * 1024) { throw new Error('该书源内容过大，暂不支持'); }
    const parsedDefinition = JSON.parse(definition) as RuntimeDefinition;
    const sessionId = await LegadoCrypto.digest('SHA256', parsedDefinition.bookSourceUrl.trim());
    await this.ensureRealm(sessionId, check);
    const session = await this.loadOrCreateSession(sessionId, action);
    const workingCookies = new LegadoCookies(); workingCookies.restore(session.cookies.serialize());
    const transport = new LegadoTransport(workingCookies); this.active = transport;
    const epoch = this.epoch;
    const executionInput = JSON.parse(input) as RuntimeInput;
    executionInput.androidId = String(session.state.androidId);
    executionInput.userAgent = this.controller?.getUserAgent() || 'OrigoX HarmonyOS';
    executionInput.actionTimestamp = Date.now();
    executionInput.seed = executionInput.actionTimestamp;
    const payload: RuntimePayload = { definition: parsedDefinition as Object, action, input: executionInput,
      state: session.state, completed: [] };
    let timeout = 0;
    let cancellation = 0;
    const checked = (): void => {
      check();
      if (epoch !== this.epoch) { throw new Error('书源状态已重置，请重试'); }
    };
    try {
      const interpreted = await Promise.race([
        this.interpret(payload, transport, session, checked),
        new Promise<InterpretedResult>((_resolve: (value: InterpretedResult) => void, reject: (error: Error) => void) => {
          timeout = setTimeout(() => {
            this.epoch++; transport.cancel(); this.loaded = false; this.realmSessionId = '';
            this.controller?.loadUrl($rawfile('legado-runtime.html'));
            reject(new Error('书源响应超时，已停止加载，请重试或更换书源'));
          }, 120000);
          cancellation = setInterval(() => {
            try { checked(); }
            catch (error) {
              this.epoch++; transport.cancel(); this.loaded = false; this.realmSessionId = '';
              this.controller?.loadUrl($rawfile('legado-runtime.html'));
              reject(new Error((error as Error).message || '操作已取消'));
            }
          }, 100);
        })
      ]);
      clearTimeout(timeout); clearInterval(cancellation); checked();
      return await this.commitSession(sessionId, session, workingCookies, interpreted, checked);
    } catch (error) {
      this.realmSessionId = '';
      throw error as Error;
    } finally { clearTimeout(timeout); clearInterval(cancellation); transport.cancel(); this.active = undefined; }
  }

  private async commitSession(sessionId: string, session: RuntimeSession, workingCookies: LegadoCookies, interpreted: InterpretedResult, checked: () => void): Promise<string> {
    const previous: SavedRuntimeSession = { state: session.state, cookies: session.cookies.serialize() };
    const saved: SavedRuntimeSession = { state: interpreted.state, cookies: workingCookies.serialize() };
    await this.storage.write(sessionId, JSON.stringify(saved));
    try { checked(); }
    catch (error) {
      await this.storage.write(sessionId, JSON.stringify(previous));
      throw new Error((error as Error).message || '操作已取消');
    }
    session.state = interpreted.state; session.cookies.restore(saved.cookies);
    return interpreted.value;
  }

  private async interpret(payload: RuntimePayload, transport: LegadoTransport, session: RuntimeSession,
    check: () => void): Promise<InterpretedResult> {
    let responseBytes = 0;
    for (let round = 0; round < 512; round++) {
      check();
      if (!this.controller) { throw new Error('书源服务暂不可用，请重试'); }
      const serialized = JSON.stringify(payload);
      const raw = await this.controller.runJavaScript(`globalThis.LegadoRuntime.run(${serialized})`);
      check();
      if (!raw || raw.length > 16 * 1024 * 1024) { throw new Error('书源返回数据异常或过大，请稍后重试'); }
      const decoded = JSON.parse(raw) as Object | string;
      const envelope = (typeof decoded === 'string' ? JSON.parse(decoded) : decoded) as RuntimeEnvelope;
      if (envelope.pending) {
        const call = envelope.pending;
        const completed: CompletedCall = { op: call.op, args: call.args };
        try { completed.value = await this.host(call, transport); }
        catch (error) { completed.error = (error as Error).message || '书源请求失败'; }
        check();
        responseBytes += JSON.stringify(completed).length;
        if (responseBytes > 32 * 1024 * 1024) { throw new Error('书源返回数据过多，已停止加载'); }
        payload.completed.push(completed); continue;
      }
      if (envelope.error) { throw new Error(envelope.error); }
      if (envelope.value === undefined) { throw new Error('书源未返回有效内容'); }
      check();
      return { value: JSON.stringify(envelope.value), state: envelope.state || session.state };
    }
    throw new Error('书源请求次数过多，已停止加载');
  }

  private async host(call: HostCall, transport: LegadoTransport): Promise<Object> {
    if (call.op === 'request') { return await transport.request(call.args[0] as LegadoRequest); }
    if (call.op === 'crypto') { return await LegadoCrypto.run(call.args); }
    if (call.op === 'digest') { return await LegadoCrypto.digest(String(call.args[0]), call.args[1],
      String(call.args[2] || 'utf8'), String(call.args[3] || 'hex')); }
    if (call.op === 'hmac') { return await LegadoCrypto.hmac(String(call.args[0]), call.args[1], call.args[2],
      String(call.args[3] || 'hex')); }
    if (call.op === 'cookieGet') { return transport.cookies.get(String(call.args[0])); }
    if (call.op === 'cookieSet') { transport.cookies.set(String(call.args[0]), String(call.args[1])); return true; }
    if (call.op === 'cookieRemove') { transport.cookies.remove(String(call.args[0])); return true; }
    throw new Error('暂不支持该书源的部分功能');
  }
}
