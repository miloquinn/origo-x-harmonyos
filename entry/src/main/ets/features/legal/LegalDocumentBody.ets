import { common } from '@kit.AbilityKit';
import { LegalDocument, LegalLink, LegalSection } from '../../core/legal/LegalModels';
import { LegalStore } from '../../core/legal/LegalStore';
import { Palette, Spacing, Type } from '../../core/theme/Tokens';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';

@ComponentV2
export struct LegalDocumentBody {
  @Param document: LegalDocument | undefined = undefined;
  @Param contentInset: number = Spacing.xl;
  private async openLink(link: LegalLink): Promise<void> {
    if (!LegalStore.shared.accepted) { return; }
    const uri = link.href;
    if (!uri.startsWith('https://')) { return; }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await context.startAbility({ action: 'ohos.want.action.viewData', uri });
    } catch (_) { AppFeedback.show(this.getUIContext(), '无法打开链接，请稍后重试'); }
  }
  build() {
    Column({ space: Spacing.xl }) {
      if (this.document) {
        Text(this.document.title).fontSize(Type.title).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary).width('100%')
        Text(`协议版本 ${this.document.revision}\n更新日期 ${this.document.updatedAt} · 生效日期 ${this.document.effectiveDate}`)
          .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
        Text(this.document.summary).fontSize(Type.body).fontColor(Palette.textSecondary).width('100%')
        ForEach(this.document.sections, (section: LegalSection) => {
          Column({ space: Spacing.md }) {
            Text(section.title).fontSize(Type.headline).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary).width('100%')
            ForEach(section.paragraphs, (text: string, index: number) => {
              Text(text).fontSize(Type.body).fontColor(Palette.textPrimary).lineHeight(Type.body * 1.8).width('100%').copyOption(CopyOptions.LocalDevice)
            }, (_text: string, index: number) => `${section.id}:p:${index}`)
            ForEach(section.bullets ?? [], (text: string, index: number) => {
              Text(`• ${text}`).fontSize(Type.body).fontColor(Palette.textPrimary).lineHeight(Type.body * 1.8).width('100%')
            }, (_text: string, index: number) => `${section.id}:b:${index}`)
            ForEach(section.links ?? [], (link: LegalLink) => {
              if (LegalStore.shared.accepted) {
                Button(link.label).buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
                  .onClick(() => this.openLink(link))
              } else {
                Text(`${link.label}：${link.href}`).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
              }
            }, (link: LegalLink) => link.href)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }, (section: LegalSection) => section.id)
      } else {
        Text('没有找到这份协议，请返回协议目录。').fontSize(Type.body).fontColor(Palette.textSecondary)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: this.contentInset, right: this.contentInset, top: Spacing.lg, bottom: Spacing.xxl })
  }
}
