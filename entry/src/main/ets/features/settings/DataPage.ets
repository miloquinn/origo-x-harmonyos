import { common } from '@kit.AbilityKit';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { LibraryBackup } from '../../core/backup/LibraryBackup';
import { ExportReadingSummary, ReadingExportService } from '../../core/backup/ReadingExportService';
import { LocalFiles } from '../../core/files/LocalFiles';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { AppRouter } from '../../core/router/AppRouter';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { SettingsRow } from '../../core/widgets/list/SettingsRow';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct DataPage {
  @Param contentInset: number = Spacing.lg;
  @Local library: LibraryStore = LibraryStore.shared;
  @Local reading: ReadingStore = ReadingStore.shared;
  @Local noteStore: ReadingNoteStore = ReadingNoteStore.shared;
  @Local busy: boolean = false;
  @Local message: string = '';

  private async exportReadingData(format: 'md' | 'json'): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.message = '正在整理书库与笔记…';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (!this.noteStore.ready) { await this.noteStore.initialize(context); }
      const date = new Date().toISOString().slice(0, 10);
      const suffix = format === 'md' ? '.md' : '.json';
      const destinations = await new picker.DocumentViewPicker(context).save({
        newFileNames: [`OrigoX-ReadingData-${date}${suffix}`],
        fileSuffixChoices: [suffix]
      });
      if (destinations.length === 0) {
        this.message = '';
        return;
      }
      const summary: ExportReadingSummary = {
        totalSeconds: this.reading.seconds(),
        totalPages: this.reading.pages(),
        streakDays: this.reading.streak()
      };
      const text = format === 'md'
        ? ReadingExportService.buildMarkdown(this.library.books, this.library.bookmarks, this.noteStore.notes, summary)
        : ReadingExportService.buildJson(this.library.books, this.library.bookmarks, this.noteStore.notes, summary);
      const bytes = new util.TextEncoder().encodeInto(text);
      await LocalFiles.write(destinations[0], bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength), false);
      this.message = format === 'md' ? '阅读数据已导出为 Markdown 文档。' : '阅读数据已导出为 JSON 文件。';
    } catch (error) {
      this.message = (error as Error).message || '导出阅读数据失败，请重试';
    } finally {
      this.busy = false;
    }
  }
  private async backup(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true; this.message = '正在整理书库…';
    let archive = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      archive = await LibraryBackup.create(context);
      const date = new Date().toISOString().slice(0, 10);
      const destinations = await new picker.DocumentViewPicker(context).save({ newFileNames: [`OrigoX-${date}.zip`], fileSuffixChoices: ['.zip'] });
      if (destinations.length > 0) {
        await LocalFiles.write(destinations[0], await LocalFiles.read(archive, LibraryBackup.maximum), false);
        this.message = '备份已保存，可在另一台鸿蒙设备恢复。';
      } else { this.message = ''; }
    } catch (error) { this.message = (error as Error).message || '备份未完成，请重试'; }
    finally { if (archive && fs.accessSync(archive)) { await fs.unlink(archive); } this.busy = false; }
  }
  private async restore(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true; this.message = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const uris = await new picker.DocumentViewPicker(context).select({ fileSuffixFilters: ['书库备份|.zip'], maxSelectNumber: 1 });
      if (uris.length === 0) { return; }
      const bytes = await LocalFiles.read(uris[0], LibraryBackup.maximum);
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: '恢复书库备份？',
        message: '将导入备份中的书籍、书签与阅读记录，不会覆盖现有书籍和进度。',
        confirmText: '开始恢复',
        cancelText: '取消'
      });
      if (!confirmed) { return; }
      this.message = '正在恢复备份…';
      const result = await LibraryBackup.restore(context, bytes);
      const notesPart = result.notesAdded > 0 ? `，合并 ${result.notesAdded} 条笔记` : '';
      this.message = `已恢复 ${result.added} 本书，保留 ${result.duplicates} 本已有书籍${notesPart}，书签和阅读记录已合并。`;
    } catch (error) { this.message = (error as Error).message || '恢复未完成，请重试'; }
    finally { this.busy = false; }
  }
  build() {
    AppPage({
      title: '数据与备份',
      contentInsetOverride: this.contentInset,
      bottomPadding: Spacing.xxl,
      onBackPress: () => this.busy
    }) {
      Column({ space: Spacing.lg }) {
          Column({ space: Spacing.lg }) {
            Row({ space: Spacing.md }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.bookshelf')).fontSize(Size.icon).fontColor([Palette.accent])
              }.width(Size.avatar).height(Size.avatar).borderRadius(Radius.pill).backgroundColor(Palette.accentSoft)
              Column({ space: Spacing.xs }) {
                Text('给书房留一份备份').fontSize(Type.headline).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
                Text(`当前书库共 ${this.library.books.length} 本书`).fontSize(Type.label).fontColor(Palette.textSecondary)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }.width('100%')
            Text('包含书籍原文件、阅读进度、书签、笔记与阅读时长。')
              .fontSize(Type.label).fontColor(Palette.textSecondary).lineHeight(Type.headline + Spacing.xs).width('100%')
            Column({ space: Spacing.sm }) {
              Button('导出书库备份').buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%').height(Size.minimumTouch)
                .enabled(!this.busy && this.library.ready).onClick(() => this.backup())
              Button('从备份恢复').buttonStyle(ButtonStyleMode.NORMAL).width('100%').height(Size.minimumTouch)
                .enabled(!this.busy && this.library.ready).onClick(() => this.restore())
              Row({ space: Spacing.sm }) {
                Button('导出 Markdown 笔记').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
                  .enabled(!this.busy && this.library.ready).onClick(() => { void this.exportReadingData('md'); })
                Button('导出 JSON 数据').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
                  .enabled(!this.busy && this.library.ready).onClick(() => { void this.exportReadingData('json'); })
              }.width('100%')
            }.width('100%')
          }.padding(Spacing.lg).width('100%').alignItems(HorizontalAlign.Start)
            .backgroundColor(Palette.surface).borderRadius(Radius.card)
            .border({ width: 0.5, color: Palette.cardBorder })
          if (this.busy) { LoadingProgress().width(Size.iconButton).height(Size.iconButton) }
          if (this.message) { Text(this.message).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%') }
          Column({ space: Spacing.sm }) {
            SectionHeader({ title: '网盘备份与空间管理' })
            SettingsGroup() {
              SettingsRow({
                icon: $r('sys.symbol.folder'),
                iconColor: Palette.tintAmber,
                iconBg: Palette.tintAmberSoft,
                title: 'WebDAV 备份',
                subtitle: '备份到个人网盘或 NAS',
                grouped: true,
                showDivider: true,
                rowId: 'dataWebDav',
                onActivate: () => AppRouter.push('webDav')
              })
              SettingsRow({
                icon: $r('sys.symbol.trash'),
                iconColor: Palette.textSecondary,
                iconBg: Palette.tintNeutralSoft,
                title: '缓存管理',
                subtitle: '查看和清理临时缓存',
                grouped: true,
                rowId: 'dataCacheManagement',
                onActivate: () => AppRouter.push('cacheManagement')
              })
            }
          }.width('100%')
          Column({ space: Spacing.xs }) {
            Text('备份仅保存到你选择的位置，不包含书源和字体，单次上限 200 MB。')
              .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%').lineHeight(Type.headline)
          }.width('100%').padding({ left: Spacing.xs, right: Spacing.xs })
      }.width('100%')
    }
  }
}
