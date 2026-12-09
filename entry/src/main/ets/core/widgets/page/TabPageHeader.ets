import { AppearanceStore } from '../../theme/AppearanceStore';
import { NativeHeaderStyle } from '../../theme/GlassModifiers';
import { ResponsiveLayout } from '../../theme/ResponsiveLayout';
import { Palette, Size, Spacing, Type } from '../../theme/Tokens';

/**
 * Unified root-tab floating header with large title, optional subtitle/leading, and trailing actions.
 */
@ComponentV2
export struct TabPageHeader {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param contentInset: number = Spacing.lg;
  @Param topAvoidVp: number = -1;
  @BuilderParam leading: () => void = this.emptyBuilder;
  @BuilderParam actions: () => void = this.emptyBuilder;
  @Local private appearance: AppearanceStore = AppearanceStore.shared;

  @Builder
  private emptyBuilder() {}

  private resolvedTopAvoid(): number {
    return this.topAvoidVp >= 0 ? this.topAvoidVp : ResponsiveLayout.topAvoidVp;
  }

  build() {
    Row({ space: Spacing.sm }) {
      this.leading()
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(Type.title)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle) {
          Text(this.subtitle)
            .fontSize(Type.caption)
            .fontColor(Palette.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: Spacing.sm }) {
        this.actions()
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({
      left: this.contentInset,
      right: this.contentInset,
      top: this.resolvedTopAvoid() + Spacing.xs,
      bottom: Spacing.sm
    })
    .constraintSize({ minHeight: Size.navigationCompact + this.resolvedTopAvoid() })
    .alignItems(VerticalAlign.Center)
    .attributeModifier(new NativeHeaderStyle({
      liquidGlassEnabled: this.appearance.liquidGlassEnabled,
      style: this.appearance.glassStyle,
      opacity: this.appearance.glassOpacity
    }))
  }
}
