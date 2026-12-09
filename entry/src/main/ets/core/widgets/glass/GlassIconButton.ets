import { AppearanceStore } from '../../theme/AppearanceStore';
import { GlassPanelStyle } from '../../theme/GlassModifiers';
import { Palette, Size } from '../../theme/Tokens';

/**
 * Circular glass/surface icon button with mandatory accessible label and minimum 44vp touch target.
 */
@ComponentV2
export struct GlassIconButton {
  @Param icon: Resource = $r('sys.symbol.magnifyingglass');
  @Param label: string = '';
  @Param iconColor: ResourceColor = Palette.textPrimary;
  @Param useGlass: boolean = true;
  @Param buttonId: string = '';
  @Param isEnabled: boolean = true;
  @Event onActivate: () => void = () => {};
  @Local private appearance: AppearanceStore = AppearanceStore.shared;

  build() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      SymbolGlyph(this.icon)
        .fontSize(Size.icon)
        .fontColor([this.iconColor])
    }
    .width(Size.minimumTouch)
    .height(Size.minimumTouch)
    .backgroundColor(this.useGlass ? Palette.transparent : Palette.surface)
    .attributeModifier(this.useGlass ? new GlassPanelStyle({
      liquidGlassEnabled: this.appearance.liquidGlassEnabled,
      style: this.appearance.glassStyle,
      opacity: this.appearance.glassOpacity
    }) : undefined)
    .enabled(this.isEnabled)
    .accessibilityText(this.label)
    .id(this.buttonId)
    .onClick(() => this.onActivate())
  }
}
