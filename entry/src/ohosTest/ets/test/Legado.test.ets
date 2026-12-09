import { describe, it, expect, beforeAll, afterAll } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { SourceApi } from '../../../main/ets/core/sources/SourceApi';
import { SourceDownload } from '../../../main/ets/core/sources/SourceDownload';
import { BookSource, SourceSelection, SourceChapter } from '../../../main/ets/core/sources/SourceModels';
import { SourceImporter } from '../../../main/ets/core/sources/SourceImporter';
import { SourceStore } from '../../../main/ets/core/sources/SourceStore';
import { TestSourceRepository } from './TestSourceRepository';
import { LegalStore } from '../../../main/ets/core/legal/LegalStore';
import { LibraryStore } from '../../../main/ets/core/library/LibraryStore';
import { TextSearch } from '../../../main/ets/core/library/TextSearch';
import { LegadoRuntime } from '../../../main/ets/core/sources/LegadoRuntime';
import { LegadoCrypto } from '../../../main/ets/core/sources/LegadoTransport';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppearanceTestContext } from './Appearance.test';
import { TextDocument } from '../../../main/ets/core/library/TextDocument';
import { LocalFiles } from '../../../main/ets/core/files/LocalFiles';
import { util } from '@kit.ArkTS';

interface SyntheticRules {
  bookList?: string;
  name?: string;
  author?: string;
  bookUrl?: string;
  init?: string;
  intro?: string;
  tocUrl?: string;
  chapterList?: string;
  chapterName?: string;
  chapterUrl?: string;
  content?: string;
}
interface SyntheticLoginControl { name: string; type: string; action?: string; }
interface SyntheticDefinition {
  bookSourceName: string;
  bookSourceUrl: string;
  enabled: boolean;
  enabledCookieJar: boolean;
  jsLib: string;
  header: string;
  searchUrl: string;
  exploreUrl?: string;
  loginUrl?: string;
  loginUi?: SyntheticLoginControl[];
  ruleSearch: SyntheticRules;
  ruleExplore?: SyntheticRules;
  ruleBookInfo: SyntheticRules;
  ruleToc: SyntheticRules;
  ruleContent: SyntheticRules;
}
interface LiveBookMetadata { lastChapter?: string; type?: number; }
interface HtmlBookMetadata { bookUrl: string; }
interface SourceIdentity { bookSourceUrl: string; }
interface SessionDiagnosticDefinition { bookSourceUrl: string; jsLib: string; loginUrl: string; }
interface SessionPresence { hasLoginHeader: boolean; }
interface EncryptedSessionTransfer { key: string; encrypted: string; }
interface EncryptedSessionEnvelope { version: number; iv: string; ciphertext: string; }

async function readEncryptedSessionTransfer(path: string): Promise<EncryptedSessionTransfer> {
  if (!path.startsWith('/') || path.length > 4096) { throw new Error('加密会话测试文件路径无效'); }
  // LocalFiles uses only native read-only fs I/O, bounds the allocation and
  // handles short reads; its finally block always closes the file descriptor.
  const bytes = await LocalFiles.read(path, 512 * 1024);
  try {
    const transfer = JSON.parse(LocalFiles.decode(bytes)) as EncryptedSessionTransfer;
    if (!transfer || Array.isArray(transfer) || Object.keys(transfer).sort().join(',') !== 'encrypted,key' ||
      typeof transfer.key !== 'string' || !/^[a-f0-9]{64}$/i.test(transfer.key) ||
      typeof transfer.encrypted !== 'string' || transfer.encrypted.length === 0 || transfer.encrypted.length > 512 * 1024) {
      throw new Error('invalid transfer');
    }
    const envelope = JSON.parse(transfer.encrypted) as EncryptedSessionEnvelope;
    if (!envelope || Array.isArray(envelope) || Object.keys(envelope).sort().join(',') !== 'ciphertext,iv,version' ||
      envelope.version !== 1 || typeof envelope.iv !== 'string' || typeof envelope.ciphertext !== 'string' ||
      !/^[A-Za-z0-9+/]+={0,2}$/.test(envelope.iv) || !/^[A-Za-z0-9+/]+={0,2}$/.test(envelope.ciphertext)) {
      throw new Error('invalid envelope');
    }
    const base64 = new util.Base64Helper();
    const iv = base64.decodeSync(envelope.iv);
    const ciphertext = base64.decodeSync(envelope.ciphertext);
    if (iv.byteLength !== 12 || ciphertext.byteLength <= 16 || ciphertext.byteLength > 256 * 1024 + 16) {
      throw new Error('invalid encrypted bounds');
    }
    return { key: transfer.key.toLowerCase(), encrypted: transfer.encrypted };
  } catch (_) { throw new Error('加密会话测试文件格式或大小无效'); }
}

