import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { ReaderCustomTheme } from '../../core/theme/ReaderCustomTheme';
import { Palette, Radius, Size, Spacing, ThemeSize, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct ReaderThemesPage {
  @Param contentInset: number = Spacing.lg;
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local busy: boolean = false;

  private async useTheme(id: string): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { await this.appearance.setReaderTheme(id); }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message); }
    finally { this.busy = false; }
  }

  private async move(id: string, direction: number): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { await this.appearance.moveCustomTheme(id, direction); }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message); }
    finally { this.busy = false; }
  }

  private async remove(theme: ReaderCustomTheme): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: '删除阅读主题？',
        message: `删除「${theme.name}」${this.appearance.readerThemeId === theme.id ? '后会恢复白天主题' : '后无法恢复'}。`,
        confirmText: '删除',
        cancelText: '取消',
        destructive: true
      });
      if (confirmed) { await this.appearance.removeCustomTheme(theme.id); }
    } catch (error) {
      AppFeedback.show(this.getUIContext(), (error as Error).message || '删除失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  @Builder
  themeMenu(theme: ReaderCustomTheme, index: number) {
    Menu() {
      if (this.appearance.readerThemeId !== theme.id) {
        MenuItem({ content: '使用主题' }).onClick(() => this.useTheme(theme.id))
      }
      MenuItem({ content: '编辑' }).onClick(() => AppRouter.push(RouteName.themeEditor, theme.id))
      MenuItem({ content: '创建副本' }).enabled(this.appearance.customThemes.length < ReaderCustomTheme.maximum)
        .onClick(() => AppRouter.push(RouteName.themeEditor, `copy:${theme.id}`))
      if (this.appearance.customThemes.length > 1) {
        MenuItemGroup() {
          if (index > 0) { MenuItem({ content: '向前移动' }).onClick(() => this.move(theme.id, -1)) }
          if (index < this.appearance.customThemes.length - 1) { MenuItem({ content: '向后移动' }).onClick(() => this.move(theme.id, 1)) }
        }
      }
      MenuItem({ content: '删除' }).onClick(() => this.remove(theme))
    }
  }

  build() {
    AppPage({ title: '自定义主题', scrollable: false, contentInsetOverride: this.contentInset }) {
      Column({ space: Spacing.lg }) {
        Row({ space: Spacing.md }) {
          Text(`已保存 ${this.appearance.customThemes.length} 个主题`).fontSize(Type.label)
            .fontColor(Palette.textSecondary).layoutWeight(1)
          Button('新建').enabled(!this.busy && this.appearance.customThemes.length < ReaderCustomTheme.maximum)
            .height(Size.chipHeight + 4).borderRadius(Radius.pill)
            .id('addReaderTheme').onClick(() => AppRouter.push(RouteName.themeEditor))
        }.width('100%')

        if (this.appearance.customThemes.length === 0) {
          Column() {
            EmptyStateCard({
              icon: $r('sys.symbol.paintpalette'),
              title: '还没有自定义主题',
              message: '从喜欢的配色开始，调整背景、文字和控制栏。',
              primaryLabel: '新建主题',
              onPrimary: () => AppRouter.push(RouteName.themeEditor)
            })
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        } else {
          SettingsGroup() {
            List() {
              ForEach(this.appearance.customThemes, (theme: ReaderCustomTheme, index: number) => {
                ListItem() {
                  Column() {
                    Row({ space: Spacing.md }) {
                      Button({ type: ButtonType.Normal }) {
                        Row({ space: Spacing.lg }) {
                          Text('Aa').fontSize(Type.headline).fontColor(theme.text).textAlign(TextAlign.Center)
                            .width(ThemeSize.rowPreview).height(ThemeSize.rowPreview).backgroundColor(theme.background)
                            .borderRadius(Radius.cover).border({ width: 1, color: theme.palette().border })
                          Column({ space: Spacing.xs }) {
                            Text(theme.name).fontSize(Type.body).fontColor(Palette.textPrimary).maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            if (this.appearance.readerThemeId === theme.id) {
                              Text('正在使用').fontSize(Type.caption).fontColor(Palette.accent)
                            }
                          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                          if (this.appearance.readerThemeId === theme.id) {
                            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.accent])
                          }
                        }.width('100%').padding({ top: Spacing.md, bottom: Spacing.md })
                      }.layoutWeight(1).backgroundColor(Palette.transparent).enabled(!this.busy)
                        .id(`customTheme-${theme.id}`).onClick(() => this.useTheme(theme.id))
                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.gearshape')).fontSize(Size.smallIcon).fontColor([Palette.textSecondary])
                      }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Palette.surfaceAlt)
                        .enabled(!this.busy).accessibilityText(`管理 ${theme.name}`).id(`customThemeMenu-${theme.id}`)
                        .bindMenu(this.themeMenu(theme, index))
                    }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg })
                    if (index < this.appearance.customThemes.length - 1) {
                      Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
                    }
                  }.width('100%')
                }
              }, (theme: ReaderCustomTheme, index: number) => `${index}:${theme.id}:${theme.name}:${theme.background}:${theme.text}`)
            }.width('100%').scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
          }
        }
      }.width('100%').layoutWeight(1)
    }
  }
}
