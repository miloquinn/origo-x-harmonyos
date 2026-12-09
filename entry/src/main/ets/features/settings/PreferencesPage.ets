import { AppearanceStore, PreferenceToggle } from '../../core/theme/AppearanceStore';
import { Spacing } from '../../core/theme/Tokens';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { SettingsRow } from '../../core/widgets/list/SettingsRow';
import { SettingsToggleRow } from '../../core/widgets/list/SettingsToggleRow';
import { AppPage } from '../../core/widgets/page/AppPage';

/**
 * Reading behaviour and power-saving preferences. Entries into visual, font and shelf
 * settings are exposed as callbacks so the router can be wired without touching this page.
 */
@ComponentV2
export struct PreferencesPage {
  @Param contentInset: number = Spacing.lg;
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Event onOpenVisuals: () => void = () => {};
  @Event onOpenFonts: () => void = () => {};
  @Event onOpenLibraryLayout: () => void = () => {};

  private saved(work: Promise<void>): void {
    work.catch((error: Error) => {
      AppFeedback.show(this.getUIContext(), error.message || '设置暂时无法保存');
    });
  }

  build() {
    AppPage({ title: '阅读偏好', contentInsetOverride: this.contentInset, bottomPadding: Spacing.xl }) {
      Column({ space: Spacing.xl }) {
          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '阅读' })
            SettingsGroup() {
              SettingsToggleRow({ title: '屏幕常亮', subtitle: '阅读时屏幕不自动熄灭',
                checked: this.appearance.keepScreenOn, showDivider: true,
                onToggle: (isOn: boolean) => { this.saved(this.appearance.setToggle(PreferenceToggle.KeepScreenOn, isOn)); } })
              SettingsToggleRow({ title: '音量键翻页',
                checked: this.appearance.volumeKeyTurnPage, showDivider: true,
                onToggle: (isOn: boolean) => { this.saved(this.appearance.setToggle(PreferenceToggle.VolumeKeyTurnPage, isOn)); } })
              SettingsToggleRow({ title: '触感反馈', subtitle: '翻页与操作时轻微振动',
                checked: this.appearance.hapticFeedbackEnabled, showDivider: true,
                onToggle: (isOn: boolean) => { this.saved(this.appearance.setToggle(PreferenceToggle.HapticFeedback, isOn)); } })
              SettingsToggleRow({ title: '启动时恢复上次阅读',
                checked: this.appearance.autoRestoreLastBook,
                onToggle: (isOn: boolean) => { this.saved(this.appearance.setToggle(PreferenceToggle.AutoRestoreLastBook, isOn)); } })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '省电与动效' })
            SettingsGroup() {
              SettingsToggleRow({ title: '省电模式', subtitle: '减少动效与视觉特效，延长续航',
                checked: this.appearance.powerSavingMode, showDivider: true,
                onToggle: (isOn: boolean) => { this.saved(this.appearance.setToggle(PreferenceToggle.PowerSaving, isOn)); } })
              SettingsToggleRow({ title: '减少动效', subtitle: '关闭页面切换与过渡动画',
                checked: this.appearance.reduceAnimations,
                onToggle: (isOn: boolean) => { this.saved(this.appearance.setToggle(PreferenceToggle.ReduceAnimations, isOn)); } })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '更多设置' })
            SettingsGroup() {
              SettingsRow({
                title: '视觉材质', value: this.appearance.liquidGlassEnabled ? '液态玻璃' : '经典背景',
                grouped: true, showDivider: true, rowId: 'preferencesVisuals', onActivate: () => this.onOpenVisuals()
              })
              SettingsRow({
                title: '字体',
                grouped: true, showDivider: true, rowId: 'preferencesFonts', onActivate: () => this.onOpenFonts()
              })
              SettingsRow({
                title: '书库布局', value: this.appearance.shelfLayoutMode === 'grid' ?
                  `网格 · ${this.appearance.shelfColumns} 列` : '列表',
                grouped: true, rowId: 'preferencesLibraryLayout', onActivate: () => this.onOpenLibraryLayout()
              })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').alignItems(HorizontalAlign.Start)
    }
  }
}
