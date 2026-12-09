import { LibraryStore } from '../../core/library/LibraryStore';
import { ReaderLayout, ReaderLayoutField } from '../../core/library/ReaderLayout';
import { ReaderMode } from '../../core/library/ReaderMode';
import { TextDocument, TextParagraph } from '../../core/library/TextDocument';
import { ReaderType } from '../../core/theme/Tokens';

export class ParagraphSource implements IDataSource {
  private paragraphs: TextParagraph[];
  constructor(paragraphs: TextParagraph[] = []) { this.paragraphs = paragraphs; }
  totalCount(): number { return this.paragraphs.length; }
  getData(index: number): TextParagraph { return this.paragraphs[index]; }
  registerDataChangeListener(_listener: DataChangeListener): void {}
  unregisterDataChangeListener(_listener: DataChangeListener): void {}
}

/**
 * Reading state shared by local books and source chapters: typography, paging
 * position and preference persistence. Content and progress storage stay in
 * the two session owners.
 */
@ObservedV2
export class ReaderSession {
  @Trace loading: boolean = true;
  @Trace error: string = '';
  @Trace saveError: string = '';
  @Trace document: TextDocument | undefined = undefined;
  @Trace documentRevision: number = 0;
  @Trace paragraphs: ParagraphSource = new ParagraphSource();
  @Trace paragraphIndex: number = 0;
  @Trace percentage: number = 0;
  @Trace chapterTitle: string = '正文';
  @Trace chapterIndex: number = 0;
  @Trace fontSize: number = LibraryStore.shared.fontSize;
  @Trace turnMode: ReaderMode = LibraryStore.shared.turnMode;
  @Trace readOffset: number = 0;
  @Trace seekRevision: number = 0;
  @Trace pageNumber: number = 0;
  @Trace pageCount: number = 0;
  @Trace layout: ReaderLayout = LibraryStore.shared.readerLayout;
  @Trace layoutRevision: number = 0;
  initialIndex: number = 0;
  onPageTurn: (pages: number) => void = () => {};
  contentFilter: ((text: string) => string) | undefined = undefined;
  documentTransform: ((document: TextDocument) => TextDocument) | undefined = undefined;
  protected lastScrollTurnOffset: number = -1;
  protected lastVisible: number = 0;
  protected finished: boolean = false;
  protected disposed: boolean = false;
  private saveTimer: number = -1;
  protected suppressScrollUpdateUntil: number = 0;
  protected suppressNextScrollUpdate: boolean = false;
  protected pendingScrollTarget: number = -1;
  protected pendingScrollDocumentRevision: number = -1;
  protected pendingScrollDirection: -1 | 0 | 1 = 0;
  protected completedScrollTarget: number = -1;
  protected completedScrollUntil: number = 0;
  protected completedScrollDirection: -1 | 0 | 1 = 0;
  protected expiredScrollTarget: number = -1;
  protected expiredScrollDirection: -1 | 0 | 1 = 0;
  protected expiredScrollUntil: number = 0;
  protected seekAuthoritative: boolean = false;

  protected endOffset(): number {
    const paragraphs = this.document?.paragraphs;
    if (!paragraphs || paragraphs.length === 0) { return 0; }
    const last = paragraphs[paragraphs.length - 1];
    return last.offset + last.text.length;
  }

  /** Local books derive the label from the document; source sessions know their catalog. */
  protected updateChapterLabel(): void {}
  protected calculatePercentage(): number { return 0; }

  protected updateProgress(): void {
    if (!this.document) { return; }
    this.updateChapterLabel();
    this.percentage = this.calculatePercentage();
    if (this.saveTimer !== -1) { clearTimeout(this.saveTimer); }
    this.saveTimer = setTimeout(() => { this.savePosition(); }, 500);
  }

