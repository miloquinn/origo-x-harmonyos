import { AppearanceStore } from '../../theme/AppearanceStore';
import { GlassBarStyle } from '../../theme/GlassModifiers';
import { ResponsiveLayout } from '../../theme/ResponsiveLayout';
import { Radius, Spacing } from '../../theme/Tokens';

/**
 * Floating bottom glass action bar used for multi-select actions and primary detail CTAs.
 */
@ComponentV2
export struct GlassBar {
  @Param maxWidth: number = ResponsiveLayout.tabsMax;
  @Param horizontalPadding: number = Spacing.lg;
  @Param bottomMargin: number = -1;
  @BuilderParam content: () => void = this.emptyBuilder;
  @Local private appearance: AppearanceStore = AppearanceStore.shared;

  @Builder
  private emptyBuilder() {}

  private resolvedBottomMargin(): number {
    if (this.bottomMargin >= 0) {
      return this.bottomMargin;
    }
    const safe = ResponsiveLayout.safeBottomVp;
    return safe > 0 ? safe + Spacing.sm : Spacing.lg;
  }

  build() {
    Column() {
      Row({ space: Spacing.sm }) {
        this.content()
      }
      .width('100%')
      .constraintSize({ maxWidth: this.maxWidth })
      .padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.sm, bottom: Spacing.sm })
      .borderRadius(Radius.panel)
      .attributeModifier(new GlassBarStyle({
        liquidGlassEnabled: this.appearance.liquidGlassEnabled,
        style: this.appearance.glassStyle,
        opacity: this.appearance.glassOpacity
      }))
    }
    .width('100%')
    .padding({
      left: this.horizontalPadding,
      right: this.horizontalPadding,
      bottom: this.resolvedBottomMargin()
    })
    .alignItems(HorizontalAlign.Center)
  }
}
