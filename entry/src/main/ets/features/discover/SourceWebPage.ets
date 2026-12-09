import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { AppEnv } from '../../app/AppEnv';
import { SourceWebTarget } from '../../core/router/AppRouter';
import { Palette, Spacing } from '../../core/theme/Tokens';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';

/** In-app isolated browser for book-source user center and web links. */
@ComponentV2
export struct SourceWebPage {
  @Param target: SourceWebTarget = { url: '', title: '' };
  @Local pageTitle: string = '';
  @Local progress: number = 0;
  @Local failedUrl: string = '';
  @Local errorText: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  private webAttached: boolean = false;

  aboutToDisappear(): void {
    this.webAttached = false;
  }

  private isAllowedUrl(uri: string): boolean {
    return /^https?:\/\//i.test(uri) || uri === 'about:blank';
  }

  private navMenus(): Array<NavigationMenuItem> {
    const menus: Array<NavigationMenuItem> = [
      {
        value: '刷新',
        symbolIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_clockwise')),
        action: () => {
          const canRefresh = this.webAttached && !this.errorText && this.isAllowedUrl(this.target.url);
          this.errorText = '';
          this.failedUrl = '';
          if (canRefresh) {
            try { this.controller.refresh(); } catch (_) {}
          }
        }
      }
    ];
    if (this.isAllowedUrl(this.target.url) && this.target.url !== 'about:blank') {
      menus.push({
        value: '浏览器打开',
        symbolIcon: new SymbolGlyphModifier($r('sys.symbol.compass')),
        action: () => { void this.openExternal(); }
      });
    }
    return menus;
  }

  private async openExternal(): Promise<void> {
    let current = '';
    if (this.webAttached && !this.errorText && this.isAllowedUrl(this.target.url)) {
      try { current = this.controller.getUrl(); } catch (_) {}
    }
    const uri = current || this.target.url;
    if (!/^https?:\/\//i.test(uri)) { return; }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await context.startAbility({ action: 'ohos.want.action.viewData', entities: ['entity.system.browsable'], uri });
    } catch (_) {
      AppFeedback.show(this.getUIContext(), '未找到可用浏览器，请直接在当前页面操作');
    }
  }

  build() {
    NavDestination() {
      Column() {
        if (this.progress > 0 && this.progress < 100) {
          Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
            .width('100%').height(2).color(Palette.accent).backgroundColor(Color.Transparent)
        }
        if (!this.isAllowedUrl(this.target.url)) {
          Column() {
            EmptyStateCard({
              icon: $r('sys.symbol.exclamationmark_circle'),
              title: '不支持打开该地址',
              message: '仅支持打开普通网页链接。'
            })
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
            .padding({ left: Spacing.lg, right: Spacing.lg, bottom: AppEnv.safeBottomVp })
        } else if (this.errorText) {
          Column() {
            EmptyStateCard({
              icon: $r('sys.symbol.exclamationmark_circle'),
              title: '网页加载失败',
              message: `${this.errorText}${this.failedUrl ? `\n${this.failedUrl}` : ''}`,
              primaryLabel: '重新加载',
              secondaryLabel: '用浏览器打开',
              onPrimary: () => {
                this.webAttached = false;
                this.errorText = '';
                this.failedUrl = '';
              },
              onSecondary: () => { void this.openExternal(); }
            })
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
            .padding({ left: Spacing.lg, right: Spacing.lg, bottom: AppEnv.safeBottomVp })
        } else {
          Web({ src: this.target.url, controller: this.controller })
            .onControllerAttached(() => { this.webAttached = true; })
            .onDisAppear(() => { this.webAttached = false; })
            .width('100%')
            .layoutWeight(1)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .fileAccess(false)
            .onlineImageAccess(true)
            .padding({ bottom: AppEnv.safeBottomVp })
            .onLoadIntercept((event) => {
              const url = event?.data.getRequestUrl() ?? '';
              return !this.isAllowedUrl(url);
            })
            .onTitleReceive((event) => {
              const title = event?.title?.trim() ?? '';
              if (title && !/^https?:\/\//i.test(title)) { this.pageTitle = title; }
            })
            .onProgressChange((event) => { this.progress = event?.newProgress ?? 0; })
            .onPageBegin(() => { this.errorText = ''; this.failedUrl = ''; })
            .onErrorReceive((event) => {
              if (!event?.request.isMainFrame()) { return; }
              this.failedUrl = event.request.getRequestUrl();
              this.errorText = event.error.getErrorInfo() || '网络连接失败，请稍后重试';
            })
        }
      }.width('100%').height('100%').backgroundColor(Palette.bg)
    }.title(this.pageTitle || this.target.title || '网页')
      .menus(this.navMenus())
      .safeAreaPadding({ top: AppEnv.topAvoidVp })
      .backgroundColor(Palette.bg)
      .onBackPressed(() => {
        try {
          if (this.controller.accessBackward()) {
            this.controller.backward();
            return true;
          }
        } catch (_) {}
        return false;
      })
  }
}
