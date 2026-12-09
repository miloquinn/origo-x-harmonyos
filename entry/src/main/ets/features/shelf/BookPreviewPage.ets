import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { AppEnv } from '../../app/AppEnv';
import { BookItem } from '../../core/library/BookItem';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { NativeUI } from '../../core/theme/NativeUI';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { BookCover } from '../../core/widgets/book/BookCover';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { GlassBar } from '../../core/widgets/glass/GlassBar';
import { SettingsGroup } from '../../core/widgets/list/SettingsGroup';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct BookPreviewPage {
  @Param contentInset: number = Spacing.xl;
  @Param bookTitle: string = '';
  @Local library: LibraryStore = LibraryStore.shared;
  @Local reading: ReadingStore = ReadingStore.shared;
  @Local noteStore: ReadingNoteStore = ReadingNoteStore.shared;
  @Local busy: boolean = false;
  @Local showEdit: boolean = false;
  @Local title: string = '';
  @Local author: string = '';

  private currentBook(): BookItem {
    return this.library.find(this.bookTitle) ?? new BookItem('书籍已移除', '', 0, Palette.blueTop, Palette.blueBottom);
  }

  private async chooseCover(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      const result = await new photoAccessHelper.PhotoViewPicker().select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1
      });
      if (result.photoUris.length > 0) {
        await this.library.setCover(this.bookTitle, result.photoUris[0]);
        AppFeedback.show(this.getUIContext(), '封面已更新');
      }
    } catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '封面保存失败，请重试'); }
    finally { this.busy = false; }
  }

  private async resetCover(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      await this.library.resetCover(this.bookTitle);
      AppFeedback.show(this.getUIContext(), '已恢复原封面');
    } catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '恢复封面失败，请重试'); }
    finally { this.busy = false; }
  }

  private async edit(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { await this.library.editBook(this.bookTitle, this.title, this.author); this.showEdit = false; }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message); }
    finally { this.busy = false; }
  }

  private async complete(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { await this.library.setCompleted(this.bookTitle, this.currentBook().progress < 1); }
    catch (_) { AppFeedback.show(this.getUIContext(), '状态保存失败，请重试'); }
    finally { this.busy = false; }
  }

  private async remove(): Promise<void> {
    if (this.busy) { return; }
    const confirmed = await AppConfirm.ask(this.getUIContext(), {
      title: '移除这本书？',
      message: '会清除阅读进度和书签，不会删除设备中的原文件。',
      confirmText: '移除',
      cancelText: '取消',
      destructive: true
    });
    if (!confirmed) { return; }
    this.busy = true;
    try { await this.library.removeBook(this.bookTitle); AppRouter.pop(); }
    catch (_) { AppFeedback.show(this.getUIContext(), '移除失败，请重试'); }
    finally { this.busy = false; }
  }

  private async exportFile(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const book = this.currentBook();
      const suffix = book.fileName.endsWith('.epub') ? '.epub' : (book.fileName.endsWith('.pdf') ? '.pdf' : '.txt');
      const destinations = await new picker.DocumentViewPicker(context).save({
        newFileNames: [`${book.title.replace(/[\\/:*?"<>|]/g, '_')}${suffix}`], fileSuffixChoices: [suffix]
      });
      if (destinations.length > 0) {
        await this.library.exportBook(book.id, destinations[0]);
        AppFeedback.show(this.getUIContext(), '书籍已导出');
      }
    } catch (_) { AppFeedback.show(this.getUIContext(), '导出失败，请重试'); }
    finally { this.busy = false; }
  }

  @Builder
  editSheet() {
    Column({ space: Spacing.lg }) {
      Text('书名').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      TextInput({ text: this.title, placeholder: '请输入书名' }).maxLength(200)
        .backgroundColor(Palette.surface)
        .onChange((value: string) => { this.title = value; })
      Text('作者').fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      TextInput({ text: this.author, placeholder: '请输入作者（选填）' }).maxLength(200)
        .backgroundColor(Palette.surface)
        .onChange((value: string) => { this.author = value; })
      Button(this.busy ? '保存中…' : '保存').buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%')
        .height(Size.minimumTouch).borderRadius(Radius.pill)
        .enabled(!this.busy && this.title.trim().length > 0)
        .onClick(() => this.edit())
    }.padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: AppEnv.safeBottomVp + Spacing.lg }).width('100%')
  }

  @Builder
  metadataRow(label: string, value: string, showDivider: boolean = true) {
    Column() {
      Row({ space: Spacing.lg }) {
        Text(label).fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1)
        Text(value).fontSize(Type.label).fontColor(Palette.textPrimary).textAlign(TextAlign.End)
      }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
      if (showDivider) {
        Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
      }
    }.width('100%')
  }

  @Builder
  secondaryAction(label: string, action: () => void) {
    Button(label).buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
      .borderRadius(Radius.pill).enabled(!this.busy).fontSize(Type.label).onClick(action)
  }

  build() {
    AppPage({
      title: '书籍详情',
      scrollable: false,
      edgeToEdgeContent: true
    }) {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column({ space: Spacing.lg }) {
            SettingsGroup({ cardPadding: Spacing.lg }) {
              Row({ space: Spacing.lg }) {
                Column({ space: Spacing.xs }) {
                  BookCover({ book: this.currentBook() }).width(Size.previewCover)
                    .onClick(() => { if (this.library.find(this.bookTitle)) { this.chooseCover(); } })
                    .accessibilityText(`封面，点按更换。${this.currentBook().title}`)
                  if (this.library.find(this.bookTitle) && this.currentBook().customCoverPath) {
                    Text('恢复原封面').fontSize(Type.caption).fontColor(Palette.accent).enabled(!this.busy)
                      .onClick(() => this.resetCover())
                  }
                }.alignItems(HorizontalAlign.Start)
                Column({ space: Spacing.sm }) {
                  Text(this.currentBook().title).fontSize(Type.headline).fontWeight(FontWeight.Bold)
                    .fontColor(Palette.textPrimary).maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                  Text(this.currentBook().author).fontSize(Type.label).fontColor(Palette.textSecondary)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                  Row() {
                    Text('阅读进度').fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1)
                    Text(this.currentBook().progress >= 1 ? '已读完' : `${Math.round(this.currentBook().progress * 100)}%`)
                      .fontSize(Type.label).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                  }.width('100%').margin({ top: Spacing.sm })
                  Progress({ value: this.currentBook().progress * 100, total: 100, type: ProgressType.Linear })
                    .color(Palette.accent).backgroundColor(Palette.surfaceAlt).width('100%')
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              }.width('100%').alignItems(VerticalAlign.Top)
            }

            if (this.library.find(this.bookTitle)) {
              Row({ space: Spacing.md }) {
                this.secondaryAction('编辑信息', () => {
                  this.title = this.currentBook().title; this.author = this.currentBook().author; this.showEdit = true;
                })
                this.secondaryAction(this.currentBook().progress >= 1 ? '取消已读完' : '标记已读完', () => this.complete())
              }.width('100%')
              Row({ space: Spacing.md }) {
                this.secondaryAction('导出原文件', () => this.exportFile())
                Button('从书库移除', { role: ButtonRole.ERROR }).buttonStyle(ButtonStyleMode.NORMAL)
                  .layoutWeight(1).height(Size.minimumTouch).borderRadius(Radius.pill)
                  .enabled(!this.busy).fontSize(Type.label).onClick(() => this.remove())
              }.width('100%')
              SettingsGroup() {
                this.metadataRow('格式', this.currentBook().fileName.endsWith('.epub') ? 'EPUB' : (this.currentBook().fileName.endsWith('.pdf') ? 'PDF' : 'TXT'))
                this.metadataRow(this.currentBook().isPdf() ? '页数' : '字数',
                  this.currentBook().isPdf() ? `${this.currentBook().characterCount} 页` : `${this.currentBook().characterCount.toLocaleString()}`)
                this.metadataRow('书签', `${this.library.bookmarksFor(this.bookTitle).length} 个`)
                Column() {
                  Button({ type: ButtonType.Normal, stateEffect: true }) {
                    Row({ space: Spacing.lg }) {
                      Text('划线与笔记').fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1)
                      Text(`${this.noteStore.notesFor(this.bookTitle).length} 条`).fontSize(Type.label).fontColor(Palette.accent)
                      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.smallIcon).fontColor([Palette.textTertiary])
                    }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: 13, bottom: 13 })
                  }.width('100%').backgroundColor(Palette.surface)
                    .onClick(() => AppRouter.push(RouteName.notesCenter, this.bookTitle))
                  Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
                }.width('100%')
                this.metadataRow('阅读时长', `${Math.floor(this.reading.seconds('', this.bookTitle) / 60)} 分钟`, false)
              }
            }
          }.width('100%').padding({
            left: this.contentInset,
            right: this.contentInset,
            top: Size.navigationCompact + Spacing.md,
            bottom: AppEnv.safeBottomVp + 104
          })
        }.height('100%').width('100%').align(Alignment.TopStart).edgeEffect(EdgeEffect.Spring).scrollBar(BarState.Off)

        if (this.library.find(this.bookTitle)) {
          GlassBar({ horizontalPadding: this.contentInset }) {
            Button(this.currentBook().lastReadAt > 0 ? '继续阅读' : '开始阅读')
              .buttonStyle(ButtonStyleMode.EMPHASIZED)
              .layoutWeight(1)
              .height(Size.minimumTouch)
              .borderRadius(Radius.pill)
              .id('bookDetailPrimaryRead')
              .onClick(() => AppRouter.push(RouteName.reader, this.bookTitle))
          }
        }
      }
      .width('100%')
      .layoutWeight(1)
      .bindSheet($$this.showEdit, this.editSheet(), NativeUI.compactSheetOptions('编辑书籍'))
    }
  }
}
