import { common } from '@kit.AbilityKit';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { NativeUI } from '../../core/theme/NativeUI';
import { TabPageHeader } from '../../core/widgets/page/TabPageHeader';
import { FontDomain } from '../../core/fonts/FontCatalog';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { SourceStore } from '../../core/sources/SourceStore';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { SettingsRow } from '../../core/widgets/list/SettingsRow';
import { AppInfo } from '../../app/AppInfo';
import { AppEnv } from '../../app/AppEnv';

@ComponentV2
struct MineQuickTile {
  @Param icon: Resource = $r('sys.symbol.cloud');
  @Param iconColor: ResourceColor = Palette.accent;
  @Param iconBg: ResourceColor = Palette.accentSoft;
  @Param title: string = '';
  @Param detail: string = '';
  @Param tileId: string = '';
  @Event onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Column({ space: Spacing.md }) {
        Stack() {
          SymbolGlyph(this.icon).fontSize(18).fontColor([this.iconColor])
        }
        .width(34).height(34).borderRadius(Radius.iconBadge).backgroundColor(this.iconBg)

        Column({ space: 3 }) {
          Text(this.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.detail)
            .fontSize(Type.caption)
            .fontColor(Palette.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.width('100%').alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(Spacing.md + 2)
    }
    .width('100%')
    .backgroundColor(Palette.surface)
    .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.card })
    .borderRadius(Radius.card)
    .shadow({ radius: 10, color: Palette.cardShadow, offsetX: 0, offsetY: 2 })
    .id(this.tileId)
    .onClick(() => this.onTap())
  }
}

@ComponentV2
export struct MinePage {
  @Param topInset: number = 0;
  @Param contentInset: number = Spacing.lg;
  @Param scroller: Scroller = new Scroller();
  @Local showAbout: boolean = false;
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local noteStore: ReadingNoteStore = ReadingNoteStore.shared;
  @Local sourceStore: SourceStore = SourceStore.shared;

  private notesTileDetail(): string {
    const count = this.noteStore.notes.length;
    return count > 0 ? `${count} 条记录` : '暂无记录';
  }

  private sourcesTileDetail(): string {
    const enabled = this.sourceStore.enabled.length;
    return enabled > 0 ? `${enabled} 个已启用` : '导入与管理';
  }

