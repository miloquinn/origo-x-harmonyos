import { LengthMetrics } from '@kit.ArkUI';
import { DAILY_GOAL_OPTIONS } from '../../../core/reading/ReadingGoalStore';
import { Palette, Radius, SheetMetrics, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { GlassPill } from '../../../core/widgets/glass/GlassPill';

@ComponentV2
export struct GoalPickerSheet {
  @Param currentMinutes: number = 30;
  @Param bottomInset: number = SheetMetrics.bottomInset;
  @Event onSelect: (minutes: number) => void = () => {};

  build() {
    Column({ space: Spacing.lg }) {
      Text('每天留出固定时间安静阅读，统计页面会自动记录进度。')
        .fontSize(Type.label)
        .fontColor(Palette.textSecondary)
        .width('100%')

      Flex({
        wrap: FlexWrap.Wrap,
        space: { main: LengthMetrics.vp(Spacing.sm), cross: LengthMetrics.vp(Spacing.sm) }
      }) {
        ForEach(DAILY_GOAL_OPTIONS, (minutes: number) => {
          GlassPill({
            label: `${minutes} 分钟`,
            selected: this.currentMinutes === minutes,
            pillId: `goalOption-${minutes}`,
            onActivate: () => this.onSelect(minutes)
          })
        }, (minutes: number) => `${minutes}`)
      }
      .width('100%')

      if (this.currentMinutes > 0) {
        Button('恢复默认（30 分钟）')
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor(Palette.textSecondary)
          .height(Size.minimumTouch)
          .borderRadius(Radius.pill)
          .onClick(() => this.onSelect(30))
      }
    }
    .width('100%')
    .padding({
      left: SheetMetrics.inset,
      right: SheetMetrics.inset,
      top: Spacing.sm,
      bottom: this.bottomInset
    })
    .alignItems(HorizontalAlign.Start)
  }
}