function sourcePreference(selection: SourceSelection): number {
  try {
    const data = JSON.parse(selection.book.metadata) as LiveBookMetadata;
    const origin = data.lastChapter ?? '';
    if (/番茄小说/.test(origin)) { return 0; }
    if (/笔趣|顶点|八一|七猫|小说|阅读/.test(origin) && !/听书|畅听|漫画|视频|短剧/.test(origin)) { return 1; }
  } catch (_) {}
  return 2;
}

function hanCount(value: string): number {
  return (value.match(/[\u3400-\u9FFF]/g) ?? []).length;
}

function proseParagraph(value: string): boolean {
  return value.length >= 50 && hanCount(value) >= 30 && hanCount(value) / value.length >= 0.5;
}

function snapshotHeading(chapter: SourceChapter, index: number): string {
  const title = chapter.title.replace(/[\r\n]/g, ' ').trim().slice(0, 55).replace(/[\uD800-\uDBFF]$/, '');
  return TextDocument.isHeading(title) ? title : `第${index + 1}章 ${title}`;
}

function argument(name: string, fallback: string = ''): string {
  const values = abilityDelegatorRegistry.getArguments().parameters;
  return String(values[`-s ${name}`] ?? values[name] ?? fallback);
}

async function importTestSource(context: common.Context, input: string, address: boolean = false): Promise<BookSource[]> {
  const store = new SourceStore(new TestSourceRepository());
  await store.initialize(context);
  const importer = new SourceImporter(store);
  const outcome = address ? await importer.importAddress(input) : await importer.importText(input);
  expect(outcome.rejected).assertEqual(0);
  const sources: BookSource[] = [];
  for (const summary of store.sources) { sources.push(await store.source(summary.key)); }
  return sources;
}

