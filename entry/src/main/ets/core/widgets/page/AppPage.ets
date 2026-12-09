import { AppearanceStore } from '../../theme/AppearanceStore';
import { GlassKit } from '../../theme/GlassKit';
import { ResponsiveLayout } from '../../theme/ResponsiveLayout';
import { Palette, Size, Spacing } from '../../theme/Tokens';

/**
 * Unified secondary page shell built on native NavDestination.
 * Uses floating STACK title bar with GlassKit blur and responsive content width.
 */
@ComponentV2
export struct AppPage {
  @Param title: string = '';
  @Param maxWidth: number = ResponsiveLayout.settingsMax;
  @Param contentInsetOverride: number = -1;
  @Param scrollable: boolean = true;
  @Param edgeToEdgeContent: boolean = false;
  @Param menus: Array<NavigationMenuItem> = [];
  @Param contentPaddingTop: number = Spacing.lg;
  @Param bottomPadding: number = Spacing.xxl;
  @Param bgColor: ResourceColor = Palette.bg;
  @Param onBackPress: (() => boolean) | undefined = undefined;
  @Param onPageShown: (() => void) | undefined = undefined;
  @BuilderParam content: () => void = this.emptyBuilder;
  @Local private appearance: AppearanceStore = AppearanceStore.shared;
  @Local private measuredWidth: number = 0;

  @Builder
  private emptyBuilder() {}

  private resolvedInset(): number {
    if (this.contentInsetOverride >= 0) {
      return this.contentInsetOverride;
    }
    const width = this.measuredWidth > 0 ? this.measuredWidth : ResponsiveLayout.windowWidth;
    return ResponsiveLayout.inset(width, this.maxWidth);
  }

  build() {
    NavDestination() {
      if (this.scrollable) {
        Scroll() {
          Column() {
            this.content()
          }
          .width('100%')
          .padding({
            left: this.resolvedInset(),
            right: this.resolvedInset(),
            top: Size.navigationCompact + this.contentPaddingTop,
            bottom: ResponsiveLayout.safeBottomVp + this.bottomPadding
          })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      } else {
        Column() {
          this.content()
        }
        .width('100%')
        .height('100%')
        .padding(this.edgeToEdgeContent ? { left: 0, right: 0, top: 0, bottom: 0 } : {
          left: this.resolvedInset(),
          right: this.resolvedInset(),
          top: Size.navigationCompact + this.contentPaddingTop,
          bottom: ResponsiveLayout.safeBottomVp + this.bottomPadding
        })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .title(this.title, {
      barStyle: BarStyle.STACK,
      backgroundBlurStyle: GlassKit.titleBlur({
        liquidGlassEnabled: this.appearance.liquidGlassEnabled,
        style: this.appearance.glassStyle
      })
    })
    .menus(this.menus)
    .safeAreaPadding({ top: ResponsiveLayout.topAvoidVp })
    .backgroundColor(this.bgColor)
    .onBackPressed(() => this.onBackPress ? this.onBackPress() : false)
    .onShown(() => { if (this.onPageShown) { this.onPageShown(); } })
    .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
      const w = Number(size.width);
      if (w > 0) {
        this.measuredWidth = w;
      }
    })
  }
}
