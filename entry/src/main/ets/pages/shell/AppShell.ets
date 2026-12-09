import { common } from '@kit.AbilityKit';
import { AppEnv } from '../../app/AppEnv';
import { AppInfo } from '../../app/AppInfo';
import { ReplaceRulesStore } from '../../core/content/ReplaceRulesStore';
import { WelcomeLetterCopy, WelcomeLetterStore } from '../../core/help/WelcomeLetterStore';
import { FolderScanService } from '../../core/library/FolderScanService';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ShelfGroupStore } from '../../core/library/ShelfGroupStore';
import { ReadingGoalStore } from '../../core/reading/ReadingGoalStore';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { AppRouter } from '../../core/router/AppRouter';
import { LegadoRuntimeHost } from '../../core/sources/LegadoRuntimeHost';
import { SourceStore } from '../../core/sources/SourceStore';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Palette, SheetMetrics } from '../../core/theme/Tokens';
import { WelcomeLetterSheetContent } from '../../core/widgets/WelcomeLetterSheetContent';
import { dispatchAppRoute } from './routes/RouteDispatcher';
import { ShellTabs } from './ShellTabs';

/**
 * Root Navigation container hosting ShellTabs, global routes, runtime host, and first-launch sheet.
 */
@ComponentV2
export struct AppShell {
  @Local private welcome: WelcomeLetterStore = WelcomeLetterStore.shared;
  @Local private showWelcome: boolean = false;
  @Local private windowWidth: number = 0;
  @Local private windowHeight: number = 0;

  private ensureOptionalStores(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context) {
      if (!ReplaceRulesStore.shared.ready) {
        void ReplaceRulesStore.shared.initialize(context);
      }
      if (!ReadingNoteStore.shared.ready) {
        void ReadingNoteStore.shared.initialize(context);
      }
      if (!ReadingGoalStore.shared.ready) {
        void ReadingGoalStore.shared.initialize(context);
      }
      void ShelfGroupStore.shared.load(context);
      void FolderScanService.shared.load(context);
    }
    const savedIds: string[] = [];
    for (const key of Object.keys(SourceStore.shared.savedBooks)) {
      const id = SourceStore.shared.savedBooks[key];
      if (id) { savedIds.push(id); }
    }
    if (savedIds.length > 0) {
      void LibraryStore.shared.markSourceBooks(savedIds);
    }
  }

  @Builder
  private welcomeSheet() {
    WelcomeLetterSheetContent({
      heading: WelcomeLetterCopy.heading,
      subtitle: `元知 鸿蒙版 ${AppInfo.versionName}`,
      paragraphs: WelcomeLetterCopy.paragraphs,
      signature: WelcomeLetterCopy.signature,
      actionLabel: WelcomeLetterCopy.confirmLabel,
      showAction: true,
      contentInset: SheetMetrics.inset,
      bottomInset: AppEnv.safeBottomVp + SheetMetrics.bottomInset,
      onAcknowledge: () => {
        this.showWelcome = false;
        this.welcome.markSeen();
      }
    })
  }

  @Builder
  private destinationBuilder(name: string, param: Object) {
    dispatchAppRoute(name, param, this.windowWidth)
  }

  build() {
    Navigation(AppRouter.stack) {
      Stack({ alignContent: Alignment.TopStart }) {
        LegadoRuntimeHost()
        ShellTabs({
          windowWidth: this.windowWidth,
          windowHeight: this.windowHeight,
          onReady: () => this.ensureOptionalStores()
        })
      }
      .width('100%')
      .height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .navDestination(this.destinationBuilder)
    .mode(NavigationMode.Stack)
    .hideTitleBar(true)
    .hideToolBar(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Palette.bg)
    .width('100%')
    .height('100%')
    .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
      const w = Number(size.width);
      const h = Number(size.height);
      this.windowWidth = w;
      this.windowHeight = h;
      ResponsiveLayout.updateWindow(w, h);
      if (this.welcome.pending && !this.showWelcome && w > 0) {
        this.showWelcome = true;
      }
    })
    .bindSheet($$this.showWelcome, this.welcomeSheet(),
      NativeUI.sheetOptions(WelcomeLetterCopy.sheetTitle, Palette.bg, () => {
        this.showWelcome = false;
        this.welcome.markSeen();
      }))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