  updatePosition(start: number, end: number, sourceDocumentRevision?: number): void {
    if (this.disposed || this.turnMode !== ReaderMode.Scroll ||
      (sourceDocumentRevision !== undefined && sourceDocumentRevision !== this.documentRevision)) { return; }
    const paragraphCount = this.document?.paragraphs.length ?? 0;
    if (this.pendingScrollTarget >= 0) {
      if (this.pendingScrollDocumentRevision !== this.documentRevision ||
        this.pendingScrollTarget >= paragraphCount) {
        this.clearScrollRestore();
      } else if (Date.now() >= this.suppressScrollUpdateUntil) {
        this.failScrollRestore(Date.now() + 500);
      }
    }
    let completedThisCallback = false;
    if (this.pendingScrollTarget >= 0) {
      if (start <= this.pendingScrollTarget && end >= this.pendingScrollTarget) {
        this.completeScrollRestore();
        completedThisCallback = true;
      } else {
        return;
      }
    }
    if (!completedThisCallback && this.completedScrollTarget >= 0 && Date.now() < this.completedScrollUntil) {
      const oppositeScroll = this.completedScrollDirection < 0 && start > this.completedScrollTarget ||
        this.completedScrollDirection > 0 && start < this.completedScrollTarget;
      if (oppositeScroll) { return; }
      this.clearScrollRestore(true);
    } else if (!completedThisCallback && this.completedScrollTarget >= 0) {
      this.clearScrollRestore(true);
    }
    if (this.expiredScrollTarget >= 0) {
      if (Date.now() >= this.expiredScrollUntil) {
        this.clearScrollRestore(true);
      } else if (start <= this.expiredScrollTarget && end >= this.expiredScrollTarget) {
        this.clearScrollRestore(true);
      } else {
        const oppositeScroll = this.expiredScrollDirection < 0 && start > this.expiredScrollTarget ||
          this.expiredScrollDirection > 0 && start < this.expiredScrollTarget;
        if (oppositeScroll) { return; }
        this.clearScrollRestore(true);
      }
    }
    if (Date.now() < this.suppressScrollUpdateUntil || this.suppressNextScrollUpdate) {
      this.suppressNextScrollUpdate = false;
      return;
    }
    if (this.seekAuthoritative) {
      this.lastVisible = end;
      return;
    }
    if (!this.document || this.document.paragraphs.length === 0) { return; }
    this.paragraphIndex = Math.max(0, Math.min(start, this.document.paragraphs.length - 1));
    this.lastVisible = end;
    this.readOffset = this.document.paragraphs[this.paragraphIndex].offset;
    if (this.lastScrollTurnOffset < 0) {
      this.lastScrollTurnOffset = this.readOffset;
    } else {
      const moved = Math.abs(this.readOffset - this.lastScrollTurnOffset);
      if (moved >= 600) {
        const pages = Math.max(1, Math.floor(moved / 600));
        this.lastScrollTurnOffset = this.readOffset;
        this.onPageTurn(pages);
      }
    }
    this.finished = !this.loading && this.lastVisible === this.document.paragraphs.length - 1;
    this.updateProgress();
  }

  updatePagedPosition(offset: number, lastParagraph: number, finalPage: boolean,
    pageNumber: number, pageCount: number): void {
    if (this.disposed || !this.document || this.turnMode === ReaderMode.Scroll) { return; }
    const turned = this.pageNumber > 0 && offset !== this.readOffset;
    this.readOffset = offset;
    this.lastScrollTurnOffset = offset;
    this.paragraphIndex = this.document.paragraphAt(offset);
    this.lastVisible = lastParagraph;
    this.finished = finalPage;
    this.pageNumber = pageNumber;
    this.pageCount = pageCount;
    this.updateProgress();
    if (turned) { this.onPageTurn(1); }
  }

  seek(offset: number, finished: boolean = false): void {
    if (!this.document || !Number.isFinite(offset)) { return; }
    this.readOffset = Math.max(0, Math.min(offset, this.endOffset()));
    this.lastScrollTurnOffset = this.readOffset;
    this.paragraphIndex = this.document.paragraphAt(this.readOffset);
    this.initialIndex = this.paragraphIndex;
    this.finished = finished;
    this.prepareScrollRestore(this.paragraphIndex);
    this.seekAuthoritative = this.turnMode === ReaderMode.Scroll;
    this.updateProgress();
    this.seekRevision++;
  }

