import { common } from '@kit.AbilityKit';
import { DownloadProgress, DownloadQueue } from '../../core/library/DownloadQueue';
import { LibraryStore } from '../../core/library/LibraryStore';
import { SourceApi } from '../../core/sources/SourceApi';
import { SourceDownload } from '../../core/sources/SourceDownload';
import { SourceBook, SourceChapter, SourceSelection } from '../../core/sources/SourceModels';
import { SourceStore } from '../../core/sources/SourceStore';
import { SourceHealth, SourceHealthPolicy, SourceHealthStage } from '../../core/sources/SourceHealth';
import { SourceHealthStore } from '../../core/sources/SourceHealthStore';

class SourceItems<T> implements IDataSource {
  private values: T[] = [];
  private listeners: Set<DataChangeListener> = new Set();
  totalCount(): number { return this.values.length; }
  getData(index: number): T { return this.values[index]; }
  replace(values: T[]): void {
    this.values = values;
    this.listeners.forEach((listener: DataChangeListener) => listener.onDataReloaded());
  }
  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener); }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener); }
}
export class SourceChapterSource extends SourceItems<SourceChapter> {}

@ObservedV2
export class SourceDetailViewModel {
  @Trace book: SourceBook | undefined = undefined;
  @Trace chapters: SourceChapter[] = [];
  @Trace chapterSource: SourceChapterSource = new SourceChapterSource();
  @Trace loading: boolean = true;
  @Trace downloading: boolean = false;
  @Trace completed: number = 0;
  @Trace error: string = '';
  @Trace localBookId: string = '';
  private api: SourceApi = new SourceApi();
  private downloadApi: SourceApi = new SourceApi();
  private revision: number = 0;
  private downloadRevision: number = 0;

  async load(selection: SourceSelection): Promise<void> {
    this.api.cancel(); this.api = new SourceApi(); this.book = selection.book; this.loading = true; this.error = '';
    const revision = ++this.revision;
    const savedId = SourceStore.shared.savedBooks[selection.key] ?? '';
    this.localBookId = LibraryStore.shared.find(savedId) ? savedId : '';
    // Detail and catalog are recorded separately: "the book opened but the catalog is
    // empty" is the most common real failure and must not look like a dead source.
    let phase: SourceHealthStage = SourceHealthStage.search;
    try {
      const book = await this.api.detail(selection);
      phase = SourceHealthStage.catalog;
      const chapters = await this.api.catalog(new SourceSelection(selection.source, book));
      this.noteHealth(selection.source.key,
        chapters.length > 0 ? SourceHealth.healthy : SourceHealth.empty, SourceHealthStage.catalog,
        chapters.length > 0 ? 'ok' : 'empty:chapters');
      if (this.revision !== revision) { return; }
      this.book = book; this.chapters = chapters; this.chapterSource.replace(chapters);
    } catch (error) {
      const message = (error as Error).message || '';
      this.noteHealth(selection.source.key, SourceHealthPolicy.fromError(message), phase, '');
      if (this.revision === revision) { this.error = message || '书籍暂时无法打开，请重试'; }
    }
    finally { if (this.revision === revision) { this.loading = false; } }
  }
  async save(context: common.Context, selection: SourceSelection): Promise<void> {
    if (this.downloading || this.chapters.length === 0) { return; }
    const revision = ++this.downloadRevision;
    const api = new SourceApi();
    this.downloadApi = api;
    this.downloading = true;
    this.completed = 0;
    this.error = '';
    const target = new SourceSelection(selection.source, this.book ?? selection.book);
    const chapters = this.chapters.slice();
    await new Promise<void>((resolve: () => void) => {
      let settled = false;
      const finish = (): void => { if (!settled) { settled = true; resolve(); } };
      DownloadQueue.shared.enqueue({
        title: target.book.title,
        kind: 'source',
        total: chapters.length,
        run: async (report: DownloadProgress): Promise<string> => {
          try {
            const result = await SourceDownload.save(context, api, target, chapters,
              (completed: number, total: number): void => {
                report(completed, total);
                if (this.downloadRevision === revision) { this.completed = completed; }
              });
            if (this.downloadRevision === revision) {
              this.localBookId = result.book.id;
              this.error = result.warning;
            }
            await SourceStore.shared.remember(selection.key, selection.source.key, result.book.id);
            finish();
            return result.warning;
          } catch (error) {
            if (this.downloadRevision === revision) {
              this.error = (error as Error).message || '保存未完成，请重试';
            }
            finish();
            throw error as Error;
          }
        },
        cancel: (): void => { api.cancel(); finish(); }
      });
    });
    if (this.downloadRevision === revision) { this.downloading = false; }
  }
  cancelDownload(): void { this.downloadRevision++; this.downloadApi.cancel(); this.downloading = false; this.completed = 0; }
  /** Fire-and-forget: health is advisory and must never break the page. */
  private noteHealth(key: string, state: SourceHealth, stage: SourceHealthStage, reason: string): void {
    SourceHealthStore.shared.record(key, state, stage, reason).catch((): void => {});
  }

  dispose(): void {
    this.revision++;
    this.downloadRevision++;
    this.api.cancel();
  }
}
