import { ReadingWorker } from '../../core/library/ReadingWorker';
import { SourceApi } from '../../core/sources/SourceApi';
import { sourceId, SourceChapter, SourceReaderTarget, SourceSelection } from '../../core/sources/SourceModels';
import { SourceReadingStore } from '../../core/sources/SourceReadingStore';
import { ParagraphSource, ReaderSession } from './ReaderSession';

export class OnlineChapterSource implements IDataSource {
  private chapters: SourceChapter[] = [];
  private listeners: Set<DataChangeListener> = new Set();
  totalCount(): number { return this.chapters.length; }
  getData(index: number): SourceChapter { return this.chapters[index]; }
  replace(chapters: SourceChapter[]): void {
    this.chapters = chapters;
    this.listeners.forEach((listener: DataChangeListener) => listener.onDataReloaded());
  }
  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener); }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener); }
}

/** Reads one source chapter at a time while sharing typography and paging with the local reader. */
@ObservedV2
export class OnlineReaderViewModel extends ReaderSession {
  @Trace bookTitle: string = '';
  @Trace readingId: string = '';
  @Trace chapters: SourceChapter[] = [];
  @Trace chapterCount: number = 0;
  @Trace chapterSource: OnlineChapterSource = new OnlineChapterSource();
  @Trace chapterLoading: boolean = false;
  @Trace chapterError: string = '';
  private selection: SourceSelection | undefined = undefined;
  private target: SourceReaderTarget | undefined = undefined;
  private api: SourceApi = new SourceApi();
  private contentApi: SourceApi = new SourceApi();
  private revision: number = 0;
  private contentRevision: number = 0;
  private chapterStart: number = 0;

  async load(target: SourceReaderTarget): Promise<void> {
    this.contentRevision++;
    this.contentApi.cancel();
    this.target = target;
    this.selection = target.selection;
    this.bookTitle = target.selection.book.title;
    this.readingId = sourceId(target.selection.key);
    this.loading = true;
    this.error = '';
    this.chapterError = '';
    this.document = undefined;
    this.clearScrollRestore();
    this.paragraphs = new ParagraphSource();
    this.chapters = [];
    this.chapterCount = 0;
    this.chapterSource = new OnlineChapterSource();
    this.percentage = 0;
    const revision = ++this.revision;
    try {
      const chapters = target.catalog.length > 0 ? target.catalog : await this.api.catalog(target.selection);
      if (revision !== this.revision) { return; }
      this.chapters = chapters;
      this.chapterCount = chapters.length;
      this.chapterSource.replace(chapters);
      const saved = SourceReadingStore.shared.mark(target.selection.key);
      let index = 0;
      let offset = 0;
      if (target.chapterIndex >= 0) {
        index = Math.min(target.chapterIndex, chapters.length - 1);
      } else if (saved) {
        const matched = chapters.findIndex((chapter: SourceChapter) => chapter.id === saved.chapterId);
        index = matched >= 0 ? matched : Math.min(saved.chapterIndex, chapters.length - 1);
        offset = matched >= 0 ? saved.offset : 0;
      }
      this.loadChapter(index, offset);
    } catch (error) {
      if (revision !== this.revision) { return; }
      this.error = (error as Error).message || '目录加载失败，请重试';
      this.loading = false;
    }
  }

  get hasPrevious(): boolean { return this.chapterIndex > 0; }
  get hasNext(): boolean { return this.chapterIndex + 1 < this.chapterCount; }

  openChapter(index: number, atEnd: boolean = false): void {
    if (index < 0 || index >= this.chapters.length) { return; }
    if (index === this.chapterIndex && this.document && !this.chapterLoading) {
      this.seek(atEnd ? this.endOffset() : 0, atEnd && index >= this.chapters.length - 1);
      return;
    }
    this.onPageTurn(1);
    this.loadChapter(index, atEnd ? Number.MAX_SAFE_INTEGER : 0);
  }

  openPrevious(atEnd: boolean = false): void {
    if (this.chapterLoading || !this.hasPrevious) { return; }
    this.onPageTurn(1);
    this.loadChapter(this.chapterIndex - 1, atEnd ? Number.MAX_SAFE_INTEGER : 0);
  }

