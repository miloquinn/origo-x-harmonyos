import { Palette, Radius, Size, Spacing, Type } from '../theme/Tokens';

/** Unified native empty-state layout with tinted symbol badge, centered copy and compact actions. */
@ComponentV2
export struct EmptyStateCard {
  @Param icon: Resource = $r('sys.symbol.bookshelf');
  @Param title: string = '';
  @Param message: string = '';
  @Param primaryLabel: string = '';
  @Param primaryEnabled: boolean = true;
  @Param secondaryLabel: string = '';
  @Event onPrimary: () => void = () => {};
  @Event onSecondary: () => void = () => {};

  build() {
    Column({ space: Spacing.lg }) {
      Stack() {
        SymbolGlyph(this.icon).fontSize(26).fontColor([Palette.accent])
      }
      .width(56)
      .height(56)
      .borderRadius(Radius.pill)
      .backgroundColor(Palette.accentSoft)

      Column({ space: Spacing.sm }) {
        Text(this.title)
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.textPrimary)
          .textAlign(TextAlign.Center)
        if (this.message) {
          Text(this.message)
            .fontSize(Type.label)
            .fontColor(Palette.textSecondary)
            .textAlign(TextAlign.Center)
            .lineHeight(21)
        }
      }.constraintSize({ maxWidth: 280 }).alignItems(HorizontalAlign.Center)

      if (this.primaryLabel || this.secondaryLabel) {
        Column({ space: Spacing.xs }) {
          if (this.primaryLabel) {
            Button(this.primaryLabel)
              .buttonStyle(ButtonStyleMode.EMPHASIZED)
              .constraintSize({ minWidth: 156 })
              .height(Size.minimumTouch)
              .borderRadius(Radius.pill)
              .padding({ left: Spacing.xl, right: Spacing.xl })
              .enabled(this.primaryEnabled)
              .onClick(() => this.onPrimary())
          }
          if (this.secondaryLabel) {
            Button(this.secondaryLabel)
              .buttonStyle(ButtonStyleMode.TEXTUAL)
              .fontSize(Type.label)
              .fontColor(Palette.accent)
              .height(Size.iconButton)
              .onClick(() => this.onSecondary())
          }
        }.alignItems(HorizontalAlign.Center).margin({ top: Spacing.xs })
      }
    }
    .width('100%')
    .padding({ left: Spacing.xl, right: Spacing.xl, top: Spacing.xxl, bottom: Spacing.xxl })
    .alignItems(HorizontalAlign.Center)
  }
}