  private async openOpenSourceRepo(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      await context?.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: AppInfo.openSourceRepoUrl
      });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '未能打开系统浏览器，请稍后重试' });
    }
  }

  @Builder
  aboutSheet() {
    Column({ space: Spacing.lg }) {
      Image($r('app.media.app_icon')).width(Size.avatar + Spacing.md).height(Size.avatar + Spacing.md)
        .borderRadius(Radius.card).accessibilityLevel('no')
      Column({ space: Spacing.xs }) {
        Text('元知').fontSize(Type.title).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
        Text('把好书留在身边').fontSize(Type.body).fontColor(Palette.textSecondary)
      }
      Text(`版本 ${AppInfo.versionName}`)
        .fontSize(Type.caption).fontWeight(FontWeight.Medium).fontColor(Palette.accent)
        .backgroundColor(Palette.accentSoft).borderRadius(Radius.pill)
        .padding({ left: Spacing.md, right: Spacing.md, top: Spacing.xs, bottom: Spacing.xs })
      Text(`支持 TXT、EPUB、PDF 阅读，提供书签、划线笔记、阅读统计、书源与 WebDAV 备份。\n元知鸿蒙版本已全部开源（${AppInfo.openSourceLicense}）。\n维护者：${AppInfo.developerName}`)
        .fontSize(Type.label).fontColor(Palette.textSecondary).textAlign(TextAlign.Center)
        .lineHeight(Type.headline + Spacing.xs)
      Row({ space: Spacing.md }) {
        Button('致读者的一封信').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
          .id('mineWelcomeLetter')
          .onClick(() => { this.showAbout = false; AppRouter.push(RouteName.welcomeLetter); })
        Button('GitHub 开源仓库').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
          .id('mineOpenSourceRepo')
          .onClick(() => { this.showAbout = false; void this.openOpenSourceRepo(); })
      }
      Button('知道了').buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%').height(Size.minimumTouch)
        .onClick(() => { this.showAbout = false; })
    }
    .padding({ left: Spacing.xl, right: Spacing.xl, top: Spacing.md, bottom: AppEnv.safeBottomVp + Spacing.lg }).width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Scroll(this.scroller) {
        Column({ space: Spacing.xl }) {
          Column({ space: Spacing.md }) {
            Row({ space: Spacing.md }) {
              MineQuickTile({
                icon: $r('sys.symbol.externaldrive'),
                iconColor: Palette.accent,
                iconBg: Palette.accentSoft,
                title: 'WebDAV 备份',
                detail: '个人网盘与 NAS',
                tileId: 'mineQuickWebDav',
                onTap: () => AppRouter.push(RouteName.webDav)
              }).layoutWeight(1)
              MineQuickTile({
                icon: $r('sys.symbol.paintpalette'),
                iconColor: Palette.tintPurple,
                iconBg: Palette.tintPurpleSoft,
                title: '外观与主题',
                detail: `${AppearanceStore.modeLabel(this.appearance.appMode)} · ${this.appearance.readerPalette.label}`,
                tileId: 'appearanceSettings',
                onTap: () => AppRouter.push(RouteName.appearance)
              }).layoutWeight(1)
            }.width('100%')

            Row({ space: Spacing.md }) {
              MineQuickTile({
                icon: $r('sys.symbol.square_and_pencil'),
                iconColor: Palette.tintAmber,
                iconBg: Palette.tintAmberSoft,
                title: '划线与笔记',
                detail: this.notesTileDetail(),
                tileId: 'mineNotesCenter',
                onTap: () => AppRouter.push(RouteName.notesCenter)
              }).layoutWeight(1)
              MineQuickTile({
                icon: $r('sys.symbol.compass'),
                iconColor: Palette.tintGreen,
                iconBg: Palette.tintGreenSoft,
                title: '书源管理',
                detail: this.sourcesTileDetail(),
                tileId: 'mineSources',
                onTap: () => AppRouter.push(RouteName.sources)
              }).layoutWeight(1)
            }.width('100%')
          }.width('100%')

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '偏好与内容' })
            SettingsGroup() {
              SettingsRow({
                icon: $r('sys.symbol.character_square'), iconColor: Palette.accent, iconBg: Palette.accentSoft,
                title: '字体与排版', subtitle: '应用字体、阅读字体与 EPUB 字体', grouped: true, showDivider: true,
                rowId: 'mineFonts', onActivate: () => AppRouter.push(RouteName.fonts, FontDomain.App)
              })
              SettingsRow({
                icon: $r('sys.symbol.slider_horizontal_2'), iconColor: Palette.tintGreen, iconBg: Palette.tintGreenSoft,
                title: '书库与导航', subtitle: '视图模式、网格列数与悬浮导航', grouped: true, showDivider: true,
                rowId: 'mineLibraryLayout', onActivate: () => AppRouter.push(RouteName.libraryLayout)
              })
              SettingsRow({
                icon: $r('sys.symbol.gearshape'), iconColor: Palette.textSecondary, iconBg: Palette.tintNeutralSoft,
                title: '阅读偏好', subtitle: '屏幕常亮、音量键翻页与省电', grouped: true, showDivider: true,
                rowId: 'minePreferences', onActivate: () => AppRouter.push(RouteName.preferences)
              })
              SettingsRow({
                icon: $r('sys.symbol.character_arrow_2_circlepath'), iconColor: Palette.tintAmber, iconBg: Palette.tintAmberSoft,
                title: '替换净化', subtitle: '正文与全局内容替换规则', grouped: true,
                rowId: 'mineReplaceRules', onActivate: () => AppRouter.push(RouteName.replaceRules)
              })
            }
          }.width('100%')

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '数据与关于' })
            SettingsGroup() {
              SettingsRow({
                icon: $r('sys.symbol.externaldrive'), iconColor: Palette.accent, iconBg: Palette.accentSoft,
                title: '数据与备份', subtitle: '本地备份、WebDAV 与缓存管理', grouped: true, showDivider: true,
                rowId: 'mineData', onActivate: () => AppRouter.push(RouteName.data)
              })
              SettingsRow({
                icon: $r('sys.symbol.message'), iconColor: Palette.tintGreen, iconBg: Palette.tintGreenSoft,
                title: '关于与支持', subtitle: '新手教程、开源仓库与说明', grouped: true, showDivider: true,
                rowId: 'mineAboutSupport', onActivate: () => AppRouter.push(RouteName.aboutSupport)
              })
              SettingsRow({
                icon: $r('sys.symbol.checkmark_shield'), iconColor: Palette.tintPurple, iconBg: Palette.tintPurpleSoft,
                title: '协议与隐私', subtitle: '使用协议、隐私政策与书源规则', grouped: true, showDivider: true,
                rowId: 'mineLegal', onActivate: () => AppRouter.push(RouteName.legal)
              })
              SettingsRow({
                icon: $r('sys.symbol.info_circle'), iconColor: Palette.textSecondary, iconBg: Palette.tintNeutralSoft,
                title: '关于元知', value: AppInfo.versionName, grouped: true,
                onActivate: () => { this.showAbout = true; }
              })
            }
          }.width('100%')
        }
        .width('100%')
        .padding({ left: this.contentInset, right: this.contentInset, top: this.topInset + Spacing.sm, bottom: AppEnv.safeBottomVp + Spacing.pageBottom })
      }
      .width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .clip(false)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showAbout, this.aboutSheet(), NativeUI.compactSheetOptions('关于'))

      TabPageHeader({ title: '我的', contentInset: this.contentInset })
    }.width('100%').height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