  openNext(): void {
    if (this.chapterLoading || !this.hasNext) { return; }
    this.onPageTurn(1);
    this.loadChapter(this.chapterIndex + 1, 0);
  }

  retry(): void {
    if (this.chapters.length === 0) {
      if (this.target) { this.load(this.target); }
      return;
    }
    this.loadChapter(this.chapterIndex, this.chapterStart);
  }

  override seekPercentage(value: number): void {
    if (this.chapters.length === 0) { return; }
    const percent = Math.max(0, Math.min(100, value));
    const index = Math.min(this.chapters.length - 1, Math.floor(percent / 100 * this.chapters.length));
    this.openChapter(index, percent >= 100);
  }

  override async savePosition(): Promise<void> {
    if (!this.selection || !this.document || this.chapters.length === 0) { return; }
    const chapter = this.chapters[Math.min(this.chapterIndex, this.chapters.length - 1)];
    if (!chapter) { return; }
    try {
      await SourceReadingStore.shared.save(this.selection.key, chapter.id, this.chapterIndex,
        this.readOffset, chapter.title);
      this.saveError = '';
    } catch (error) {
      this.saveError = (error as Error).message || '阅读进度保存失败';
    }
  }

  protected override updateChapterLabel(): void {
    const chapter = this.chapters[this.chapterIndex];
    if (chapter) { this.chapterTitle = chapter.title; }
  }

  protected override calculatePercentage(): number {
    if (this.chapterCount <= 0) { return 0; }
    if (this.finished && this.chapterIndex >= this.chapterCount - 1) { return 100; }
    const end = this.endOffset();
    const within = end > 0 ? Math.min(0.999, this.readOffset / end) : 0;
    return Math.min(99, Math.floor((this.chapterIndex + within) / this.chapterCount * 100));
  }

  override dispose(): void {
    this.revision++;
    this.contentRevision++;
    this.api.cancel();
    this.contentApi.cancel();
    super.dispose();
  }

  private loadChapter(index: number, offset: number): void {
    if (!this.selection) { return; }
    void this.loadChapterContent(this.selection, index, offset);
  }

  private async loadChapterContent(selection: SourceSelection, index: number, offset: number): Promise<void> {
    const chapter = this.chapters[index];
    if (!chapter) { return; }
    this.contentApi.cancel();
    this.contentApi = new SourceApi();
    const token = ++this.contentRevision;
    this.chapterStart = offset;
    this.chapterIndex = index;
    this.chapterTitle = chapter.title;
    this.chapterLoading = true;
    this.chapterError = '';
    this.document = undefined;
    this.clearScrollRestore();
    this.paragraphs = new ParagraphSource();
    this.readOffset = 0;
    this.paragraphIndex = 0;
    this.initialIndex = 0;
    this.pageNumber = 0;
    this.pageCount = 0;
    this.finished = false;
    try {
      const rawText = await this.contentApi.content(selection, chapter);
      if (token !== this.contentRevision) { return; }
      const text = this.contentFilter ? this.contentFilter(rawText) : rawText;
      const document = await ReadingWorker.online(text, chapter.title);
      if (token !== this.contentRevision) { return; }
      if (document.paragraphs.length === 0) { throw new Error('本章暂无内容，请重试或换源'); }
      const start = Math.max(0, Math.min(offset, document.paragraphs[document.paragraphs.length - 1].offset +
        document.paragraphs[document.paragraphs.length - 1].text.length - 1));
      this.document = document;
      this.documentRevision++;
      this.paragraphs = new ParagraphSource(document.paragraphs);
      this.readOffset = start;
      this.lastScrollTurnOffset = start;
      this.paragraphIndex = document.paragraphAt(start);
      this.initialIndex = this.paragraphIndex;
      this.chapterStart = start;
      this.seekRevision++;
      this.chapterLoading = false;
      this.loading = false;
      this.prepareScrollRestore(this.paragraphIndex);
      this.updateProgress();
    } catch (error) {
      if (token !== this.contentRevision) { return; }
      this.chapterError = (error as Error).message || '章节正文加载失败，请重试';
      this.chapterLoading = false;
      this.loading = false;
    }
  }

}
