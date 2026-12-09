import { ReadingLedger } from '../../../core/reading/ReadingLedger';
import { ReadingStore } from '../../../core/reading/ReadingStore';
import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { NativeUI } from '../../../core/theme/NativeUI';
import { Palette, Radius, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { SettingsGroup } from '../../../core/widgets/list/SettingsGroup';
import { formatHomeMinutesLabel } from '../HomeDashboardLogic';

@ComponentV2
export struct TodayCard {
  @Param todaySeconds: number = 0;
  @Param todayPages: number = 0;
  @Param streakDays: number = 0;
  @Param weekSeconds: number = 0;
  @Param goalMinutes: number = 30;
  @Param goalConfigured: boolean = false;
  @Event onTapGoal: () => void = () => {};
  @Local private reading: ReadingStore = ReadingStore.shared;

  private todayMinutes(): number {
    return Math.floor(this.todaySeconds / 60);
  }

  private barHeight(day: string): number {
    const maximum = Math.max(60, ...this.reading.recentDays().map((d: string) => this.reading.seconds(d)));
    return Math.max(Spacing.xs, (this.reading.seconds(day) / maximum) * 64);
  }

  build() {
    SettingsGroup({ cardPadding: Spacing.lg }) {
      Column({ space: Spacing.lg }) {
        Row({ space: Spacing.lg }) {
          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Stack({ alignContent: Alignment.Center }) {
              Progress({
                value: Math.min(this.todayMinutes(), this.goalMinutes),
                total: Math.max(1, this.goalMinutes),
                type: ProgressType.Ring
              })
                .width(68)
                .height(68)
                .color(Palette.accent)
                .backgroundColor(Palette.segmentTrack)
                .style({ strokeWidth: 7 })
              Column({ space: 1 }) {
                Text(`${this.todayMinutes()}`)
                  .fontSize(Type.headline)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textPrimary)
                Text(`/ ${this.goalMinutes}m`)
                  .fontSize(10.5)
                  .fontColor(Palette.textTertiary)
              }.alignItems(HorizontalAlign.Center)
            }
            .width(72)
            .height(72)
          }
          .backgroundColor(Palette.transparent)
          .accessibilityText(`今日目标 ${this.goalMinutes} 分钟，已完成 ${this.todayMinutes()} 分钟`)
          .id('homeTodayGoalRing')
          .onClick(() => this.onTapGoal())

          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Column({ space: Spacing.xs }) {
              Row({ space: Spacing.xs }) {
                Text('今日')
                  .fontSize(Type.label)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Palette.textSecondary)
                Text(this.goalConfigured ? `目标 ${this.goalMinutes} 分钟` : '点击圆环设目标')
                  .fontSize(Type.caption)
                  .fontColor(Palette.textTertiary)
              }
              Text(`${formatHomeMinutesLabel(this.todaySeconds)} · ${this.todayPages} 页`)
                .fontSize(Type.body)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`连续 ${this.streakDays} 天 · 近 7 天 ${formatHomeMinutesLabel(this.weekSeconds)}`)
                .fontSize(Type.caption)
                .fontColor(Palette.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1)
          .backgroundColor(Palette.transparent)
          .id('homeTodayStatsTrigger')
          .onClick(() => AppRouter.push(RouteName.stats))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: Spacing.sm }) {
          ForEach(this.reading.recentDays(), (day: string) => {
            Column({ space: Spacing.xs }) {
              Column()
                .width(12)
                .height(this.barHeight(day))
                .backgroundColor(day === ReadingLedger.day(Date.now()) ? Palette.accent :
                  (this.reading.seconds(day) > 0 ? Palette.heatmapLevels[2] : Palette.segmentTrack))
                .borderRadius(Radius.pill)
                .animation({ curve: NativeUI.spring() })
              Text(day === ReadingLedger.day(Date.now()) ? '今' : `${Number(day.slice(8))}`)
                .fontSize(11)
                .fontColor(day === ReadingLedger.day(Date.now()) ? Palette.accent : Palette.textTertiary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
          }, (day: string) => day)
        }
        .width('100%')
        .height(86)
        .alignItems(VerticalAlign.Bottom)
        .onClick(() => AppRouter.push(RouteName.stats))
      }
      .width('100%')
    }
  }
}
