import { SourceSelection } from '../../core/sources/SourceModels';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { DefaultCoverStyle } from '../../core/widgets/book/DefaultCoverStyle';

/** Discovery / search book row with quiet paper fallback cover when no artwork is provided. */
@ComponentV2
export struct DiscoverBookRow {
  @Param selection: SourceSelection | undefined = undefined;
  @Event onActivate: () => void = () => {};
  @Local coverFailed: boolean = false;

  @Computed
  get paperStyle(): DefaultCoverStyle {
    return DefaultCoverStyle.forBook(this.selection?.book.title ?? '', this.selection?.book.author ?? '');
  }

  @Builder
  fallbackCover() {
    Stack({ alignContent: Alignment.TopStart }) {
      Rect().width('4.5%').height('100%').fill(this.paperStyle.accent).opacity(0.28)
      Rect().width(0.5).height('100%').fill(this.paperStyle.ink).opacity(0.10).position({ x: '4.5%', y: 0 })
      Column({ space: 4 }) {
        Rect().width(12).height(1.5).fill(this.paperStyle.accent).opacity(0.85)
        Text((this.selection?.book.title ?? '').trim() || '在线书籍')
          .fontSize(10.5)
          .lineHeight(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.paperStyle.ink)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 9, right: 6, top: 9 })
      .width('100%')
    }
    .width(56)
    .height(84)
    .backgroundColor(this.paperStyle.paper)
    .borderRadius(Radius.cover)
    .border({ width: 0.5, color: Palette.cardBorder })
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
    .clip(true)
  }

  build() {
    if (this.selection) {
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Row({ space: Spacing.md + 2 }) {
          if (this.selection.book.coverUrl && !this.coverFailed) {
            Image(this.selection.book.coverUrl)
              .width(56)
              .height(84)
              .objectFit(ImageFit.Cover)
              .borderRadius(Radius.cover)
              .border({ width: 0.5, color: Palette.cardBorder })
              .shadow(ShadowStyle.OUTER_DEFAULT_XS)
              .onError(() => { this.coverFailed = true; })
          } else {
            this.fallbackCover()
          }
          Column({ space: 4 }) {
            Text(this.selection.book.title)
              .fontSize(15.5)
              .lineHeight(21)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.selection.book.author || '未知作者')
              .fontSize(13)
              .fontColor(Palette.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.selection.source.name)
              .fontSize(Type.caption)
              .fontColor(Palette.textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron).fontColor([Palette.textTertiary])
        }.width('100%').padding(Spacing.md + 2).alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .backgroundColor(Palette.surface)
      .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.card })
      .borderRadius(Radius.card)
      .shadow({ radius: 10, color: Palette.cardShadow, offsetX: 0, offsetY: 2 })
      .onClick(() => this.onActivate())
    }
  }
}
