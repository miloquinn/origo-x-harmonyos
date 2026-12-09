import { AbilityConstant, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { AppEnv } from '../app/AppEnv';
import { AppStartup } from '../app/AppStartup';
import { ResponsiveLayout } from '../core/theme/ResponsiveLayout';
import { Palette } from '../core/theme/Tokens';
import { AppearanceStore } from '../core/theme/AppearanceStore';
import { FontStore } from '../core/fonts/FontStore';
import { ReadingStore } from '../core/reading/ReadingStore';

const TAG: string = 'OrigoX';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;
  private pxToVp(px: number): number {
    if (px <= 0) { return 0; }
    if (this.mainWindow) {
      try {
        return this.mainWindow.getUIContext().px2vp(px);
      } catch (_) {
        // UIContext may not be initialized before loadContent; fall back to default display density.
      }
    }
    try {
      const density = display.getDefaultDisplaySync().densityPixels;
      return density > 0 ? px / density : 0;
    } catch (_) {
      return 0;
    }
  }
  private syncAvoidArea(): void {
    if (!this.mainWindow) { return; }
    try {
      const statusArea: window.AvoidArea = this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const indicatorArea: window.AvoidArea = this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      AppEnv.topAvoidVp = this.pxToVp(statusArea.topRect.height);
      AppEnv.bottomAvoidVp = this.pxToVp(indicatorArea.bottomRect.height);
      ResponsiveLayout.updateAvoidArea(AppEnv.topAvoidVp, AppEnv.bottomAvoidVp);
    } catch (err) {
      hilog.warn(0x0000, TAG, 'avoid area sync failed: %{public}s', (err as Error).message);
    }
  }
  private avoidAreaChanged = (event: window.AvoidAreaOptions): void => {
    if (!this.mainWindow) { return; }
    if (event.type === window.AvoidAreaType.TYPE_SYSTEM) {
      AppEnv.topAvoidVp = this.pxToVp(event.area.topRect.height);
      ResponsiveLayout.updateAvoidArea(AppEnv.topAvoidVp, AppEnv.bottomAvoidVp);
    } else if (event.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      AppEnv.bottomAvoidVp = this.pxToVp(event.area.bottomRect.height);
      ResponsiveLayout.updateAvoidArea(AppEnv.topAvoidVp, AppEnv.bottomAvoidVp);
    }
  };
  private windowSizeChanged = (): void => {
    this.syncAvoidArea();
  };
  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.setupImmersiveWindow(windowStage).then(async () => {
      await AppearanceStore.shared.initialize(this.context);
      AppearanceStore.shared.setBarListener(() => this.updateSystemBars());
      await AppStartup.shared.initialize(this.context);
      this.updateSystemBars();
      windowStage.loadContent('pages/Index', (err) => {
        if (err.code) {
          hilog.error(0x0000, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        } else if (this.mainWindow) {
          this.syncAvoidArea();
          try { AppStartup.shared.attachUI(this.mainWindow.getUIContext()); }
          catch (_) { FontStore.shared.error = '字体加载失败，已使用系统字体'; }
        }
      });
    }).catch((err: Error) => {
      hilog.error(0x0000, TAG, 'window setup failed: %{public}s', err.message);
      windowStage.loadContent('pages/Index');
    });
  }

  /**
   * 沉浸式布局：内容铺满全屏（延伸到状态栏与导航指示条之下），
   * 在加载根页前读取避让区，避免首次绘制时状态栏与导航栏错位。
   */
  private async setupImmersiveWindow(windowStage: window.WindowStage): Promise<void> {
    try {
      const main: window.Window = windowStage.getMainWindowSync();
      this.mainWindow = main;
      await main.setWindowLayoutFullScreen(true);
      this.syncAvoidArea();
      main.on('avoidAreaChange', this.avoidAreaChanged);
      main.on('windowSizeChange', this.windowSizeChanged);
      this.updateSystemBars();
    } catch (err) {
      hilog.warn(0x0000, TAG, 'immersive setup rejected: %{public}s', (err as Error).message);
    }
  }

  private updateSystemBars(): void {
    if (!this.mainWindow) {
      return;
    }
    const iconColor: string = AppearanceStore.shared.systemBarDark ?
      Palette.onCover : Palette.systemBarDark;
    try {
      this.mainWindow.setWindowSystemBarProperties({
        statusBarColor: Palette.transparent,
        navigationBarColor: Palette.transparent,
        statusBarContentColor: iconColor,
        navigationBarContentColor: iconColor
      }).catch((err: Error) => {
        hilog.warn(0x0000, TAG, 'system bars rejected: %{public}s', err.message);
      });
    } catch (err) {
      hilog.warn(0x0000, TAG, 'system bars unavailable: %{public}s', (err as Error).message);
    }
  }

  onConfigurationUpdate(config: Configuration): void {
    AppearanceStore.shared.updateSystemMode(config.colorMode);
  }

  onWindowStageDestroy(): void {
    AppearanceStore.shared.setBarListener(undefined);
    const win = this.mainWindow;
    this.mainWindow = undefined;
    if (!win) {
      return;
    }
    try {
      win.off('avoidAreaChange', this.avoidAreaChanged);
    } catch (err) {
      hilog.warn(0x0000, TAG, 'detach avoidAreaChange skipped: %{public}s', (err as Error).message);
    }
    try {
      win.off('windowSizeChange', this.windowSizeChanged);
    } catch (err) {
      hilog.warn(0x0000, TAG, 'detach windowSizeChange skipped: %{public}s', (err as Error).message);
    }
  }

  onForeground(): void {
    ReadingStore.shared.setForeground(true);
  }

  onBackground(): void {
    ReadingStore.shared.setForeground(false);
  }
}
