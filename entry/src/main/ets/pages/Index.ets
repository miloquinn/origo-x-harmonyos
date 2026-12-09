import { AppStartup } from '../app/AppStartup';
import { LegalStore } from '../core/legal/LegalStore';
import { ResponsiveLayout } from '../core/theme/ResponsiveLayout';
import { Palette, Size, Spacing } from '../core/theme/Tokens';
import { AgreementGate } from '../features/legal/AgreementGate';
import { AppShell } from './shell/AppShell';

@Entry
@ComponentV2
struct Index {
  @Local legal: LegalStore = LegalStore.shared;
  @Local startup: AppStartup = AppStartup.shared;
  @Local windowWidth: number = 0;

  build() {
    if (!this.legal.accepted) {
      AgreementGate({
        contentInset: ResponsiveLayout.inset(this.windowWidth, ResponsiveLayout.settingsMax),
        onWidthChanged: (width: number) => {
          this.windowWidth = width;
        }
      })
    } else if (!this.startup.ready) {
      Column({ space: Spacing.lg }) {
        LoadingProgress().width(Size.iconButton).height(Size.iconButton)
        Text(this.startup.error || '正在打开书库…').fontColor(Palette.textSecondary)
        if (this.startup.error) {
          Button('重试').onClick(() => this.startup.start())
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .backgroundColor(Palette.bg)
    } else {
      AppShell()
    }
  }
}
