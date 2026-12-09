import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { Palette, Radius, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { SettingsGroup } from '../../../core/widgets/list/SettingsGroup';

@ComponentV2
export struct NewUserChecklist {
  @Param goalSet: boolean = false;
  @Param hasBooks: boolean = false;
  @Param hasSources: boolean = false;
  @Event onSetGoal: () => void = () => {};
  @Event onOpenLibrary: () => void = () => {};

  @Builder
  private stepRow(done: boolean, title: string, detail: string, rowId: string,
    showDivider: boolean, onTap: () => void) {
    Column() {
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Row({ space: Spacing.md }) {
          Stack() {
            SymbolGlyph(done ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
              .fontSize(Size.icon)
              .fontColor([done ? Palette.tintGreen : Palette.accent])
          }
          Column({ space: 2 }) {
            Text(title)
              .fontSize(15.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
            Text(detail)
              .fontSize(12.5)
              .fontColor(Palette.textSecondary)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(Size.chevron)
            .fontColor([Palette.textTertiary])
        }
        .width('100%')
        .padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .backgroundColor(Palette.surface)
      .id(rowId)
      .onClick(() => onTap())

      if (showDivider) {
        Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
      }
    }
    .width('100%')
  }

  build() {
    Column({ space: Spacing.sm }) {
      Text('开始阅读')
        .fontSize(Type.label)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textSecondary)
        .padding({ left: Spacing.sm })
      SettingsGroup() {
        this.stepRow(
          this.goalSet,
          '设定每日阅读目标',
          this.goalSet ? '已设定每日目标，可随时调整' : '例如每天 30 分钟，保持阅读节奏',
          'checklistGoalRow',
          true,
          () => this.onSetGoal()
        )
        this.stepRow(
          this.hasBooks,
          this.hasBooks ? '去书架打开一本书' : '导入本地电子书',
          this.hasBooks ? '书架已有书籍，点这里马上开始' : '支持 TXT、EPUB 与 PDF 文件',
          'checklistLibraryRow',
          true,
          () => this.onOpenLibrary()
        )
        this.stepRow(
          this.hasSources,
          '添加或管理书源',
          this.hasSources ? '已添加书源，可前往发现或搜索书籍' : '导入书源后可搜索与在线阅读',
          'checklistSourceRow',
          false,
          () => AppRouter.push(RouteName.sources)
        )
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
