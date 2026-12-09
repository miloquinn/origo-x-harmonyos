import { AppEnv } from '../../app/AppEnv';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { NativeUI } from '../../core/theme/NativeUI';
import { Palette, SheetMetrics, Spacing } from '../../core/theme/Tokens';
import { GlassIconButton } from '../../core/widgets/glass/GlassIconButton';
import { TabPageHeader } from '../../core/widgets/page/TabPageHeader';
import { ContinueReadingCard } from './cards/ContinueReadingCard';
import { GoalPickerSheet } from './cards/GoalPickerSheet';
import { NewUserChecklist } from './cards/NewUserChecklist';
import { NoteReviewCard } from './cards/NoteReviewCard';
import { TodayCard } from './cards/TodayCard';
import { HomeViewModel } from './HomeViewModel';

@ComponentV2
export struct HomePage {
  @Param topInset: number = 0;
  @Param contentInset: number = Spacing.lg;
  @Param scroller: Scroller = new Scroller();
  @Param bottomPadding: number = Spacing.pageBottom;
  @Param isWide: boolean = false;
  @Event onOpenLibrary: () => void = () => {};
  @Local private vm: HomeViewModel = new HomeViewModel();

  aboutToAppear(): void {
    this.vm.refreshSecondary();
  }

  @Builder
  private headerActions() {
    GlassIconButton({
      icon: $r('sys.symbol.magnifyingglass'),
      label: '全局搜索',
      buttonId: 'homeSearchButton',
      onActivate: () => AppRouter.push(RouteName.globalSearch)
    })
  }

  @Builder
  private goalSheet() {
    GoalPickerSheet({
      currentMinutes: this.vm.goal.effectiveMinutes,
      bottomInset: AppEnv.safeBottomVp + SheetMetrics.bottomInset,
      onSelect: (minutes: number) => {
        this.vm.showGoalSheet = false;
        void this.vm.goal.setGoalMinutes(minutes);
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Scroll(this.scroller) {
        Column({ space: Spacing.lg }) {
          if (this.vm.isNewUser()) {
            NewUserChecklist({
              goalSet: this.vm.goal.isConfigured,
              hasBooks: this.vm.library.books.length > 0,
              hasSources: this.vm.sources.sources.length > 0,
              onSetGoal: () => { this.vm.showGoalSheet = true; },
              onOpenLibrary: () => this.onOpenLibrary()
            })
          }

          if (this.isWide && this.vm.continueBook()) {
            Row({ space: Spacing.lg }) {
              Column() {
                ContinueReadingCard({ book: this.vm.continueBook()! })
              }.layoutWeight(1)
              Column() {
                TodayCard({
                  todaySeconds: this.vm.todaySeconds(),
                  todayPages: this.vm.reading.pages(),
                  streakDays: this.vm.reading.streak(),
                  weekSeconds: this.vm.weekSeconds(),
                  goalMinutes: this.vm.goal.effectiveMinutes,
                  goalConfigured: this.vm.goal.isConfigured,
                  onTapGoal: () => { this.vm.showGoalSheet = true; }
                })
              }.layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          } else {
            if (this.vm.continueBook()) {
              ContinueReadingCard({ book: this.vm.continueBook()! })
            }
            TodayCard({
              todaySeconds: this.vm.todaySeconds(),
              todayPages: this.vm.totalPages(),
              streakDays: this.vm.reading.streak(),
              weekSeconds: this.vm.weekSeconds(),
              goalMinutes: this.vm.goal.effectiveMinutes,
              goalConfigured: this.vm.goal.isConfigured,
              onTapGoal: () => { this.vm.showGoalSheet = true; }
            })
          }

          if (this.vm.reviewNote()) {
            NoteReviewCard({
              note: this.vm.reviewNote()!,
              canCycle: this.vm.notes.notes.length > 1,
              onCycle: () => this.vm.cycleNote()
            })
          }
        }
        .width('100%')
        .padding({
          left: this.contentInset,
          right: this.contentInset,
          top: this.topInset + Spacing.md,
          bottom: this.bottomPadding
        })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

      TabPageHeader({
        title: '首页',
        contentInset: this.contentInset,
        actions: () => { this.headerActions(); }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.bg)
    .bindSheet($$this.vm.showGoalSheet, this.goalSheet(),
      NativeUI.compactSheetOptions('每日阅读目标', Palette.bg, () => {
        this.vm.showGoalSheet = false;
      }))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
