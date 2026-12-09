import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { ReadingLedger } from '../../core/reading/ReadingLedger';
import { LibraryStore } from '../../core/library/LibraryStore';
import { BookItem } from '../../core/library/BookItem';
import { BookCover } from '../../core/widgets/book/BookCover';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { AppPage } from '../../core/widgets/page/AppPage';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { StatsDetailView } from './StatsDetailView';

@ComponentV2
struct StatsSummaryRow {
  @Param label: string = '';
  @Param value: string = '';
  @Param showDivider: boolean = false;

  build() {
    Column() {
      Row() {
        Text(this.label).fontSize(15.5).fontColor(Palette.textSecondary).layoutWeight(1)
        Text(this.value).fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
      }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
      if (this.showDivider) {
        Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
      }
    }.width('100%')
  }
}

@ComponentV2
struct StatsHeroCard {
  @Param icon: Resource = $r('sys.symbol.clock');
  @Param iconColor: ResourceColor = Palette.accent;
  @Param iconBg: ResourceColor = Palette.accentSoft;
  @Param label: string = '';
  @Param value: number = 0;
  @Param unit: string = '';
  @Param detail: string = '';

  build() {
    Column({ space: Spacing.sm }) {
      Row({ space: Spacing.sm }) {
        Stack() {
          SymbolGlyph(this.icon).fontSize(14).fontColor([this.iconColor])
        }.width(26).height(26).borderRadius(8).backgroundColor(this.iconBg)
        Text(this.label).fontSize(13).fontWeight(FontWeight.Medium).fontColor(Palette.textSecondary)
      }.alignItems(VerticalAlign.Center)
      Row({ space: Spacing.xs }) {
        Text(`${this.value}`).fontSize(31).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
        Text(this.unit).fontSize(Type.caption).fontColor(Palette.textSecondary).margin({ bottom: 4 })
      }.alignItems(VerticalAlign.Bottom).margin({ top: 2 })
      if (this.detail) {
        Text(this.detail).fontSize(Type.caption).fontColor(Palette.textTertiary)
      }
    }.alignItems(HorizontalAlign.Start).padding(Spacing.md + 2)
      .backgroundColor(Palette.surface).borderRadius(Radius.card)
      .border({ width: 0.5, color: Palette.cardBorder })
      .shadow({ radius: 10, color: Palette.cardShadow, offsetX: 0, offsetY: 2 })
      .width('100%')
  }
}

@ComponentV2
export struct StatsPage {
  @Param contentInset: number = Spacing.lg;
  @Local reading: ReadingStore = ReadingStore.shared;
  @Local library: LibraryStore = LibraryStore.shared;

  @Computed
  get recentBooks(): BookItem[] {
    return this.library.books.filter((book: BookItem) => book.lastReadAt > 0)
      .sort((a: BookItem, b: BookItem) => b.lastReadAt - a.lastReadAt).slice(0, 10);
  }

  private weekSeconds(): number {
    return this.reading.recentDays().reduce((total: number, day: string) => total + this.reading.seconds(day), 0);
  }

  private booksReadCount(): number {
    return new Set(this.reading.records.map((record) => record.bookId)).size;
  }

  private finishedBooksCount(): number {
    return this.library.books.filter((book: BookItem) => book.progress >= 1).length;
  }

  private barHeight(day: string): number {
    const maximum = Math.max(60, ...this.reading.recentDays().map((value: string) => this.reading.seconds(value)));
    return Math.max(Spacing.xs, this.reading.seconds(day) / maximum * Size.chartHeight);
  }

  private timeLabel(seconds: number): string {
    return seconds > 0 && seconds < 60 ? '不足 1 分钟' : `${Math.floor(seconds / 60)} 分钟`;
  }

