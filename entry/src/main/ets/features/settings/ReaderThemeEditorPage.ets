import { AppRouter } from '../../core/router/AppRouter';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { GlassBarStyle } from '../../core/theme/GlassModifiers';
import { ReaderCustomTheme, ThemeColor } from '../../core/theme/ReaderCustomTheme';
import { ReaderPalette, ReaderThemes } from '../../core/theme/ReaderThemes';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Palette, Radius, Size, Spacing, ThemeSize, Type } from '../../core/theme/Tokens';
import { FontStore } from '../../core/fonts/FontStore';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';

/** Color edits stay local until the user saves; the reader never sees an unfinished draft. */
@ComponentV2
export struct ReaderThemeEditorPage {
  @Param contentInset: number = Spacing.lg;
  @Param themeId: string = '';
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local fonts: FontStore = FontStore.shared;
  @Local editingId: string = '';
  @Local name: string = '';
  @Local paperColor: string = ReaderThemes.day.background;
  @Local text: string = ReaderThemes.day.text;
  @Local controlBar: string = ReaderThemes.day.controlBar;
  @Local accent: string = ReaderThemes.day.accent;
  @Local colorIndex: number = 0;
  @Local hex: string = ReaderThemes.day.background;
  @Local precise: boolean = false;
  @Local saving: boolean = false;
  @Local error: string = '';
  private original: ReaderPalette = ReaderThemes.day;
  private originalAccent: string = ReaderThemes.day.accent;
  private initialDraft: string = '';
  private leaving: boolean = false;
  private bottomBarStyle: GlassBarStyle = new GlassBarStyle();

  aboutToAppear(): void {
    const copying = this.themeId.startsWith('copy:');
    const sourceId = copying ? this.themeId.slice(5) : this.themeId;
    const existing = this.appearance.customThemes.find((theme: ReaderCustomTheme) => theme.id === sourceId);
    this.editingId = existing && !copying ? existing.id : '';
    this.original = sourceId ? this.appearance.resolveReaderTheme(sourceId) : this.appearance.readerPalette;
    this.originalAccent = existing?.accent ?? this.original.accent;
    this.name = existing ? `${existing.name}${copying ? ' 副本' : ''}`.slice(0, ReaderCustomTheme.nameLimit) :
      `我的主题 ${this.appearance.customThemes.length + 1}`;
    this.resetColors();
    this.initialDraft = this.fingerprint();
  }

  @Computed
  get previewPalette(): ReaderPalette {
    return new ReaderCustomTheme(this.editingId, this.name || '我的主题', this.paperColor, this.text,
      this.controlBar, this.accent).palette();
  }
  @Computed
  get validation(): string {
    if (!ThemeColor.normalize(this.hex)) { return '请输入 6 位颜色值，例如 #F3F5F7'; }
    try {
      ReaderCustomTheme.validate(new ReaderCustomTheme(this.editingId, this.name, this.paperColor,
        this.text, this.controlBar, this.accent));
      return '';
    } catch (error) { return (error as Error).message; }
  }

