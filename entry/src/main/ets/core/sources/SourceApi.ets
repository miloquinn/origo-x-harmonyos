import { http } from '@kit.NetworkKit';
import { BookSource, SourceManifestData, SourceBookData, SourceBook, SourceSelection, SourcePageData,
  SourcePage, SourceChapter, SourceCatalogData, SourceContent, SourceExploreKind, SourceExploreKindsData,
  SourceExploreControl, SourceExploreActionResult, SourceExploreRequest,
  httpUrl, manifestUrl, sourceId, wireId } from './SourceModels';
import { SourceLoginControl, SourceLoginForm, parseLoginControls, loginInitialValues } from './SourceLoginRules';
import { LegadoRuntime } from './LegadoRuntime';
import { LegadoExploreControlData, LegadoExploreKindData, LegadoExploreRequestData,
  parseExploreCatalog, parseExploreRequests, parseSourceMessages, sanitizeExploreValues } from './SourceExploreRules';

interface LegadoBookData {
  bookUrl: string;
  name: string;
  author?: string;
  intro?: string;
  coverUrl?: string;
  tocUrl?: string;
  variables?: Object;
  type?: number;
}
interface LegadoChapterData {
  url: string;
  title: string;
  index: number;
  isVolume?: boolean;
  isVip?: boolean;
  isPay?: boolean;
}
interface LegadoSearchData extends LegadoListMessages { books: LegadoBookData[]; hasMore: boolean; }
interface LegadoCatalogData { chapters: LegadoChapterData[]; book?: LegadoBookData; }
interface LegadoSearchInput { key: string; page: number; }
interface LegadoBookInput { book: LegadoBookData; }
interface LegadoContentInput { book: LegadoBookData; chapter: LegadoChapterData; }
interface LegadoLoginInput { loginInfo: Record<string, string>; actionScript: string; }
interface LegadoLoginFieldsInput {}
interface LegadoLoginFieldsData { controls?: Object; values?: Object; }
interface LegadoLoginData { messages?: string[]; hasLoginHeader?: boolean; result?: Object; openUrl?: string; openTitle?: string; }
interface LegadoExploreInput { url: string; page: number; }
interface LegadoExploreKindsInput {}
interface LegadoExploreActionInput { action: string; title: string; type: string; value: string;
  values: Record<string, string>; }
interface LegadoListMessages { messages?: Object; }
interface LegadoExploreData extends LegadoListMessages { books?: LegadoBookData[]; hasMore?: boolean; }
interface LegadoExploreKindsResponse extends LegadoListMessages {
  kinds?: LegadoExploreKindData[];
  controls?: LegadoExploreControlData[];
}
interface LegadoExploreActionResponse extends LegadoExploreKindsResponse {
  requests?: LegadoExploreRequestData[];
}

export interface SourceLoginResult { messages: string[]; hasLoginHeader: boolean; result: string; openUrl?: string; openTitle?: string; }

export interface SourceImportDocument { text: string; location: string; }

/** Public source transport is independent of the account service and never sends account credentials. */
class SourceRequestError extends Error {}

export class SourceApi {
  private requests: Set<http.HttpRequest> = new Set();
  private loginForms: Map<string, SourceLoginForm> = new Map();
  private cancelled: boolean = false;
  cancel(): void { this.cancelled = true; this.requests.forEach((request: http.HttpRequest) => request.destroy()); this.requests.clear(); }
  check(): void { if (this.cancelled) { throw new Error('操作已取消'); } }

  async cover(location: string): Promise<ArrayBuffer> {
    this.check();
    const request = http.createHttp(); this.requests.add(request);
    try {
      const response = await request.request(location, { method: http.RequestMethod.GET,
        header: { 'Accept': 'image/*' }, expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000, readTimeout: 15000, maxLimit: 4 * 1024 * 1024, maxRedirects: 5, usingCache: false });
      this.check();
      if (response.responseCode < 200 || response.responseCode >= 300 || !(response.result instanceof ArrayBuffer) ||
        response.result.byteLength === 0 || response.result.byteLength > 4 * 1024 * 1024) { throw new Error('封面暂时无法下载'); }
      return response.result;
    } finally { if (this.requests.delete(request)) { request.destroy(); } }
  }

