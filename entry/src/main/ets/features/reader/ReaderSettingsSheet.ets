import { AppEnv } from '../../app/AppEnv';
import { ReaderLayoutField } from '../../core/library/ReaderLayout';
import { ReaderMode } from '../../core/library/ReaderMode';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { FontStore } from '../../core/fonts/FontStore';
import { Radius, ReaderLayoutLimits, ReaderType, SheetMetrics, Size, Spacing, Type } from '../../core/theme/Tokens';
import { ReaderThemePicker } from '../../core/widgets/ReaderThemePicker';
import { SegmentedControl, SegmentedOption } from '../../core/widgets/list/SegmentedControl';
import { ReaderSession } from './ReaderSession';
import { ReaderLayoutControl } from './ReaderLayoutControl';

/** Same groups as Flutter; each native tab owns its scroll area. */
@ComponentV2
export struct ReaderSettingsSheet {
  @Param vm: ReaderSession = new ReaderSession();
  @Param appearance: AppearanceStore = AppearanceStore.shared;
  @Param fonts: FontStore = FontStore.shared;
  @Param selectedTab: number = 0;
  /** Cap passed by the caller (half the window); content may be shorter than this. */
  @Param maxHeight: number = 0;
  @Local advancedExpanded: boolean = false;
  @Event onTabChange: (index: number) => void = () => {};
  @Event onThemeSelected: (id: string) => void = () => {};
  @Event onChooseFont: () => void = () => {};
  @Event onManageThemes: () => void = () => {};
  @Event onCreateTheme: () => void = () => {};
  @Event onClose: () => void = () => {};

  private tabStyle(title: string): SubTabBarStyle {
    return SubTabBarStyle.of(title).selectedMode(SelectedMode.INDICATOR)
      .indicator({ color: this.appearance.readerPalette.accent, height: 2.5 })
      .padding({ left: Spacing.sm, right: Spacing.sm, top: 0, bottom: 0 })
      .labelStyle({ selectedColor: this.appearance.readerPalette.accent,
        unselectedColor: this.appearance.readerPalette.secondaryText, font: { size: 15, weight: FontWeight.Medium } });
  }

  private static readonly fontWeightOptions: SegmentedOption[] = [
    { value: '400', label: '常规' },
    { value: '500', label: '中等' },
    { value: '700', label: '加粗' }
  ];
  private static readonly turnModeOptions: SegmentedOption[] = [
    { value: ReaderMode.Scroll, label: '上下滚动' },
    { value: ReaderMode.Horizontal, label: '左右滑动' },
    { value: ReaderMode.Cover, label: '覆盖翻页' }
  ];

  private selectedWeightValue(): string {
    return this.vm.layout.fontWeight >= 700 ? '700' : this.vm.layout.fontWeight >= 500 ? '500' : '400';
  }

