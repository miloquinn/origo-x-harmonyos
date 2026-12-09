import { common } from '@kit.AbilityKit';
import { CacheCategoryId, CacheCategoryReport, CacheCleaner } from '../../core/sync/CacheCleaner';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct CacheManagementPage {
  @Param contentInset: number = Spacing.lg;
  @Local totalBytes: number = 0;
  @Local categories: CacheCategoryReport[] = [];
  @Local scanning: boolean = true;
  @Local busyId: string = '';
  @Local message: string = '';
  private readonly cleaner: CacheCleaner = new CacheCleaner();
  private active: boolean = true;

  aboutToAppear(): void {
    void this.refreshScan();
  }

  aboutToDisappear(): void {
    this.active = false;
  }

  private async refreshScan(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) { return; }
    this.scanning = true;
    try {
      const summary = await this.cleaner.scan(context);
      if (this.active) {
        this.totalBytes = summary.totalBytes;
        this.categories = summary.categories;
      }
    } catch (_) {
      if (this.active) { this.message = '缓存统计暂不可用'; }
    } finally {
      if (this.active) { this.scanning = false; }
    }
  }

  private async cleanOne(category: CacheCategoryReport): Promise<void> {
    if (this.busyId || category.bytes <= 0) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) { return; }
    this.busyId = category.id;
    this.message = '';
    try {
      await this.cleaner.clearCategory(context, category.id as CacheCategoryId);
      if (this.active) {
        this.message = `已清理「${category.title}」`;
        AppFeedback.show(this.getUIContext(), this.message);
      }
      await this.refreshScan();
    } catch (_) {
      if (this.active) { this.message = '部分文件正被占用，请稍后再试'; }
    } finally {
      if (this.active) { this.busyId = ''; }
    }
  }

  private async cleanAll(): Promise<void> {
    if (this.busyId || this.totalBytes <= 0) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) { return; }
    const confirmed = await AppConfirm.ask(this.getUIContext(), {
      title: '清理全部缓存？',
      message: `将释放约 ${CacheCleaner.formatBytes(this.totalBytes)} 空间，不会影响你的书籍、书签与阅读记录。`,
      confirmText: '清理',
      cancelText: '取消'
    });
    if (!confirmed) { return; }
    try {
      this.busyId = 'all';
      await this.cleaner.clearAll(context);
      if (this.active) {
        this.message = '缓存已清理完成';
        AppFeedback.show(this.getUIContext(), this.message);
      }
      await this.refreshScan();
    } catch (_) {
      if (this.active) { this.message = '清理未完全完成，请稍后重试'; }
    } finally {
      if (this.active) { this.busyId = ''; }
    }
  }

  build() {
    AppPage({ title: '缓存管理', contentInsetOverride: this.contentInset }) {
      Column({ space: Spacing.lg }) {
        SettingsGroup({ cardPadding: Spacing.lg }) {
          Column({ space: Spacing.md }) {
            Text('可释放空间').fontSize(Type.label).fontColor(Palette.textSecondary)
            Text(this.scanning ? '正在统计…' : CacheCleaner.formatBytes(this.totalBytes))
              .fontSize(Type.title).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
            Button(this.busyId === 'all' ? '正在清理…' : '一键清理全部缓存')
              .buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%').height(Size.minimumTouch)
              .borderRadius(Radius.pill)
              .enabled(!this.scanning && !this.busyId && this.totalBytes > 0)
              .onClick(() => { void this.cleanAll(); })
          }.width('100%').alignItems(HorizontalAlign.Start)
        }

        if (this.message.length > 0) {
          Text(this.message).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }

        Column({ space: Spacing.sm }) {
          SectionHeader({
            title: '分项缓存',
            actionLabel: this.scanning ? '扫描中…' : '重新扫描',
            onAction: () => { void this.refreshScan(); }
          })
          SettingsGroup() {
            ForEach(this.categories, (item: CacheCategoryReport, index: number) => {
              Column() {
                Row({ space: Spacing.md }) {
                  Column({ space: Spacing.xs }) {
                    Text(item.title).fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                    Text(item.description).fontSize(Type.caption).fontColor(Palette.textSecondary)
                    Text(`${CacheCleaner.formatBytes(item.bytes)} · ${item.fileCount} 项`)
                      .fontSize(Type.caption).fontColor(Palette.textTertiary)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Button(this.busyId === item.id ? '清理中' : '清理')
                    .buttonStyle(ButtonStyleMode.NORMAL).height(34)
                    .enabled(!this.scanning && !this.busyId && item.bytes > 0)
                    .onClick(() => { void this.cleanOne(item); })
                }.width('100%').padding(Spacing.lg)
                if (index < this.categories.length - 1) {
                  Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
                }
              }.width('100%')
            }, (item: CacheCategoryReport) => item.id)
          }
        }.width('100%')

        Text('清理缓存不会删除你的书籍、书签、阅读记录、导入的字体或登录状态。')
          .fontSize(Type.caption).fontColor(Palette.textTertiary).lineHeight(Type.headline).width('100%')
      }.width('100%')
    }
  }
}
