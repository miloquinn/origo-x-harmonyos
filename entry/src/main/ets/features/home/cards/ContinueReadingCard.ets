import { BookItem } from '../../../core/library/BookItem';
import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { Palette, Radius, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { BookCover } from '../../../core/widgets/book/BookCover';

@ComponentV2
export struct ContinueReadingCard {
  @Param @Require book: BookItem;

  private progressText(): string {
    const pct = Math.round(Math.max(0, Math.min(1, this.book.progress)) * 100);
    return pct > 0 ? `已读 ${pct}%` : '刚刚打开';
  }

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: Spacing.lg }) {
        BookCover({ book: this.book, compact: false }).width(Size.continueCover)
        Column({ space: Spacing.xs }) {
          Text(this.book.title)
            .fontSize(Type.headline)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.book.author.trim()) {
            Text(this.book.author)
              .fontSize(Type.label)
              .fontColor(Palette.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          Row({ space: Spacing.sm }) {
            Text(this.progressText())
              .fontSize(Type.caption)
              .fontColor(Palette.textTertiary)
            Blank()
            Row({ space: Spacing.xs }) {
              Text('继续阅读')
                .fontSize(Type.label)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.accent)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(Size.chevron)
                .fontColor([Palette.accent])
            }
          }
          .width('100%')
          .margin({ top: Spacing.sm })
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding(Spacing.lg)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .backgroundColor(Palette.surface)
    .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.card })
    .borderRadius(Radius.card)
    .shadow({ radius: 10, color: Palette.cardShadow, offsetX: 0, offsetY: 2 })
    .id('homeContinueCard')
    .onClick(() => AppRouter.push(RouteName.reader, this.book.id))
  }
}
