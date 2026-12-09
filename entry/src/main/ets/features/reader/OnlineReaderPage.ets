import { common } from '@kit.AbilityKit';
import { AppEnv } from '../../app/AppEnv';
import { ReplaceRulesStore } from '../../core/content/ReplaceRulesStore';
import { FontDomain } from '../../core/fonts/FontCatalog';
import { FontStore } from '../../core/fonts/FontStore';
import { ReaderMode } from '../../core/library/ReaderMode';
import { TextParagraph } from '../../core/library/TextDocument';
import {
  DEFAULT_NOTE_COLOR,
  NOTE_COLOR_PRESETS,
  NoteColorOption
} from '../../core/reading/ReadingNoteModels';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { SourceChangeTarget, SourceChapter, SourceReaderTarget } from '../../core/sources/SourceModels';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Palette, Radius, ReaderLayoutLimits, ReaderType, Size, Spacing, Type } from '../../core/theme/Tokens';
import { OnlineReaderViewModel } from './OnlineReaderViewModel';
import { ReaderPagedSurface } from './ReaderPagedSurface';
import { ReaderScrollCallback, ReaderScrollCommands } from './ReaderScrollCommands';
import { ReaderSettingsSheet } from './ReaderSettingsSheet';

@ComponentV2
export struct OnlineReaderPage {
  @Param target: SourceReaderTarget | undefined = undefined;
  @Local vm: OnlineReaderViewModel = new OnlineReaderViewModel();
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local fonts: FontStore = FontStore.shared;
  @Local reading: ReadingStore = ReadingStore.shared;
  @Local noteStore: ReadingNoteStore = ReadingNoteStore.shared;
  @Local replaceRules: ReplaceRulesStore = ReplaceRulesStore.shared;
  @Local showChapters: boolean = false;
  @Local showSettings: boolean = false;
  @Local showNoteSheet: boolean = false;
  @Local noteDraft: string = '';
  @Local noteColor: string = DEFAULT_NOTE_COLOR;
  @Local noteSaving: boolean = false;
  @Local settingsTab: number = 0;
  @Local chromeVisible: boolean = true;
  @Local pageVisible: boolean = false;
  @Local windowWidth: number = 0;
  @Local windowHeight: number = 0;
  private scroller: ListScroller = new ListScroller();
  private scrollCommands: ReaderScrollCommands = new ReaderScrollCommands();
  private readingOwner: string = `online-${Date.now()}-${Math.random()}`;

