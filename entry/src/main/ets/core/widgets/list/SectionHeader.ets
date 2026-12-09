import { Palette, Spacing, Type } from '../../theme/Tokens';

/** Native-style grouped section header with optional trailing label or textual action. */
@ComponentV2
export struct SectionHeader {
  @Param title: string = '';
  @Param detail: string = '';
  @Param actionLabel: string = '';
  @Param actionId: string = '';
  @Event onAction: () => void = () => {};

  build() {
    Row({ space: Spacing.sm }) {
      Text(this.title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textSecondary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.detail) {
        Text(this.detail)
          .fontSize(Type.caption)
          .fontColor(Palette.textTertiary)
          .maxLines(1)
          .constraintSize({ maxWidth: '50%' })
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.actionLabel) {
        Button(this.actionLabel)
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .controlSize(ControlSize.SMALL)
          .fontColor(Palette.accent)
          .id(this.actionId)
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .padding({ left: Spacing.sm, right: Spacing.sm })
    .alignItems(VerticalAlign.Center)
  }
}
