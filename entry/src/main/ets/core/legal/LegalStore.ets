import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LegalAcceptance, LegalCatalog, LegalDocument } from './LegalModels';

/** Offline documents and explicit consent. No account or network dependencies. */
@ObservedV2
export class LegalStore {
  private static instance: LegalStore | undefined = undefined;
  static get shared(): LegalStore {
    if (!LegalStore.instance) { LegalStore.instance = new LegalStore(); }
    return LegalStore.instance;
  }
  @Trace loaded: boolean = false;
  @Trace accepted: boolean = false;
  @Trace busy: boolean = false;
  @Trace error: string = '';
  @Trace acceptedAt: string = '';
  @Trace documents: LegalDocument[] = [];
  private catalog: LegalCatalog | undefined = undefined;
  private prefs: preferences.Preferences | undefined = undefined;
  private contentHash: string = '';

  async initialize(context: common.Context, name: string = 'legal_consent_v1'): Promise<void> {
    this.loaded = false; this.accepted = false; this.error = ''; this.acceptedAt = '';
    try {
      const bytes = await context.resourceManager.getRawFileContent('legal/documents.json');
      const catalog = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as LegalCatalog;
      if (catalog.schemaVersion !== 1 || !Array.isArray(catalog.documents) ||
        !['terms', 'privacy', 'sources'].every((id: string) => catalog.documents.some((d: LegalDocument) =>
          d.id === id && d.requiresAcceptance && d.sections.length > 0))) { throw new Error('Invalid legal catalog'); }
      this.catalog = catalog; this.documents = catalog.documents;
      // Hash only required documents: updating a reference-only license need not require new consent.
      const md = cryptoFramework.createMd('SHA256');
      await md.update({ data: new util.TextEncoder().encodeInto(JSON.stringify(this.requiredDocuments())) });
      this.contentHash = Array.from((await md.digest()).data).map((b: number) => b.toString(16).padStart(2, '0')).join('');
      this.prefs = await preferences.getPreferences(context, { name });
      const raw = String(await this.prefs.get('acceptance', ''));
      try {
        const record = JSON.parse(raw) as LegalAcceptance;
        this.accepted = record.version === 1 && record.locale === catalog.locale && record.contentHash === this.contentHash &&
          JSON.stringify(record.documentVersions) === JSON.stringify(this.versions()) &&
          typeof record.acceptedAt === 'string' && Number.isFinite(Date.parse(record.acceptedAt));
        if (this.accepted) { this.acceptedAt = record.acceptedAt; }
      } catch (_) { this.accepted = false; }
      this.loaded = true;
    } catch (error) {
      hilog.error(0x0000, 'OrigoXLegal', 'Offline legal initialization failed: %{public}s', (error as Error).message);
      this.error = '协议加载失败，请重试。';
    }
  }
  private requiredDocuments(): LegalDocument[] { return this.documents.filter((d: LegalDocument) => d.requiresAcceptance); }
  private versions(): string[] { return this.requiredDocuments().map((d: LegalDocument) => `${d.id}:${d.consentVersion}`); }
  document(id: string): LegalDocument | undefined { return this.documents.find((d: LegalDocument) => d.id === id); }

  async accept(): Promise<void> {
    if (this.busy) { return; }
    if (!this.loaded || !this.prefs || !this.catalog) { throw new Error('请先重新加载协议'); }
    this.busy = true; this.error = '';
    let previous: preferences.ValueType = '';
    const record: LegalAcceptance = { version: 1, acceptedAt: new Date().toISOString(), locale: this.catalog.locale,
      contentHash: this.contentHash, documentVersions: this.versions() };
    try {
      previous = await this.prefs.get('acceptance', '');
      await this.prefs.put('acceptance', JSON.stringify(record)); await this.prefs.flush();
      this.acceptedAt = record.acceptedAt; this.accepted = true;
    } catch (_) {
      try { await this.prefs.put('acceptance', previous); await this.prefs.flush(); } catch (_) {}
      this.error = '保存失败，请检查设备存储空间后重试。';
      throw new Error(this.error);
    } finally { this.busy = false; }
  }

  async revoke(): Promise<void> {
    if (this.busy || !this.prefs) { throw new Error('请稍后重试'); }
    this.busy = true;
    let previous: preferences.ValueType = '';
    try {
      previous = await this.prefs.get('acceptance', '');
      await this.prefs.put('acceptance', ''); await this.prefs.flush();
      this.accepted = false; this.acceptedAt = ''; this.error = '';
    } catch (_) {
      try { await this.prefs.put('acceptance', previous); await this.prefs.flush(); } catch (_) {}
      throw new Error('操作失败，请重试');
    } finally { this.busy = false; }
  }
}
