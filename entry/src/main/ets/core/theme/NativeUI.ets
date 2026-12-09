import { common } from '@kit.AbilityKit';
import { curves, uiMaterial, window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { GlassKit, GlassResolveOptions } from './GlassKit';
import { GlassBarStyle, GlassPanelStyle, NativeHeaderStyle, NativeMaterialStyle, NativeTabsStyle } from './GlassModifiers';
import { Motion, Palette, Radius } from './Tokens';
import { ResponsiveLayout } from './ResponsiveLayout';

export { GlassBarStyle, GlassPanelStyle, NativeHeaderStyle, NativeMaterialStyle, NativeTabsStyle };

/** Optional appearance overrides; omitting them keeps the historical defaults. */
export type NativeMaterialOptions = GlassResolveOptions;

/** Keep API 26 materials behind a runtime check for API 21–24 devices. */
export class NativeUI {
  static material(header: boolean = false, options?: NativeMaterialOptions): uiMaterial.ImmersiveMaterial | undefined {
    return GlassKit.material(header ? 'header' : 'panel', options);
  }

  /** Neutral tint for fallback blur layers when the native material is unavailable or disabled. */
  static glassColor(opacity: number = 0.72): string {
    return GlassKit.fallbackColor({ opacity });
  }

  static usesFloatingTabs(): boolean {
    return deviceInfo.apiAvailable('26.0.0');
  }

  static async setKeepScreenOn(context: common.BaseContext | undefined, keepOn: boolean): Promise<void> {
    if (!context) { return; }
    try {
      const win = await window.getLastWindow(context);
      await win.setWindowKeepScreenOn(keepOn);
    } catch (_) {
      // Best-effort power hint; unsupported environments fall back safely.
    }
  }

  static spring(): curves.ICurve {
    return curves.springMotion(Motion.response, Motion.damping);
  }

  /**
   * Shared bottom-sheet options.
   *
   * Every menu in the app behaves the same way: a half-height panel with the system drag
   * handle, dismissed by dragging the handle down or by tapping outside. There is no close
   * button, so `showClose` stays false everywhere — the handle and the scrim are the two
   * documented ways out, which is also what the platform encourages.
   */
  static sheetOptions(title: string = '', background?: ResourceColor,
    onDisappear?: () => void): SheetOptions {
    const height = ResponsiveLayout.sheetHeight(
      ResponsiveLayout.windowWidth, ResponsiveLayout.windowHeight);
    const options: SheetOptions = {
      height: height,
      detents: [height, SheetSize.LARGE],
      dragBar: true,
      showClose: false,
      preferType: SheetType.BOTTOM,
      enableOutsideInteractive: false,
      radius: { topLeft: Radius.sheet, topRight: Radius.sheet, bottomLeft: 0, bottomRight: 0 }
    };
    if (title) { options.title = { title: title }; }
    if (background !== undefined) { options.backgroundColor = background; }
    if (onDisappear) { options.onDisappear = onDisappear; }
    return options;
  }

  /** Compact auto-sized sheet sharing the unified 28vp radius, drag handle, and scrim rules. */
  static compactSheetOptions(title: string = '', background: ResourceColor = Palette.bg,
    onDisappear?: () => void): SheetOptions {
    const options: SheetOptions = {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      preferType: SheetType.BOTTOM,
      enableOutsideInteractive: false,
      backgroundColor: background,
      radius: { topLeft: Radius.sheet, topRight: Radius.sheet, bottomLeft: 0, bottomRight: 0 }
    };
    if (title) { options.title = { title: title }; }
    if (onDisappear) { options.onDisappear = onDisappear; }
    return options;
  }
}
