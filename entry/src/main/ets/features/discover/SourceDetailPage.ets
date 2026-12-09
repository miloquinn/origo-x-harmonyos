import { common } from '@kit.AbilityKit';
import { SourceSelection, SourceChapter, SourceBook, SourceReaderTarget } from '../../core/sources/SourceModels';
import { SourceBookPresentation, SourceDetailField } from '../../core/sources/SourceBookPresentation';
import { SourceDetailViewModel } from './SourceDetailViewModel';
import { SourceDetailActionButton, SourceDetailInfoRow } from './SourceDetailControls';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { ExpandableTextBlock } from '../../core/widgets/ExpandableTextBlock';
import { DefaultCoverStyle } from '../../core/widgets/book/DefaultCoverStyle';
import { GlassBarStyle } from '../../core/theme/GlassModifiers';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';

const contentWidth: number = 752;
const actionHeight: number = 56;
const actionDockHeight: number = actionHeight + Spacing.md + Spacing.lg + Spacing.xl;

@ComponentV2
export struct SourceDetailPage {
  @Param contentInset: number = Spacing.lg;
  @Param selection: SourceSelection | undefined = undefined;
  @Local vm: SourceDetailViewModel = new SourceDetailViewModel();
  @Local showCatalog: boolean = false;
  private pendingChapter: number = -1;
  private presentationKey: string = '';
  private presentationValue: SourceBookPresentation =
    new SourceBookPresentation(new SourceBook({ id: 'empty', title: '书籍详情' }));
  private dockStyle: GlassBarStyle = new GlassBarStyle();

  aboutToAppear(): void {
    if (this.selection) { this.vm.load(this.selection); }
  }
  aboutToDisappear(): void { this.vm.dispose(); }

  private book(): SourceBook | undefined { return this.vm.book ?? this.selection?.book; }
  private presentation(): SourceBookPresentation {
    const book = this.book();
    const key = book ? `${book.id}\n${book.author}\n${book.description}` : '';
    if (key !== this.presentationKey) {
      this.presentationKey = key;
      this.presentationValue = book ? new SourceBookPresentation(book) : this.presentationValue;
    }
    return this.presentationValue;
  }
  private title(): string {
    return this.book()?.title ?? (this.presentation().value(SourceDetailField.originalTitle) || '书籍详情');
  }
  private author(): string {
    const raw = this.book()?.author ?? '';
    const parsed = this.presentation().value(SourceDetailField.author);
    return raw.trim() && raw.trim() !== '未知作者' ? raw : (parsed || raw);
  }
  private sourceLabel(): string {
    return this.presentation().value(SourceDetailField.source) || this.selection?.source.name || '';
  }
  private latestChapter(): string {
    const chapters = this.vm.chapters;
    return chapters.length > 0 ? chapters[chapters.length - 1].title : '';
  }
  private canAdd(): boolean {
    return !!this.selection && !this.vm.loading && !this.vm.downloading &&
      !this.vm.localBookId && this.vm.chapters.length > 0;
  }
  private canRead(): boolean {
    return !!this.selection && !this.vm.downloading;
  }
  private shelfLabel(): string {
    if (this.vm.localBookId) { return '已在书库'; }
    if (this.vm.downloading) { return '保存中…'; }
    return '加入书库';
  }
  private readLabel(): string {
    return this.vm.downloading ? '保存中…' : '阅读';
  }
  private readIcon(): Resource {
    return this.vm.localBookId ? $r('sys.symbol.book') : $r('sys.symbol.play_fill');
  }
  private horizontalInset(): number { return this.contentInset; }
  private dockSpace(): number { return actionDockHeight + ResponsiveLayout.safeBottomVp; }
  private coverStyle(): DefaultCoverStyle { return DefaultCoverStyle.forBook(this.title(), this.author()); }

