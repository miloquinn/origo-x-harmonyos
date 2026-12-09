import { BookSource, SourceSummary } from '../../core/sources/SourceModels';
import { SourceStore } from '../../core/sources/SourceStore';
import { SourceHealthRecord } from '../../core/sources/SourceHealth';
import { SourceHealthStore } from '../../core/sources/SourceHealthStore';
import { SourceImporter, SourceImportOutcome } from '../../core/sources/SourceImporter';

const statusOptions: string[] = ['all', 'enabled', 'disabled', 'search', 'explore'];

function contains(value: string, query: string): boolean {
  return value.toLowerCase().includes(query);
}

@ObservedV2
export class SourceManagementViewModel {
  @Trace store: SourceStore = SourceStore.shared;
  @Trace query: string = '';
  @Trace status: string = 'all';
  @Trace group: string = '';
  @Trace visible: SourceSummary[] = [];
  @Trace selectionMode: boolean = false;
  @Trace selectedKeys: string[] = [];
  @Trace busy: boolean = false;
  @Trace progress: number = 0;
  @Trace progressTotal: number = 0;
  @Trace error: string = '';
  @Trace notice: string = '';
  @Trace warning: string = '';
  @Trace issues: string[] = [];
  @Trace detail: SourceSummary | undefined = undefined;
  @Trace detailSource: BookSource | undefined = undefined;
  @Trace detailLoading: boolean = false;
  @Trace detailError: string = '';
  private importer: SourceImporter | undefined = undefined;
  private importRevision: number = 0;
  private detailRevision: number = 0;

  get groups(): string[] {
    const groups = new Set<string>();
    for (const source of this.store.sources) { for (const group of source.groups) { groups.add(group); } }
    return Array.from(groups).sort((a: string, b: string) => a < b ? -1 : a > b ? 1 : 0);
  }
  get enabledCount(): number { return this.store.sources.filter((source: SourceSummary) => source.enabled).length; }
  get selectedCount(): number { return this.selectedKeys.length; }
  get statusIndex(): number { return Math.max(0, statusOptions.indexOf(this.status)); }
  get groupIndex(): number { return this.group ? this.groups.indexOf(this.group) + 1 : 0; }
  isSelected(key: string): boolean { return this.selectedKeys.includes(key); }
  private matches(source: SourceSummary, query: string): boolean {
    if (!query) { return true; }
    return contains(source.name, query) || contains(source.description, query) ||
      source.groups.some((group: string) => contains(group, query));
  }
  private matchesStatus(source: SourceSummary): boolean {
    if (this.status === 'enabled') { return source.enabled; }
    if (this.status === 'disabled') { return !source.enabled; }
    if (this.status === 'search') { return source.hasSearch; }
    if (this.status === 'explore') { return source.hasExplore; }
    return true;
  }
  refresh(): void {
    const query = this.query.trim().toLowerCase();
    if (this.group && !this.groups.includes(this.group)) { this.group = ''; }
    this.visible = this.store.sources.filter((source: SourceSummary) =>
      this.matches(source, query) && this.matchesStatus(source) && (!this.group || source.groups.includes(this.group)));
    const keys = new Set(this.store.sources.map((source: SourceSummary) => source.key));
    this.selectedKeys = this.selectedKeys.filter((key: string) => keys.has(key));
    if (this.detail) { this.detail = this.store.summary(this.detail.key); }
  }
  /** Read-through so the row never reaches into the store directly. */
  healthOf(key: string): SourceHealthRecord {
    return SourceHealthStore.shared.get(key);
  }

