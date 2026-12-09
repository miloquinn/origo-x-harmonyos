import { Palette, Radius, Size, Spacing, Type } from '../theme/Tokens';

/** Pure presentation view for the developer thank-you letter. */
@ComponentV2
export struct WelcomeLetterSheetContent {
  @Param heading: string = '';
  @Param subtitle: string = '';
  @Param paragraphs: string[] = [];
  @Param signature: string = '';
  @Param actionLabel: string = '开始使用';
  @Param showAction: boolean = true;
  @Param contentInset: number = Spacing.xl;
  @Param bottomInset: number = Spacing.xl;
  @Event onAcknowledge: () => void = () => {};

  build() {
    Column() {
      Scroll() {
        Column({ space: Spacing.lg }) {
          Row({ space: Spacing.md }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.book')).fontSize(Size.icon).fontColor([Palette.accent])
            }
            .width(Size.avatar).height(Size.avatar).borderRadius(Radius.pill).backgroundColor(Palette.accentSoft)
            Column({ space: Spacing.xs }) {
              Text(this.heading).fontSize(Type.headline).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
                .width('100%')
              if (this.subtitle) {
                Text(this.subtitle).fontSize(Type.caption).fontColor(Palette.accent).width('100%')
              }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(VerticalAlign.Center)

          Divider().color(Palette.hairline)

          Column({ space: Spacing.md }) {
            ForEach(this.paragraphs, (paragraph: string, index: number) => {
              Text(paragraph).fontSize(Type.body).fontColor(Palette.textPrimary)
                .lineHeight(Type.body * 1.75).width('100%')
            }, (_item: string, index: number) => `welcome-p-${index}`)
          }.width('100%').alignItems(HorizontalAlign.Start)

          if (this.signature) {
            Text(this.signature).fontSize(Type.label).fontColor(Palette.textSecondary)
              .width('100%').textAlign(TextAlign.End).padding({ top: Spacing.sm })
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
          .padding({ left: this.contentInset, right: this.contentInset, top: Spacing.md,
            bottom: this.showAction ? Spacing.lg : this.bottomInset })
      }.layoutWeight(1).width('100%').align(Alignment.TopStart).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)

      if (this.showAction) {
        Column() {
          Button(this.actionLabel).width('100%').constraintSize({ minHeight: Size.minimumTouch })
            .id('welcomeLetterConfirm').onClick(() => this.onAcknowledge())
        }.width('100%').padding({ left: this.contentInset, right: this.contentInset, top: Spacing.sm, bottom: this.bottomInset })
      }
    }.width('100%').height('100%')
  }
}
