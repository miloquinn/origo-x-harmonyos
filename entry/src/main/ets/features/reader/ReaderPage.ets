import { common } from '@kit.AbilityKit';
import { AppEnv } from '../../app/AppEnv';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { ReplaceRulesStore } from '../../core/content/ReplaceRulesStore';
import { TextChapter, TextDocument, TextParagraph } from '../../core/library/TextDocument';
import { ReaderMode } from '../../core/library/ReaderMode';
import { Radius, ReaderLayoutLimits, ReaderType, Size, Spacing, Type } from '../../core/theme/Tokens';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { ReaderViewModel } from './ReaderViewModel';
import { ReaderScrollCallback, ReaderScrollCommands } from './ReaderScrollCommands';
import { ReaderPagedSurface } from './ReaderPagedSurface';
import { ReaderSettingsSheet } from './ReaderSettingsSheet';
import { ReaderToolsSheet } from './ReaderToolsSheet';
import { AloudVoice, ReaderAloud } from './ReaderAloud';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ReadingBookmark } from '../../core/library/ReadingBookmark';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { FontStore } from '../../core/fonts/FontStore';
import { FontDomain } from '../../core/fonts/FontCatalog';

@ComponentV2
export struct ReaderPage {
  @Param bookId: string = '';
  @Local vm: ReaderViewModel = new ReaderViewModel();
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local fonts: FontStore = FontStore.shared;
  @Local showChapters: boolean = false;
  @Local showSettings: boolean = false;
  @Local showTools: boolean = false;
  @Local toolsTab: number = 0;
  @Local library: LibraryStore = LibraryStore.shared;
  @Local reading: ReadingStore = ReadingStore.shared;
  @Local replaceRules: ReplaceRulesStore = ReplaceRulesStore.shared;
  @Local aloud: ReaderAloud = new ReaderAloud();
  @Local pageVisible: boolean = false;
  @Local bookmarkBusy: boolean = false;
  @Local settingsTab: number = 0;
  @Local chromeVisible: boolean = true;
  @Local windowWidth: number = 0;
  @Local windowHeight: number = 0;
  private scroller: ListScroller = new ListScroller();
  private scrollCommands: ReaderScrollCommands = new ReaderScrollCommands();
  private readingOwner: string = `reader-${Date.now()}-${Math.random()}`;

