import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { NativeUI } from '../../../core/theme/NativeUI';
import { Motion, Palette, Radius, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { BookCover } from '../../../core/widgets/book/BookCover';
import { BookItem, ShelfViewModel } from '../ShelfViewModel';

@ComponentV2
export struct BookCard {
  @Param @Require book: BookItem = new BookItem('', '', 0, Palette.blueTop, Palette.blueBottom);
  @Local pressed: boolean = false;

  private statusLabel(): string {
    if (this.book.progress >= 1) { return '已读完'; }
    if (this.book.lastReadAt > 0 || this.book.progress > 0) {
      return `${Math.max(1, Math.round(this.book.progress * 100))}%`;
    }
    return '未开始';
  }

  private progressRatio(): number {
    return Math.max(0, Math.min(1, this.book.progress));
  }

  build() {
    Column({ space: Spacing.xs }) {
      Stack() {
        Stack({ alignContent: Alignment.BottomStart }) {
          BookCover({ book: this.book })
          if (this.progressRatio() > 0) {
            Row() {
              Row()
                .width(`${Math.max(4, Math.round(this.progressRatio() * 100))}%`)
                .height(2.5)
                .borderRadius(Radius.pill)
                .backgroundColor(Palette.accent)
            }
            .width('100%')
            .height(2.5)
            .backgroundColor('#24000000')
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .width('100%')
        .borderRadius(Radius.cover)
        .clip(true)
      }
      .width('100%')
      .borderRadius(Radius.cover)
      .shadow(ShadowStyle.OUTER_DEFAULT_XS)

      Text(this.book.title)
        .fontSize(Type.label)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textPrimary)
        .maxLines(2)
        .lineHeight(19)
        .width('100%')
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 3 })

      Text(this.statusLabel())
        .fontSize(11.5)
        .fontColor(Palette.textTertiary)
        .maxLines(1)
        .width('100%')
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .id(`shelfBookCard-${this.book.id}`)
    .scale({ x: this.pressed ? Motion.pressedScale : 1, y: this.pressed ? Motion.pressedScale : 1 })
    .animation({ curve: NativeUI.spring() })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) { this.pressed = true; }
      else if (event.type === TouchType.Up || event.type === TouchType.Cancel) { this.pressed = false; }
    })
    .onClick(() => AppRouter.push(RouteName.reader, this.book.id))
    .priorityGesture(LongPressGesture({ repeat: false, duration: 500 }).onAction(() => {
      this.pressed = false;
      AppRouter.push(RouteName.bookDetail, this.book.id);
    }))
    .accessibilityText(`${this.book.title}，${this.book.author}，${this.statusLabel()}，点按阅读，长按管理`)
    .accessibilityLevel('yes')
  }
}

@ComponentV2
export struct BookListRow {
  @Param @Require book: BookItem = new BookItem('', '', 0, Palette.blueTop, Palette.blueBottom);
  @Local pressed: boolean = false;

  private statusText(): string {
    const typeLabel = this.book.mediaType === 'source' ? '书源' : '电子书';
    if (this.book.progress >= 1) { return `${typeLabel} · 已读完`; }
    if (this.book.lastReadAt > 0 || this.book.progress > 0) {
      return `${typeLabel} · 已读 ${Math.max(1, Math.round(this.book.progress * 100))}%`;
    }
    return `${typeLabel} · 未开始`;
  }

  private progressRatio(): number {
    return Math.max(0, Math.min(1, this.book.progress));
  }

  build() {
    Row({ space: Spacing.md + 2 }) {
      Column() {
        BookCover({ book: this.book, compact: true })
      }.width(50)
      Column({ space: 4 }) {
        Text(this.book.title).fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.book.author || '未知作者').fontSize(12.5).fontColor(Palette.textSecondary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.statusText()).fontSize(Type.caption).fontColor(Palette.textTertiary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.progressRatio() > 0 && this.progressRatio() < 1) {
          Row() {
            Row()
              .width(`${Math.max(4, Math.round(this.progressRatio() * 100))}%`)
              .height(2.5)
              .borderRadius(Radius.pill)
              .backgroundColor(Palette.accent)
          }
          .width('100%')
          .height(2.5)
          .borderRadius(Radius.pill)
          .backgroundColor(Palette.segmentTrack)
          .margin({ top: 2 })
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron).fontColor([Palette.textTertiary])
    }
    .width('100%')
    .padding(Spacing.md + 2)
    .backgroundColor(Palette.surface)
    .borderRadius(Radius.card)
    .border({ width: 0.5, color: Palette.cardBorder })
    .shadow({ radius: 10, color: Palette.cardShadow, offsetX: 0, offsetY: 2 })
    .id(`shelfBookRow-${this.book.id}`)
    .scale({ x: this.pressed ? Motion.pressedScale : 1, y: this.pressed ? Motion.pressedScale : 1 })
    .animation({ curve: NativeUI.spring() })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) { this.pressed = true; }
      else if (event.type === TouchType.Up || event.type === TouchType.Cancel) { this.pressed = false; }
    })
    .onClick(() => AppRouter.push(RouteName.reader, this.book.id))
    .priorityGesture(LongPressGesture({ repeat: false, duration: 500 }).onAction(() => {
      this.pressed = false;
      AppRouter.push(RouteName.bookDetail, this.book.id);
    }))
    .accessibilityText(`${this.book.title}，${this.book.author}，${this.statusText()}，点按阅读，长按管理`)
    .accessibilityLevel('yes')
  }
}

/**
 * A book while the shelf is organized: tap selects, long-press drags inside the Grid.
 */
@ComponentV2
export struct ArrangeCard {
  @Param @Require vm: ShelfViewModel = new ShelfViewModel();
  @Param @Require book: BookItem = new BookItem('', '', 0, Palette.blueTop, Palette.blueBottom);

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: Spacing.xs }) {
        BookCover({ book: this.book })
        Text(this.book.title).fontSize(Type.label).fontColor(Palette.textPrimary)
          .maxLines(2).lineHeight(19).width('100%').textOverflow({ overflow: TextOverflow.Ellipsis })
      }.alignItems(HorizontalAlign.Start).width('100%')
        .opacity(this.vm.selectedIds.includes(this.book.id) ? 0.6 : 1)
        .animation({ curve: NativeUI.spring() })
        .onClick(() => this.vm.toggle(this.book.id))
      Text(this.vm.selectedIds.includes(this.book.id) ? '✓' : '').fontSize(Type.caption).fontWeight(FontWeight.Bold)
        .fontColor(Palette.onCover).textAlign(TextAlign.Center)
        .width(Size.smallIcon + 4).height(Size.smallIcon + 4).borderRadius((Size.smallIcon + 4) / 2)
        .backgroundColor(this.vm.selectedIds.includes(this.book.id) ? Palette.accent : Palette.transparent)
        .border({ width: 1.5, color: Palette.onCover })
        .margin({ top: Spacing.xs, right: Spacing.xs })
        .hitTestBehavior(HitTestMode.None)
    }.width('100%').id(`shelfArrangeCard-${this.book.id}`).accessibilityLevel('yes')
      .accessibilityText(`${this.book.title}，${this.vm.selectedIds.includes(this.book.id) ? '已选中' : '点按选中'}，长按拖动排序`)
  }
}