  @Builder
  preview() {
    Column({ space: Spacing.sm + 2 }) {
      Text('效果预览').fontSize(Type.caption).fontColor(this.appearance.readerPalette.secondaryText)
      Text('把好书留在身边，慢慢读。\n每一页，都有新的风景。')
        .fontFamily(this.fonts.familyFor(this.fonts.readerFontId))
        .fontSize(this.vm.fontSize).fontWeight(this.vm.layout.fontWeight)
        .lineHeight(this.vm.fontSize * this.vm.layout.lineHeight).letterSpacing(this.vm.layout.letterSpacing)
        .textIndent(this.vm.layout.paragraphIndent > 0 ? this.vm.fontSize * this.vm.layout.paragraphIndent : 0)
        .textAlign(this.vm.layout.textJustify > 0 ? TextAlign.JUSTIFY : TextAlign.Start)
        .fontColor(this.appearance.readerPalette.text).width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(Spacing.lg)
      .backgroundColor(this.appearance.readerPalette.background).borderRadius(Radius.card)
      .border({ width: 0.5, color: this.appearance.readerPalette.border })
  }

  @Builder
  themePanel() {
    Column({ space: Spacing.lg }) {
      Row({ space: Spacing.md }) {
        Text('阅读主题').fontSize(Type.body).fontWeight(FontWeight.Medium)
          .fontColor(this.appearance.readerPalette.text).layoutWeight(1)
        Text(this.appearance.readerPalette.label).fontSize(Type.label)
          .fontColor(this.appearance.readerPalette.secondaryText).maxLines(1)
          .constraintSize({ maxWidth: '50%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%')
      ReaderThemePicker({ selectedId: this.appearance.readerThemeId, systemDark: this.appearance.systemDark,
        onSelect: (id: string) => this.onThemeSelected(id) })
      Row() {
        Text('自定义主题').fontSize(Type.body).fontWeight(FontWeight.Medium)
          .fontColor(this.appearance.readerPalette.text).layoutWeight(1)
        Button('管理', { type: ButtonType.Normal }).fontSize(Type.label).backgroundColor(Color.Transparent)
          .fontColor(this.appearance.readerPalette.accent).height(Size.minimumTouch)
          .onClick(() => this.onManageThemes())
      }.width('100%')
      ReaderThemePicker({ selectedId: this.appearance.readerThemeId, themes: this.appearance.customPalettes,
        usePresets: false, showCreate: true, actionPalette: this.appearance.readerPalette,
        onSelect: (id: string) => this.onThemeSelected(id),
        onCreate: () => this.onCreateTheme() })
      this.preview()
    }.width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: SheetMetrics.inset, right: SheetMetrics.inset, top: Spacing.lg, bottom: Spacing.lg })
  }

  @Builder
  textPanel() {
    Column({ space: Spacing.lg }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: Spacing.md }) {
          Text('阅读字体').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(this.appearance.readerPalette.text)
            .layoutWeight(1).textAlign(TextAlign.Start)
          Text(this.fonts.option(this.fonts.readerFontId).label).fontSize(13.5)
            .fontColor(this.appearance.readerPalette.secondaryText).maxLines(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron)
            .fontColor([this.appearance.readerPalette.secondaryText])
        }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
      }.width('100%').backgroundColor(this.appearance.readerPalette.controlFill).borderRadius(Radius.card - 4)
        .onClick(() => this.onChooseFont())
      ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '文字大小', value: this.vm.fontSize,
        minimum: ReaderType.min, maximum: ReaderType.max, step: ReaderType.step,
        onChange: (value: number) => { this.vm.setFontSize(value); } })
      Column({ space: Spacing.sm }) {
        Text('字重').fontSize(Type.body).fontColor(this.appearance.readerPalette.text).width('100%')
        SegmentedControl({
          options: ReaderSettingsSheet.fontWeightOptions,
          selected: this.selectedWeightValue(),
          trackColor: this.appearance.readerPalette.controlFill,
          activeBg: this.appearance.readerPalette.background,
          activeText: this.appearance.readerPalette.text,
          inactiveText: this.appearance.readerPalette.secondaryText,
          onSelect: (value: string) => {
            this.vm.setLayout(ReaderLayoutField.FontWeight, Number(value) || 400);
          }
        })
      }.width('100%')
      ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '行距', value: this.vm.layout.lineHeight,
        minimum: ReaderLayoutLimits.minLineHeight, maximum: ReaderLayoutLimits.maxLineHeight,
        step: ReaderLayoutLimits.lineHeightStep, suffix: ' 倍',
        onChange: (value: number) => { this.vm.setLayout(ReaderLayoutField.LineHeight, value); } })
      Column({ space: Spacing.lg }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: Spacing.md }) {
            Column({ space: 3 }) {
              Text('高级排版').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(this.appearance.readerPalette.text)
              Text('字间距 · 段距').fontSize(12.5).fontColor(this.appearance.readerPalette.secondaryText)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            SymbolGlyph(this.advancedExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
              .fontSize(Size.chevron).fontColor([this.appearance.readerPalette.secondaryText])
          }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
        }.width('100%').backgroundColor(this.appearance.readerPalette.controlFill).borderRadius(Radius.card - 4)
          .accessibilityText(this.advancedExpanded ? '高级排版，已展开' : '高级排版，已收起')
          .onClick(() => { this.advancedExpanded = !this.advancedExpanded; })
        if (this.advancedExpanded) {
          ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '字间距', value: this.vm.layout.letterSpacing,
            maximum: ReaderLayoutLimits.maxLetterSpacing, step: ReaderLayoutLimits.letterSpacingStep,
            onChange: (value: number) => { this.vm.setLayout(ReaderLayoutField.LetterSpacing, value); } })
          ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '段距', value: this.vm.layout.paragraphGap,
            maximum: ReaderLayoutLimits.maxParagraphGap, step: ReaderLayoutLimits.marginStep,
            onChange: (value: number) => { this.vm.setLayout(ReaderLayoutField.ParagraphGap, value); } })
        }
      }.width('100%')
      this.preview()
    }.width('100%').padding({ left: SheetMetrics.inset, right: SheetMetrics.inset, top: Spacing.lg, bottom: Spacing.lg })
  }

  @Builder
  layoutPanel() {
    Column({ space: Spacing.lg }) {
      Text('页边距').fontSize(Type.body).fontWeight(FontWeight.Medium)
        .fontColor(this.appearance.readerPalette.text)
      ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '左右边距', value: this.vm.layout.horizontalMargin,
        maximum: ReaderLayoutLimits.maxHorizontalMargin, step: ReaderLayoutLimits.marginStep,
        onChange: (value: number) => { this.vm.setLayout(ReaderLayoutField.HorizontalMargin, value); } })
      ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '上边距', value: this.vm.layout.topMargin,
        maximum: ReaderLayoutLimits.maxVerticalMargin, step: ReaderLayoutLimits.marginStep,
        onChange: (value: number) => { this.vm.setLayout(ReaderLayoutField.TopMargin, value); } })
      ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '下边距', value: this.vm.layout.bottomMargin,
        maximum: ReaderLayoutLimits.maxVerticalMargin, step: ReaderLayoutLimits.marginStep,
        onChange: (value: number) => { this.vm.setLayout(ReaderLayoutField.BottomMargin, value); } })
      Divider().color(this.appearance.readerPalette.border)
      Row({ space: Spacing.md }) {
        Column({ space: 3 }) {
          Text('首行缩进').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(this.appearance.readerPalette.text)
          Text('段落开头空两格').fontSize(12.5).lineHeight(18).fontColor(this.appearance.readerPalette.secondaryText)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: this.vm.layout.paragraphIndent > 0 })
          .selectedColor(this.appearance.readerPalette.accent)
          .onChange((isOn: boolean) => { void this.vm.setLayout(ReaderLayoutField.ParagraphIndent, isOn ? 2 : 0); })
      }.width('100%')
      Row({ space: Spacing.md }) {
        Column({ space: 3 }) {
          Text('两端对齐').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(this.appearance.readerPalette.text)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: this.vm.layout.textJustify > 0 })
          .selectedColor(this.appearance.readerPalette.accent)
          .onChange((isOn: boolean) => { void this.vm.setLayout(ReaderLayoutField.TextJustify, isOn ? 1 : 0); })
      }.width('100%')
      Row({ space: Spacing.md }) {
        Column({ space: 3 }) {
          Text('底部状态栏').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(this.appearance.readerPalette.text)
          Text('显示章节名和阅读进度').fontSize(12.5).lineHeight(18).fontColor(this.appearance.readerPalette.secondaryText)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: this.vm.layout.showInfoBar > 0 })
          .selectedColor(this.appearance.readerPalette.accent)
          .onChange((isOn: boolean) => { void this.vm.setLayout(ReaderLayoutField.ShowInfoBar, isOn ? 1 : 0); })
      }.width('100%')
      Divider().color(this.appearance.readerPalette.border)
      Button('恢复默认排版').width('100%').height(Size.minimumTouch).borderRadius(Radius.card - 4)
        .backgroundColor(this.appearance.readerPalette.controlFill)
        .fontColor(this.appearance.readerPalette.text).onClick(() => { this.vm.resetLayout(); })
    }.width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: SheetMetrics.inset, right: SheetMetrics.inset, top: Spacing.lg, bottom: Spacing.lg })
  }

  @Builder
  pagingPanel() {
    Column({ space: Spacing.lg }) {
      Column({ space: Spacing.sm }) {
        Text('翻页方式').fontSize(Type.body).fontColor(this.appearance.readerPalette.text).width('100%')
        SegmentedControl({
          options: ReaderSettingsSheet.turnModeOptions,
          selected: this.vm.turnMode,
          trackColor: this.appearance.readerPalette.controlFill,
          activeBg: this.appearance.readerPalette.background,
          activeText: this.appearance.readerPalette.text,
          inactiveText: this.appearance.readerPalette.secondaryText,
          onSelect: (value: string) => {
            this.vm.setTurnMode(value === ReaderMode.Horizontal ? ReaderMode.Horizontal :
              value === ReaderMode.Cover ? ReaderMode.Cover : ReaderMode.Scroll);
          }
        })
      }.width('100%')
      Divider().color(this.appearance.readerPalette.border)
      ReaderLayoutControl({ palette: this.appearance.readerPalette, label: '阅读进度', value: this.vm.percentage,
        maximum: 100, step: 1, suffix: '%', onChange: (value: number) => { this.vm.seekPercentage(value); } })
      Text(this.vm.chapterTitle).fontSize(Type.label).fontColor(this.appearance.readerPalette.secondaryText)
        .maxLines(2).width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: SheetMetrics.inset, right: SheetMetrics.inset, top: Spacing.lg, bottom: Spacing.lg })
  }

  build() {
    // The sheet is a fixed half window; each tab scrolls internally. The drag bar belongs
    // to the sheet chrome, never to a scroll area, or dragging down would scroll instead
    // of closing.
    Column() {
      // The sheet title comes from the system header; no duplicate heading here, and no
      // close button — the drag handle and the scrim are the documented exits.
      Tabs({ barPosition: BarPosition.Start, index: this.selectedTab }) {
        TabContent() {
          Scroll() { this.themePanel() }.width('100%').height('100%')
            .align(Alignment.TopStart).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        }.tabBar(this.tabStyle('主题'))
        TabContent() {
          Scroll() { this.textPanel() }.width('100%').height('100%')
            .align(Alignment.TopStart).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        }.tabBar(this.tabStyle('文字'))
        TabContent() {
          Scroll() { this.layoutPanel() }.width('100%').height('100%')
            .align(Alignment.TopStart).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        }.tabBar(this.tabStyle('版式'))
        TabContent() {
          Scroll() { this.pagingPanel() }.width('100%').height('100%')
            .align(Alignment.TopStart).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        }.tabBar(this.tabStyle('翻页'))
      }.width('100%').layoutWeight(1).barMode(BarMode.Fixed).barHeight(Size.search)
        .scrollable(false).onChange((index: number) => this.onTabChange(index))
    }.width('100%')
      .constraintSize({ maxHeight: this.maxHeight > 0 ? this.maxHeight : '100%' })
      // The sheet container owns the rounded corners (see NativeUI.sheetOptions), so the
      // content only contributes its fill and the bottom inset.
      .backgroundColor(this.appearance.readerPalette.surface)
      .padding({ bottom: AppEnv.safeBottomVp + SheetMetrics.bottomInset })
  }
}