  aboutToAppear(): void {
    this.prepareSession();
  }
  aboutToDisappear(): void {
    this.scrollCommands.cancel();
    this.vm.dispose();
    this.reading.setBook(this.bookId, false, this.readingOwner);
    void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), false);
    this.aloud.dispose();
  }

  private async prepareSession(): Promise<void> {
    if (!this.replaceRules.ready) {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (context) { await this.replaceRules.initialize(context); }
    }
    this.vm.documentTransform = (doc: TextDocument): TextDocument => {
      if (this.replaceRules.enabledCount === 0) { return doc; }
      const paragraphs: TextParagraph[] = [];
      for (const item of doc.paragraphs) {
        const text = item.image ? item.text : this.replaceRules.apply(item.text);
        paragraphs.push(new TextParagraph(item.offset, text, item.heading, item.image));
      }
      return TextDocument.restore({ paragraphs, chapters: doc.chapters });
    };
    this.vm.onPageTurn = (pages: number): void => {
      if (this.bookId) {
        this.reading.recordPageTurn(this.bookId, pages);
      }
    };
    void this.vm.load(this.bookId);
  }

  @Monitor('appearance.keepScreenOn')
  keepScreenOnChanged(): void {
    if (this.pageVisible) {
      void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), this.appearance.keepScreenOn);
    }
  }

  private activeFontFamily(): string {
    const isEpub = this.vm.book?.fileName.toLowerCase().endsWith('.epub') === true;
    const epubFont = isEpub ? this.appearance.epubFontFamily.trim() : '';
    if (epubFont.length > 0) {
      return `${epubFont},${this.fonts.familyFor(this.fonts.readerFontId)}`;
    }
    return this.fonts.familyFor(this.fonts.readerFontId);
  }

  @Monitor('showChapters', 'showSettings', 'showTools', 'vm.loading', 'vm.error', 'pageVisible')
  updateReadingActivity(): void {
    this.reading.setBook(this.bookId, this.pageVisible && !this.vm.loading && !this.vm.error &&
      !this.showChapters && !this.showSettings && !this.showTools, this.readingOwner);
    if (!this.pageVisible || this.showChapters || this.showSettings || this.showTools) { this.aloud.pause(); }
  }

  @Monitor('reading.foreground')
  foregroundChanged(): void {
    if (!this.reading.foreground) { this.vm.savePosition(); this.aloud.pause(); }
  }
  private toggleAloud(): void {
    if (this.aloud.playing || this.aloud.starting) { this.aloud.pause(); }
    else if (this.vm.document) { this.aloud.play(this.vm.document, this.vm.readOffset, (offset: number) => this.goToOffset(offset, true)); }
  }

  private currentBookmark(): ReadingBookmark | undefined {
    return this.library.bookmarksFor(this.bookId).find((bookmark: ReadingBookmark) => bookmark.offset === this.vm.readOffset);
  }
  private async toggleBookmark(): Promise<void> {
    if (this.bookmarkBusy || !this.vm.document || this.vm.loading) { return; }
    this.bookmarkBusy = true;
    try {
      const existing = this.currentBookmark();
      if (existing) { await this.library.removeBookmark(existing.key); }
      else {
        const paragraph = this.vm.document.paragraphs[this.vm.paragraphIndex];
        const offset = Math.max(0, this.vm.readOffset - paragraph.offset);
        await this.library.addBookmark(new ReadingBookmark(this.bookId, this.vm.readOffset, this.vm.chapterTitle,
          paragraph.text.slice(offset, offset + 120)));
      }
      this.getUIContext().getPromptAction().showToast({ message: existing ? '书签已移除' : '书签已添加' });
    } catch (_) { this.getUIContext().getPromptAction().showToast({ message: '书签保存失败，请重试' }); }
    finally { this.bookmarkBusy = false; }
  }

  @Monitor('vm.documentRevision', 'vm.fontSize', 'vm.layoutRevision', 'fonts.readerFontId', 'appearance.epubFontFamily', 'windowWidth')
  reflowScroll(): void {
    if (this.vm.turnMode !== ReaderMode.Scroll) { return; }
    this.scheduleReflowScroll();
  }

  private scheduleReflowScroll(): void {
    const anchor = this.vm.paragraphIndex;
    this.scrollCommands.schedule(anchor, 150, () => ({
      anchor: this.vm.paragraphIndex,
      documentRevision: this.vm.documentRevision,
      active: this.vm.turnMode === ReaderMode.Scroll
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

  @Monitor('vm.seekRevision')
  seekPositionChanged(): void {
    if (this.vm.turnMode !== ReaderMode.Scroll) { return; }
    this.scrollCommands.jump(this.vm.paragraphIndex, () => ({
      anchor: this.vm.paragraphIndex,
      documentRevision: this.vm.documentRevision,
      active: this.vm.turnMode === ReaderMode.Scroll
    }), (target: number): void => this.scroller.scrollToIndex(target, false, ScrollAlign.START));
  }

  private goToParagraph(index: number): void {
    this.goToOffset(this.vm.document?.paragraphs[index]?.offset ?? 0);
  }

  private goToOffset(offset: number, fromAloud: boolean = false): void {
    if (!fromAloud) { this.aloud.pause(); }
    this.vm.seek(offset);
  }

  private previousChapter(): void {
    const chapters = this.vm.document?.chapters;
    if (!chapters || this.vm.chapterIndex <= 0) {
      this.getUIContext().getPromptAction().showToast({ message: '已经是第一章' });
      return;
    }
    this.goToParagraph(chapters[this.vm.chapterIndex - 1].paragraphIndex);
  }

  private nextChapter(): void {
    const chapters = this.vm.document?.chapters;
    if (!chapters || this.vm.chapterIndex + 1 >= chapters.length) {
      this.getUIContext().getPromptAction().showToast({ message: '已经是最后一章' });
      return;
    }
    this.goToParagraph(chapters[this.vm.chapterIndex + 1].paragraphIndex);
  }

  /** Speech rates offered in the panel; kept in one place so the label and value agree. */
  static readonly speeds: number[] = [0.75, 1, 1.25, 1.5, 2];
  private static speedIndex(speed: number): number {
    const index = ReaderPage.speeds.indexOf(speed);
    return index < 0 ? 1 : index;
  }

  private sheetHeightVp(): number {
    return ResponsiveLayout.sheetHeightPx(this.windowWidth, this.windowHeight);
  }

  private async selectTheme(id: string): Promise<void> {
    try { await this.appearance.setReaderTheme(id); }
    catch (error) { this.getUIContext().getPromptAction().showToast({ message: (error as Error).message }); }
  }

  @Builder
  toolsSheet() {
    ReaderToolsSheet({ vm: this.vm, palette: this.appearance.readerPalette, initialTab: this.toolsTab,
      onSeek: (offset: number) => { this.goToOffset(offset); this.showTools = false; } })
  }

  @Builder
  chaptersSheet() {
    Column({ space: Spacing.md }) {
      Text(`${this.vm.book?.title ?? ''} · ${this.vm.chapters.totalCount()} 章`)
        .fontSize(13).fontColor(this.appearance.readerPalette.secondaryText)
        .padding({ left: Spacing.xs }).width('100%')
      List({ space: Spacing.xs, initialIndex: this.vm.chapterIndex }) {
        LazyForEach(this.vm.chapters, (chapter: TextChapter, index: number) => {
          ListItem() {
            Button({ type: ButtonType.Normal }) {
              Row({ space: Spacing.md }) {
                Text(chapter.title).fontSize(15).lineHeight(21)
                  .fontColor(index === this.vm.chapterIndex ? this.appearance.readerPalette.accent : this.appearance.readerPalette.text)
                  .fontWeight(index === this.vm.chapterIndex ? FontWeight.Medium : FontWeight.Regular)
                  .maxLines(2).textAlign(TextAlign.Start).layoutWeight(1)
                if (index === this.vm.chapterIndex) {
                  SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.chevron)
                    .fontColor([this.appearance.readerPalette.accent])
                }
              }
            }.width('100%').padding({ left: Spacing.md, right: Spacing.md, top: 11, bottom: 11 }).borderRadius(12)
              .id(`readerChapter-${chapter.paragraphIndex}`)
              .backgroundColor(index === this.vm.chapterIndex ? this.appearance.readerPalette.controlFill : Color.Transparent)
              .onClick(() => { this.goToParagraph(chapter.paragraphIndex); this.showChapters = false; })
          }
        }, (chapter: TextChapter) => `${chapter.paragraphIndex}`)
      }.layoutWeight(1).width('100%').padding({ right: Spacing.sm })
        .scrollBar(BarState.On).scrollBarWidth(Spacing.xs).scrollBarColor(this.appearance.readerPalette.secondaryText)
    }.width('100%').height('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: Spacing.xl })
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
  aloudPanel() {
    Column({ space: Spacing.md }) {
      Row({ space: Spacing.md }) {
        Text(this.aloud.starting ? '准备朗读…' : this.aloud.playing ? '正在朗读' : '朗读已暂停')
          .fontSize(Type.label).fontColor(this.appearance.readerPalette.text).layoutWeight(1)
        Button(this.aloud.playing ? '暂停' : '继续').fontSize(Type.label).enabled(!this.aloud.starting)
          .fontColor(this.appearance.readerPalette.text).backgroundColor(this.appearance.readerPalette.controlFill)
          .onClick(() => this.toggleAloud())
        Button('结束').fontSize(Type.label).backgroundColor(this.appearance.readerPalette.controlFill)
          .fontColor(this.appearance.readerPalette.text).onClick(() => this.aloud.stop())
      }.width('100%')
      // Rate and voice apply to the next paragraph, so changing them never cuts a sentence.
      Row({ space: Spacing.sm }) {
        Text('语速').fontSize(Type.caption).fontColor(this.appearance.readerPalette.secondaryText)
        Select([{ value: '0.75×' }, { value: '1.0×' }, { value: '1.25×' }, { value: '1.5×' }, { value: '2.0×' }])
          .selected(ReaderPage.speedIndex(this.aloud.options.speed))
          .value(`${this.aloud.options.speed}×`)
          .font({ size: Type.caption }).fontColor(this.appearance.readerPalette.text)
          .backgroundColor(this.appearance.readerPalette.controlFill)
          .onSelect((index: number) => { this.aloud.setSpeed(ReaderPage.speeds[index]); })
        Text('音色').fontSize(Type.caption).fontColor(this.appearance.readerPalette.secondaryText)
        Select([{ value: '女声' }, { value: '男声' }])
          .selected(this.aloud.options.voice === AloudVoice.male ? 1 : 0)
          .value(this.aloud.options.voice === AloudVoice.male ? '男声' : '女声')
          .font({ size: Type.caption }).fontColor(this.appearance.readerPalette.text)
          .backgroundColor(this.appearance.readerPalette.controlFill)
          .onSelect((index: number) => { this.aloud.setVoice(index === 1 ? AloudVoice.male : AloudVoice.female); })
      }.width('100%')
      if (this.aloud.error) {
        Text(this.aloud.error).fontSize(Type.caption).fontColor(this.appearance.readerPalette.secondaryText).width('100%')
      }
    }.width('100%').padding(Spacing.lg).backgroundColor(this.appearance.readerPalette.controlBar).borderRadius(Radius.card)
      .border({ width: 0.5, color: this.appearance.readerPalette.border })
      .shadow(ShadowStyle.OUTER_DEFAULT_XS)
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
          `${this.vm.chapterIndex + 1} / ${Math.max(1, this.vm.chapters.totalCount())} 章 · ${this.vm.percentage}%` :
          `${this.vm.pageNumber} / ${Math.max(1, this.vm.pageCount)} 页 · ${this.vm.percentage}%`)
          .fontSize(Type.caption)
          .fontColor(this.appearance.readerPalette.secondaryText)
          .maxLines(1)
      }.width('100%').padding({ left: Spacing.xs, right: Spacing.xs })

      Row({ space: Spacing.xs }) {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(Size.chevron)
            .fontColor([this.vm.chapterIndex > 0 ? this.appearance.readerPalette.text : this.appearance.readerPalette.secondaryText])
        }
        .width(38).height(38).backgroundColor(Color.Transparent)
        .enabled(this.vm.chapterIndex > 0)
        .accessibilityText('上一章')
        .onClick(() => this.previousChapter())

        Slider({ value: this.vm.percentage, min: 0, max: 100, step: 1 })
          .layoutWeight(1)
          .trackColor(this.appearance.readerPalette.controlFill)
          .selectedColor(this.appearance.readerPalette.accent)
          .blockColor(this.appearance.readerPalette.accent)
          .trackThickness(2.5)
          .onChange((value: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.vm.seekPercentage(Math.round(value));
            }
          })

        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron)
            .fontColor([this.vm.chapterIndex + 1 < this.vm.chapters.totalCount() ?
              this.appearance.readerPalette.text : this.appearance.readerPalette.secondaryText])
        }
        .width(38).height(38).backgroundColor(Color.Transparent)
        .enabled(this.vm.chapterIndex + 1 < this.vm.chapters.totalCount())
        .accessibilityText('下一章')
        .onClick(() => this.nextChapter())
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
          SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(20).fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('章节目录')
          .id('readerChapters')
          .onClick(() => { this.showChapters = true; })
          .bindSheet($$this.showChapters, this.chaptersSheet(),
            NativeUI.sheetOptions('目录', this.appearance.readerPalette.surface))
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.bookmark')).fontSize(20).fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('查看书签').id('readerBookmarks').onClick(() => { this.toolsTab = 0; this.showTools = true; })
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.headphones')).fontSize(20)
            .fontColor([this.aloud.playing ? this.appearance.readerPalette.accent : this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText(this.aloud.playing ? '暂停朗读' : '开始朗读').id('readerAloud').onClick(() => this.toggleAloud())
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.gearshape')).fontSize(20).fontColor([this.appearance.readerPalette.text])
        }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
          .accessibilityText('阅读设置')
          .id('readerSettings')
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
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        Row({ space: Spacing.xs }) {
          Button({ type: ButtonType.Circle, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([this.appearance.readerPalette.text])
          }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
            .accessibilityText('返回').id('readerBack').onClick(() => AppRouter.pop())
          Text(this.vm.book?.title ?? '阅读').fontSize(15.5).fontWeight(FontWeight.Medium)
            .fontColor(this.appearance.readerPalette.text).layoutWeight(1).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Button({ type: ButtonType.Circle, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.bookmark')).fontSize(20)
              .fontColor([this.currentBookmark() ? this.appearance.readerPalette.accent : this.appearance.readerPalette.text])
          }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
            .enabled(!this.vm.loading && !this.vm.error && !this.bookmarkBusy)
            .accessibilityText(this.currentBookmark() ? '移除当前书签' : '添加当前书签')
            .id('readerBookmark')
            .onClick(() => this.toggleBookmark())
            .gesture(LongPressGesture().onAction(() => { this.toolsTab = 0; this.showTools = true; }))
          Button({ type: ButtonType.Circle, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(20).fontColor([this.appearance.readerPalette.text])
          }.width(Size.iconButton).height(Size.iconButton).backgroundColor(Color.Transparent)
            .enabled(!this.vm.loading && !this.vm.error).accessibilityText('书签与笔记').id('readerTools')
            .onClick(() => { this.toolsTab = 2; this.showTools = true; })
            .bindSheet($$this.showTools, this.toolsSheet(),
              NativeUI.sheetOptions('书签与笔记', this.appearance.readerPalette.surface))
        }.width('100%').height(Size.readerCapsule)
          .padding({ left: Spacing.sm, right: Spacing.sm })
          .backgroundColor(this.appearance.readerPalette.controlBar).borderRadius(Radius.pill)
          .border({ width: 0.5, color: this.appearance.readerPalette.border })
          .shadow(ShadowStyle.OUTER_DEFAULT_XS)
      }.width('100%')
        .padding({ left: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax),
          right: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax), top: AppEnv.topAvoidVp + Spacing.sm })
    }.width('100%').height(AppEnv.topAvoidVp + Spacing.sm + Size.readerCapsule)
      .opacity(this.chromeVisible ? 1 : 0)
      .translate({ y: this.chromeVisible ? 0 : -Size.readerToolbar })
      .animation({ curve: NativeUI.spring() })
      .hitTestBehavior(this.chromeVisible ? HitTestMode.Transparent : HitTestMode.None)
      .accessibilityLevel(this.chromeVisible ? 'auto' : 'no-hide-descendants')
  }

  build() {
    NavDestination() {
      WithTheme({ theme: this.appearance.readerPalette.theme(),
        colorMode: this.appearance.readerPalette.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.vm.loading) {
            Column({ space: Spacing.lg }) {
              LoadingProgress().width(Size.iconButton).height(Size.iconButton)
              Text('正在打开…').fontSize(Type.body).fontColor(this.appearance.readerPalette.secondaryText)
            }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          } else if (this.vm.error) {
            Column({ space: Spacing.lg }) {
              Text(this.vm.error).fontSize(Type.body).fontColor(this.appearance.readerPalette.secondaryText).textAlign(TextAlign.Center)
              Button('返回').backgroundColor(this.appearance.readerPalette.accent)
                .fontColor(this.appearance.readerPalette.onAccent).onClick(() => AppRouter.pop())
            }.padding(Spacing.xl).width('100%').height('100%').justifyContent(FlexAlign.Center)
          } else {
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
                          .id(`readerParagraph-${paragraph.offset}`)
                          .fontFamily(this.activeFontFamily())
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
                  }, (paragraph: TextParagraph) => `${paragraph.offset}`)
                }
                .width('100%').layoutWeight(1)
                .padding({ left: ResponsiveLayout.readerInset(this.windowWidth, this.vm.layout.horizontalMargin),
                  right: ResponsiveLayout.readerInset(this.windowWidth, this.vm.layout.horizontalMargin) })
                .clip(true)
                .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
                .onAppear(() => this.scheduleReflowScroll())
                .onTouch((event: TouchEvent) => {
                  if (event.type === TouchType.Down) {
                    this.scrollCommands.cancel();
                    this.vm.markScrollUserInteraction();
                  }
                })
                .onScrollIndex(this.scrollPositionHandler())
              }.width('100%').height('100%')
                // Chrome is an overlay: visibility must never change the reading viewport or its anchor.
                .padding({ top: AppEnv.topAvoidVp + this.vm.layout.topMargin,
                  bottom: AppEnv.safeBottomVp + this.vm.layout.bottomMargin +
                    (this.vm.layout.showInfoBar > 0 ? ReaderLayoutLimits.infoBarHeight : 0) })
            } else {
              Row() {
                Column() {
                  ReaderPagedSurface({ vm: this.vm, fontFamily: this.activeFontFamily(),
                    palette: this.appearance.readerPalette, chromeVisible: this.chromeVisible,
                    onToggleChrome: () => { this.chromeVisible = !this.chromeVisible; } })
                }.width(ResponsiveLayout.readerWidth(this.windowWidth, this.vm.layout.horizontalMargin)).height('100%')
              }.width('100%').height('100%').justifyContent(FlexAlign.Center)
            }
            if (this.vm.layout.showInfoBar > 0 && !this.chromeVisible) {
              Row({ space: Spacing.md }) {
                Text(this.vm.chapterTitle).fontSize(Type.tab).fontColor(this.appearance.readerPalette.secondaryText)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                Text(this.vm.turnMode === ReaderMode.Scroll ? `${this.vm.percentage}%` :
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
            Stack({ alignContent: Alignment.BottomStart }) {
              Column({ space: Spacing.md }) {
                if (this.aloud.visible) { this.aloudPanel() }
                this.readerControls()
              }.width('100%')
                .padding({ left: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax),
                  right: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.readerMax), bottom: AppEnv.safeBottomVp + Spacing.md })
            }.width('100%').height('100%')
              .opacity(this.chromeVisible ? 1 : 0)
              .translate({ y: this.chromeVisible ? 0 : Size.readerToolbar })
              .animation({ curve: NativeUI.spring() })
              .hitTestBehavior(this.chromeVisible ? HitTestMode.Transparent : HitTestMode.None)
              .accessibilityLevel(this.chromeVisible ? 'auto' : 'no-hide-descendants')
          }
          this.readerHeader()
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
