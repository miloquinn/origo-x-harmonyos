import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';

/** Floating detail action; parameters stay reactive after the catalog loads. */
@ComponentV2
export struct SourceDetailActionButton {
  @Param primary: boolean = false;
  @Param flexWeight: number = 1;
  @Param label: string = '';
  @Param icon: Resource | undefined = undefined;
  @Param active: boolean = true;
  @Event onActivate: () => void = () => {};

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: Spacing.sm }) {
        if (this.icon) {
          SymbolGlyph(this.icon).fontSize(20)
            .fontColor([this.primary ? Palette.onCover : Palette.textPrimary])
        }
        Text(this.label).fontSize(Type.body).fontWeight(FontWeight.Medium)
          .fontColor(this.primary ? Palette.onCover : Palette.textPrimary).textAlign(TextAlign.Center)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').justifyContent(FlexAlign.Center)
    }.height(56).layoutWeight(this.flexWeight)
      .backgroundColor(this.primary ? Palette.accent : Palette.surface)
      .borderRadius(Radius.pill)
      .enabled(this.active).onClick(() => this.onActivate())
  }
}

/** One label/value row; a component rather than a value-passed builder so it updates. */
@ComponentV2
export struct SourceDetailInfoRow {
  @Param label: string = '';
  @Param value: string = '';

  build() {
    Row({ space: Spacing.lg }) {
      Text(this.label).fontSize(Type.label).fontColor(Palette.textSecondary).width(72)
      Text(this.value).fontSize(Type.label).fontColor(Palette.textPrimary)
        .layoutWeight(1).textAlign(TextAlign.End).copyOption(CopyOptions.LocalDevice)
    }.width('100%').constraintSize({ minHeight: Size.minimumTouch - Spacing.xs })
  }
}
