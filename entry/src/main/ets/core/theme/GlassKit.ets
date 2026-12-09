import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { AppearanceStore, GlassStyle } from './AppearanceStore';
import {
  GlassSurfaceKind,
  GlassTier,
  resolveFallbackAlpha,
  resolveGlassStyleLevel,
  resolveGlassTier
} from './GlassPolicy';

export { GlassSurfaceKind, GlassTier, resolveGlassTier };

export interface GlassResolveOptions {
  liquidGlassEnabled?: boolean;
  style?: GlassStyle;
  opacity?: number;
}

/**
 * Single entry point for glass material resolution across the entire app.
 * Pages and widgets must never check API levels or tune blur parameters directly.
 */
export class GlassKit {
  static currentOptions(overrides?: GlassResolveOptions): GlassResolveOptions {
    const store = AppearanceStore.shared;
    return {
      liquidGlassEnabled: overrides?.liquidGlassEnabled !== undefined
        ? overrides.liquidGlassEnabled
        : store.liquidGlassEnabled,
      style: overrides?.style ?? store.glassStyle,
      opacity: overrides?.opacity ?? store.glassOpacity
    };
  }

  static tier(overrides?: GlassResolveOptions): GlassTier {
    const opts = GlassKit.currentOptions(overrides);
    const api26 = deviceInfo.apiAvailable('26.0.0');
    const supported = api26 ? uiMaterial.isImmersiveMaterialSupported() : false;
    return resolveGlassTier(api26, supported, opts.liquidGlassEnabled !== false);
  }

  static material(kind: GlassSurfaceKind = 'panel',
    overrides?: GlassResolveOptions): uiMaterial.ImmersiveMaterial | undefined {
    if (GlassKit.tier(overrides) !== 'material') {
      return undefined;
    }
    const opts = GlassKit.currentOptions(overrides);
    const level = resolveGlassStyleLevel(kind, opts.style);
    const isHeader = kind === 'header';
    return new uiMaterial.ImmersiveMaterial({
      style: GlassKit.toImmersiveStyle(level),
      colorInvert: !isHeader,
      interactive: !isHeader,
      applyShadow: !isHeader,
      lightEffect: { color: undefined }
    });
  }

  static blurStyle(kind: GlassSurfaceKind = 'panel', overrides?: GlassResolveOptions): BlurStyle {
    const opts = GlassKit.currentOptions(overrides);
    if (opts.liquidGlassEnabled === false) {
      return BlurStyle.NONE;
    }
    const level = resolveGlassStyleLevel(kind, opts.style);
    if (level === 'thin') { return BlurStyle.COMPONENT_THIN; }
    if (level === 'regular') { return BlurStyle.COMPONENT_REGULAR; }
    return BlurStyle.COMPONENT_THICK;
  }

  static titleBlur(overrides?: GlassResolveOptions): BlurStyle {
    return GlassKit.blurStyle('header', overrides);
  }

  static fallbackColor(overrides?: GlassResolveOptions): string {
    const opts = GlassKit.currentOptions(overrides);
    const alpha = resolveFallbackAlpha(opts.opacity);
    return `rgba(120, 120, 128, ${alpha.toFixed(2)})`;
  }

  private static toImmersiveStyle(level: 'thin' | 'regular' | 'thick'): uiMaterial.ImmersiveStyle {
    if (level === 'thin') { return uiMaterial.ImmersiveStyle.THIN; }
    if (level === 'regular') { return uiMaterial.ImmersiveStyle.REGULAR; }
    return uiMaterial.ImmersiveStyle.THICK;
  }
}