  private currentColor(): string {
    return this.colorIndex === 1 ? this.text : this.colorIndex === 2 ? this.controlBar : this.colorIndex === 3 ? this.accent : this.paperColor;
  }
  private setColor(color: string): void {
    if (this.colorIndex === 1) { this.text = color; }
    else if (this.colorIndex === 2) { this.controlBar = color; }
    else if (this.colorIndex === 3) { this.accent = color; }
    else { this.paperColor = color; }
    this.hex = color; this.error = '';
  }
  private selectField(index: number): void { this.colorIndex = index; this.hex = this.currentColor(); }
  private swatches(): string[] {
    const colors = ReaderThemes.all(false).slice(1).map((theme: ReaderPalette) =>
      this.colorIndex === 1 ? theme.text : this.colorIndex === 2 ? theme.controlBar : this.colorIndex === 3 ? theme.accent : theme.background);
    return colors.filter((color: string, index: number, source: string[]) => source.indexOf(color) === index);
  }
  private setChannel(index: number, value: number): void {
    const color = this.currentColor();
    this.setColor(ThemeColor.fromChannels(index === 0 ? value : ThemeColor.channel(color, 0),
      index === 1 ? value : ThemeColor.channel(color, 1), index === 2 ? value : ThemeColor.channel(color, 2)));
  }
  private resetColors(): void {
    this.paperColor = this.original.background; this.text = this.original.text;
    this.controlBar = this.original.controlBar; this.accent = this.originalAccent;
    this.hex = this.currentColor(); this.error = '';
  }
  private fingerprint(): string {
    return JSON.stringify([this.name, this.paperColor, this.text, this.controlBar, this.accent]);
  }
  private async save(): Promise<void> {
    if (this.saving || this.validation) { return; }
    this.saving = true; this.error = '';
    try {
      await this.appearance.saveCustomTheme(new ReaderCustomTheme(this.editingId, this.name,
        this.paperColor, this.text, this.controlBar, this.accent));
      this.initialDraft = this.fingerprint();
      AppFeedback.show(this.getUIContext(), '主题已保存并使用');
      AppRouter.pop();
    } catch (error) { this.error = (error as Error).message || '主题未能保存，请重试'; }
    finally { this.saving = false; }
  }
  private async confirmLeave(): Promise<void> {
    if (this.leaving) { return; }
    this.leaving = true;
    try {
      const leave = await AppConfirm.ask(this.getUIContext(), {
        title: '放弃本次修改？',
        message: '尚未保存的配色会丢失。',
        confirmText: '放弃修改',
        cancelText: '继续编辑',
        destructive: true
      });
      if (leave) { AppRouter.pop(); }
    } catch (_) {} finally { this.leaving = false; }
  }

  @Builder
  preview() {
    Column() {
      Row({ space: Spacing.md }) {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(Size.smallIcon).fontColor([this.text])
        Text('第一章').fontSize(Type.label).fontColor(this.text).layoutWeight(1)
        SymbolGlyph($r('sys.symbol.bookmark')).fontSize(Size.smallIcon).fontColor([this.text])
      }.width('100%').padding(Spacing.md).backgroundColor(this.controlBar)
      Text('把好书留在身边，慢慢读。\n每一页，都有新的风景。')
        .fontFamily(this.fonts.readerFamily).fontSize(Type.headline).lineHeight(Type.headline * 1.75)
        .fontColor(this.text).width('100%').padding(Spacing.lg).backgroundColor(this.paperColor)
      Row({ space: Spacing.md }) {
        Text('1 / 24').fontSize(Type.caption).fontColor(this.previewPalette.secondaryText).layoutWeight(1)
        SymbolGlyph($r('sys.symbol.gearshape')).fontSize(Size.smallIcon).fontColor([this.previewPalette.accent])
      }.width('100%').padding(Spacing.md).backgroundColor(this.controlBar)
    }.width('100%').borderRadius(Radius.card).clip(true).id('readerThemePreview')
  }

  @Builder
  colorTabs() {
    Tabs({ index: this.colorIndex }) {
      TabContent() {}.tabBar(this.colorTabStyle('背景'))
      TabContent() {}.tabBar(this.colorTabStyle('文字'))
      TabContent() {}.tabBar(this.colorTabStyle('控制栏'))
      TabContent() {}.tabBar(this.colorTabStyle('强调色'))
    }.width('100%').height(Size.navigationCompact + Spacing.sm).barHeight(Size.navigationCompact)
      .barMode(BarMode.Fixed).scrollable(false)
      .onChange((index: number) => this.selectField(index))
  }

  private colorTabStyle(title: string): SubTabBarStyle {
    return SubTabBarStyle.of(title).padding({ left: Spacing.sm, right: Spacing.sm, top: 0, bottom: 0 })
      .labelStyle({ selectedColor: Palette.accent, unselectedColor: Palette.textSecondary, font: { size: Type.label } });
  }