  protected prepareScrollRestore(target: number = this.paragraphIndex): void {
    const paragraphCount = this.document?.paragraphs.length ?? 0;
    if (this.turnMode !== ReaderMode.Scroll || target < 0 || target >= paragraphCount) {
      this.clearScrollRestore();
      return;
    }
    this.suppressScrollUpdateUntil = Date.now() + 500;
    this.suppressNextScrollUpdate = true;
    this.pendingScrollTarget = target;
    this.pendingScrollDocumentRevision = this.documentRevision;
    const direction = target - this.lastVisible;
    this.pendingScrollDirection = direction > 0 ? 1 : direction < 0 ? -1 : 0;
    this.completedScrollTarget = -1;
    this.completedScrollUntil = 0;
    this.completedScrollDirection = 0;
    this.expiredScrollTarget = -1;
    this.expiredScrollDirection = 0;
    this.expiredScrollUntil = 0;
  }

  protected clearScrollRestore(keepSeek: boolean = false): void {
    this.pendingScrollTarget = -1;
    this.pendingScrollDocumentRevision = -1;
    this.pendingScrollDirection = 0;
    this.completedScrollTarget = -1;
    this.completedScrollUntil = 0;
    this.completedScrollDirection = 0;
    this.expiredScrollTarget = -1;
    this.expiredScrollDirection = 0;
    this.expiredScrollUntil = 0;
    this.suppressScrollUpdateUntil = 0;
    this.suppressNextScrollUpdate = false;
    if (!keepSeek) { this.seekAuthoritative = false; }
  }

  markScrollUserInteraction(): void {
    if (this.turnMode !== ReaderMode.Scroll) { return; }
    this.clearScrollRestore();
  }

  protected failScrollRestore(graceDeadline: number): void {
    const target = this.pendingScrollTarget;
    const direction = this.pendingScrollDirection;
    this.pendingScrollTarget = -1;
    this.pendingScrollDocumentRevision = -1;
    this.pendingScrollDirection = 0;
    this.completedScrollTarget = -1;
    this.completedScrollUntil = 0;
    this.completedScrollDirection = 0;
    this.expiredScrollTarget = target;
    this.expiredScrollDirection = direction;
    this.expiredScrollUntil = graceDeadline;
    this.suppressScrollUpdateUntil = 0;
    this.suppressNextScrollUpdate = false;
  }

  protected completeScrollRestore(): void {
    const target = this.pendingScrollTarget;
    const direction = this.pendingScrollDirection;
    this.pendingScrollTarget = -1;
    this.pendingScrollDocumentRevision = -1;
    this.pendingScrollDirection = 0;
    this.completedScrollTarget = target;
    this.completedScrollUntil = Date.now() + 250;
    this.completedScrollDirection = direction;
    this.expiredScrollTarget = -1;
    this.expiredScrollDirection = 0;
    this.expiredScrollUntil = 0;
    this.suppressScrollUpdateUntil = 0;
    this.suppressNextScrollUpdate = false;
  }

  /** Whole-book progress from the paging panel; each session maps it to its own content. */
  seekPercentage(_value: number): void {}

  async savePosition(): Promise<void> {}

  async setFontSize(size: number): Promise<void> {
    this.fontSize = size;
    try {
      await LibraryStore.shared.saveFontSize(size);
    } catch (_error) {
      this.saveError = '字号保存失败';
    }
  }

  async setTurnMode(mode: ReaderMode): Promise<void> {
    if (mode === this.turnMode) { return; }
    this.initialIndex = this.paragraphIndex;
    this.pageNumber = 0;
    this.pageCount = 0;
    this.turnMode = mode;
    if (mode === ReaderMode.Scroll) { this.prepareScrollRestore(this.paragraphIndex); }
    else { this.clearScrollRestore(); }
    try {
      await LibraryStore.shared.saveReaderMode(mode);
    } catch (_error) {
      this.saveError = '翻页设置保存失败';
    }
  }

  async setLayout(field: ReaderLayoutField, value: number): Promise<void> {
    this.layout.set(field, value);
    this.layoutRevision++;
    await this.saveLayout();
  }

  async resetLayout(): Promise<void> {
    this.layout.reset();
    this.fontSize = ReaderType.defaultSize;
    this.layoutRevision++;
    await this.setFontSize(ReaderType.defaultSize);
    await this.saveLayout();
  }

  private async saveLayout(): Promise<void> {
    try {
      await LibraryStore.shared.saveReaderLayout(this.layout);
    } catch (_error) {
      this.saveError = '排版设置保存失败';
    }
  }

  dispose(): void {
    this.disposed = true;
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    this.savePosition();
  }
}
