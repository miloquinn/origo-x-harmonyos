import { BookItem } from '../../core/library/BookItem';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ReaderMode } from '../../core/library/ReaderMode';
import { TextChapter } from '../../core/library/TextDocument';
import { ParagraphSource, ReaderSession } from './ReaderSession';

export class ChapterSource implements IDataSource {
  private chapters: TextChapter[];
  constructor(chapters: TextChapter[] = []) { this.chapters = chapters; }
  totalCount(): number { return this.chapters.length; }
  getData(index: number): TextChapter { return this.chapters[index]; }
  registerDataChangeListener(_listener: DataChangeListener): void {}
  unregisterDataChangeListener(_listener: DataChangeListener): void {}
}

@ObservedV2
export class ReaderViewModel extends ReaderSession {
  @Trace book: BookItem | undefined = undefined;
  @Trace chapters: ChapterSource = new ChapterSource();
  private loadRevision: number = 0;

  async load(id: string): Promise<void> {
    this.loading = true;
    const revision = ++this.loadRevision;
    try {
      this.book = LibraryStore.shared.find(id);
      if (!this.book) {
        throw new Error('找不到这本书，请返回重新导入');
      }
      const rawDocument = await LibraryStore.shared.readBook(id);
      if (revision !== this.loadRevision) { return; }
      const document = this.documentTransform ? this.documentTransform(rawDocument) : rawDocument;
      this.document = document;
      this.documentRevision++;
      this.initialIndex = document.paragraphAt(this.book.readOffset);
      this.readOffset = this.book.readOffset;
      this.lastScrollTurnOffset = this.book.readOffset;
      this.paragraphIndex = this.initialIndex;
      this.paragraphs = new ParagraphSource(document.paragraphs);
      this.chapters = new ChapterSource(document.chapters);
      this.prepareScrollRestore(this.initialIndex);
      this.updateProgress();
    } catch (error) {
      if (revision !== this.loadRevision) { return; }
      this.error = (error as Error).message || '无法打开这本书，请重新导入';
    } finally {
      if (revision === this.loadRevision) { this.loading = false; }
    }
  }

  protected override updateChapterLabel(): void {
    if (!this.document) { return; }
    for (let index: number = 0; index < this.document.chapters.length; index++) {
      const chapter: TextChapter = this.document.chapters[index];
      if (chapter.paragraphIndex > this.paragraphIndex) { break; }
      this.chapterTitle = chapter.title;
      this.chapterIndex = index;
    }
  }

  protected override calculatePercentage(): number {
    if (!this.book) { return 0; }
    return this.finished ? 100 : Math.min(99, Math.round(this.readOffset / this.book.characterCount * 100));
  }

  override seekPercentage(value: number): void {
    if (!this.book) { return; }
    const percent = Math.max(0, Math.min(100, value));
    this.seek(this.book.characterCount * percent / 100, percent >= 100);
  }

  override async savePosition(): Promise<void> {
    if (!this.book || !this.document) { return; }
    try {
      await LibraryStore.shared.savePosition(this.book.id, this.readOffset, this.finished);
      this.saveError = '';
    } catch (_error) {
      this.saveError = '阅读进度保存失败，请检查存储空间';
    }
  }

  override dispose(): void {
    this.loadRevision++;
    super.dispose();
  }
}