  aboutToAppear(): void {
    void this.prepareSession();
  }
  aboutToDisappear(): void {
    this.scrollCommands.cancel();
    if (this.vm.readingId) { this.reading.setBook(this.vm.readingId, false, this.readingOwner); }
    void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), false);
    this.vm.dispose();
  }

  private async prepareSession(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context && !this.replaceRules.ready) {
      await this.replaceRules.initialize(context);
    }
    if (context && !this.noteStore.ready) {
      void this.noteStore.initialize(context);
    }
    this.vm.contentFilter = (text: string): string => this.replaceRules.apply(text);
    this.vm.onPageTurn = (pages: number): void => {
      if (this.vm.readingId) { this.reading.recordPageTurn(this.vm.readingId, pages); }
    };
    if (this.target) { void this.vm.load(this.target); }
  }

  @Monitor('appearance.keepScreenOn')
  keepScreenOnChanged(): void {
    if (this.pageVisible) {
      void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), this.appearance.keepScreenOn);
    }
  }

  @Monitor('showChapters', 'showSettings', 'showNoteSheet', 'vm.loading', 'vm.chapterLoading', 'vm.error', 'vm.chapterError', 'pageVisible')
  updateReadingActivity(): void {
    if (!this.vm.readingId) { return; }
    this.reading.setBook(this.vm.readingId, this.pageVisible && !this.vm.loading && !this.vm.chapterLoading &&
      !this.vm.error && !this.vm.chapterError && !this.showChapters && !this.showSettings && !this.showNoteSheet, this.readingOwner);
  }

  @Monitor('reading.foreground')
  foregroundChanged(): void {
    if (!this.reading.foreground) { this.vm.savePosition(); }
  }

  @Monitor('vm.seekRevision', 'vm.documentRevision')
  syncChapter(): void { this.seekPositionChanged(); }

  @Monitor('vm.fontSize', 'vm.layoutRevision', 'fonts.readerFontId', 'windowWidth', 'vm.turnMode')
  reflow(): void { this.scrollToAnchor(); }

  private scheduleReflowScroll(): void {
    this.scrollCommands.schedule(this.vm.paragraphIndex, 150, () => ({
      anchor: this.vm.paragraphIndex,
      documentRevision: this.vm.documentRevision,
      active: this.vm.turnMode === ReaderMode.Scroll
    }), (target: number): void => this.scroller.scrollToIndex(target, false, ScrollAlign.START));
  }

  private seekPositionChanged(): void {
    this.scrollCommands.jump(this.vm.paragraphIndex, () => ({
      anchor: this.vm.paragraphIndex,
      documentRevision: this.vm.documentRevision,
      active: this.vm.turnMode === ReaderMode.Scroll && !!this.vm.document
    }), (target: number): void => this.scroller.scrollToIndex(target, false, ScrollAlign.START));
  }

  private scrollPositionHandler(): (start: number, end: number) => void {
    const vm = this.vm;
    const documentRevision = this.vm.documentRevision;
    const sink = (start: number, end: number): void => {
      vm.updatePosition(start, end, documentRevision);
    };
    const callback = new ReaderScrollCallback(sink, documentRevision);
    return (start: number, end: number): void => callback.update(start, end);
  }

  private scrollToAnchor(): void {
    if (this.vm.turnMode !== ReaderMode.Scroll || !this.vm.document) { return; }
    this.scheduleReflowScroll();
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message });
  }
  private async selectTheme(id: string): Promise<void> {
    try { await this.appearance.setReaderTheme(id); }
    catch (error) { this.toast((error as Error).message); }
  }
  private previous(): void {
    if (!this.vm.hasPrevious) { this.toast('已经是第一章'); return; }
    this.vm.openPrevious(false);
  }
  private next(): void {
    if (!this.vm.hasNext) { this.toast('已经是最后一章'); return; }
    this.vm.openNext();
  }
  private previousPageChapter(): void {
    if (!this.vm.hasPrevious) { this.toast('已经是第一章'); return; }
    this.vm.openPrevious(true);
  }

  private openSourceChange(): void {
    if (!this.target) { return; }
    AppRouter.push(RouteName.sourceChange,
      new SourceChangeTarget(this.target.selection, this.vm.chapterIndex, this.vm.chapterTitle));
  }

  private async saveCurrentNote(): Promise<void> {
    if (this.noteSaving || !this.vm.document || !this.vm.readingId) { return; }
    this.noteSaving = true;
    try {
      const paragraph = this.vm.document.paragraphs[this.vm.paragraphIndex];
      const excerpt = paragraph && !paragraph.image ? paragraph.text.trim().slice(0, 240) : '';
      await this.noteStore.addNote(
        this.vm.readingId,
        this.vm.bookTitle || '在线书籍',
        this.vm.chapterTitle || '正文',
        excerpt,
        this.noteDraft,
        this.noteDraft.trim() ? 'note' : 'highlight',
        this.noteColor,
        this.vm.readOffset
      );
      this.noteDraft = '';
      this.showNoteSheet = false;
      this.toast('已保存到划线与笔记');
    } catch (error) {
      this.toast((error as Error).message || '保存失败，请重试');
    } finally {
      this.noteSaving = false;
    }
  }

  @Builder
  noteSheet() {
    Column({ space: Spacing.lg }) {
      Row({ space: Spacing.sm }) {
        Text(this.vm.chapterTitle || '当前章节').fontSize(Type.body).fontWeight(FontWeight.Medium)
          .fontColor(this.appearance.readerPalette.text).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button('笔记中心').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.caption)
          .fontColor(this.appearance.readerPalette.accent)
          .onClick(() => {
            this.showNoteSheet = false;
            AppRouter.push(RouteName.notesCenter, this.vm.readingId);
          })
      }.width('100%')
      Row({ space: Spacing.md }) {
        ForEach(NOTE_COLOR_PRESETS, (option: NoteColorOption) => {
          Button({ type: ButtonType.Circle }) {
            if (this.noteColor === option.hex) {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.systemBarDark])
            }
          }
          .width(30).height(30).backgroundColor(option.hex)
          .accessibilityText(option.label)
          .onClick(() => { this.noteColor = option.hex; })
        }, (option: NoteColorOption) => option.id)
      }.width('100%')
      TextArea({ text: this.noteDraft, placeholder: '写下想法（留空则仅划线）' })
        .height(110).width('100%').backgroundColor(this.appearance.readerPalette.controlFill)
        .fontColor(this.appearance.readerPalette.text).borderRadius(Radius.cover)
        .onChange((val: string) => { this.noteDraft = val; })
      Button(this.noteSaving ? '保存中…' : '保存')
        .backgroundColor(this.appearance.readerPalette.accent).fontColor(this.appearance.readerPalette.onAccent)
        .width('100%').height(Size.minimumTouch)
        .enabled(!this.noteSaving && !!this.vm.document)
        .onClick(() => { void this.saveCurrentNote(); })
    }
    .width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }

  @Builder
  chaptersSheet() {
    Column({ space: Spacing.md }) {
      Text(`${this.vm.chapterCount} 章 · ${this.vm.chapterTitle}`)
        .fontSize(13).fontColor(this.appearance.readerPalette.secondaryText)
        .padding({ left: Spacing.xs }).width('100%')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      List({ space: Spacing.xs, initialIndex: this.vm.chapterIndex }) {
        LazyForEach(this.vm.chapterSource, (chapter: SourceChapter, index: number) => {
          ListItem() {
            Button({ type: ButtonType.Normal }) {
              Row({ space: Spacing.md }) {
                Text(chapter.title).fontSize(15).lineHeight(21)
                  .fontColor(index === this.vm.chapterIndex ? this.appearance.readerPalette.accent :
                    this.appearance.readerPalette.text)
                  .fontWeight(index === this.vm.chapterIndex ? FontWeight.Medium : FontWeight.Regular)
                  .maxLines(2).textAlign(TextAlign.Start).layoutWeight(1)
                if (index === this.vm.chapterIndex) {
                  SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.chevron)
                    .fontColor([this.appearance.readerPalette.accent])
                }
              }
            }.width('100%').padding({ left: Spacing.md, right: Spacing.md, top: 11, bottom: 11 }).borderRadius(12)
              .id(`onlineChapter-${index}`)
              .backgroundColor(index === this.vm.chapterIndex ? this.appearance.readerPalette.controlFill : Color.Transparent)
              .onClick(() => { this.vm.openChapter(index); this.showChapters = false; })
          }
        }, (chapter: SourceChapter) => chapter.id)
      }.layoutWeight(1).width('100%').padding({ right: Spacing.sm })
        .scrollBar(BarState.On).scrollBarWidth(Spacing.xs).scrollBarColor(this.appearance.readerPalette.secondaryText)
    }.width('100%').height('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: Spacing.xl })
  }

  private sheetHeightVp(): number {
    return ResponsiveLayout.sheetHeightPx(this.windowWidth, this.windowHeight);
  }

  @Builder
  settingsSheet() {
    ReaderSettingsSheet({ vm: this.vm, appearance: this.appearance, fonts: this.fonts,
      selectedTab: this.settingsTab, maxHeight: this.sheetHeightVp(),
      onTabChange: (index: number) => { this.settingsTab = index; },
      onThemeSelected: (id: string) => this.selectTheme(id),
      onChooseFont: () => { this.showSettings = false; AppRouter.push(RouteName.fonts, FontDomain.Reader); },
      onManageThemes: () => { this.showSettings = false; AppRouter.push(RouteName.readerThemes); },
      onCreateTheme: () => { this.showSettings = false; AppRouter.push(RouteName.themeEditor); },
      onClose: () => { this.showSettings = false; } })
  }

  @Builder
  loadingView(title: string) {
    Column({ space: Spacing.lg }) {
      LoadingProgress().width(Size.iconButton).height(Size.iconButton)
      Text(title).fontSize(Type.body).fontColor(this.appearance.readerPalette.secondaryText)
        .textAlign(TextAlign.Center).maxLines(2).padding({ left: Spacing.xl, right: Spacing.xl })
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }

  @Builder
  errorView(title: string, message: string) {
    Column({ space: Spacing.lg }) {
      Text(title).fontSize(Type.headline).fontWeight(FontWeight.Medium)
        .fontColor(this.appearance.readerPalette.text).textAlign(TextAlign.Center)
      Text(message).fontSize(Type.body).fontColor(this.appearance.readerPalette.secondaryText)
        .textAlign(TextAlign.Center).maxLines(5)
      Button('重试').backgroundColor(this.appearance.readerPalette.accent)
        .fontColor(this.appearance.readerPalette.onAccent).onClick(() => this.vm.retry())
      // A dead source is the most common failure; offering a switch here is the fastest
      // path back to reading, which is why the Flutter reader does the same.
      if (this.target) {
        Button('换源').backgroundColor(this.appearance.readerPalette.controlFill)
          .fontColor(this.appearance.readerPalette.text)
          .onClick(() => this.openSourceChange())
      }
      Button('返回').backgroundColor(this.appearance.readerPalette.controlFill)
        .fontColor(this.appearance.readerPalette.text).onClick(() => AppRouter.pop())
    }.padding(Spacing.xl).width('100%').height('100%').justifyContent(FlexAlign.Center)
  }

  @Builder
  readingContent() {
    if (this.vm.turnMode === ReaderMode.Scroll) {
      Column() {
        List({ space: this.vm.layout.paragraphGap, initialIndex: this.vm.initialIndex, scroller: this.scroller }) {
          LazyForEach(this.vm.paragraphs, (paragraph: TextParagraph) => {
            ListItem() {
              if (paragraph.image) {
                Image(paragraph.image).width('100%').height(ReaderType.imageHeight).objectFit(ImageFit.Contain)
                  .onClick(() => { this.chromeVisible = !this.chromeVisible; })
              } else {
                Text(paragraph.text)
                  .id(`onlineParagraph-${this.vm.documentRevision}-${paragraph.offset}`)
                  .fontFamily(this.fonts.familyFor(this.fonts.readerFontId))
                  .fontSize(paragraph.heading ? Math.max(ReaderType.heading, this.vm.fontSize) : this.vm.fontSize)
                  .fontWeight(paragraph.heading ? Math.max(FontWeight.Medium, this.vm.layout.fontWeight) : this.vm.layout.fontWeight)
                  .lineHeight(this.vm.fontSize * this.vm.layout.lineHeight).letterSpacing(this.vm.layout.letterSpacing)
                  .textIndent(!paragraph.heading && this.vm.layout.paragraphIndent > 0 ? this.vm.fontSize * this.vm.layout.paragraphIndent : 0)
                  .textAlign(paragraph.heading ? TextAlign.Start : (this.vm.layout.textJustify > 0 ? TextAlign.JUSTIFY : TextAlign.Start))
                  .fontColor(this.appearance.readerPalette.text).width('100%')
                  .padding({ top: paragraph.heading ? Spacing.xl : 0, bottom: paragraph.heading ? Spacing.md : 0 })
                  .copyOption(CopyOptions.LocalDevice)
                  .onClick(() => { this.chromeVisible = !this.chromeVisible; })
              }
            }
          }, (paragraph: TextParagraph) => `${this.vm.documentRevision}-${paragraph.offset}`)
        }
        .width('100%').layoutWeight(1)
        .padding({ left: ResponsiveLayout.readerInset(this.windowWidth, this.vm.layout.horizontalMargin),
          right: ResponsiveLayout.readerInset(this.windowWidth, this.vm.layout.horizontalMargin) })
        .clip(true).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
        .onAppear(() => this.scheduleReflowScroll())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.scrollCommands.cancel();
            this.vm.markScrollUserInteraction();
          }
        })
        .onScrollIndex(this.scrollPositionHandler())
      }.width('100%').height('100%')
        .padding({ top: AppEnv.topAvoidVp + this.vm.layout.topMargin,
          bottom: AppEnv.safeBottomVp + this.vm.layout.bottomMargin +
            (this.vm.layout.showInfoBar > 0 ? ReaderLayoutLimits.infoBarHeight : 0) })
    } else {
      Row() {
        Column() {
          ReaderPagedSurface({ vm: this.vm, contiguousChapters: true, chromeVisible: this.chromeVisible,
            fontFamily: this.fonts.familyFor(this.fonts.readerFontId), palette: this.appearance.readerPalette,
            onToggleChrome: () => { this.chromeVisible = !this.chromeVisible; },
            onPreviousChapter: () => this.previousPageChapter(), onNextChapter: () => this.next() })
        }.width(ResponsiveLayout.readerWidth(this.windowWidth, this.vm.layout.horizontalMargin)).height('100%')
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
  }

  @Builder
  progressBar() {
    Column({ space: Spacing.xs }) {
      Row({ space: Spacing.sm }) {
        Text(this.vm.chapterTitle)
          .fontSize(Type.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.appearance.readerPalette.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.vm.turnMode === ReaderMode.Scroll ?
          `${this.vm.chapterIndex + 1} / ${Math.max(1, this.vm.chapterCount)} 章 · ${this.vm.percentage}%` :
          `${this.vm.pageNumber} / ${Math.max(1, this.vm.pageCount)} 页 · ${this.vm.percentage}%`)
          .fontSize(Type.caption)
          .fontColor(this.appearance.readerPalette.secondaryText)
          .maxLines(1)
      }.width('100%').padding({ left: Spacing.xs, right: Spacing.xs })

      Row({ space: Spacing.xs }) {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(Size.chevron)
            .fontColor([this.vm.hasPrevious ? this.appearance.readerPalette.text : this.appearance.readerPalette.secondaryText])
        }
        .width(38).height(38).backgroundColor(Color.Transparent)
        .accessibilityText('上一章').id('onlineReaderPrevious')
        .enabled(this.vm.hasPrevious && !this.vm.chapterLoading)
        .onClick(() => this.previous())

        Slider({ value: this.vm.percentage, min: 0, max: 100, step: 1 })
          .layoutWeight(1)
          .trackColor(this.appearance.readerPalette.controlFill)
          .selectedColor(this.appearance.readerPalette.accent)
          .blockColor(this.appearance.readerPalette.accent)
          .trackThickness(2.5)
          .enabled(this.vm.chapterCount > 0 && !this.vm.chapterLoading)
          .onChange((value: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.vm.seekPercentage(Math.round(value));
            }
          })

        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron)
            .fontColor([this.vm.hasNext ? this.appearance.readerPalette.text : this.appearance.readerPalette.secondaryText])
        }
        .width(38).height(38).backgroundColor(Color.Transparent)
        .accessibilityText('下一章').id('onlineReaderNext')
        .enabled(this.vm.hasNext && !this.vm.chapterLoading)
        .onClick(() => this.next())
      }.width('100%').alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: Spacing.md, right: Spacing.md, top: 10, bottom: 6 })
    .backgroundColor(this.appearance.readerPalette.controlBar)
    .borderRadius(Radius.card)
    .border({ width: 0.5, color: this.appearance.readerPalette.border })
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
  }

  @Builder
  readerControls() {
    Column({ space: 10 }) {
      this.progressBar()
      Row() {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(20)
            .fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('章节目录').id('onlineReaderChapters')
          .enabled(this.vm.chapterCount > 0)
          .onClick(() => { this.showChapters = true; })
          .bindSheet($$this.showChapters, this.chaptersSheet(),
            NativeUI.sheetOptions('目录', this.appearance.readerPalette.surface))
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.square_and_pencil')).fontSize(20)
            .fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('划线与笔记')
          .enabled(!!this.vm.document && !this.vm.chapterLoading)
          .onClick(() => { this.showNoteSheet = true; })
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(20)
            .fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('刷新当前章节')
          .enabled(!this.vm.chapterLoading)
          .onClick(() => this.vm.retry())
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.gearshape')).fontSize(20)
            .fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('阅读设置').id('onlineReaderSettings')
          .enabled(!!this.vm.document && !this.vm.chapterLoading)
          .onClick(() => { this.showSettings = true; })
          .bindSheet($$this.showSettings, this.settingsSheet(),
            NativeUI.sheetOptions('阅读设置', this.appearance.readerPalette.surface))
      }
      .width('100%').height(Size.readerCapsule)
      .justifyContent(FlexAlign.SpaceAround)
      .alignItems(VerticalAlign.Center)
      .padding({ left: Spacing.sm, right: Spacing.sm })
      .backgroundColor(this.appearance.readerPalette.controlBar).borderRadius(Radius.pill)
      .border({ width: 0.5, color: this.appearance.readerPalette.border })
      .shadow(ShadowStyle.OUTER_DEFAULT_XS)
    }.width('100%')
  }

  @Builder
  readerHeader() {
    Row({ space: Spacing.xs }) {
      Button({ type: ButtonType.Circle, stateEffect: true }) {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20)
          .fontColor([this.appearance.readerPalette.text])
      }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
        .accessibilityText('返回书籍详情').id('onlineReaderBack')
        .onClick(() => AppRouter.pop())
      Column({ space: 1 }) {
        Text(this.vm.bookTitle || '在线阅读').fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.appearance.readerPalette.text).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        if (this.vm.chapterCount > 0) {
          Text(`${this.vm.chapterIndex + 1} / ${this.vm.chapterCount} 章`)
            .fontSize(11.5).fontColor(this.appearance.readerPalette.secondaryText).width('100%')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button({ type: ButtonType.Circle, stateEffect: true }) {
        SymbolGlyph($r('sys.symbol.doc_text')).fontSize(20)
          .fontColor([this.appearance.readerPalette.text])
      }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
        .accessibilityText('划线与笔记').id('onlineReaderNotes')
        .enabled(!!this.vm.document && !this.vm.chapterLoading)
        .onClick(() => { this.showNoteSheet = true; })
        .bindSheet($$this.showNoteSheet, this.noteSheet(),
          NativeUI.compactSheetOptions('记笔记', this.appearance.readerPalette.surface, () => {
            this.showNoteSheet = false;
          }))
      if (this.target) {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.arrow_left_arrow_right')).fontSize(20)
            .fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('换源')
          .id('onlineReaderChangeSource')
          .onClick(() => this.openSourceChange())
      }
    }.width('100%').height(Size.readerCapsule)
      .padding({ left: Spacing.sm, right: Spacing.sm })
      .backgroundColor(this.appearance.readerPalette.controlBar).borderRadius(Radius.pill)
      .border({ width: 0.5, color: this.appearance.readerPalette.border })
      .shadow(ShadowStyle.OUTER_DEFAULT_XS)
  }

  build() {
    NavDestination() {
      WithTheme({ theme: this.appearance.readerPalette.theme(),
        colorMode: this.appearance.readerPalette.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.vm.loading) {
            this.loadingView('正在打开…')
          } else if (this.vm.error) {
            this.errorView('暂时无法打开这本书', this.vm.error)
          } else if (this.vm.chapterError) {
            Column({ space: Spacing.lg }) {
              Text(this.vm.chapterTitle).fontSize(Type.headline).fontWeight(FontWeight.Medium)
                .fontColor(this.appearance.readerPalette.text)
              Text(this.vm.chapterError).fontSize(Type.body)
                .fontColor(this.appearance.readerPalette.secondaryText).textAlign(TextAlign.Center).maxLines(5)
              Button('重试本章').backgroundColor(this.appearance.readerPalette.accent)
                .fontColor(this.appearance.readerPalette.onAccent).onClick(() => this.vm.retry())
              Row({ space: Spacing.md }) {
                if (this.vm.hasPrevious) {
                  Button('上一章').backgroundColor(this.appearance.readerPalette.controlFill)
                    .fontColor(this.appearance.readerPalette.text).onClick(() => this.previous())
                }
                Button('返回').backgroundColor(this.appearance.readerPalette.controlFill)
                  .fontColor(this.appearance.readerPalette.text).onClick(() => AppRouter.pop())
              }
            }.padding(Spacing.xl).width('100%').height('100%').justifyContent(FlexAlign.Center)
          } else if (this.vm.chapterLoading || !this.vm.document) {
            this.loadingView(this.vm.chapterTitle ? `正在加载「${this.vm.chapterTitle}」…` : '正在加载章节…')
          } else {
            this.readingContent()
            if (this.vm.layout.showInfoBar > 0 && !this.chromeVisible) {
              Row({ space: Spacing.md }) {
                Text(this.vm.chapterTitle).fontSize(Type.tab).fontColor(this.appearance.readerPalette.secondaryText)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                Text(this.vm.turnMode === ReaderMode.Scroll ?
                  `${this.vm.chapterIndex + 1}/${this.vm.chapterCount} · ${this.vm.percentage}%` :
                  `${this.vm.pageNumber}/${this.vm.pageCount} · ${this.vm.percentage}%`)
                  .fontSize(Type.tab).fontColor(this.appearance.readerPalette.secondaryText)
              }
              .width('100%').height(ReaderLayoutLimits.infoBarHeight)
              .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
              .margin({ bottom: AppEnv.safeBottomVp })
              .padding({
                left: ResponsiveLayout.readerInset(this.windowWidth, this.vm.layout.horizontalMargin),
                right: ResponsiveLayout.readerInset(this.windowWidth, this.vm.layout.horizontalMargin)
              })
              .opacity(0.68).hitTestBehavior(HitTestMode.None)
            }
          }
          Stack({ alignContent: Alignment.BottomStart }) {
            Column({ space: Spacing.md }) {
              this.readerControls()
            }.width('100%')
              .padding({ left: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax),
                right: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax),
                bottom: AppEnv.safeBottomVp + Spacing.md })
          }.width('100%').height('100%')
            .opacity(this.chromeVisible ? 1 : 0)
            .translate({ y: this.chromeVisible ? 0 : Size.readerToolbar })
            .animation({ curve: NativeUI.spring() })
            .hitTestBehavior(this.chromeVisible ? HitTestMode.Transparent : HitTestMode.None)
            .accessibilityLevel(this.chromeVisible ? 'auto' : 'no-hide-descendants')
          Column() { this.readerHeader() }.width('100%')
            .padding({ left: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax),
              right: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax),
              top: AppEnv.topAvoidVp + Spacing.sm })
            .opacity(this.chromeVisible ? 1 : 0)
            .translate({ y: this.chromeVisible ? 0 : -Size.readerToolbar })
            .animation({ curve: NativeUI.spring() })
            .hitTestBehavior(this.chromeVisible ? HitTestMode.Transparent : HitTestMode.None)
            .accessibilityLevel(this.chromeVisible ? 'auto' : 'no-hide-descendants')
          if (this.vm.saveError) {
            Text(this.vm.saveError).fontSize(Type.caption).fontColor(this.appearance.readerPalette.accent)
              .padding(Spacing.md).backgroundColor(this.appearance.readerPalette.surface)
              .margin({ top: AppEnv.topAvoidVp + Size.readerToolbar + Spacing.lg }).width('100%')
          }
        }.width('100%').height('100%')
        .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
          this.windowWidth = Number(size.width); this.windowHeight = Number(size.height);
        })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      }
    }
    .hideTitleBar(true).backgroundColor(this.appearance.readerPalette.background)
    .onShown(() => {
      this.pageVisible = true;
      this.appearance.setReaderVisible(true);
      void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), this.appearance.keepScreenOn);
    })
    .onHidden(() => {
      this.pageVisible = false;
      this.appearance.setReaderVisible(false);
      void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), false);
      this.vm.savePosition();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
