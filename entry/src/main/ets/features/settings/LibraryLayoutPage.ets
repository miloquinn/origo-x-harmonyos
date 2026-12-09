import {
  AppearanceStore, clampShelfColumns, PreferenceToggle, SHELF_LAYOUT_MODES, ShelfLayoutMode, shelfLayoutLabel
} from '../../core/theme/AppearanceStore';
import { Palette, Spacing, ThemeSize, Type } from '../../core/theme/Tokens';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { AppPage } from '../../core/widgets/page/AppPage';

/** Shelf layout mode, grid density and floating navigation preferences. */
@ComponentV2
export struct LibraryLayoutPage {
  @Param contentInset: number = Spacing.lg;
  @Local appearance: AppearanceStore = AppearanceStore.shared;

  private saved(work: Promise<void>): void {
    work.catch((error: Error) => {
      AppFeedback.show(this.getUIContext(), error.message || '设置暂时无法保存');
    });
  }
  private layoutOptions(): SelectOption[] {
    return SHELF_LAYOUT_MODES.map((mode: ShelfLayoutMode): SelectOption => {
      return { value: shelfLayoutLabel(mode) };
    });
  }
  private columnOptions(): SelectOption[] {
    return [{ value: '2 列' }, { value: '3 列' }, { value: '4 列' }];
  }
  private columnIndex(): number {
    return clampShelfColumns(this.appearance.shelfColumns) - 2;
  }

  build() {
    AppPage({ title: '书库布局', contentInsetOverride: this.contentInset, bottomPadding: Spacing.xl }) {
      Column({ space: Spacing.lg }) {
        Column({ space: Spacing.sm }) {
          SectionHeader({ title: '书库视图' })
          SettingsGroup() {
              Row({ space: Spacing.md }) {
                Column({ space: Spacing.xs }) {
                  Text('视图模式').fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Select(this.layoutOptions())
                  .selected(SHELF_LAYOUT_MODES.indexOf(this.appearance.shelfLayoutMode))
                  .value(shelfLayoutLabel(this.appearance.shelfLayoutMode)).width(ThemeSize.modeSelect)
                  .onSelect((index: number) => {
                    this.saved(this.appearance.setShelfLayoutMode(SHELF_LAYOUT_MODES[index]));
                  })
              }.width('100%').padding(Spacing.lg)
              Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
              Row({ space: Spacing.md }) {
                Column({ space: Spacing.xs }) {
                  Text('网格列数').fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                  Text('仅在网格视图中生效。').fontSize(Type.caption).fontColor(Palette.textSecondary)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Select(this.columnOptions()).selected(this.columnIndex())
                  .value(`${clampShelfColumns(this.appearance.shelfColumns)} 列`).width(ThemeSize.modeSelect)
                  .enabled(this.appearance.shelfLayoutMode === 'grid')
                  .onSelect((index: number) => {
                    this.saved(this.appearance.setShelfColumns(index + 2));
                  })
              }.width('100%').padding(Spacing.lg)
              Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
              Row({ space: Spacing.md }) {
                Column({ space: Spacing.xs }) {
                  Text('悬浮导航栏').fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                  Text('底部导航栏悬浮显示')
                    .fontSize(Type.caption).fontColor(Palette.textSecondary)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Toggle({ type: ToggleType.Switch, isOn: this.appearance.floatingNavEnabled })
                    .onChange((isOn: boolean) => {
                      this.saved(this.appearance.setToggle(PreferenceToggle.FloatingNav, isOn));
                    })
                }.width('100%').padding(Spacing.lg)
              }
            }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }
    }
}
