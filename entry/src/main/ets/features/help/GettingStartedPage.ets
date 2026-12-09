import { common } from '@kit.AbilityKit';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { StarterBook } from '../../core/library/StarterBook';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct GettingStartedPage {
  @Param contentInset: number = Spacing.lg;
  @Local busy: boolean = false;
  @Local error: string = '';
  private active: boolean = false;

  aboutToAppear(): void { this.active = true; }
  aboutToDisappear(): void { this.active = false; }

  private async readSample(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.error = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const id = await StarterBook.open(context);
      if (this.active) { AppRouter.push(RouteName.reader, id); }
    } catch (error) {
      if (this.active) { this.error = (error as Error).message || '示例书未能打开，请重试。'; }
    } finally { this.busy = false; }
  }

  @Builder
  step(title: string, text: string) {
    Column({ space: Spacing.xs }) {
      Text(title).fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary).width('100%')
      Text(text).fontSize(Type.label).fontColor(Palette.textSecondary).lineHeight(Type.headline + Spacing.xs).width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    AppPage({ title: '新手教程', contentInsetOverride: this.contentInset }) {
      Column({ space: Spacing.lg }) {
          Column({ space: Spacing.md }) {
            Row({ space: Spacing.md }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.book')).fontSize(Size.icon).fontColor([Palette.accent])
              }.width(Size.avatar).height(Size.avatar).borderRadius(Radius.pill).backgroundColor(Palette.accentSoft)
              Column({ space: Spacing.xs }) {
                Text('从第一本书开始').fontSize(Type.headline).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
                Text('不用登录或配置书源，直接打开试读').fontSize(Type.label).fontColor(Palette.textSecondary)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }.width('100%')
            Button(this.busy ? '正在准备示例书…' : '打开示例书').buttonStyle(ButtonStyleMode.EMPHASIZED)
              .width('100%').height(Size.minimumTouch).enabled(!this.busy)
              .id('openStarterBook').onClick(() => this.readSample())
            Text('示例书会留在书库并记住进度，长按封面可移除。')
              .fontSize(Type.caption).fontColor(Palette.textTertiary).width('100%')
            if (this.error) {
              Text(this.error).fontSize(Type.label).fontColor(Palette.warning).width('100%')
            }
          }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '快速上手' })
            Column({ space: Spacing.md }) {
              this.step('1 · 导入自己的书', '在「书库」点右上角「＋」→「导入书籍」，选择本地 TXT、EPUB 或 PDF 文件。导入后轻点封面即可阅读，长按封面可管理书籍。')
              Divider().color(Palette.hairline)
              this.step('2 · 找到阅读工具', '轻点屏幕中央呼出菜单，可查看目录、书签、笔记与朗读，或在阅读设置里调整翻页方式、字号、间距与主题，阅读进度会自动保存。')
            }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
          }.width('100%')

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '同步与备份' })
            Column({ space: Spacing.md }) {
              this.step('多设备同步与本地备份', '登录元知账号后，可在「我的」→「官方云同步」开启多设备同步；也可以在「数据与备份」中导出本地备份或使用 WebDAV 备份。')
              Button('前往数据与备份').buttonStyle(ButtonStyleMode.NORMAL).width('100%').height(Size.minimumTouch)
                .onClick(() => AppRouter.push(RouteName.data))
            }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
          }.width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start)
    }
  }
}