function fixtureIdentity(base: string): string {
  return `${base}/native-test-${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

// Scripts are synthetic fixtures. The original live source stays on the host,
// supplied through source_url; no source credentials or source scripts are bundled.
function genericDefinition(base: string): string {
  const library = `function host(){return ${JSON.stringify(base)};}
function typed(kind,value){return 'data:'+kind+';base64,'+java.base64Encode(JSON.stringify(value))+',{"type":"generic-native"}';}
function config(){var raw=source.getVariable();return raw?JSON.parse(raw):{};}`;
  const search: SyntheticRules = {
    bookList: '$.data', name: '$.title', author: '$.author',
    bookUrl: '@js:typed("details", {id:result.id})'
  };
  const detail: SyntheticRules = {
    init: '<js>if(config().nativeBridge!=="ready")throw new Error("encrypted source state was not restored");if(source.getLoginHeader()!=="fixture-session")throw new Error("encrypted login state was not restored");var value=JSON.parse(java.hexDecodeToString(result));var op={method:"POST",body:value};result=java.ajax(host()+"/legado/details,"+JSON.stringify(op));result;</js>\n$.data',
    name: '$.title', author: '$.author', intro: '$.intro',
    tocUrl: '@js:typed("catalog", {id:result.id})'
  };
  const toc: SyntheticRules = {
    chapterList: '<js>var value=JSON.parse(java.hexDecodeToString(result));JSON.parse(java.ajax(host()+"/legado/catalog,"+JSON.stringify({method:"POST",body:value}))).data;</js>',
    chapterName: '$.title', chapterUrl: '@js:typed("chapter", {id:result.id})'
  };
  const content: SyntheticRules = {
    content: '<js>var value=JSON.parse(java.hexDecodeToString(result));if(config().nativeBridge!=="ready")throw new Error("source state was lost");var plain="原生 Crypto 正文 "+value.id+"：离线后无需网络。";var cipher=java.createSymmetricCrypto("AES/CBC/PKCS5Padding","0123456789abcdef","fedcba9876543210");var encrypted=cipher.encryptBase64(plain);var restored=cipher.decryptStr(java.base64DecodeToByteArray(encrypted));if(restored!==plain)throw new Error("Crypto round trip failed");restored;</js>'
  };
  const loginUi: SyntheticLoginControl[] = [
    { name: '账号', type: 'text' }, { name: '密码', type: 'password' },
    { name: '测试登录', type: 'button', action: 'login()' }
  ];
  const definition: SyntheticDefinition = {
    bookSourceName: '原生通用规则测试', bookSourceUrl: fixtureIdentity(base), enabled: true, enabledCookieJar: true,
    jsLib: library,
    header: '@js:JSON.stringify({"X-Native-Legado":"fixture","User-Agent":java.getWebViewUA()})',
    loginUi,
    loginUrl: 'function login(){var info=source.getLoginInfoMap();var request={method:"POST",body:{user:info["账号"],password:info["密码"]}};var response=JSON.parse(java.ajax(host()+"/legado/login,"+JSON.stringify(request)));if(!response.session)throw new Error("fixture login failed");source.putLoginHeader(response.session);java.toast(response.message);true;}',
    searchUrl: '<js>source.setVariable(JSON.stringify({nativeBridge:"ready"}));var response;try{response=JSON.parse(java.ajax(host()+"/legado/probe"));}catch(error){response={ok:false};}if(response.ok!==true)throw new Error("caught native network request did not resume");host()+"/legado/search?key={{encodeURIComponent(key)}}&page={{page}}";</js>',
    ruleSearch: search, ruleBookInfo: detail, ruleToc: toc, ruleContent: content
  };
  return JSON.stringify(definition);
}

function htmlDefinition(base: string): string {
  const search: SyntheticRules = {
    bookList: '@xpath://article[contains(@class,"book")]', bookUrl: 'a@href',
    name: '@css:.name@text', author: 'class.author@text'
  };
  const reading: SyntheticRules = {};
  const definition: SyntheticDefinition = {
    bookSourceName: '原生 HTML 规则测试', bookSourceUrl: fixtureIdentity(base), enabled: true, enabledCookieJar: false,
    jsLib: '', header: '{"X-Native-Legado":"fixture"}', searchUrl: `${base}/legado/html-search`,
    ruleSearch: search, ruleBookInfo: reading, ruleToc: reading, ruleContent: reading
  };
  return JSON.stringify(definition);
}

// Synthetic explore fixture: kinds are produced by a script over a fixture
// request, and the list request reuses the shared rule plumbing. The explore
// book keeps the same typed data-URL context contract as search results.
function exploreDefinition(base: string): string {
  const list: SyntheticRules = {
    bookList: '$.data', name: '$.title', author: '$.author',
    bookUrl: '@js:typed("details", {id:result.id})'
  };
  const reading: SyntheticRules = {};
  const library = `function host(){return ${JSON.stringify(base)};}
function typed(kind,value){return 'data:'+kind+';base64,'+java.base64Encode(JSON.stringify(value))+',{"type":"generic-native"}';}`;
  const definition: SyntheticDefinition = {
    bookSourceName: '原生发现规则测试', bookSourceUrl: fixtureIdentity(base), enabled: true, enabledCookieJar: false,
    jsLib: library, header: '{"X-Native-Legado":"fixture"}', searchUrl: `${base}/legado/search`,
    exploreUrl: '<js>var response=JSON.parse(java.ajax(host()+"/legado/kinds"));java.toast(response.notice);' +
      'JSON.stringify(response.categories.map(function(name){return {title:name,url:host()+"/legado/explore?name="+encodeURIComponent(name)+"&page={{page}}"}}))</js>',
    ruleSearch: list, ruleExplore: list, ruleBookInfo: reading, ruleToc: reading, ruleContent: reading
  };
  return JSON.stringify(definition);
}

export default function legadoTest(): void {
  describe('LegadoNativeIntegration', () => {
    let context: common.Context | undefined = undefined;
    let consent: preferences.Preferences | undefined = undefined;
    let originalAcceptance: preferences.ValueType = '';
    let importedSessionPrefs: preferences.Preferences | undefined = undefined;
    let importedSessionKey = '';
    let originalSession: preferences.ValueType = '';
    let originalSessionExisted = false;

    beforeAll(async () => {
      await AppearanceTestContext.ready();
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      context = delegator.getAppContext().createModuleContext('entry');
      consent = await preferences.getPreferences(context, { name: 'legal_consent_v1' });
      originalAcceptance = await consent.get('acceptance', '');
      // The test module owns both this store and the mounted production ArkWeb
      // host component. Valid production consent makes that host appear.
      await LegalStore.shared.initialize(context);
      expect(LegalStore.shared.loaded).assertTrue();
      await LegalStore.shared.accept();
      expect(LegalStore.shared.accepted).assertTrue();
      const sessionFile = argument('live_session_file');
      if (argument('legado_live') === 'true' && sessionFile) {
        const transfer = await readEncryptedSessionTransfer(sessionFile);
        importedSessionPrefs = await preferences.getPreferences(context, { name: 'legado_sessions_v1' });
        originalSessionExisted = await importedSessionPrefs.has(transfer.key);
        originalSession = await importedSessionPrefs.get(transfer.key, '');
        importedSessionKey = transfer.key;
        // Copy the exact AEAD envelope into the test namespace. The native
        // runtime validates/decrypts it with its existing AssetStore key.
        await importedSessionPrefs.put(importedSessionKey, transfer.encrypted);
        await importedSessionPrefs.flush();
      }
      // Import must be durable before any runtime session/cache is initialized.
      LegadoRuntime.shared.initialize(context);
    });

    afterAll(async () => {
      try {
        if (importedSessionPrefs && importedSessionKey) {
          if (originalSessionExisted) { await importedSessionPrefs.put(importedSessionKey, originalSession); }
          else { await importedSessionPrefs.delete(importedSessionKey); }
          await importedSessionPrefs.flush();
        }
      } finally {
        if (context) { LegadoRuntime.shared.initialize(context); }
        if (consent && context) {
          await consent.put('acceptance', originalAcceptance); await consent.flush();
          await LegalStore.shared.initialize(context);
        }
      }
    });

    it('realArkWebNetworkCryptoTypedUrlsAndOfflineDownload', 0, async () => {
      const base = argument('fixture_base', 'http://127.0.0.1:8788').replace(/\/$/, '');
      const definition = genericDefinition(base);
      const api = new SourceApi();
      const sources = await importTestSource(context!, definition);
      expect(sources.length).assertEqual(1);
      expect(sources[0].kind).assertEqual('legado');
      expect(sources[0].definition).assertEqual(definition);
      const library = new LibraryStore(); await library.initialize(context!, 'legado_native_library_v1');
      let savedId = '';
      try {
        const loginInfo: Record<string, string> = {};
        loginInfo['账号'] = 'fixture-user'; loginInfo['密码'] = 'fixture-password';
        const login = await api.login(sources[0], loginInfo, 'login()');
        expect(login.hasLoginHeader).assertTrue();
        expect(login.messages.some((message: string) => message.includes('测试登录成功'))).assertTrue();
        const page = await api.search(sources[0], '原生验收');
        expect(page.books.length).assertEqual(1);
        const selection = page.books[0];
        expect(selection.book.title).assertEqual('原生通用书源验收');
        // Drop runtime session memory: subsequent scripts must restore the
        // source variable and login header from encrypted preferences, not a JS closure.
        LegadoRuntime.shared.initialize(context!);
        const detail = await api.detail(selection);
        expect(detail.description).assertEqual('NetworkKit详情');
        const chapters = await api.catalog(new SourceSelection(selection.source, detail));
        expect(chapters.length).assertEqual(2);
        expect(chapters[0].title).assertEqual('第一章 原生桥');
        expect(chapters[0].id === chapters[1].id).assertFalse();
        expect(await api.content(selection, chapters[0])).assertEqual('原生 Crypto 正文 c1：离线后无需网络。');
        // A fresh API reconstructs the complete rule context from chapter metadata.
        const downloadApi = new SourceApi();
        let completed = 0;
        try {
          const saved = await SourceDownload.save(context!, downloadApi, selection, chapters,
            (count: number, total: number) => { completed = count; expect(total).assertEqual(2); }, library);
          savedId = saved.book.id;
          expect(completed).assertEqual(2);
          expect(saved.warning).assertEqual('');
        } finally { downloadApi.cancel(); }
        api.cancel();
        const restored = new LibraryStore(); await restored.initialize(context!, 'legado_native_library_v1');
        const offline = await restored.readBook(savedId);
        expect(offline.chapters.length).assertEqual(2);
        expect((await TextSearch.find(offline, '离线后无需网络')).length).assertEqual(2);
        expect(restored.find(savedId)?.title).assertEqual(selection.book.title);
      } finally {
        api.cancel();
        if (savedId) { await library.removeBook(savedId); }
        await LegadoRuntime.shared.forget(sources[0].definition);
      }
    });

    it('realArkWebHtmlSelectors', 0, async () => {
      const base = argument('fixture_base', 'http://127.0.0.1:8788').replace(/\/$/, '');
      const api = new SourceApi();
      const sources = await importTestSource(context!, htmlDefinition(base));
      try {
        expect(sources.length).assertEqual(1);
        const page = await api.search(sources[0], '原生 HTML');
        expect(page.books.length).assertEqual(1);
        expect(page.books[0].book.title).assertEqual('原生 HTML 书籍');
        expect(page.books[0].book.author).assertEqual('开元阅读');
        const metadata = JSON.parse(page.books[0].book.metadata) as HtmlBookMetadata;
        expect(metadata.bookUrl).assertEqual(`${base}/book/7`);
      } finally { api.cancel(); await LegadoRuntime.shared.forget(sources[0].definition); }
    });

    it('realArkWebExploreKindsAndExploreList', 0, async () => {
      const base = argument('fixture_base', 'http://127.0.0.1:8788').replace(/\/$/, '');
      const api = new SourceApi();
      const sources = await importTestSource(context!, exploreDefinition(base));
      try {
        expect(sources.length).assertEqual(1);
        expect(sources[0].hasExplore).assertTrue();
        const kinds = await api.exploreKinds(sources[0]);
        expect(kinds.kinds.length).assertEqual(2);
        expect(kinds.kinds[0].title).assertEqual('本周最热');
        expect(kinds.kinds[0].url).assertEqual(`${base}/legado/explore?name=${encodeURIComponent('本周最热')}&page={{page}}`);
        expect(kinds.messages.length).assertEqual(1);
        expect(kinds.messages[0]).assertEqual('原生发现提示');
        const page = await api.explore(sources[0], kinds.kinds[0], 1);
        expect(page.books.length).assertEqual(1);
        expect(page.books[0].book.title).assertEqual('原生发现书籍');
        expect(page.books[0].book.author).assertEqual('开元阅读');
        expect(page.hasMore).assertTrue();
        // The explore book carries the same typed context the detail/catalog
        // chain consumes for search results.
        const metadata = JSON.parse(page.books[0].book.metadata) as HtmlBookMetadata;
        expect(metadata.bookUrl.startsWith('data:details;base64,')).assertTrue();
      } finally { api.cancel(); await LegadoRuntime.shared.forget(sources[0].definition); }
    });

    if (argument('legado_live') === 'true') {
      it('originalShushanExploreKindsAndList', 0, async () => {
        const sourceUrl = argument('source_url');
        if (!/^https?:\/\//i.test(sourceUrl)) { throw new Error('legado_live requires the host source_url'); }
        const api = new SourceApi();
        try {
          const sources = await importTestSource(context!, sourceUrl, true);
          expect(sources.length).assertEqual(1);
          const source = sources[0];
          expect(source.kind).assertEqual('legado');
          expect(source.hasExplore).assertTrue();
          const kinds = await api.exploreKinds(source);
          hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=exploreKinds count=%{public}d messages=%{public}s',
            kinds.kinds.length, kinds.messages.join(' | '));
          expect(kinds.kinds.length > 0).assertTrue();
          let listed = false;
          let lastError = '没有可用分类';
          for (const kind of kinds.kinds.slice(0, 12)) {
            try {
              const page = await api.explore(source, kind, 1);
              hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=explore kind=%{public}s books=%{public}d hints=%{public}s',
                kind.title, page.books.length, page.hints.join(' | '));
              if (page.books.length === 0) { throw new Error('分类没有返回书籍'); }
              const detail = await api.detail(page.books[0]);
              hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=exploreDetail title=%{public}s', detail.title);
              const chapters = await api.catalog(new SourceSelection(source, detail));
              hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=exploreCatalog title=%{public}s chapters=%{public}d',
                detail.title, chapters.length);
              if (chapters.length === 0) { throw new Error('发现书籍目录为空'); }
              listed = true; break;
            } catch (error) {
              lastError = `${kind.title}：${(error as Error).message}`;
              hilog.warn(0x0000, 'LegadoNativeTest', 'Live explore kind=%{public}s rejected=%{public}s', kind.title, lastError);
            }
          }
          if (!listed) { throw new Error(`书山发现验收未通过：${lastError}`); }
          expect(listed).assertTrue();
        } finally { api.cancel(); }
      });

      it('originalShushanSearchDetailCatalogAndText', 0, async () => {
        const sourceUrl = argument('source_url');
        if (!/^https?:\/\//i.test(sourceUrl)) { throw new Error('legado_live requires the host source_url'); }
        const api = new SourceApi();
        try {
          const sources = await importTestSource(context!, sourceUrl, true);
          expect(sources.length).assertEqual(1);
          const source = sources[0];
          expect(source.kind).assertEqual('legado');
          const identity = JSON.parse(source.definition) as SourceIdentity;
          if (importedSessionKey) {
            expect(importedSessionKey).assertEqual(await LegadoCrypto.digest('SHA256', identity.bookSourceUrl.trim()));
          }
          // Inspect only presence through a standalone generic operation with
          // the same source identity: original login code and credentials are
          // never evaluated, logged or placed in this diagnostic definition.
          const diagnostic: SessionDiagnosticDefinition = { bookSourceUrl: identity.bookSourceUrl, jsLib: '', loginUrl: '' };
          const presence = JSON.parse(await LegadoRuntime.shared.execute(JSON.stringify(diagnostic), 'login',
            '{"actionScript":"Boolean(source.getLoginHeader())"}', () => api.check())) as SessionPresence;
          hilog.info(0x0000, 'LegadoNativeTest', 'Live session hasLoginHeader=%{public}s', String(presence.hasLoginHeader));
          const query = argument('live_query', '狂人日记');
          const page = await api.search(source, query);
          expect(page.books.length > 0).assertTrue();
          hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=search query=%{public}s candidates=%{public}d', query, page.books.length);
          let read = false;
          let lastError = '没有找到普通文本来源';
          const candidates = page.books.slice().sort((left: SourceSelection, right: SourceSelection) =>
            sourcePreference(left) - sourcePreference(right));
          for (const selection of candidates.slice(0, 8)) {
            // Exclude media/download sources before fetching their content. This
            // test never invokes login, purchase, source buttons or shelf sync.
            if (!selection.book.title.includes(query) || /听书|畅听|漫画|短剧|视频|下载/.test(selection.book.title)) { continue; }
            try {
              const detail = await api.detail(selection);
              hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=detail title=%{public}s', detail.title);
              if (!detail.title.includes(query)) { throw new Error('详情标题不包含搜索词'); }
              const metadata = JSON.parse(detail.metadata) as LiveBookMetadata;
              if (metadata.type !== undefined && Number(metadata.type) !== 0 && Number(metadata.type) !== 8) { continue; }
              const chapters = await api.catalog(new SourceSelection(source, detail));
              hilog.info(0x0000, 'LegadoNativeTest', 'Live stage=catalog title=%{public}s chapters=%{public}d', detail.title, chapters.length);
              if (chapters.length === 0 || chapters.length > 30) { throw new Error('完整离线验收只接受 1 至 30 章短本'); }
              if (chapters.some((chapter) => chapter.isPay === true || chapter.isVip === true)) { throw new Error('目录包含付费章节'); }
              let body = '';
              let onlineParagraph = '';
              let chosenIndex = -1;
              for (let index = 0; index < Math.min(5, chapters.length); index++) {
                const candidate = await api.content(new SourceSelection(source, detail), chapters[index]);
                hilog.info(0x0000, 'LegadoNativeTest',
                  'Live stage=content title=%{public}s chapters=%{public}d chapterIndex=%{public}d length=%{public}d han=%{public}d',
                  detail.title, chapters.length, index, candidate.length, hanCount(candidate));
                if (/未登录|请先登录|API请求失败|API 请求失败|登录后阅读/.test(candidate)) { throw new Error('章节返回登录/接口提示'); }
                // A short copyright/title page is valid text but cannot prove
                // a decrypted chapter. Keep the same prose threshold and look
                // at the next bounded chapter instead of weakening that proof.
                const paragraph = candidate.split('\n').map((line: string) => line.trim()).find(proseParagraph);
                if (candidate.length > 100 && hanCount(candidate) >= 100 && paragraph) {
                  body = candidate; onlineParagraph = paragraph; chosenIndex = index; break;
                }
              }
              if (chosenIndex < 0) { throw new Error('前五个章节没有足够汉字的可核对正文'); }
              const onlineHash = await LegadoCrypto.digest('SHA256', onlineParagraph.slice(0, 40));
              {
                const library = new LibraryStore(); await library.initialize(context!, 'legado_live_library_v1');
                const downloadApi = new SourceApi();
                let savedId = '';
                let completed = 0;
                try {
                  try {
                    const saved = await SourceDownload.save(context!, downloadApi, new SourceSelection(source, detail), chapters,
                      (count: number, total: number) => {
                        completed = count;
                        if (total !== chapters.length) { throw new Error('下载目录总章数不一致'); }
                      }, library);
                    savedId = saved.book.id;
                    if (completed !== chapters.length) { throw new Error('全书下载未完成'); }
                  } finally { downloadApi.cancel(); }
                  const restored = new LibraryStore(); await restored.initialize(context!, 'legado_live_library_v1');
                  const offline = await restored.readBook(savedId);
                  if (offline.chapters.length < chapters.length) { throw new Error('离线书籍章数不足'); }
                  if (restored.find(savedId)?.title !== detail.title) { throw new Error('离线书籍标题不一致'); }
                  // Resolve original catalogue order against generated snapshot
                  // headings; headings inside prose must not shift this index.
                  let sectionStart = -1;
                  let cursor = 0;
                  for (let index = 0; index <= chosenIndex; index++) {
                    const heading = snapshotHeading(chapters[index], index);
                    const position = offline.paragraphs.slice(cursor).findIndex((paragraph) => paragraph.heading && paragraph.text === heading);
                    if (position < 0) { throw new Error('离线书籍缺少选定目录章节标题'); }
                    sectionStart = cursor + position; cursor = sectionStart + 1;
                  }
                  let sectionEnd = offline.paragraphs.length;
                  if (chosenIndex + 1 < chapters.length) {
                    const heading = snapshotHeading(chapters[chosenIndex + 1], chosenIndex + 1);
                    const position = offline.paragraphs.slice(cursor).findIndex((paragraph) => paragraph.heading && paragraph.text === heading);
                    if (position < 0) { throw new Error('离线书籍缺少下一目录章节标题'); }
                    sectionEnd = cursor + position;
                  }
                  const selectedChapter = offline.paragraphs.slice(sectionStart, sectionEnd);
                  const offlineParagraph = selectedChapter.find((paragraph) => !paragraph.heading && proseParagraph(paragraph.text.trim()));
                  if (!offlineParagraph) { throw new Error('离线选定章节没有足够汉字的可核对段落'); }
                  const offlineHash = await LegadoCrypto.digest('SHA256', offlineParagraph.text.trim().slice(0, 40));
                  const snapshotHan = selectedChapter.reduce((count: number, paragraph) => count + hanCount(paragraph.text), 0);
                  hilog.info(0x0000, 'LegadoNativeTest',
                    'Live stage=snapshot title=%{public}s chapterIndex=%{public}d onlineHan=%{public}d snapshotHan=%{public}d onlineHash=%{public}s snapshotHash=%{public}s',
                    detail.title, chosenIndex, hanCount(body), snapshotHan, onlineHash, offlineHash);
                  if (onlineHash !== offlineHash) { throw new Error('离线选定章节首个正文段落 SHA256 与在线正文不一致'); }
                  if (!selectedChapter.some((paragraph) => paragraph.text.includes(onlineParagraph.slice(0, 40)))) {
                    throw new Error('离线选定章节未保留在线首个正文段落');
                  }
                  hilog.info(0x0000, 'LegadoNativeTest', 'Live offline title=%{public}s downloaded=%{public}d paragraphs=%{public}d',
                    detail.title, completed, offline.paragraphs.length);
                } finally { if (savedId) { await library.removeBook(savedId); } }
              }
              read = true; break;
            } catch (error) {
              lastError = (error as Error).message;
              hilog.warn(0x0000, 'LegadoNativeTest', 'Live candidate title=%{public}s rejected=%{public}s', selection.book.title, lastError);
            }
          }
          if (!read) { throw new Error(`书山正文验收未通过：${lastError}`); }
          expect(read).assertTrue();
        } finally { api.cancel(); }
      });
    }
  });
}
