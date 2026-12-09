import { Palette, Radius, Size, Spacing } from '../../theme/Tokens';

/** Unified switch row with title, caption subtitle below, and optional aligned divider. */
@ComponentV2
export struct SettingsToggleRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param checked: boolean = false;
  @Param interactive: boolean = true;
  @Param icon: Resource | undefined = undefined;
  @Param iconColor: ResourceColor = Palette.accent;
  @Param iconBg: ResourceColor | undefined = undefined;
  @Param showDivider: boolean = false;
  @Param toggleId: string = '';
  @Event onToggle: (isOn: boolean) => void = () => {};

  private dividerStartInset(): number {
    return this.icon ? Spacing.lg + Size.iconBadge + Spacing.md : Spacing.lg;
  }

  build() {
    Column() {
      Row({ space: Spacing.md }) {
        if (this.icon) {
          Stack() {
            SymbolGlyph(this.icon)
              .fontSize(16)
              .fontColor([this.iconColor])
          }
          .width(Size.iconBadge)
          .height(Size.iconBadge)
          .borderRadius(Radius.iconBadge)
          .backgroundColor(this.iconBg !== undefined ? this.iconBg : Palette.accentSoft)
        }
        Column({ space: 3 }) {
          Text(this.title)
            .fontSize(15.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textPrimary)
            .width('100%')
          if (this.subtitle) {
            Text(this.subtitle)
              .fontSize(12.5)
              .fontColor(Palette.textSecondary)
              .lineHeight(18)
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.checked })
          .selectedColor(Palette.accent)
          .enabled(this.interactive)
          .id(this.toggleId)
          .onChange((isOn: boolean) => {
            if (isOn !== this.checked) {
              this.onToggle(isOn);
            }
          })
      }
      .width('100%')
      .constraintSize({ minHeight: Size.minimumTouch + Spacing.sm })
      .padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        Divider()
          .color(Palette.hairline)
          .margin({ left: this.dividerStartInset(), right: Spacing.lg })
      }
    }
    .width('100%')
    .backgroundColor(Palette.surface)
  }
}
