import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { GlassKit, GlassResolveOptions } from './GlassKit';
import { Palette, Radius, Size, Spacing } from './Tokens';
import { ResponsiveLayout } from './ResponsiveLayout';

/** One native material surface behind both status icons and root tab header content. */
export class NativeHeaderStyle implements AttributeModifier<CommonAttribute> {
  private options?: GlassResolveOptions;

  constructor(options?: GlassResolveOptions) {
    this.options = options;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    const mat: uiMaterial.ImmersiveMaterial | undefined = GlassKit.material('header', this.options);
    if (deviceInfo.apiAvailable('26.0.0') && mat) {
      instance.systemMaterial(mat);
    }
    const resolved = GlassKit.currentOptions(this.options);
    if (resolved.liquidGlassEnabled === false) {
      instance.backgroundColor(Palette.bg);
    } else {
      instance.backgroundEffect({ radius: Radius.glassBlur, color: Palette.glassTint });
    }
  }
}

/** Platform tab bar modifier: floating glass pill on API 26+ portrait, thick blur or vertical rail otherwise. */
export class NativeTabsStyle implements AttributeModifier<TabsAttribute> {
  private bottomInset: number;
  private windowWidth: number;
  private floating: boolean;
  private materialOptions: GlassResolveOptions | undefined;
  private verticalMode: boolean;

  constructor(bottomInset: number, windowWidth: number = 0, floating: boolean = true,
    materialOptions?: GlassResolveOptions, verticalMode: boolean = false) {
    this.bottomInset = bottomInset;
    this.windowWidth = windowWidth;
    this.floating = floating;
    this.materialOptions = materialOptions;
    this.verticalMode = verticalMode;
  }

  applyNormalAttribute(instance: TabsAttribute): void {
    if (this.verticalMode) {
      instance.vertical(true)
        .barWidth(88)
        .barOverlap(false)
        .barBackgroundColor(Palette.surface)
        .barBackgroundBlurStyle(GlassKit.blurStyle('bar', this.materialOptions));
      return;
    }
    instance.vertical(false);
    const safeBottom = this.bottomInset > 0 ? Math.max(this.bottomInset, 28) : 0;
    if (deviceInfo.apiAvailable('26.0.0') && this.floating) {
      instance.barHeight(Size.tabBar)
        .barOverlap(true)
        .barFloatingStyle({
          barWidth: {
            smallBarWidth: ResponsiveLayout.tabsWidth(this.windowWidth),
            mediumBarWidth: ResponsiveLayout.tabsWidth(this.windowWidth),
            largeBarWidth: ResponsiveLayout.tabsWidth(this.windowWidth)
          },
          barSideMargin: Spacing.lg,
          barBottomMargin: Math.max(safeBottom, 28) + Spacing.sm,
          systemMaterial: GlassKit.material('bar', this.materialOptions),
          adaptToHandedness: true
        });
    } else {
      instance.barHeight(Size.tabBar + safeBottom)
        .barOverlap(false)
        .barBackgroundColor(Palette.surface)
        .barBackgroundBlurStyle(GlassKit.blurStyle('bar', this.materialOptions));
    }
  }
}

/** Shared glass surface modifier for floating action bars and overlays. */
export class GlassBarStyle implements AttributeModifier<CommonAttribute> {
  private options?: GlassResolveOptions;

  constructor(options?: GlassResolveOptions) {
    this.options = options;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    const resolved = GlassKit.currentOptions(this.options);
    const mat = GlassKit.material('bar', resolved);
    if (deviceInfo.apiAvailable('26.0.0') && mat) {
      instance.systemMaterial(mat);
      return;
    }
    if (resolved.liquidGlassEnabled === false) {
      instance.backgroundColor(Palette.surface)
        .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.panel });
      return;
    }
    instance.backgroundColor(Palette.surface)
      .backgroundBlurStyle(GlassKit.blurStyle('bar', resolved))
      .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.panel });
  }
}

/** Shared glass surface modifier for pills, icon buttons, and floating panels. */
export class GlassPanelStyle implements AttributeModifier<CommonAttribute> {
  private options?: GlassResolveOptions;

  constructor(options?: GlassResolveOptions) {
    this.options = options;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    const resolved = GlassKit.currentOptions(this.options);
    const mat = GlassKit.material('panel', resolved);
    if (deviceInfo.apiAvailable('26.0.0') && mat) {
      instance.systemMaterial(mat);
      return;
    }
    if (resolved.liquidGlassEnabled === false) {
      instance.backgroundColor(Palette.surface);
      return;
    }
    instance.backgroundColor(Palette.surface)
      .backgroundBlurStyle(GlassKit.blurStyle('panel', resolved));
  }
}

export class NativeMaterialStyle implements AttributeModifier<CommonAttribute> {
  private material: uiMaterial.ImmersiveMaterial | undefined;
  private options?: GlassResolveOptions;

  constructor(options?: GlassResolveOptions) {
    this.options = options;
    this.material = GlassKit.material('panel', options);
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0') && this.material) {
      instance.systemMaterial(this.material);
      return;
    }
    const resolved = GlassKit.currentOptions(this.options);
    if (resolved.liquidGlassEnabled === false) {
      instance.backgroundColor(Palette.surface);
    } else {
      instance.backgroundBlurStyle(GlassKit.blurStyle('panel', resolved));
    }
  }
}
