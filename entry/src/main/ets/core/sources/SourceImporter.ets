import { BookSource } from './SourceModels';
import { SourceApi, SourceImportDocument } from './SourceApi';
import { SourceStore } from './SourceStore';
import { SourceImportParser, SourceImportPlan } from './SourceImportParser';

const bulkImportThreshold: number = 64;
const maximumRecords: number = 10000;
const maximumIssues: number = 20;
const maximumSourceDocuments: number = 200;
const maximumUrlDepth: number = 2;

export class SourceImportOutcome {
  readonly added: number;
  readonly updated: number;
  readonly duplicates: number;
  readonly rejected: number;
  readonly issues: string[];
  readonly warning: string;
  constructor(added: number, updated: number, duplicates: number, rejected: number,
    issues: string[], warning: string) {
    this.added = added; this.updated = updated; this.duplicates = duplicates;
    this.rejected = rejected; this.issues = issues; this.warning = warning;
  }
  get skipped(): number { return this.rejected; }
}

/** User-initiated import coordinator; definitions are flushed in bounded batches. */
export class SourceImporter {
  private store: SourceStore;
  private createApi: () => SourceApi;
  private api: SourceApi;
  private cancelled: boolean = false;
  private added: number = 0;
  private updated: number = 0;
  private duplicates: number = 0;
  private rejected: number = 0;
  private accepted: number = 0;
  private issues: string[] = [];
  private warning: string = '';
  private progress: ((completed: number, total: number) => void) | undefined = undefined;
  private sourceDocuments: number = 0;
  private visitedUrls: Set<string> = new Set();

  constructor(store: SourceStore, createApi: () => SourceApi = () => new SourceApi()) {
    this.store = store; this.createApi = createApi; this.api = createApi();
  }
  cancel(): void { this.cancelled = true; this.api.cancel(); }
  private check(): void { if (this.cancelled) { throw new Error('导入已取消，已导入的书源会保留'); } }
  private reset(progress?: (completed: number, total: number) => void): void {
    this.cancelled = false; this.added = 0; this.updated = 0; this.duplicates = 0;
    this.rejected = 0; this.accepted = 0; this.issues = []; this.warning = '';
    this.progress = progress; this.api = this.createApi();
    this.sourceDocuments = 0; this.visitedUrls.clear();
  }
  private outcome(): SourceImportOutcome {
    return new SourceImportOutcome(this.added, this.updated, this.duplicates, this.rejected,
      [...this.issues], this.warning);
  }
  private noteIssue(message: string): void {
    if (this.issues.length < maximumIssues) { this.issues.push(message); }
  }
  async importAddress(input: string, progress?: (completed: number, total: number) => void): Promise<SourceImportOutcome> {
    this.reset(progress);
    const document = await this.api.fetchSourceList(input);
    this.check();
    await this.importDocument(document.text, document.location, true);
    return this.outcome();
  }
  async importText(raw: string, progress?: (completed: number, total: number) => void): Promise<SourceImportOutcome> {
    this.reset(progress);
    await this.importDocument(raw, '', true);
    return this.outcome();
  }
  private async importDocument(raw: string, location: string, allowUrls: boolean): Promise<void> {
    const plan: SourceImportPlan = SourceImportParser.plan(raw, allowUrls);
    if (plan.kind === 'urls') {
      if (location && !this.visitedUrls.has(location)) {
        this.visitedUrls.add(location); this.sourceDocuments++;
      }
      await this.importUrls(plan.urls);
      return;
    }
    if (this.accepted + plan.count > maximumRecords) {
      throw new Error(`超出单次导入上限（最多 ${maximumRecords} 个），请分批导入`);
    }
    if (this.progress) { this.progress(0, plan.count); }
    await this.importRecords(raw, plan, location, plan.count > bulkImportThreshold);
  }
  private async importUrls(urls: string[], depth: number = 0): Promise<void> {
    const root = depth === 0;
    if (root && this.progress) { this.progress(0, urls.length); }
    for (let index = 0; index < urls.length; index++) {
      this.check();
      const address = urls[index];
      const label = root ? `第 ${index + 1} 个链接` : `第 ${index + 1} 个子链接`;
      if (!this.visitedUrls.has(address)) {
        if (this.sourceDocuments >= maximumSourceDocuments) {
          this.noteIssue(`${label}：链接数量过多，已跳过`);
        } else {
          this.visitedUrls.add(address); this.sourceDocuments++;
          let document: SourceImportDocument | undefined = undefined;
          let plan: SourceImportPlan | undefined = undefined;
          try {
            document = await this.api.fetchSourceList(address);
            plan = SourceImportParser.plan(document.text);
          } catch (error) {
            if (this.cancelled) { throw error instanceof Error ? error : new Error('导入已取消，已导入的书源会保留'); }
            this.noteIssue(`${label}：${(error as Error).message || '无法读取'}`);
          }
          if (document && plan) {
            if (plan.kind === 'urls') {
              if (depth >= maximumUrlDepth) { this.noteIssue(`${label}：链接层级过多，已跳过`); }
              else { await this.importUrls(plan.urls, depth + 1); }
            } else if (this.accepted + plan.count > maximumRecords) {
              this.noteIssue(`${label}：超出书源数量上限，已跳过`);
            } else {
              await this.importRecords(document.text, plan, document.location, plan.count > bulkImportThreshold, false);
            }
          }
        }
      }
      if (root && this.progress) { this.progress(index + 1, urls.length); }
    }
  }
  private async importRecords(raw: string, plan: SourceImportPlan, location: string, disableNew: boolean,
    reportProgress: boolean = true): Promise<void> {
    const parsed = await SourceImportParser.parse(raw, plan, location, async (batch: BookSource[]) => {
      this.check();
      const prepared = disableNew ? batch.map((source: BookSource) => source.withEnabled(false)) : batch;
      const summary = await this.store.addMany(prepared);
      this.added += summary.added; this.updated += summary.updated; this.duplicates += summary.duplicates; this.accepted += batch.length;
      if (reportProgress && this.progress) { this.progress(this.accepted, plan.count); }
      this.check();
    });
    this.duplicates += parsed.duplicates; this.rejected += parsed.rejected;
    for (const issue of parsed.issues) { this.noteIssue(issue); }
    if (disableNew && parsed.accepted > 0) {
      this.warning = '批量导入的书源已默认关闭，可按需开启。';
    }
  }
}
