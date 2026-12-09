import { Palette, Size, Spacing, Type } from '../theme/Tokens';

/** Clamped source text whose disclosure state resets when the content changes. */
@ComponentV2
export struct ExpandableTextBlock {
  @Param text: string = '';
  @Param collapsedLines: number = 6;
  @Param expandThreshold: number = 120;
  @Param copyable: boolean = false;
  @Local expanded: boolean = false;

  @Monitor('text')
  textChanged(): void { this.expanded = false; }

  build() {
    Column({ space: Spacing.sm }) {
      Text(this.text).fontSize(Type.body).fontColor(Palette.textPrimary)
        .lineHeight(Type.body * 1.75).width('100%')
        .maxLines(this.expanded ? 1000 : this.collapsedLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(this.copyable ? CopyOptions.LocalDevice : CopyOptions.None)
      if (this.text.length > this.expandThreshold) {
        Button(this.expanded ? '收起' : '展开').buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor(Palette.accent).fontSize(Type.label).alignSelf(ItemAlign.Start)
          .constraintSize({ minHeight: Size.minimumTouch })
          .onClick(() => { this.expanded = !this.expanded; })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
