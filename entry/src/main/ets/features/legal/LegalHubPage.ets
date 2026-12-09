import { AppInfo } from '../../app/AppInfo';
import { LegalStore } from '../../core/legal/LegalStore';
import { LegalDocument } from '../../core/legal/LegalModels';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { Palette, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { SettingsRow } from '../../core/widgets/list/SettingsRow';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct LegalHubPage {
  @Param contentInset: number = Spacing.lg;
  @Local legal: LegalStore = LegalStore.shared;
  @Local busy: boolean = false;
  @Local message: string = '';
  private async revoke(): Promise<void> {
    if (this.busy) { return; }
    const confirmed = await AppConfirm.ask(this.getUIContext(), {
      title: '撤回协议同意？',
      message: '撤回后将返回协议页，本机书库会保留，下次使用需重新同意。',
      confirmText: '撤回同意',
      cancelText: '取消',
      destructive: true
    });
    if (!confirmed) { return; }
    this.busy = true;
    try {
      await this.legal.revoke();
      AppRouter.stack.clear();
    } catch (error) { this.message = (error as Error).message; }
    finally { this.busy = false; }
  }
  build() {
    AppPage({ title: '协议与隐私', contentInsetOverride: this.contentInset }) {
      Column({ space: Spacing.lg }) {
          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '协议与政策' })
            SettingsGroup() {
              ForEach(this.legal.documents, (document: LegalDocument, index: number) => {
                SettingsRow({
                  icon: $r('sys.symbol.checkmark_shield'),
                  iconColor: Palette.tintGreen,
                  iconBg: Palette.tintGreenSoft,
                  title: document.title,
                  subtitle: document.summary,
                  grouped: true,
                  showDivider: index < this.legal.documents.length - 1,
                  onActivate: () => AppRouter.push(RouteName.legalDocument, document.id)
                })
              }, (document: LegalDocument) => document.id)
            }
          }.width('100%')
          Text(`同意时间：${this.legal.acceptedAt ? new Date(this.legal.acceptedAt).toLocaleString() : '尚未同意'}\n开源社区：${AppInfo.developerName}\n仓库地址：${AppInfo.openSourceRepoUrl}`)
            .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
            .padding({ left: Spacing.xs, right: Spacing.xs })
          Button('撤回同意', { role: ButtonRole.ERROR }).buttonStyle(ButtonStyleMode.NORMAL)
            .width('100%').height(Size.minimumTouch)
            .enabled(!this.busy).onClick(() => this.revoke())
          if (this.message) { Text(this.message).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%') }
      }.width('100%')
    }
  }
}
