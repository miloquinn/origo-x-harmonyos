import { common } from '@kit.AbilityKit';
import { AppEnv } from '../../app/AppEnv';
import { AppInfo } from '../../app/AppInfo';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { NativeUI } from '../../core/theme/NativeUI';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { SettingsRow } from '../../core/widgets/list/SettingsRow';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct AboutSupportPage {
  @Param contentInset: number = Spacing.lg;
  @Local showSheet: boolean = false;
  @Local sheetKind: string = '';

  private async openExternalUrl(uri: string): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      await context?.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri
      });
    } catch (_) {
      AppFeedback.show(this.getUIContext(), '未能打开系统浏览器，请稍后重试');
    }
  }

  private openDetailSheet(kind: string): void {
    this.sheetKind = kind;
    this.showSheet = true;
  }

  @Builder
  detailSheet() {
    Column({ space: Spacing.lg }) {
      if (this.sheetKind === 'performance') {
        Text('元知只在你阅读时进行排版计算，不保留后台进程，日常使用更省电。')
          .fontSize(Type.label).fontColor(Palette.textSecondary).lineHeight(Type.headline).width('100%')
        Text('如果遇到耗电偏快或翻页卡顿，可以在 GitHub Issues 提交问题，并附上你的机型和书籍格式。')
          .fontSize(Type.label).fontColor(Palette.textSecondary).lineHeight(Type.headline).width('100%')
        Button('前往 GitHub Issues').buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%').height(Size.minimumTouch)
          .onClick(() => { this.showSheet = false; void this.openExternalUrl(AppInfo.openSourceIssuesUrl); })
      } else {
        Text(`元知鸿蒙版基于 ${AppInfo.openSourceLicense} 协议全部开源，源码托管于 ${AppInfo.openSourceRepoUrl}。`)
          .fontSize(Type.label).fontColor(Palette.textPrimary).lineHeight(Type.headline).width('100%')
        Button('访问 GitHub 开源仓库').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
          .onClick(() => { void this.openExternalUrl(AppInfo.openSourceRepoUrl); })
        Text('元知致谢以下开源项目与公开规范：')
          .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        Text('· OpenHarmony / HarmonyOS\n· Open Reading Source Protocol (ORSP)\n· Noto Serif SC / 思源黑体 / Instrument Sans / Newsreader / JetBrains Mono 开源字体')
          .fontSize(Type.label).fontColor(Palette.textPrimary).lineHeight(Type.headline).width('100%')
        Button('知道了').buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%').height(Size.minimumTouch)
          .onClick(() => { this.showSheet = false; })
      }
    }.width('100%').padding({ left: Spacing.xl, right: Spacing.xl, top: Spacing.md, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }

  build() {
    AppPage({ title: '关于与支持', contentInsetOverride: this.contentInset, contentPaddingTop: Spacing.md }) {
      Column({ space: Spacing.lg }) {
          Column({ space: Spacing.sm }) {
            Image($r('app.media.app_icon')).width(Size.avatar + Spacing.md).height(Size.avatar + Spacing.md)
              .borderRadius(Radius.card).accessibilityLevel('no')
            Text('元知').fontSize(Type.title).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
            Text('把好书留在身边').fontSize(Type.body).fontColor(Palette.textSecondary)
            Text(`版本 ${AppInfo.versionName} (${AppInfo.versionCode})`)
              .fontSize(Type.caption).fontWeight(FontWeight.Medium).fontColor(Palette.accent)
              .backgroundColor(Palette.accentSoft).borderRadius(Radius.pill)
              .padding({ left: Spacing.md, right: Spacing.md, top: Spacing.xs, bottom: Spacing.xs })
            Text(`元知鸿蒙版本已全部开源（${AppInfo.openSourceLicense}）`)
              .fontSize(Type.caption).fontColor(Palette.textSecondary)
          }.width('100%').padding({ top: Spacing.md, bottom: Spacing.sm })

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '使用指南' })
            SettingsGroup() {
              SettingsRow({ icon: $r('sys.symbol.book'), iconColor: Palette.accent, iconBg: Palette.accentSoft,
                title: '新手教程', subtitle: '含内置示例书', grouped: true, showDivider: true,
                rowId: 'aboutGettingStarted', onActivate: () => AppRouter.push(RouteName.gettingStarted) })
              SettingsRow({ icon: $r('sys.symbol.doc_text'), iconColor: Palette.tintAmber, iconBg: Palette.tintAmberSoft,
                title: '致读者的一封信', grouped: true,
                rowId: 'aboutWelcomeLetter', onActivate: () => AppRouter.push(RouteName.welcomeLetter) })
            }
          }.width('100%')

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '支持与开源' })
            SettingsGroup() {
              SettingsRow({ icon: $r('sys.symbol.link'), iconColor: Palette.tintPurple, iconBg: Palette.tintPurpleSoft,
                title: 'GitHub 开源仓库', subtitle: '鸿蒙版本全部开源，查看源码与发布说明', value: 'miloquinn/origo-x-harmonyos',
                grouped: true, showDivider: true,
                rowId: 'aboutOpenSourceRepo', onActivate: () => { void this.openExternalUrl(AppInfo.openSourceRepoUrl); } })
              SettingsRow({ icon: $r('sys.symbol.message'), iconColor: Palette.accent, iconBg: Palette.accentSoft,
                title: '问题反馈与建议', subtitle: '前往 GitHub Issues 提交反馈', grouped: true, showDivider: true,
                rowId: 'aboutFeedback', onActivate: () => { void this.openExternalUrl(AppInfo.openSourceIssuesUrl); } })
              SettingsRow({ icon: $r('sys.symbol.bolt'), iconColor: Palette.tintGreen, iconBg: Palette.tintGreenSoft,
                title: '耗电与性能说明', grouped: true,
                rowId: 'aboutPerformance', onActivate: () => this.openDetailSheet('performance') })
            }
          }.width('100%')

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '更多信息' })
            SettingsGroup() {
              SettingsRow({ icon: $r('sys.symbol.checkmark_shield'), iconColor: Palette.tintGreen, iconBg: Palette.tintGreenSoft,
                title: '协议与隐私', grouped: true, showDivider: true,
                rowId: 'aboutLegal', onActivate: () => AppRouter.push(RouteName.legal) })
              SettingsRow({ icon: $r('sys.symbol.info_circle'), iconColor: Palette.textSecondary, iconBg: Palette.tintNeutralSoft,
                title: '开源许可与声明', grouped: true,
                rowId: 'aboutLicenses', onActivate: () => this.openDetailSheet('licenses') })
            }
          }.width('100%')

          Text(`开源许可：${AppInfo.openSourceLicense} · ${AppInfo.developerName}`)
            .fontSize(Type.caption).fontColor(Palette.textTertiary).width('100%').textAlign(TextAlign.Center)
      }.width('100%')
        .bindSheet($$this.showSheet, this.detailSheet(),
          NativeUI.compactSheetOptions(this.sheetKind === 'performance' ? '耗电与性能说明' : '开源许可与声明'))
    }
  }
}