  setQuery(query: string): void { this.query = query; this.refresh(); }
  setStatus(index: number): void { this.status = statusOptions[index] ?? 'all'; this.refresh(); }
  setGroup(index: number): void { this.group = index <= 0 ? '' : (this.groups[index - 1] ?? ''); this.refresh(); }
  toggleSelectionMode(): void {
    this.selectionMode = !this.selectionMode;
    if (!this.selectionMode) { this.selectedKeys = []; }
  }
  toggleSelected(key: string): void {
    const selected = new Set(this.selectedKeys);
    if (selected.has(key)) { selected.delete(key); } else { selected.add(key); }
    this.selectedKeys = Array.from(selected);
  }
  selectAllVisible(): void {
    const keys = new Set(this.selectedKeys);
    if (this.visible.every((source: SourceSummary) => keys.has(source.key))) {
      for (const source of this.visible) { keys.delete(source.key); }
    } else {
      for (const source of this.visible) { keys.add(source.key); }
    }
    this.selectedKeys = Array.from(keys);
  }
  async setEnabled(source: SourceSummary, enabled: boolean): Promise<void> {
    try {
      await this.store.enable(source.key, enabled);
      this.error = '';
    } catch (_) { this.error = '书源状态未能保存，请重试'; }
    finally { this.refresh(); }
  }
  async enableSelected(enabled: boolean): Promise<void> {
    if (this.busy || this.selectedKeys.length === 0) { return; }
    this.busy = true;
    try {
      await this.store.enableMany(this.selectedKeys, enabled);
      this.selectedKeys = []; this.error = '';
    } catch (_) { this.error = '所选书源状态未能保存，请重试'; }
    finally { this.busy = false; this.refresh(); }
  }
  private async removeKeys(keys: string[]): Promise<boolean> {
    if (this.busy || keys.length === 0) { return false; }
    this.busy = true; this.error = '';
    try {
      await this.store.removeMany(keys);
      this.selectedKeys = this.selectedKeys.filter((key: string) => !keys.includes(key));
      if (this.detail && keys.includes(this.detail.key)) {
        this.detail = undefined; this.detailSource = undefined; this.detailError = '';
      }
      return true;
    } catch (error) {
      this.error = (error as Error).message || '所选书源未能移除，请重试';
      return false;
    } finally { this.busy = false; this.refresh(); }
  }
  async removeSelected(): Promise<void> {
    if (await this.removeKeys(this.selectedKeys)) { this.selectionMode = false; }
  }
  async removeDetail(key: string): Promise<void> {
    if (this.detail?.key === key) { await this.removeKeys([key]); }
  }
  async move(key: string, offset: number): Promise<void> {
    try { await this.store.move(key, offset); this.refresh(); }
    catch (_) { this.error = '书源排序未能保存，请重试'; }
  }
  async openDetail(source: SourceSummary | undefined): Promise<void> {
    if (!source) { return; }
    const revision = ++this.detailRevision;
    this.detail = source; this.detailSource = undefined; this.detailLoading = true; this.detailError = '';
    try {
      const loaded = await this.store.source(source.key);
      if (this.detailRevision === revision) { this.detailSource = loaded; }
    } catch (error) { if (this.detailRevision === revision) { this.detailError = (error as Error).message || '书源详情无法读取'; } }
    finally { if (this.detailRevision === revision) { this.detailLoading = false; } }
  }
  closeDetail(): void {
    this.detailRevision++; this.detail = undefined; this.detailSource = undefined;
    this.detailLoading = false; this.detailError = '';
  }
  private beginImport(): boolean {
    if (this.busy) { return false; }
    this.busy = true; this.error = ''; this.notice = ''; this.warning = ''; this.issues = [];
    this.progress = 0; this.progressTotal = 0;
    this.importer = new SourceImporter(this.store);
    return true;
  }
  private updateProgress(completed: number, total: number): void {
    this.progress = completed; this.progressTotal = total;
  }
  private finishImport(outcome: SourceImportOutcome): void {
    const parts: string[] = [];
    if (outcome.added > 0) { parts.push(`新增 ${outcome.added} 个`); }
    if (outcome.updated > 0) { parts.push(`更新 ${outcome.updated} 个`); }
    if (outcome.duplicates > 0) { parts.push(`去重 ${outcome.duplicates} 个`); }
    if (outcome.rejected > 0) { parts.push(`跳过 ${outcome.rejected} 个无效书源`); }
    this.notice = parts.join(' · ') || '没有新增书源';
    this.warning = outcome.warning; this.issues = outcome.issues;
  }
  async importAddress(address: string): Promise<void> {
    if (!address.trim() || !this.beginImport()) { return; }
    const revision = ++this.importRevision;
    try {
      const outcome = await (this.importer as SourceImporter).importAddress(address.trim(),
        (completed: number, total: number) => this.updateProgress(completed, total));
      if (this.importRevision === revision) { this.finishImport(outcome); }
    } catch (error) { if (this.importRevision === revision) { this.error = (error as Error).message || '连接失败，请检查地址后重试'; } }
    finally { this.busy = false; this.importer = undefined; this.refresh(); }
  }
  async importText(raw: string): Promise<void> {
    if (!this.beginImport()) { return; }
    const revision = ++this.importRevision;
    try {
      const outcome = await (this.importer as SourceImporter).importText(raw,
        (completed: number, total: number) => this.updateProgress(completed, total));
      if (this.importRevision === revision) { this.finishImport(outcome); }
    } catch (error) { if (this.importRevision === revision) { this.error = (error as Error).message || '书源文件未能导入'; } }
    finally { this.busy = false; this.importer = undefined; this.refresh(); }
  }
  cancelImport(): void { this.importer?.cancel(); }
  dispose(): void { this.importRevision++; this.cancelImport(); this.closeDetail(); }
  statusLabels(): string[] { return ['全部状态', '已启用', '已停用', '可搜索', '可发现']; }
  groupLabels(): string[] { return ['全部分组', ...this.groups]; }
}
