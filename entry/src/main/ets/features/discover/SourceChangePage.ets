import { SourceSelection, SourceChapter, SourceReaderTarget } from '../../core/sources/SourceModels';
import { SourceAlternatives, SourceAlternative, SourceAlternativeCheck,
  SourceAlternativeError } from '../../core/sources/SourceAlternatives';
import { SourceHealth, SourceHealthStage } from '../../core/sources/SourceHealth';
import { SourceHealthStore } from '../../core/sources/SourceHealthStore';
import { SourceStore } from '../../core/sources/SourceStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';

const contentWidth: number = 720;

/**
 * Source replacement page.
 *
 * Mirrors the Flutter flow: a dedicated page with two steps. The first lists same-title
 * candidates found in other sources; the second proves the chosen candidate is actually
 * readable (catalog + chapter count) before handing the reader over. Migrating into
 * another dead source is worse than staying put, so the check is mandatory.
 */
@ComponentV2
export struct SourceChangePage {
  @Param contentInset: number = Spacing.lg;
  @Param selection: SourceSelection | undefined = undefined;
  @Param chapterIndex: number = -1;
  @Param chapterTitle: string = '';
  @Param knownCatalog: SourceChapter[] = [];

  @Local query: string = '';
  @Local candidates: SourceAlternative[] = [];
  @Local loading: boolean = false;
  @Local searched: boolean = false;
  @Local error: string = '';
  @Local checking: boolean = false;
  @Local checkError: string = '';
  @Local checked: SourceAlternativeCheck | undefined = undefined;

  private finder: SourceAlternatives | undefined = undefined;
  private revision: number = 0;

  aboutToAppear(): void {
    const selection = this.selection;
    if (!selection) { return; }
    // The reader already knows the title; searching it immediately saves a keystroke.
    this.query = selection.book.title;
    this.search();
  }

  aboutToDisappear(): void {
    this.revision++;
    this.finder?.cancel();
    this.finder = undefined;
  }

  private toast(message: string): void {
    AppFeedback.show(this.getUIContext(), message);
  }

  private async search(): Promise<void> {
    const selection = this.selection;
    if (!selection || this.loading) { return; }
    const revision = ++this.revision;
    this.finder?.cancel();
    const finder = new SourceAlternatives(SourceStore.shared);
    this.finder = finder;
    this.loading = true; this.error = ''; this.searched = true;
    this.candidates = []; this.checked = undefined; this.checkError = '';
    try {
      const found = await finder.find(selection);
      if (this.revision !== revision) { return; }
      this.candidates = found;
    } catch (error) {
      if (this.revision === revision) { this.error = (error as Error).message || '搜索失败，请重试'; }
    } finally {
      if (this.revision === revision) { this.loading = false; }
    }
  }

  /** Step two: prove the candidate serves a catalog before offering the hand-over. */
  private async verify(alternative: SourceAlternative): Promise<void> {
    if (this.checking) { return; }
    const finder = this.finder;
    if (!finder) { return; }
    const revision = ++this.revision;
    this.checking = true; this.checkError = ''; this.checked = undefined;
    try {
      const result = await finder.verify(alternative);
      if (this.revision !== revision) { return; }
      this.checked = result;
      SourceHealthStore.shared.record(alternative.selection.source.key, SourceHealth.healthy,
        SourceHealthStage.catalog, 'ok').catch((): void => {});
    } catch (error) {
      // Record the observation so the source list reflects it on the next visit.
      SourceHealthStore.shared.record(alternative.selection.source.key, SourceHealth.unreachable,
        SourceHealthStage.catalog, '').catch((): void => {});
      if (this.revision !== revision) { return; }
      const failure = error instanceof SourceAlternativeError ? error.message :
        ((error as Error).message || '目标书源暂时无法读取');
      this.checkError = failure;
    } finally {
      if (this.revision === revision) { this.checking = false; }
    }
  }

  private matchedChapterIndex(checked: SourceAlternativeCheck): number {
    return SourceAlternatives.matchChapterIndex(checked.catalog, this.chapterTitle, this.chapterIndex);
  }

  private openReader(): void {
    const checked = this.checked;
    if (!checked) { return; }
    const targetIndex = this.matchedChapterIndex(checked);
    // Replace this page: the reader below should own the new session, and going back
    // must not return to a stale source-change screen.
    AppRouter.pop();
    AppRouter.push(RouteName.onlineReader,
      new SourceReaderTarget(checked.alternative.selection, targetIndex, checked.catalog));
  }

  private horizontalInset(): number { return Math.max(this.contentInset, Spacing.lg); }