  private addInfo(rows: [string, string][], label: string, value: string): void {
    const clean = value.trim();
    if (clean) { rows.push([label, clean]); }
  }
  private infoRows(): [string, string][] {
    const rows: [string, string][] = [];
    const presentation = this.presentation();
    const bookTitle = this.title().trim();
    const original = presentation.value(SourceDetailField.originalTitle);
    if (original.trim() !== bookTitle) { this.addInfo(rows, '原名', original); }
    const alternate = presentation.value(SourceDetailField.alternateTitle);
    if (alternate.trim() !== bookTitle) { this.addInfo(rows, '别名', alternate); }
    this.addInfo(rows, '主角', presentation.value(SourceDetailField.characters));
    this.addInfo(rows, '发布时间', presentation.value(SourceDetailField.startedAt));
    this.addInfo(rows, '在读', SourceBookPresentation.readers(presentation.value(SourceDetailField.readers)));
    this.addInfo(rows, '状态',
      presentation.value(SourceDetailField.availability) || presentation.value(SourceDetailField.status));
    this.addInfo(rows, '字数', presentation.value(SourceDetailField.wordCount));
    this.addInfo(rows, '标签', presentation.value(SourceDetailField.tags));
    if (this.vm.chapters.length === 0) {
      this.addInfo(rows, '更新', presentation.value(SourceDetailField.updatedAt));
    }
    return rows;
  }
  private provenanceRows(): [string, string][] {
    const rows: [string, string][] = [];
    const sourceName = this.selection?.source.name ?? '';
    this.addInfo(rows, '书源', sourceName);
    const contentSource = this.presentation().value(SourceDetailField.source);
    if (contentSource.trim() !== sourceName.trim()) { this.addInfo(rows, '内容来源', contentSource); }
    return rows;
  }

  private toast(message: string): void {
    AppFeedback.show(this.getUIContext(), message);
  }
  /** A saved copy opens the offline reader; a chosen source chapter always opens online. */
  private openReader(index: number = -1): void {
    if (!this.selection) { return; }
    if (index < 0 && this.vm.localBookId) {
      AppRouter.push(RouteName.reader, this.vm.localBookId);
      return;
    }
    const book = this.book() ?? this.selection.book;
    AppRouter.push(RouteName.onlineReader,
      new SourceReaderTarget(new SourceSelection(this.selection.source, book), index, this.vm.chapters));
  }
  private async save(): Promise<void> {
    if (!this.selection || !this.canAdd()) { return; }
    await this.vm.save(this.getUIContext().getHostContext() as common.UIAbilityContext, this.selection);
    if (this.vm.localBookId) { this.toast('已加入书库'); }
    else if (this.vm.error) { this.toast(this.vm.error); }
  }

  @Builder
  catalogSheet() {
    List({ space: Spacing.xs }) {
      LazyForEach(this.vm.chapterSource, (chapter: SourceChapter, index: number) => {
        ListItem() {
          Button({ type: ButtonType.Normal }) {
            Text(`${index + 1}. ${chapter.title}`).fontSize(Type.body).fontColor(Palette.textPrimary)
              .textAlign(TextAlign.Start).width('100%').padding(Spacing.md)
          }.width('100%').backgroundColor(Color.Transparent)
            .onClick(() => { this.pendingChapter = index; this.showCatalog = false; })
        }
      }, (chapter: SourceChapter) => chapter.id)
    }.width('100%').height('100%').padding(Spacing.lg).scrollBar(BarState.On)
  }