  @Builder
  colorPicker() {
    Column({ space: Spacing.md }) {
      this.colorTabs()
      List({ space: Spacing.sm }) {
        ForEach(this.swatches(), (color: string) => {
          ListItem() {
            Button({ type: ButtonType.Circle }) {
              if (this.currentColor() === color) {
                SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([ThemeColor.foreground(color)])
              }
            }.width(ThemeSize.swatch).height(ThemeSize.swatch).backgroundColor(color)
              .border({ width: 1, color: Palette.hairline }).accessibilityText(`颜色 ${color}`)
              .onClick(() => this.setColor(color))
          }
        }, (color: string) => color)
      }.width('100%').height(ThemeSize.swatch + Spacing.sm).listDirection(Axis.Horizontal).scrollBar(BarState.Off)
      Row({ space: Spacing.md }) {
        Text('颜色值').fontSize(Type.label).fontColor(Palette.textSecondary)
        TextInput({ text: this.hex, placeholder: '#RRGGBB' }).maxLength(7).layoutWeight(1)
          .backgroundColor(Palette.surface).id('readerThemeHex').accessibilityText('颜色值')
          .onChange((value: string) => {
            this.hex = value;
            const color = ThemeColor.normalize(value);
            if (color) { this.setColor(color); }
          })
      }.width('100%')
      Button({ type: ButtonType.Normal }) {
        Row() {
          Text('精细调色').fontSize(Type.label).fontColor(Palette.textPrimary).layoutWeight(1).textAlign(TextAlign.Start)
          SymbolGlyph(this.precise ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
            .fontSize(Size.smallIcon).fontColor([Palette.textSecondary])
        }.width('100%')
      }.width('100%').height(Size.minimumTouch).backgroundColor(Palette.transparent)
        .onClick(() => { this.precise = !this.precise; })
      if (this.precise) {
        ForEach([0, 1, 2], (index: number) => {
          Row({ space: Spacing.sm }) {
            Text(['红', '绿', '蓝'][index]).fontSize(Type.label).fontColor(Palette.textSecondary)
            Slider({ value: ThemeColor.channel(this.currentColor(), index), min: 0, max: 255, step: 1 })
              .layoutWeight(1).height(Size.minimumTouch).accessibilityText(['红色', '绿色', '蓝色'][index])
              .onChange((value: number) => this.setChannel(index, value))
            Text(`${ThemeColor.channel(this.currentColor(), index)}`).fontSize(Type.caption).fontColor(Palette.textSecondary)
              .width(ThemeSize.colorValue).textAlign(TextAlign.End)
          }.width('100%')
        })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    AppPage({
      title: this.editingId ? '编辑阅读主题' : '新建阅读主题',
      scrollable: false,
      edgeToEdgeContent: true,
      contentInsetOverride: this.contentInset,
      onBackPress: () => {
        if (this.saving) { return true; }
        if (this.fingerprint() === this.initialDraft && ThemeColor.normalize(this.hex)) { return false; }
        void this.confirmLeave();
        return true;
      }
    }) {
      Column() {
        Scroll() {
          Column({ space: Spacing.lg }) {
            this.preview()
            Column({ space: Spacing.sm }) {
              Text('主题名称').fontSize(Type.label).fontColor(Palette.textSecondary)
              TextInput({ text: this.name, placeholder: '给主题起个名字' }).maxLength(ReaderCustomTheme.nameLimit)
                .backgroundColor(Palette.surface).id('readerThemeName').onChange((value: string) => { this.name = value; })
            }.width('100%').alignItems(HorizontalAlign.Start)
            this.colorPicker()
            Text(this.error || this.validation || '配色清晰可读')
              .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%').id('readerThemeValidation')
            Button('恢复初始配色', { type: ButtonType.Normal }).backgroundColor(Palette.transparent)
              .fontColor(Palette.accent).fontSize(Type.label).height(Size.minimumTouch).onClick(() => this.resetColors())
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({
              left: this.contentInset,
              right: this.contentInset,
              top: Size.navigationCompact + Spacing.lg,
              bottom: Spacing.lg
            })
        }.width('100%').layoutWeight(1).align(Alignment.TopStart).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
          .enabled(!this.saving)
        Row() {
          Button(this.saving ? '正在保存…' : '保存并使用').width('100%').height(Size.minimumTouch)
            .enabled(!this.saving && !this.validation).id('saveReaderTheme').onClick(() => this.save())
        }.width('100%').padding({
          left: this.contentInset,
          right: this.contentInset,
          top: Spacing.md,
          bottom: ResponsiveLayout.safeBottomVp + Spacing.lg
        }).attributeModifier(this.bottomBarStyle)
      }.width('100%').height('100%')
    }
  }
}