  private async getText(location: string, maximum: number = 2 * 1024 * 1024): Promise<string> {
    this.check();
    const request = http.createHttp(); this.requests.add(request);
    try {
      const response = await request.request(location, { method: http.RequestMethod.GET,
        header: { 'Accept': 'application/json', 'X-Open-Reading-Protocol': '1.5' },
        expectDataType: http.HttpDataType.STRING, connectTimeout: 15000, readTimeout: 20000,
        maxLimit: maximum, maxRedirects: 5, usingCache: false });
      this.check();
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new SourceRequestError(response.responseCode === 404 ? '书源中已没有这本书或章节，请刷新后重试' :
          response.responseCode === 429 ? '书源请求较多，请稍后重试' : '书源暂时不可用，请稍后重试');
      }
      if (typeof response.result !== 'string' || response.result.length > maximum) { throw new SourceRequestError('书源响应超过支持的大小'); }
      return response.result;
    } catch (error) {
      this.check();
      if (error instanceof SourceRequestError) { throw error; }
      throw new Error('无法连接书源，请检查网络后重试');
    } finally { if (this.requests.delete(request)) { request.destroy(); } }
  }

  async fetchSourceList(input: string): Promise<SourceImportDocument> {
    const value = input.trim();
    const direct = httpUrl(/^[a-z]+:\/\//i.test(value) ? value : `https://${value}`);
    const suffix = direct.replace(/^https?:\/\/[^/]+/i, '');
    const location = suffix !== '' && suffix !== '/' ? direct : manifestUrl(direct);
    return { text: await this.getText(location, 64 * 1024 * 1024), location: location };
  }

  async get<T>(location: string): Promise<T> {
    const text = await this.getText(location);
    try { return JSON.parse(text) as T; }
    catch (_) { throw new SourceRequestError('书源没有返回可读取的数据'); }
  }

  private parseMetadata<T>(value: string, message: string): T {
    try { return JSON.parse(value) as T; } catch (_) { throw new Error(message); }
  }
  private legadoBook(data: LegadoBookData): SourceBook {
    if (!data || typeof data.bookUrl !== 'string' || !data.bookUrl || typeof data.name !== 'string' || !data.name.trim()) {
      throw new Error('书源返回的书籍信息有误');
    }
    return new SourceBook({ id: sourceId(data.bookUrl), title: data.name, author: data.author,
      description: data.intro, coverUrl: data.coverUrl, metadata: JSON.stringify(data) });
  }
  private async run<T>(source: BookSource, action: string, input: Object): Promise<T> {
    this.check();
    const result = await LegadoRuntime.shared.execute(source.definition, action, JSON.stringify(input), () => this.check());
    this.check();
    try { return JSON.parse(result) as T; }
    catch (_) { throw new Error('书源返回的数据无法识别'); }
  }

  /** Evaluates loginUi in the sandbox so dynamic aggregate forms expose every action. */
  async loginFields(source: BookSource): Promise<SourceLoginForm> {
    if (source.kind !== 'legado') { throw new Error('该书源暂不支持登录'); }
    const input: LegadoLoginFieldsInput = {};
    const data = await this.run<LegadoLoginFieldsData>(source, 'loginFields', input);
    if (!data || typeof data !== 'object') { throw new Error('书源返回的登录信息有误'); }
    const controls = parseLoginControls(data.controls);
    const form = new SourceLoginForm(controls, loginInitialValues(controls, data.values));
    if (this.loginForms.size >= 16 && !this.loginForms.has(source.key)) {
      this.loginForms.delete(this.loginForms.keys().next().value as string);
    }
    this.loginForms.set(source.key, form);
    return form;
  }

  async clearLogin(source: BookSource): Promise<void> {
    if (source.kind !== 'legado') { throw new Error('该书源暂不支持登录'); }
    await LegadoRuntime.shared.clearLogin(source.definition);
    this.loginForms.delete(source.key);
  }

  private async loginForm(source: BookSource): Promise<SourceLoginForm> {
    const cached = this.loginForms.get(source.key);
    if (cached) { return cached; }
    if (source.loginControls.length > 0) {
      const form = new SourceLoginForm(source.loginControls,
        loginInitialValues(source.loginControls, undefined));
      this.loginForms.set(source.key, form);
      return form;
    }
    return await this.loginFields(source);
  }

  async login(source: BookSource, loginInfo: Record<string, string>, actionScript: string): Promise<SourceLoginResult> {
    if (source.kind !== 'legado') { throw new Error('该书源暂不支持登录'); }
    const form = await this.loginForm(source);
    const button = form.controls.find((control: SourceLoginControl) =>
      control.type === 'button' && !control.isHeading && control.action === actionScript);
    if (actionScript && !button) { throw new Error('这个登录操作已失效，请重新打开页面'); }
    const values: Record<string, string> = {};
    const passwords: string[] = [];
    for (const control of form.controls) {
      if (control.type === 'button') { continue; }
      const value = typeof loginInfo[control.name] === 'string' ? loginInfo[control.name] : '';
      if (Array.from(value).length > 2000) { throw new Error(`${control.name}内容过长`); }
      values[control.name] = value;
      if (control.type === 'password' && value) { passwords.push(value); }
    }
    passwords.sort((a: string, b: string) => b.length - a.length);
    const clean = (value: string): string => {
      let text = value;
      for (const password of passwords) { text = text.split(password).join('••••'); }
      return text.slice(0, 4000);
    };
    const input: LegadoLoginInput = { loginInfo: values, actionScript: button ? button.action : '' };
    let data: LegadoLoginData;
    try { data = await this.run<LegadoLoginData>(source, 'login', input); }
    catch (error) { throw new Error(clean((error as Error).message || '书源登录操作失败')); }
    if (!data || (data.messages !== undefined && (!Array.isArray(data.messages) || data.messages.length > 20)) ||
      (data.hasLoginHeader !== undefined && typeof data.hasLoginHeader !== 'boolean')) {
      throw new Error('书源返回的登录结果有误');
    }
    const messages: string[] = [];
    for (const message of data.messages ?? []) {
      if (typeof message !== 'string') { throw new Error('书源返回的登录提示有误'); }
      messages.push(clean(message));
    }
    let result = '';
    if (data.result !== undefined) {
      try { result = clean(typeof data.result === 'string' ? data.result : JSON.stringify(data.result)); }
      catch (_) { throw new Error('书源返回的登录结果有误'); }
    }
    const openUrl = typeof data.openUrl === 'string' && /^https?:\/\//i.test(data.openUrl) ? data.openUrl : '';
    const openTitle = typeof data.openTitle === 'string' ? data.openTitle.slice(0, 120) : '';
    return { messages, hasLoginHeader: data.hasLoginHeader === true, result, openUrl, openTitle };
  }

  async search(source: BookSource, query: string, page: number = 1): Promise<SourcePage> {
    if (!query.trim() || Array.from(query.trim()).length > 200) { throw new Error('搜索词需为 1 至 200 字'); }
    if (source.kind === 'legado') {
      const input: LegadoSearchInput = { key: query.trim(), page };
      const data = await this.run<LegadoSearchData>(source, 'search', input);
      if (!data || !Array.isArray(data.books) || data.books.length > 1000 || typeof data.hasMore !== 'boolean') {
        throw new Error('书源返回的搜索结果有误');
      }
      return new SourcePage(data.books.map((book: LegadoBookData) => new SourceSelection(source, this.legadoBook(book))),
        data.hasMore, parseSourceMessages(data.messages));
    }
    const data = await this.get<SourcePageData>(`${source.apiBaseUrl}v1/search?q=${encodeURIComponent(query.trim())}&page=${page}&pageSize=20`);
    if (!data || !Array.isArray(data.items) || data.items.length > 100 || typeof data.hasMore !== 'boolean' ||
      (data.page !== undefined && data.page !== page)) { throw new Error('书源返回的搜索结果有误'); }
    return new SourcePage(data.items.map((item: SourceBookData) => new SourceSelection(source, new SourceBook(item, source.apiBaseUrl))), data.hasMore);
  }
  async exploreKinds(source: BookSource): Promise<SourceExploreKindsData> {
    if (source.kind !== 'legado') { throw new Error('该书源不支持发现功能'); }
    const kindsInput: LegadoExploreKindsInput = {};
    const data = await this.run<LegadoExploreKindsResponse>(source, 'exploreKinds', kindsInput);
    if (!data) { throw new Error('书源返回的分类有误'); }
    const catalog = parseExploreCatalog(data.kinds, data.controls);
    return { kinds: catalog.kinds, controls: catalog.controls, messages: parseSourceMessages(data.messages) };
  }

  /** Runs one declared discovery action and returns the rebuilt catalog and UI requests. */
  async exploreAction(source: BookSource, control: SourceExploreControl, value: string,
    values: Record<string, string>): Promise<SourceExploreActionResult> {
    if (source.kind !== 'legado') { throw new Error('该书源不支持发现功能'); }
    if (!control.canExecute) { throw new Error('该选项暂不支持操作'); }
    const input: LegadoExploreActionInput = { action: control.action.slice(0, 64 * 1024), title: control.title,
      type: control.type, value: value.slice(0, 4096), values: sanitizeExploreValues(values) };
    const data = await this.run<LegadoExploreActionResponse>(source, 'exploreAction', input);
    if (!data) { throw new Error('书源返回的选项结果有误'); }
    const catalog = parseExploreCatalog(data.kinds, data.controls);
    return { kinds: catalog.kinds, controls: catalog.controls, messages: parseSourceMessages(data.messages),
      requests: parseExploreRequests(data.requests) };
  }

  async explore(source: BookSource, kind: SourceExploreKind, page: number = 1): Promise<SourcePage> {
    if (source.kind !== 'legado') { throw new Error('该书源不支持发现功能'); }
    if (!Number.isSafeInteger(page) || page < 1 || page > 10000) { throw new Error('页码超出支持范围'); }
    const input: LegadoExploreInput = { url: kind.url, page };
    const data = await this.run<LegadoExploreData>(source, 'explore', input);
    if (!data || !Array.isArray(data.books) || data.books.length > 1000 || typeof data.hasMore !== 'boolean') {
      throw new Error('书源返回的发现结果有误');
    }
    return new SourcePage(data.books.map((book: LegadoBookData) => new SourceSelection(source, this.legadoBook(book))),
      data.hasMore, parseSourceMessages(data.messages));
  }

  async detail(selection: SourceSelection): Promise<SourceBook> {
    if (selection.source.kind === 'legado') {
      const raw = this.parseMetadata<LegadoBookData>(selection.book.metadata, '书籍信息不完整，请返回重试');
      const input: LegadoBookInput = { book: raw };
      const detail = await this.run<LegadoBookData>(selection.source, 'detail', input);
      return this.legadoBook(detail);
    }
    const book = new SourceBook(await this.get<SourceBookData>(`${selection.source.apiBaseUrl}v1/books/${wireId(selection.book.id)}`), selection.source.apiBaseUrl);
    if (book.id !== selection.book.id) { throw new Error('书源返回了其他书籍的详情'); }
    return book;
  }
  async catalog(selection: SourceSelection): Promise<SourceChapter[]> {
    if (selection.source.kind === 'legado') {
      const book = this.parseMetadata<LegadoBookData>(selection.book.metadata, '书籍信息不完整，请返回重试');
      const input: LegadoBookInput = { book };
      const data = await this.run<LegadoCatalogData>(selection.source, 'catalog', input);
      if (!data || !Array.isArray(data.chapters) || data.chapters.length > 30000) { throw new Error('书源返回的目录有误'); }
      const catalogBook = data.book ?? book;
      const bookMetadata = JSON.stringify(catalogBook);
      const chapters: SourceChapter[] = [];
      const ids = new Set<string>();
      for (let index = 0; index < data.chapters.length; index++) {
        const chapter = data.chapters[index];
        if (!chapter || typeof chapter.url !== 'string' || typeof chapter.title !== 'string' || !chapter.title.trim()) {
          throw new Error('章节目录存在异常内容');
        }
        if (chapter.isVolume) { continue; }
        const id = sourceId(chapter.url);
        if (ids.has(id)) { throw new Error('章节目录存在重复章节'); }
        ids.add(id);
        chapters.push({ id, title: chapter.title.trim().slice(0, 200),
          order: Number.isSafeInteger(chapter.index) ? chapter.index : index,
          isVolume: false, isVip: chapter.isVip === true, isPay: chapter.isPay === true,
          metadata: JSON.stringify(chapter), bookMetadata });
      }
      if (chapters.length === 0) { throw new Error('这本书还没有可阅读的章节'); }
      return chapters.sort((a: SourceChapter, b: SourceChapter) => a.order - b.order);
    }
    const chapters: SourceChapter[] = [];
    const ids = new Set<string>();
    for (let page = 1; page <= 1000; page++) {
      const data = await this.get<SourceCatalogData>(`${selection.source.apiBaseUrl}v1/books/${wireId(selection.book.id)}/chapters?page=${page}&pageSize=${selection.source.catalogPageSize}`);
      if (!data || !Array.isArray(data.items) || typeof data.hasMore !== 'boolean' ||
        data.items.length > selection.source.catalogPageSize || (data.page !== undefined && data.page !== page)) {
        throw new Error('书源返回的目录有误');
      }
      for (const chapter of data.items) {
        wireId(chapter.id);
        if (ids.has(chapter.id) || typeof chapter.title !== 'string' || !chapter.title.trim() || chapter.title.length > 200 || !Number.isSafeInteger(chapter.order)) {
          throw new Error('章节目录存在重复或异常内容');
        }
        ids.add(chapter.id); chapters.push(chapter);
      }
      if (chapters.length > 30000 || (page === 1000 && data.hasMore)) { throw new Error('章节数量过多，暂不支持完整加载'); }
      if (!data.hasMore) { break; }
      if (data.items.length === 0) { throw new Error('书源目录分页没有返回内容'); }
    }
    if (chapters.length === 0) { throw new Error('这本书还没有可阅读的章节'); }
    return chapters.sort((a: SourceChapter, b: SourceChapter) => a.order - b.order);
  }
  async content(selection: SourceSelection, chapter: SourceChapter): Promise<string> {
    if (selection.source.kind === 'legado') {
      const rawChapter = this.parseMetadata<LegadoChapterData>(chapter.metadata ?? '', '章节信息不完整，请刷新目录重试');
      const rawBook = this.parseMetadata<LegadoBookData>(chapter.bookMetadata || selection.book.metadata,
        '书籍信息不完整，请返回重试');
      const context: LegadoContentInput = { book: rawBook, chapter: rawChapter };
      const content = await this.run<string>(selection.source, 'content', context);
      if (typeof content !== 'string' || !content.trim() || content.includes('\u0000')) { throw new Error('章节正文为空或无法读取'); }
      const readable = content.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
      const trimmed = readable.trim();
      if (trimmed.length >= 1024 && /^[A-Za-z0-9+/=_-]+$/.test(trimmed)) {
        throw new Error('章节内容暂时无法读取，请尝试登录书源或更换其他书源');
      }
      // Sources surface server rejections (device bans, paywalls) as tiny text
      // bodies; rendering those as a chapter hides the real failure.
      if (trimmed.length <= 150 &&
        /封禁|伪造.{0,6}设备|管理员处理|请先登录|登录后阅读|开通会员|购买本章|余额不足|账号异常/.test(trimmed)) {
        throw new Error('暂时无法读取正文，请检查书源登录状态或稍后重试');
      }
      return readable;
    }
    const data = await this.get<SourceContent>(`${selection.source.apiBaseUrl}v1/books/${wireId(selection.book.id)}/chapters/${wireId(chapter.id)}`);
    if (!data || data.bookId !== selection.book.id || data.chapterId !== chapter.id) { throw new Error('书源返回了其他章节的正文'); }
    if (data.contentType !== 'text/plain') { throw new Error('暂仅支持纯文本内容，该章节无法阅读'); }
    if (typeof data.content !== 'string' || !data.content.trim() || data.content.includes('\u0000')) { throw new Error('章节正文为空或无法读取'); }
    return data.content.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  }
}
