import { Palette, Radius, Size, Spacing, Type } from '../../theme/Tokens';

/**
 * Restrained pill selector/filter chip used in shelf categories, search options, and pickers.
 */
@ComponentV2
export struct GlassPill {
  @Param label: string = '';
  @Param selected: boolean = false;
  @Param icon: Resource | undefined = undefined;
  @Param pillId: string = '';
  @Event onActivate: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: Spacing.xs }) {
        if (this.icon) {
          SymbolGlyph(this.icon)
            .fontSize(Size.chevron)
            .fontColor([this.selected ? Palette.accent : Palette.textSecondary])
        }
        Text(this.label)
          .fontSize(Type.label)
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.selected ? Palette.accent : Palette.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .padding({ left: Spacing.md, right: Spacing.md })
      .alignItems(VerticalAlign.Center)
    }
    .height(Size.chipHeight + 4)
    .borderRadius(Radius.pill)
    .backgroundColor(this.selected ? Palette.accentSoft : Palette.surface)
    .border({ width: 0.5, color: this.selected ? Palette.accent : Palette.cardBorder, radius: Radius.pill })
    .id(this.pillId)
    .onClick(() => this.onActivate())
  }
}
