import { ReaderPalette, ReaderThemes } from '../theme/ReaderThemes';
import { Palette, Radius, Size, Spacing, ThemeSize, Type } from '../theme/Tokens';

/** A single horizontal native list; persistence and navigation belong to its owner. */
@ComponentV2
export struct ReaderThemePicker {
  @Param selectedId: string = 'day';
  @Param systemDark: boolean = false;
  @Param themes: ReaderPalette[] = [];
  @Param usePresets: boolean = true;
  @Param showCreate: boolean = false;
  @Param actionPalette: ReaderPalette | undefined = undefined;
  @Event onSelect: (id: string) => void = () => {};
  @Event onCreate: () => void = () => {};
  private scroller: ListScroller = new ListScroller();

  private options(): ReaderPalette[] { return this.usePresets ? ReaderThemes.all(this.systemDark) : this.themes; }
  private selectedIndex(): number { return Math.max(0, this.options().findIndex((theme: ReaderPalette) => theme.id === this.selectedId)); }

  @Monitor('selectedId')
  selectionChanged(): void {
    const index = this.options().findIndex((theme: ReaderPalette) => theme.id === this.selectedId);
    if (index >= 0) { this.scroller.scrollToIndex(index, true, ScrollAlign.CENTER); }
  }

  build() {
    List({ space: Spacing.md, initialIndex: this.selectedIndex(), scroller: this.scroller }) {
      ForEach(this.options(), (theme: ReaderPalette) => {
        ListItem() {
          Button({ type: ButtonType.Normal }) {
            Column({ space: Spacing.md }) {
              Row() {
                Text('阅 Aa').fontSize(Type.headline).fontColor(theme.text).layoutWeight(1).textAlign(TextAlign.Start)
                if (theme.id === this.selectedId) {
                  SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([theme.accent])
                }
              }.width('100%')
              Text(theme.label).fontSize(Type.label).fontColor(theme.secondaryText).width('100%')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Start)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(Spacing.md)
          }.width(ThemeSize.tileWidth).height(ThemeSize.tileHeight - Spacing.sm)
            .backgroundColor(theme.background)
            .border({ width: theme.id === this.selectedId ? 2 : 1,
              color: theme.id === this.selectedId ? theme.accent : theme.border, radius: Radius.cover })
            .borderRadius(Radius.cover).clip(true)
            .id(`themeOption-${theme.id}`)
            .accessibilityText(`${theme.label}${theme.id === this.selectedId ? '，已选中' : ''}`)
            .onClick(() => this.onSelect(theme.id))
        }
      }, (theme: ReaderPalette) => `${theme.id}:${theme.label}:${theme.background}:${theme.text}:${theme.secondaryText}:${theme.accent}`)
      if (this.showCreate) {
        ListItem() {
          Button({ type: ButtonType.Normal }) {
            Column({ space: Spacing.md }) {
              SymbolGlyph($r('sys.symbol.plus')).fontSize(Size.icon).fontColor([this.actionPalette?.accent ?? Palette.accent])
              Text('新建主题').fontSize(Type.label).fontColor(this.actionPalette?.accent ?? Palette.accent)
            }
          }.width(ThemeSize.tileWidth).height(ThemeSize.tileHeight - Spacing.sm)
            .backgroundColor(this.actionPalette?.controlFill ?? Palette.surface).borderRadius(Radius.cover)
            .id('createReaderTheme').onClick(() => this.onCreate())
        }
      }
    }.width('100%').height(ThemeSize.tileHeight).listDirection(Axis.Horizontal)
      .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
  }
}
