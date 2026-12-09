import { Palette, Radius } from '../../theme/Tokens';
import { BookItem } from '../../library/BookItem';
import { DefaultCoverStyle } from './DefaultCoverStyle';

/** Original artwork when available; otherwise a locally typeset paper cover. */
@ComponentV2
export struct BookCover {
  @Param @Require book: BookItem = new BookItem('', '', 0, Palette.blueTop, Palette.blueBottom);
  @Param compact: boolean = false;
  @Local failedCoverPaths: string[] = [];
  @Local coverWidth: number = 108;

  @Computed
  get style(): DefaultCoverStyle {
    return DefaultCoverStyle.forBook(this.book.title, this.book.author);
  }

  @Builder
  originalCover(path: string) {
    Image(path).width('100%').height('100%').objectFit(ImageFit.Cover)
      .onError(() => { this.failedCoverPaths = [...this.failedCoverPaths, path]; })
  }

  @Builder
  defaultCover() {
    Stack({ alignContent: Alignment.TopStart }) {
      // A narrow binding edge and a single abstract imprint evoke a printed book.
      Rect().width('4.5%').height('100%').fill(this.style.accent).opacity(0.28)
      Rect().width(0.5).height('100%').fill(this.style.ink).opacity(0.10)
        .position({ x: '4.5%', y: 0 })
      Stack() {}.width('74%').aspectRatio(1).backgroundColor(this.style.accent)
        .borderRadius(999).opacity(0.14)
        .position({ x: '44%', y: '69%' })
      Stack() {}.width('48%').aspectRatio(1).backgroundColor(Color.Transparent)
        .border({ width: 0.75, color: this.style.accent }).borderRadius(999).opacity(0.36)
        .position({ x: '31%', y: '78%' })
      Column({ space: this.compact ? 4 : 8 }) {
        Rect().width(this.compact ? 12 : 20).height(1.5).fill(this.style.accent).opacity(0.85)
          .margin({ bottom: this.compact ? 2 : 6 })
        Text(this.book.title.trim() || '未命名书籍')
          .fontSize(this.compact ? 10.5 : Math.max(13.5, Math.min(24, this.coverWidth * 0.175)))
          .lineHeight(this.compact ? 14 : Math.max(18, Math.min(30, this.coverWidth * 0.225)))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.style.ink)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .align(Alignment.TopStart)
        if (!this.compact && this.book.author.trim()) {
          Text(this.book.author.trim())
            .fontSize(Math.max(9.5, Math.min(12, this.coverWidth * 0.085)))
            .fontColor(this.style.ink)
            .opacity(0.66)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: this.compact ? 10 : this.coverWidth * 0.155,
        right: this.compact ? 6 : this.coverWidth * 0.12,
        top: this.compact ? 9 : this.coverWidth * 0.18
      })
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.style.paper)
    .clip(true)
    .accessibilityLevel('no-hide-descendants')
  }

  build() {
    Stack() {
      if (this.book.customCoverPath && !this.failedCoverPaths.includes(this.book.customCoverPath)) {
        this.originalCover(this.book.customCoverPath)
      } else if (this.book.coverPath && !this.failedCoverPaths.includes(this.book.coverPath)) {
        this.originalCover(this.book.coverPath)
      } else {
        this.defaultCover()
      }
    }
    .width('100%')
    .aspectRatio(2 / 3)
    .backgroundColor(this.style.paper)
    .borderRadius(Radius.cover)
    .border({ width: 0.5, color: Palette.cardBorder })
    .clip(true)
    .shadow(ShadowStyle.OUTER_DEFAULT_XS)
    .onSizeChange((_old: SizeOptions, size: SizeOptions) => { this.coverWidth = Number(size.width); })
    .accessibilityText(`${this.book.title}，${this.book.author}`)
  }
}