  @Builder
  cover() {
    if (this.book()?.coverUrl) {
      Image(this.book()?.coverUrl).width(Size.continueCover * 1.5).height(Size.continueCover * 2.25)
        .objectFit(ImageFit.Cover).borderRadius(Radius.cover)
        .border({ width: 0.5, color: Palette.hairline })
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        Rect().width('6%').height('100%').fill(this.coverStyle().accent).opacity(0.35)
        Column({ space: 6 }) {
          Rect().width(18).height(2).fill(this.coverStyle().accent)
          Text(this.title())
            .fontSize(Type.label).fontWeight(FontWeight.Medium).fontColor(this.coverStyle().ink)
            .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }.alignItems(HorizontalAlign.Start).padding({ left: 14, right: 10, top: 14 }).width('100%')
      }.width(Size.continueCover * 1.5).height(Size.continueCover * 2.25)
        .backgroundColor(this.coverStyle().paper).borderRadius(Radius.cover)
        .border({ width: 0.5, color: Palette.hairline }).clip(true)
    }
  }

  @Builder
  hero() {
    Row({ space: Spacing.lg }) {
      this.cover()
      Column({ space: Spacing.sm }) {
        Text(this.title()).fontSize(Type.headline).fontWeight(FontWeight.Bold)
          .fontColor(Palette.textPrimary).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.author()).fontSize(Type.label).fontColor(Palette.textSecondary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        Text(this.sourceLabel()).fontSize(Type.caption).fontColor(Palette.accent)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        Blank().layoutWeight(1)
        if (this.vm.chapters.length > 0) {
          Text(`${this.vm.chapters.length} 章`).fontSize(Type.caption).fontColor(Palette.textTertiary)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).height(Size.continueCover * 2.25)
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
      .border({ width: 0.5, color: Palette.cardBorder })
      .alignItems(VerticalAlign.Top)
  }

  @Builder
  catalogCard() {
    if (this.vm.chapters.length > 0) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: Spacing.md }) {
          Column({ space: Spacing.xs }) {
            Text('目录').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
            Text(this.latestChapter()).fontSize(Type.body).fontColor(Palette.textPrimary)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text(`${this.vm.chapters.length} 章`).fontSize(Type.caption).fontColor(Palette.textTertiary)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.smallIcon).fontColor([Palette.textTertiary])
        }.width('100%').padding(Spacing.lg)
      }.width('100%').backgroundColor(Palette.surface).borderRadius(Radius.card)
        .border({ width: 0.5, color: Palette.cardBorder })
        .accessibilityText('打开目录').onClick(() => { this.showCatalog = true; })
    }
  }

  @Builder
  descriptionCard() {
    Column({ space: Spacing.md }) {
      Text('简介').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      if (this.presentation().synopsis.trim()) {
        ExpandableTextBlock({ text: this.presentation().synopsis, copyable: true })
      } else {
        Text('暂无简介').fontSize(Type.body).fontColor(Palette.textSecondary).width('100%')
      }
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
      .border({ width: 0.5, color: Palette.cardBorder })
      .alignItems(HorizontalAlign.Start)
  }

  @Builder
  metadataCard() {
    if (this.infoRows().length > 0 || this.provenanceRows().length > 0 ||
      this.presentation().value(SourceDetailField.copyright).trim() || this.presentation().supplement.trim()) {
      Column({ space: Spacing.md }) {
        if (this.infoRows().length > 0) {
          Text('书籍信息').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
          ForEach(this.infoRows(), (row: [string, string]) => {
            SourceDetailInfoRow({ label: row[0], value: row[1] })
          }, (row: [string, string]) => `${row[0]}|${row[1]}`)
        }
        if (this.provenanceRows().length > 0 || this.presentation().value(SourceDetailField.copyright).trim()) {
          if (this.infoRows().length > 0) { Divider().color(Palette.hairline) }
          Text('来源与版权').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
          ForEach(this.provenanceRows(), (row: [string, string]) => {
            SourceDetailInfoRow({ label: row[0], value: row[1] })
          }, (row: [string, string]) => `${row[0]}|${row[1]}`)
          if (this.presentation().value(SourceDetailField.copyright).trim()) {
            Text(this.presentation().value(SourceDetailField.copyright)).fontSize(Type.label)
              .fontColor(Palette.textSecondary).lineHeight(Type.label * 1.7).width('100%')
              .copyOption(CopyOptions.LocalDevice)
          }
        }
        if (this.presentation().supplement.trim()) {
          if (this.infoRows().length > 0 || this.provenanceRows().length > 0 ||
            this.presentation().value(SourceDetailField.copyright).trim()) {
            Divider().color(Palette.hairline)
          }
          Text('补充信息').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
          ExpandableTextBlock({ text: this.presentation().supplement, copyable: true })
        }
      }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
        .border({ width: 0.5, color: Palette.cardBorder })
        .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  errorCard() {
    Column({ space: Spacing.md }) {
      Text(this.vm.error).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      if (this.vm.chapters.length === 0) {
        Button('重新加载').height(Size.minimumTouch)
          .onClick(() => { if (this.selection) { this.vm.load(this.selection); } })
      }
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
      .alignItems(HorizontalAlign.Start)
  }

  @Builder
  content() {
    Column({ space: Spacing.lg }) {
      this.hero()
      this.catalogCard()
      if (this.vm.loading) {
        Column({ space: Spacing.md }) {
          LoadingProgress().width(Size.iconButton).height(Size.iconButton)
          Text('正在读取目录…').fontSize(Type.label).fontColor(Palette.textSecondary)
        }.width('100%').padding(Spacing.xxl)
      }
      if (this.vm.error) { this.errorCard() }
      this.descriptionCard()
      this.metadataCard()
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  downloadProgress() {
    Column({ space: Spacing.sm }) {
      Row({ space: Spacing.md }) {
        Text(`正在保存 ${this.vm.completed} / ${this.vm.chapters.length} 章`)
          .fontSize(Type.label).fontColor(Palette.textPrimary).layoutWeight(1)
        Button('取消').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
          .fontSize(Type.label).onClick(() => { this.vm.cancelDownload(); })
      }.width('100%')
      Progress({ value: this.vm.completed, total: Math.max(this.vm.chapters.length, 1), type: ProgressType.Linear })
        .color(Palette.accent).backgroundColor(Palette.surfaceAlt).width('100%')
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
  }

  @Builder
  actionDock() {
    Column({ space: Spacing.md }) {
      if (this.vm.downloading) { this.downloadProgress() }
      Row({ space: Spacing.md }) {
        SourceDetailActionButton({ primary: false, flexWeight: 5, label: this.shelfLabel(),
          icon: this.vm.localBookId ? $r('sys.symbol.checkmark') : $r('sys.symbol.bookshelf'),
          active: this.canAdd(), onActivate: () => { this.save(); } })
        SourceDetailActionButton({ primary: true, flexWeight: 6, label: this.readLabel(), icon: this.readIcon(),
          active: this.canRead(), onActivate: () => { this.openReader(); } })
      }.width('100%').alignItems(VerticalAlign.Center)
    }.width('100%').constraintSize({ maxWidth: contentWidth })
      .padding({ left: this.horizontalInset(), right: this.horizontalInset(), top: Spacing.md,
        bottom: ResponsiveLayout.safeBottomVp + Spacing.lg })
  }

  build() {
    AppPage({ title: '书籍详情', scrollable: false, edgeToEdgeContent: true, maxWidth: contentWidth }) {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column() {
            Column() {
              this.content()
            }.width('100%').constraintSize({ maxWidth: contentWidth })
              .padding({
                left: this.horizontalInset(),
                right: this.horizontalInset(),
                top: Size.navigationCompact + Spacing.lg,
                bottom: this.dockSpace()
              })
          }.width('100%').alignItems(HorizontalAlign.Center)
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        Column() { this.actionDock() }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .attributeModifier(this.dockStyle)
      }.width('100%').height('100%')
        .bindSheet($$this.showCatalog, this.catalogSheet(), NativeUI.sheetOptions('目录', undefined, () => {
          if (this.pendingChapter >= 0) { const index = this.pendingChapter; this.pendingChapter = -1; this.openReader(index); }
        }))
    }
  }
}