  build() {
    AppPage({
      title: '阅读统计',
      maxWidth: ResponsiveLayout.statsMax,
      contentInsetOverride: this.contentInset
    }) {
      Column({ space: Spacing.xl }) {
        Column({ space: Spacing.md }) {
          Row({ space: Spacing.md }) {
            StatsHeroCard({
              icon: $r('sys.symbol.clock'),
              iconColor: Palette.accent,
              iconBg: Palette.accentSoft,
              label: '今日阅读',
              value: Math.floor(this.reading.seconds(ReadingLedger.day(Date.now())) / 60),
              unit: '分钟',
              detail: `已翻 ${this.reading.pages(ReadingLedger.day(Date.now()))} 页`
            }).layoutWeight(1)
            StatsHeroCard({
              icon: $r('sys.symbol.calendar'),
              iconColor: Palette.tintGreen,
              iconBg: Palette.tintGreenSoft,
              label: '连续阅读',
              value: this.reading.streak(),
              unit: '天',
              detail: `近 7 天 ${this.timeLabel(this.weekSeconds())}`
            }).layoutWeight(1)
          }.width('100%')
        }.width('100%')

        Column({ space: Spacing.sm }) {
          SectionHeader({ title: '近 7 天', detail: this.timeLabel(this.weekSeconds()) })
          SettingsGroup({ cardPadding: Spacing.lg }) {
            Column({ space: Spacing.md + 2 }) {
              Row({ space: Spacing.sm }) {
                ForEach(this.reading.recentDays(), (day: string) => {
                  Column({ space: 6 }) {
                    Text(`${Math.floor(this.reading.seconds(day) / 60)}`).fontSize(11.5)
                      .fontColor(this.reading.seconds(day) >= 60 ? Palette.textSecondary : Palette.textTertiary)
                    Column().width(Size.chartBar).height(this.barHeight(day))
                      .backgroundColor(day === ReadingLedger.day(Date.now()) ? Palette.accent :
                        (this.reading.seconds(day) > 0 ? Palette.heatmapLevels[2] : Palette.segmentTrack))
                      .borderRadius(Radius.pill).animation({ curve: NativeUI.spring() })
                    Text(day === ReadingLedger.day(Date.now()) ? '今天' : `${Number(day.slice(8))}日`)
                      .fontSize(11.5)
                      .fontWeight(day === ReadingLedger.day(Date.now()) ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(day === ReadingLedger.day(Date.now()) ? Palette.accent : Palette.textSecondary)
                  }.layoutWeight(1).alignItems(HorizontalAlign.Center)
                    .accessibilityText(`${day}，${this.timeLabel(this.reading.seconds(day))}`)
                }, (day: string) => day)
              }.width('100%').height(Size.chartHeight + Type.caption * 2 + Spacing.xl).alignItems(VerticalAlign.Bottom)
            }.alignItems(HorizontalAlign.Start).width('100%')
          }
        }.width('100%')

        StatsDetailView({ records: this.reading.records })

        Column({ space: Spacing.sm }) {
          SectionHeader({ title: '书库统计' })
          SettingsGroup() {
            StatsSummaryRow({ label: '读过的书', value: `${this.booksReadCount()} 本`, showDivider: true })
            StatsSummaryRow({ label: '已读完', value: `${this.finishedBooksCount()} 本`, showDivider: true })
            StatsSummaryRow({ label: '书库藏书', value: `${this.library.books.length} 本` })
          }
        }.width('100%')

        if (this.recentBooks.length > 0) {
          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '最近阅读' })
            SettingsGroup() {
              ForEach(this.recentBooks, (book: BookItem, index: number) => {
                Column() {
                  if (index > 0) {
                    Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
                  }
                  Button({ type: ButtonType.Normal, stateEffect: true }) {
                    Row({ space: Spacing.md }) {
                      BookCover({ book, compact: true }).width(36)
                      Column({ space: 3 }) {
                        Text(book.title).fontSize(15.5).fontWeight(FontWeight.Medium)
                          .fontColor(Palette.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(`${this.timeLabel(this.reading.seconds('', book.id))} · 已读 ${Math.round(book.progress * 100)}%`)
                          .fontSize(12.5).fontColor(Palette.textSecondary)
                      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron).fontColor([Palette.textTertiary])
                    }.padding({ left: Spacing.lg, right: Spacing.lg, top: 12, bottom: 12 }).width('100%')
                  }.width('100%').backgroundColor(Palette.surface)
                    .onClick(() => AppRouter.push(RouteName.reader, book.id))
                }.width('100%')
              }, (book: BookItem) => book.id)
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
        }

        if (this.reading.error) {
          Text(this.reading.error)
            .fontSize(Type.caption).fontColor(Palette.textTertiary).width('100%').textAlign(TextAlign.Center)
        }
      }.width('100%')
    }
  }
}
