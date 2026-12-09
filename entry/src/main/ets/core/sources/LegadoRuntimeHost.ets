import { webview } from '@kit.ArkWeb';
import { LegadoRuntime } from './LegadoRuntime';

/** Interpreter-only page: no shared cookies, JS proxies, network, storage or visible browser UI. */
@ComponentV2
export struct LegadoRuntimeHost {
  private controller: webview.WebviewController = new webview.WebviewController();
  aboutToDisappear(): void { LegadoRuntime.shared.detach(); }
  build() {
    Web({ src: $rawfile('legado-runtime.html'), controller: this.controller })
      .javaScriptAccess(true).domStorageAccess(false).databaseAccess(false).fileAccess(false)
      .onlineImageAccess(false).width(1).height(1).opacity(0).enabled(false)
      .onControllerAttached(() => LegadoRuntime.shared.attach(this.controller))
      .onPageEnd(() => LegadoRuntime.shared.ready())
      .onLoadIntercept((event) => !event?.data.getRequestUrl().startsWith('resource://') &&
        !event?.data.getRequestUrl().startsWith('file://'))
  }
}
