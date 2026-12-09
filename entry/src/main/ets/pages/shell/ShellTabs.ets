import { SymbolGlyphModifier } from '@kit.ArkUI';
import { AppEnv } from '../../app/AppEnv';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { NativeTabsStyle, NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Motion, Palette, Size, Spacing, Type } from '../../core/theme/Tokens';
import { DiscoverPage } from '../../features/discover/DiscoverPage';
import { HomePage } from '../../features/home/HomePage';
import { MinePage } from '../../features/mine/MinePage';
import { ShelfPage } from '../../features/shelf/ShelfPage';

/**
 * Root tab container aligned with Flutter destinations:
 * Home / Library / Discover / Mine + Search action (opens full-screen GlobalSearchPage).
 */
@ComponentV2
export struct ShellTabs {
  @Param windowWidth: number = 0;
  @Param windowHeight: number = 0;
  @Param onReady: () => void = () => {};
  @Local activeIndex: number = 0;
  @Local private appearance: AppearanceStore = AppearanceStore.shared;
  private controller: TabsController = new TabsController();
  private scrollers: Scroller[] = [new Scroller(), new Scroller(), new Scroller(), new Scroller()];

  private isWide(): boolean {
    return ResponsiveLayout.isWideLayout(this.windowWidth, this.windowHeight);
  }

  private selectTab(index: number): void {
    if (index === 4) { return; }
    this.activeIndex = index;
  }

  private contentInset(maxWidth: number): number {
    return ResponsiveLayout.inset(this.windowWidth, maxWidth);
  }

  private tabStyle(icon: Resource, label: string): BottomTabBarStyle {
    const symbols: TabBarSymbol = {
      normal: new SymbolGlyphModifier(icon).fontSize(Size.icon).fontColor([Palette.textSecondary]),
      selected: new SymbolGlyphModifier(icon).fontSize(Size.icon).fontColor([Palette.accent])
        .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.activeIndex)
    };
    const style = BottomTabBarStyle.of(symbols, label)
      .labelStyle({
        selectedColor: Palette.accent,
        unselectedColor: Palette.textSecondary,
        font: { size: Type.tab, weight: FontWeight.Medium }
      })
      .layoutMode(LayoutMode.VERTICAL);
    if (!this.isWide()) {
      if (!NativeUI.usesFloatingTabs() && AppEnv.safeBottomVp > 0) {
        style.padding({ top: Spacing.xs, bottom: AppEnv.safeBottomVp });
      } else if (!this.appearance.floatingNavEnabled && AppEnv.safeBottomVp > 0) {
        style.padding({ top: Spacing.xs, bottom: AppEnv.safeBottomVp });
      }
    }
    return style;
  }

  build() {
    Tabs({
      barPosition: this.isWide() ? BarPosition.Start : BarPosition.End,
      index: $$this.activeIndex,
      controller: this.controller
    }) {
      TabContent() {
        HomePage({
          scroller: this.scrollers[0],
          topInset: Size.navigationCompact + AppEnv.topAvoidVp,
          contentInset: this.contentInset(ResponsiveLayout.statsMax),
          bottomPadding: this.isWide() ? AppEnv.safeBottomVp + Spacing.xl : AppEnv.safeBottomVp + Spacing.pageBottom,
          isWide: this.isWide(),
          onOpenLibrary: () => this.selectTab(1)
        })
      }.tabBar(this.tabStyle($r('sys.symbol.house'), '首页'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        ShelfPage({
          scroller: this.scrollers[1],
          topInset: Size.navigationCompact + AppEnv.topAvoidVp,
          windowWidth: this.windowWidth
        })
      }.tabBar(this.tabStyle($r('sys.symbol.bookshelf'), '书库'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        DiscoverPage({
          scroller: this.scrollers[2],
          topInset: Size.navigationCompact + AppEnv.topAvoidVp,
          contentInset: this.contentInset(ResponsiveLayout.discoverMax)
        })
      }.tabBar(this.tabStyle($r('sys.symbol.compass'), '发现'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        MinePage({
          scroller: this.scrollers[3],
          topInset: Size.navigationCompact + AppEnv.topAvoidVp,
          contentInset: this.contentInset(ResponsiveLayout.settingsMax)
        })
      }.tabBar(this.tabStyle($r('sys.symbol.person'), '我的'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        Column() {}
      }.tabBar(this.tabStyle($r('sys.symbol.magnifyingglass'), '搜索'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .barMode(BarMode.Fixed)
    .scrollable(false)
    .animationDuration(Motion.pageDuration)
    .onAppear(() => this.onReady())
    .attributeModifier(new NativeTabsStyle(
      AppEnv.safeBottomVp,
      this.windowWidth,
      this.appearance.floatingNavEnabled,
      {
        liquidGlassEnabled: this.appearance.liquidGlassEnabled,
        style: this.appearance.glassStyle,
        opacity: this.appearance.glassOpacity
      },
      this.isWide()
    ))
    .onContentWillChange((_currentIndex: number, comingIndex: number): boolean => {
      if (comingIndex === 4) {
        AppRouter.push(RouteName.globalSearch);
        return false;
      }
      return true;
    })
    .onTabBarClick((index: number) => this.selectTab(index))
    .onChange((index: number) => this.selectTab(index))
  }
}
