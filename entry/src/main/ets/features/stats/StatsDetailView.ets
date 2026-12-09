import { ReadingDay, ReadingHeatmapCell, ReadingLedger, ReadingRange, ReadingStatsSummary } from '../../core/reading/ReadingLedger';
import { Palette, Spacing, Type } from '../../core/theme/Tokens';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SegmentedControl, SegmentedOption } from '../../core/widgets/list/SegmentedControl';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';

const RANGE_OPTIONS: SegmentedOption[] = [
  { value: '7d', label: '7天' },
  { value: '30d', label: '30天' },
  { value: '90d', label: '90天' },
  { value: '1y', label: '1年' },
  { value: 'all', label: '全部' }
];
const WEEK_INDEXES: number[] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];
const DAY_OFFSETS: number[] = [0, 1, 2, 3, 4, 5, 6];

@ComponentV2
struct StatsMetricItem {
  @Param label: string = '';
  @Param value: string = '';

  build() {
    Column({ space: Spacing.xs }) {
      Text(this.label).fontSize(Type.caption).fontColor(Palette.textSecondary)
      Text(this.value).fontSize(Type.headline).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}

@ComponentV2
export struct StatsDetailView {
  @Param records: ReadingDay[] = [];
  @Local selectedRange: ReadingRange = '7d';

  @Computed
  get summary(): ReadingStatsSummary {
    return ReadingLedger.summarize(this.records, this.selectedRange);
  }

  private formatDuration(seconds: number): string {
    if (seconds <= 0) { return '0 分钟'; }
    if (seconds < 60) { return '不足 1 分钟'; }
    const minutes = Math.floor(seconds / 60);
    if (minutes < 60) { return `${minutes} 分钟`; }
    const hours = Math.floor(minutes / 60);
    const rem = minutes % 60;
    return rem === 0 ? `${hours} 小时` : `${hours} 小时 ${rem} 分`;
  }

  private hourBarHeight(hour: number): number {
    const peak = Math.max(60, ...this.summary.hourlySeconds);
    const value = this.summary.hourlySeconds[hour] ?? 0;
    return Math.max(4, (value / peak) * 68);
  }

  private hourBarColor(hour: number): ResourceColor {
    const seconds = this.summary.hourlySeconds[hour] ?? 0;
    if (seconds > 0 && hour === this.summary.peakHour) {
      return Palette.accent;
    }
    return seconds > 0 ? Palette.accentSoft : Palette.surfaceAlt;
  }

  private heatColor(level: number): ResourceColor {
    const idx = Math.max(0, Math.min(Palette.heatmapLevels.length - 1, Math.round(level)));
    return Palette.heatmapLevels[idx];
  }

  private heatmapCell(cells: ReadingHeatmapCell[], weekIndex: number, dayOffset: number): ReadingHeatmapCell | undefined {
    const idx = weekIndex * 7 + dayOffset;
    return idx >= 0 && idx < cells.length ? cells[idx] : undefined;
  }

  build() {
    Column({ space: Spacing.lg }) {
      Column({ space: Spacing.sm }) {
        SectionHeader({ title: '阶段统计' })
        SegmentedControl({
          options: RANGE_OPTIONS,
          selected: this.selectedRange,
          onSelect: (value: string) => {
            this.selectedRange = value === '30d' ? '30d' : value === '90d' ? '90d' :
              value === '1y' ? '1y' : value === 'all' ? 'all' : '7d';
          }
        })

        SettingsGroup({ cardPadding: Spacing.lg }) {
          Column({ space: Spacing.md }) {
            Row({ space: Spacing.md }) {
              StatsMetricItem({ label: '总时长', value: this.formatDuration(this.summary.totalSeconds) }).layoutWeight(1)
              StatsMetricItem({ label: '总翻页', value: `${this.summary.totalPages} 页` }).layoutWeight(1)
            }.width('100%')
            Divider().color(Palette.hairline)
            Row({ space: Spacing.md }) {
              StatsMetricItem({ label: '日均阅读', value: this.formatDuration(this.summary.averageDailySeconds) }).layoutWeight(1)
              StatsMetricItem({ label: '日均翻页', value: `${Math.round(this.summary.averageDailyPages)} 页` }).layoutWeight(1)
              StatsMetricItem({ label: '阅读天数', value: `${this.summary.activeDays} 天` }).layoutWeight(1)
            }.width('100%')
          }.width('100%')
        }
      }.width('100%')

      Column({ space: Spacing.sm }) {
        SectionHeader({
          title: '阅读时段',
          detail: ReadingLedger.peakWindowLabel(this.summary.peakHour)
        })
        SettingsGroup({ cardPadding: Spacing.lg }) {
          Column({ space: Spacing.sm }) {
            Row({ space: 2 }) {
              ForEach(this.summary.hourlySeconds, (_seconds: number, hour: number) => {
                Column() {
                  Column()
                    .width('100%')
                    .height(this.hourBarHeight(hour))
                    .backgroundColor(this.hourBarColor(hour))
                    .borderRadius(2)
                }.layoutWeight(1).height(72).justifyContent(FlexAlign.End)
              }, (_s: number, hour: number) => `hour-${hour}`)
            }.width('100%')
            Row() {
              Text('00:00').fontSize(10).fontColor(Palette.textTertiary)
              Blank()
              Text('06:00').fontSize(10).fontColor(Palette.textTertiary)
              Blank()
              Text('12:00').fontSize(10).fontColor(Palette.textTertiary)
              Blank()
              Text('18:00').fontSize(10).fontColor(Palette.textTertiary)
              Blank()
              Text('23:00').fontSize(10).fontColor(Palette.textTertiary)
            }.width('100%')
          }.width('100%')
        }
      }.width('100%')

      Column({ space: Spacing.sm }) {
        SectionHeader({ title: '近 90 天阅读记录', detail: '颜色越深读得越久' })
        SettingsGroup({ cardPadding: Spacing.lg }) {
          Row({ space: 4 }) {
            ForEach(WEEK_INDEXES, (weekIdx: number) => {
              Column({ space: 4 }) {
                ForEach(DAY_OFFSETS, (dayOffset: number) => {
                  Column()
                    .width('100%')
                    .aspectRatio(1)
                    .borderRadius(3)
                    .backgroundColor(this.heatColor(
                      this.heatmapCell(this.summary.heatmap, weekIdx, dayOffset)?.level ?? 0
                    ))
                }, (dayOffset: number) => `cell-${weekIdx}-${dayOffset}`)
              }.layoutWeight(1)
            }, (weekIdx: number) => `week-${weekIdx}`)
          }.width('100%')
        }
      }.width('100%')
    }.width('100%')
  }
}
