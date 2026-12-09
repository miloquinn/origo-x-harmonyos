import { common } from '@kit.AbilityKit';
import { AppEnv } from '../../app/AppEnv';
import { AppStartup } from '../../app/AppStartup';
import { LegalStore } from '../../core/legal/LegalStore';
import { LegalDocument } from '../../core/legal/LegalModels';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { LegalDocumentBody } from './LegalDocumentBody';

@ComponentV2
export struct AgreementGate {
  @Local legal: LegalStore = LegalStore.shared;
  @Local agreed: boolean = false;
  @Local documentId: string = '';
  @Param contentInset: number = Spacing.xl;
  @Event onWidthChanged: (width: number) => void = () => {};

  private async accept(): Promise<void> {
    if (!this.agreed) { return; }
    try { await this.legal.accept(); await AppStartup.shared.start(); }
    catch (_) { /* The store displays the persistence error and keeps the gate closed. */ }
  }
  private async retry(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await this.legal.initialize(context);
    if (this.legal.accepted) { await AppStartup.shared.start(); }
  }
  private async refuse(): Promise<void> {
    try { await (this.getUIContext().getHostContext() as common.UIAbilityContext).terminateSelf(); }
    catch (_) { this.legal.error = '需同意协议后才能使用，请手动退出应用。'; }
  }
  build() {
    Column() {
      if (this.documentId.length > 0) {
        Row() {
          Button('返回协议目录').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
            .onClick(() => { this.documentId = ''; })
        }.width('100%').padding({ left: this.contentInset })
        Scroll() {
          LegalDocumentBody({ document: this.legal.document(this.documentId), contentInset: this.contentInset })
        }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
      } else {
        Scroll() {
          Column({ space: Spacing.lg }) {
            Column({ space: Spacing.md }) {
              Image($r('app.media.app_icon')).width(Size.avatar + Spacing.md).height(Size.avatar + Spacing.md)
                .borderRadius(Radius.card).accessibilityLevel('no')
              Text('欢迎使用元知').fontSize(Type.title).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
                .width('100%')
              Text('开始使用前，请先阅读以下协议与规则。')
                .fontSize(Type.body).fontColor(Palette.textSecondary).lineHeight(Type.body * 1.75).width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)
            Text('本地阅读无需登录，书籍和阅读记录保存在本机。账号、书源和在线字体均在你主动使用时才会启用。')
              .fontSize(Type.label).fontColor(Palette.textPrimary).lineHeight(Type.label * 1.75).width('100%')
              .padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
            ForEach(this.legal.documents, (document: LegalDocument) => {
              Button({ type: ButtonType.Normal }) {
                Column({ space: Spacing.sm }) {
                  Text(document.title).fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.accent)
                    .width('100%')
                  Text(document.summary).fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
                }.padding(Spacing.lg).alignItems(HorizontalAlign.Start)
              }.width('100%').backgroundColor(Palette.surface).borderRadius(Radius.card)
                .onClick(() => { this.documentId = document.id; })
            }, (document: LegalDocument) => document.id)
            if (this.legal.error) {
              Text(this.legal.error).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
            }
            if (!this.legal.loaded) {
              Button('重新加载').onClick(() => this.retry())
            }
          }.width('100%').padding({ left: this.contentInset, right: this.contentInset, top: Spacing.xl, bottom: Spacing.xl })
        }.layoutWeight(1).width('100%').scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        Divider().color(Palette.hairline)
        Column({ space: Spacing.md }) {
          Row({ space: Spacing.sm }) {
            Checkbox({ name: 'legal-consent' }).select(this.agreed).id('legalConsent').enabled(this.legal.loaded && !this.legal.busy)
              .accessibilityText('已阅读并同意使用协议、隐私政策及书源规则')
              .onChange((value: boolean) => { this.agreed = value; })
            Text('我已阅读并同意《使用协议》《隐私政策》和《书源与第三方内容使用规则》。')
              .fontSize(Type.label).fontColor(Palette.textPrimary).layoutWeight(1)
              .onClick(() => { if (this.legal.loaded && !this.legal.busy) { this.agreed = !this.agreed; } })
          }.width('100%')
          Row({ space: Spacing.md }) {
            Button('不同意并退出').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
              .enabled(!this.legal.busy).id('legalRefuse').onClick(() => this.refuse())
            Button(this.legal.busy ? '正在保存…' : '同意并继续').buttonStyle(ButtonStyleMode.EMPHASIZED)
              .layoutWeight(1).height(Size.minimumTouch)
              .id('legalAccept').enabled(this.agreed && this.legal.loaded && !this.legal.busy).onClick(() => this.accept())
          }.width('100%')
        }.padding({ left: this.contentInset, right: this.contentInset, top: Spacing.md, bottom: Spacing.lg }).width('100%')
      }
    }.width('100%').height('100%').backgroundColor(Palette.bg)
      .padding({ top: AppEnv.topAvoidVp, bottom: AppEnv.safeBottomVp })
      .onSizeChange((_old: SizeOptions, size: SizeOptions) => this.onWidthChanged(Number(size.width)))
  }
}
