import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { AppColorMode, AppearanceStore, GlassStyle, PreferenceToggle } from '../../core/theme/AppearanceStore';
import { Palette, Spacing, Type } from '../../core/theme/Tokens';
import { ReaderThemePicker } from '../../core/widgets/ReaderThemePicker';
import { FontStore } from '../../core/fonts/FontStore';
import { FontDomain } from '../../core/fonts/FontCatalog';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SegmentedControl, SegmentedOption } from '../../core/widgets/list/SegmentedControl';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { SettingsRow } from '../../core/widgets/list/SettingsRow';
import { SettingsToggleRow } from '../../core/widgets/list/SettingsToggleRow';

const COLOR_MODE_OPTIONS: SegmentedOption[] = [
  { value: AppColorMode.System, label: '跟随系统' },
  { value: AppColorMode.Light, label: '浅色' },
  { value: AppColorMode.Dark, label: '深色' }
];

const GLASS_STYLE_OPTIONS: SegmentedOption[] = [
  { value: 'thin', label: '纤细' },
  { value: 'regular', label: '标准' },
  { value: 'thick', label: '厚实' }
];

@ComponentV2
export struct AppearancePage {
  @Param contentInset: number = Spacing.lg;
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local fonts: FontStore = FontStore.shared;

  private async setMode(mode: AppColorMode): Promise<void> {
    try { await this.appearance.setAppMode(mode); }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '设置暂时无法保存'); }
  }
  private async setReaderTheme(id: string): Promise<void> {
    try { await this.appearance.setReaderTheme(id); }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '设置暂时无法保存'); }
  }
  private async saved(work: Promise<void>): Promise<void> {
    try { await work; }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '设置暂时无法保存'); }
  }

  build() {
    AppPage({ title: '外观与主题', contentInsetOverride: this.contentInset, bottomPadding: Spacing.xl }) {
      Column({ space: Spacing.xl }) {
          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '应用外观' })
            SettingsGroup({ cardPadding: Spacing.lg }) {
              Column({ space: Spacing.md }) {
                Text('深浅色').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                SegmentedControl({
                  options: COLOR_MODE_OPTIONS,
                  selected: this.appearance.appMode,
                  controlId: 'appColorMode',
                  onSelect: (value: string) => {
                    const mode = value === AppColorMode.Light ? AppColorMode.Light :
                      value === AppColorMode.Dark ? AppColorMode.Dark : AppColorMode.System;
                    void this.setMode(mode);
                  }
                })
              }.width('100%').alignItems(HorizontalAlign.Start)
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '阅读主题', detail: this.appearance.readerPalette.label })
            SettingsGroup({ cardPadding: Spacing.lg }) {
              Column({ space: Spacing.md }) {
                ReaderThemePicker({ selectedId: this.appearance.readerThemeId, systemDark: this.appearance.systemDark,
                  onSelect: (id: string) => this.setReaderTheme(id) })
                Text('配色仅用于阅读页面').fontSize(12.5).lineHeight(18).fontColor(Palette.textSecondary)
              }.width('100%').alignItems(HorizontalAlign.Start)
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '自定义主题', actionLabel: '管理', actionId: 'manageReaderThemes',
              onAction: () => AppRouter.push(RouteName.readerThemes) })
            SettingsGroup() {
              Column() {
                ReaderThemePicker({ selectedId: this.appearance.readerThemeId, themes: this.appearance.customPalettes,
                  usePresets: false, showCreate: true, onSelect: (id: string) => this.setReaderTheme(id),
                  onCreate: () => AppRouter.push(RouteName.themeEditor) })
              }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.lg, bottom: Spacing.lg })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '视觉材质' })
            SettingsGroup() {
              SettingsToggleRow({
                title: '液态玻璃',
                subtitle: '导航栏与浮层呈现半透明磨砂效果',
                checked: this.appearance.liquidGlassEnabled,
                showDivider: this.appearance.liquidGlassEnabled,
                onToggle: (isOn: boolean) => {
                  void this.saved(this.appearance.setToggle(PreferenceToggle.LiquidGlass, isOn));
                }
              })
              if (this.appearance.liquidGlassEnabled) {
                Column({ space: Spacing.sm }) {
                  Text('玻璃厚度').fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                  SegmentedControl({
                    options: GLASS_STYLE_OPTIONS,
                    selected: this.appearance.glassStyle,
                    controlId: 'glassStyle',
                    onSelect: (value: string) => {
                      const style: GlassStyle = value === 'thin' ? 'thin' : value === 'thick' ? 'thick' : 'regular';
                      void this.saved(this.appearance.setGlassStyle(style));
                    }
                  })
                }.width('100%').alignItems(HorizontalAlign.Start)
                  .padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: Spacing.lg })
              }
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '字体' })
            SettingsGroup() {
              SettingsRow({
                title: '应用字体', value: this.fonts.option(this.fonts.appFontId).label,
                grouped: true, showDivider: true,
                rowId: 'appFontSettings', onActivate: () => AppRouter.push(RouteName.fonts, FontDomain.App)
              })
              SettingsRow({
                title: '阅读字体', value: this.fonts.option(this.fonts.readerFontId).label,
                grouped: true,
                rowId: 'readerFontSettings', onActivate: () => AppRouter.push(RouteName.fonts, FontDomain.Reader)
              })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          if (this.appearance.error) {
            Text(this.appearance.error).fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
          }
      }.width('100%').alignItems(HorizontalAlign.Start)
    }
  }
}