  @Builder
  headerCard() {
    Column({ space: Spacing.md }) {
      Text(this.selection?.book.title ?? '换源').fontSize(Type.title)
        .fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      Row({ space: Spacing.sm }) {
        Column({ space: 2 }) {
          Text('当前书源').fontSize(Type.caption).fontColor(Palette.textTertiary)
          Text(this.selection?.source.name ?? '未知').fontSize(Type.label)
            .fontColor(Palette.textPrimary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(Size.smallIcon)
          .fontColor([Palette.accent])
        Column({ space: 2 }) {
          Text('目标书源').fontSize(Type.caption).fontColor(Palette.textTertiary)
          Text(this.checked?.alternative.sourceName ?? '未选择').fontSize(Type.label)
            .fontColor(this.checked ? Palette.textPrimary : Palette.textTertiary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.chapterIndex >= 0) {
        Text(this.chapterTitle ? `当前读到：${this.chapterTitle}（第 ${this.chapterIndex + 1} 章）` :
          `当前读到第 ${this.chapterIndex + 1} 章`).fontSize(Type.caption)
          .fontColor(Palette.textSecondary).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      }
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface)
      .borderRadius(Radius.card).alignItems(HorizontalAlign.Start)
  }

  @Builder
  searchRow() {
    Row({ space: Spacing.sm }) {
      Search({ value: this.query, placeholder: '搜索书名' }).maxLength(200)
        .height(Size.search).layoutWeight(1).textFont({ size: Type.label })
        .placeholderFont({ size: Type.label }).fontColor(Palette.textPrimary)
        .placeholderColor(Palette.textSecondary).backgroundColor(Palette.surface)
        .borderRadius(Radius.pill).searchButton('搜索')
        .onChange((value: string) => { this.query = value; })
        .onSubmit(() => { this.search(); })
    }.width('100%')
  }

  @Builder
  candidateRow(alternative: SourceAlternative) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Spacing.md }) {
        Column({ space: Spacing.xs }) {
          Text(alternative.selection.book.title).fontSize(Type.body)
            .fontColor(Palette.textPrimary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          Text(alternative.selection.book.author).fontSize(Type.label)
            .fontColor(Palette.textSecondary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          Text(alternative.sourceName).fontSize(Type.caption).fontColor(Palette.accent)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.smallIcon)
          .fontColor([Palette.textTertiary])
      }.width('100%').padding(Spacing.md)
    }.width('100%').backgroundColor(Palette.surfaceAlt).borderRadius(Radius.card)
      .enabled(!this.checking)
      .accessibilityText(`检查 ${alternative.sourceName}`)
      .onClick(() => { this.verify(alternative); })
  }

  @Builder
  checkPanel() {
    Column({ space: Spacing.sm }) {
      Text('目录校验').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      if (this.checking) {
        Row({ space: Spacing.sm }) {
          LoadingProgress().width(Size.smallIcon).height(Size.smallIcon)
          Text('正在确认目录…').fontSize(Type.label).fontColor(Palette.textSecondary)
        }.width('100%')
      } else if (this.checkError) {
        Text(this.checkError).fontSize(Type.label).fontColor(Palette.warning).width('100%')
      } else if (this.checked) {
        Text('目录可用').fontSize(Type.label).fontColor(Palette.accent).width('100%')
        Text(`共 ${this.checked.chapters} 章 · ${this.checked.firstChapterTitle}`)
          .fontSize(Type.caption).fontColor(Palette.textSecondary).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        if (this.checked.catalog.length > 0 && (this.chapterIndex >= 0 || !!this.chapterTitle)) {
          Text(`将续读：${this.checked.catalog[this.matchedChapterIndex(this.checked)].title}`)
            .fontSize(Type.caption).fontColor(Palette.accent).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }
      } else {
        Text('点击下方书源以验证目录')
          .fontSize(Type.label).fontColor(Palette.textTertiary).width('100%')
      }
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface)
      .borderRadius(Radius.card).alignItems(HorizontalAlign.Start)
  }

  @Builder
  body() {
    Column({ space: Spacing.md }) {
      this.headerCard()
      this.searchRow()
      this.checkPanel()
      if (this.loading) {
        Column({ space: Spacing.sm }) {
          LoadingProgress().width(Size.iconButton).height(Size.iconButton)
          Text('正在搜索其他书源…').fontSize(Type.label).fontColor(Palette.textSecondary)
        }.width('100%').padding(Spacing.xl)
      } else if (this.error) {
        Text(this.error).fontSize(Type.label).fontColor(Palette.textSecondary)
          .width('100%').padding(Spacing.lg)
      } else if (this.searched && this.candidates.length === 0) {
        Text('未在其他书源找到同名书籍，可修改书名重试或启用更多书源')
          .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%').padding(Spacing.lg)
      }
      ForEach(this.candidates, (alternative: SourceAlternative) => {
        this.candidateRow(alternative)
      }, (alternative: SourceAlternative) => alternative.key)
      if (this.checked) {
        // Primary action follows the project convention: native Button foreground so the
        // contrast is correct in both light and dark appearance.
        Button('切换并阅读').width('100%').height(Size.minimumTouch)
          .backgroundColor(Palette.accent).fontSize(Type.body)
          .onClick(() => { this.openReader(); })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    AppPage({ title: '换源', contentInsetOverride: 0, contentPaddingTop: 0, bottomPadding: 0 }) {
      Column() {
        Column() { this.body() }.width('100%').constraintSize({ maxWidth: contentWidth })
          .padding({ left: this.horizontalInset(), right: this.horizontalInset(), top: Spacing.lg, bottom: Spacing.xxl })
      }.width('100%').alignItems(HorizontalAlign.Center)
    }
  }
}
