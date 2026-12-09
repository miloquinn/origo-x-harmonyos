import { Palette, Radius } from '../../theme/Tokens';

/** Unified grouped surface card with 20vp radius and 0.5vp subtle border. */
@ComponentV2
export struct SettingsGroup {
  @Param cardPadding: number = 0;
  @BuilderParam content: () => void = this.defaultContent;

  @Builder
  defaultContent() {}

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding(this.cardPadding)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(Palette.surface)
    .borderRadius(Radius.card)
    .border({ width: 0.5, color: Palette.cardBorder })
    .shadow({ radius: 10, color: Palette.cardShadow, offsetX: 0, offsetY: 2 })
    .clip(true)
  }
}
