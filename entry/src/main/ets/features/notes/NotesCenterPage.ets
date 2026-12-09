import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppEnv } from '../../app/AppEnv';
import { LocalFiles } from '../../core/files/LocalFiles';
import { LibraryStore } from '../../core/library/LibraryStore';
import {
  NOTE_COLOR_PRESETS,
  NoteColorOption,
  noteTypeLabel,
  ReadingNote,
  ReadingNoteCatalog,
  ReadingNoteType
} from '../../core/reading/ReadingNoteModels';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppPage } from '../../core/widgets/page/AppPage';

interface TypeFilterChip {
  key: string;
  label: string;
}

interface BookFilterOption {
  id: string;
  title: string;
}

const TYPE_FILTERS: TypeFilterChip[] = [
  { key: 'all', label: '全部' },
  { key: 'highlight', label: '高亮' },
  { key: 'underline', label: '下划线' },
  { key: 'note', label: '笔记' }
];

@ComponentV2
export struct NotesCenterPage {
  @Param contentInset: number = Spacing.lg;
  @Param initialBookId: string = '';
  @Local store: ReadingNoteStore = ReadingNoteStore.shared;
  @Local library: LibraryStore = LibraryStore.shared;
  @Local query: string = '';
  @Local typeFilter: string = 'all';
  @Local selectedBookId: string = '';
  @Local editing: ReadingNote | undefined = undefined;
  @Local editText: string = '';
  @Local editType: ReadingNoteType = 'highlight';
  @Local editColor: string = NOTE_COLOR_PRESETS[0].hex;
  @Local showEditor: boolean = false;
  @Local exporting: boolean = false;
  @Local statusMessage: string = '';

  aboutToAppear(): void {
    if (this.initialBookId && !this.selectedBookId) {
      this.selectedBookId = this.initialBookId;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context && !this.store.ready) {
      void this.store.initialize(context);
    }
  }

  private filteredNotes(): ReadingNote[] {
    return ReadingNoteCatalog.filter(this.store.notes, this.query, this.typeFilter, this.selectedBookId);
  }

  private bookChoices(): BookFilterOption[] {
    const seen = new Map<string, string>();
    const options: BookFilterOption[] = [];
    for (const item of this.store.notes) {
      if (!seen.has(item.bookId)) {
        seen.set(item.bookId, item.bookTitle);
        options.push({ id: item.bookId, title: item.bookTitle });
      }
    }
    return options;
  }

  private openEdit(item: ReadingNote): void {
    this.editing = item;
    this.editText = item.note;
    this.editType = item.type;
    this.editColor = item.color;
    this.showEditor = true;
  }

  private async saveEdit(): Promise<void> {
    if (!this.editing) { return; }
    await this.store.updateNote(this.editing.id, this.editText, this.editType, this.editColor);
    this.showEditor = false;
    this.editing = undefined;
    this.statusMessage = '已保存';
  }

  private async remove(item: ReadingNote): Promise<void> {
    await this.store.removeNote(item.id);
    this.statusMessage = '已删除';
  }

  private async openBook(item: ReadingNote): Promise<void> {
    const book = this.library.find(item.bookId);
    if (!book) {
      this.statusMessage = '这本书不在当前设备中，无法跳转';
      return;
    }
    if (book.isPdf()) {
      if (item.offset >= 0 && book.characterCount > 0) {
        const page = Math.min(item.offset, Math.max(0, book.characterCount - 1));
        await this.library.savePdfProgress(book.id, page, book.characterCount, page >= book.characterCount - 1);
      }
      AppRouter.push(RouteName.pdfReader, book.id);
      return;
    }
    if (item.offset > 0) {
      await this.library.savePosition(book.id, item.offset, false);
    }
    AppRouter.push(RouteName.reader, book.id);
  }

  private async exportMarkdown(): Promise<void> {
    if (this.exporting) { return; }
    const list = this.filteredNotes();
    if (list.length === 0) {
      this.statusMessage = '当前没有可导出的笔记';
      return;
    }
    this.exporting = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const date = new Date().toISOString().slice(0, 10);
      const destinations = await new picker.DocumentViewPicker(context).save({
        newFileNames: [`元知笔记-${date}.md`],
        fileSuffixChoices: ['.md']
      });
      if (destinations.length === 0) { return; }
      const content = ReadingNoteCatalog.toMarkdown(list, '元知读书笔记');
      const bytes = new util.TextEncoder().encodeInto(content);
      await LocalFiles.write(destinations[0], bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength), false);
      this.statusMessage = `已导出 ${list.length} 条笔记`;
    } catch (error) {
      this.statusMessage = (error as Error).message || '导出失败，请重试';
    } finally {
      this.exporting = false;
    }
  }

  @Builder
  editorSheet() {
    Column({ space: Spacing.lg }) {
      if (this.editing && this.editing.excerpt) {
        Text(this.editing.excerpt)
          .fontSize(Type.label).fontColor(Palette.textSecondary).maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          .padding(Spacing.md).backgroundColor(Palette.surface).borderRadius(Radius.cover)
      }
      Row({ space: Spacing.sm }) {
        ForEach(['highlight', 'underline', 'note'] as ReadingNoteType[], (kind: ReadingNoteType) => {
          Button(noteTypeLabel(kind))
            .buttonStyle(this.editType === kind ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL)
            .height(Size.search)
            .onClick(() => { this.editType = kind; })
        }, (kind: ReadingNoteType) => kind)
      }.width('100%')
      Row({ space: Spacing.md }) {
        ForEach(NOTE_COLOR_PRESETS, (option: NoteColorOption) => {
          Button({ type: ButtonType.Circle }) {
            if (this.editColor === option.hex) {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.systemBarDark])
            }
          }
          .width(34).height(34).backgroundColor(option.hex)
          .borderWidth(this.editColor === option.hex ? 2 : 0).borderColor(Palette.textPrimary)
          .accessibilityText(option.label)
          .onClick(() => { this.editColor = option.hex; })
        }, (option: NoteColorOption) => option.id)
      }.width('100%')
      TextArea({ text: this.editText, placeholder: '写下你的想法…' })
        .height(120).width('100%').backgroundColor(Palette.surface).borderRadius(Radius.cover)
        .onChange((val: string) => { this.editText = val; })
      Button('保存修改').buttonStyle(ButtonStyleMode.EMPHASIZED).width('100%').height(Size.minimumTouch)
        .onClick(() => { void this.saveEdit(); })
    }
    .width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }

  build() {
    AppPage({
      title: '划线与笔记',
      scrollable: false,
      edgeToEdgeContent: true,
      contentInsetOverride: this.contentInset
    }) {
      Column({ space: Spacing.md }) {
        Row({ space: Spacing.sm }) {
          Search({ value: this.query, placeholder: '搜索书名、摘录或笔记' })
            .layoutWeight(1).height(Size.search)
            .backgroundColor(Palette.surface)
            .borderRadius(Radius.pill)
            .border({ width: 0.5, color: Palette.cardBorder })
            .onChange((value: string) => { this.query = value; })
          Button('导出')
            .buttonStyle(ButtonStyleMode.NORMAL).height(Size.search)
            .enabled(!this.exporting)
            .onClick(() => { void this.exportMarkdown(); })
        }.width('100%').padding({ left: this.contentInset, right: this.contentInset, top: Size.navigationCompact + Spacing.sm })

        Scroll() {
          Row({ space: Spacing.sm }) {
            ForEach(TYPE_FILTERS, (chip: TypeFilterChip) => {
              Text(chip.label)
                .fontSize(Type.label)
                .fontWeight(this.typeFilter === chip.key ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.typeFilter === chip.key ? Palette.onCover : Palette.textPrimary)
                .backgroundColor(this.typeFilter === chip.key ? Palette.accent : Palette.surface)
                .border(this.typeFilter === chip.key ? undefined : { width: 0.5, color: Palette.cardBorder })
                .height(34)
                .borderRadius(Radius.pill)
                .padding({ left: Spacing.md, right: Spacing.md })
                .textAlign(TextAlign.Center)
                .onClick(() => { this.typeFilter = chip.key; })
            }, (chip: TypeFilterChip) => chip.key)
          }.padding({ left: this.contentInset, right: this.contentInset })
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start).width('100%')

        if (this.bookChoices().length > 1) {
          Scroll() {
            Row({ space: Spacing.sm }) {
              Text('全部书籍')
                .fontSize(Type.caption)
                .fontWeight(this.selectedBookId === '' ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.selectedBookId === '' ? Palette.onCover : Palette.textPrimary)
                .backgroundColor(this.selectedBookId === '' ? Palette.accent : Palette.surface)
                .border(this.selectedBookId === '' ? undefined : { width: 0.5, color: Palette.cardBorder })
                .height(34)
                .borderRadius(Radius.pill)
                .padding({ left: Spacing.md, right: Spacing.md })
                .textAlign(TextAlign.Center)
                .onClick(() => { this.selectedBookId = ''; })
              ForEach(this.bookChoices(), (entry: BookFilterOption) => {
                Text(entry.title)
                  .fontSize(Type.caption)
                  .fontWeight(this.selectedBookId === entry.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedBookId === entry.id ? Palette.onCover : Palette.textPrimary)
                  .backgroundColor(this.selectedBookId === entry.id ? Palette.accent : Palette.surface)
                  .border(this.selectedBookId === entry.id ? undefined : { width: 0.5, color: Palette.cardBorder })
                  .height(34)
                  .borderRadius(Radius.pill)
                  .padding({ left: Spacing.md, right: Spacing.md })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .onClick(() => { this.selectedBookId = entry.id; })
              }, (entry: BookFilterOption) => entry.id)
            }.padding({ left: this.contentInset, right: this.contentInset })
          }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start).width('100%')
        }

        if (this.store.count > 0) {
          Text(`共 ${this.store.stats().total} 条 · ${this.store.stats().books} 本书`)
            .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
            .padding({ left: this.contentInset, right: this.contentInset })
        }

        if (this.statusMessage) {
          Text(this.statusMessage).fontSize(Type.caption).fontColor(Palette.accent)
            .width('100%').padding({ left: this.contentInset, right: this.contentInset })
        }

        if (this.filteredNotes().length === 0) {
          Column({ space: Spacing.md }) {
            SymbolGlyph($r('sys.symbol.doc_text')).fontSize(Size.avatar).fontColor([Palette.accent])
            Text('还没有划线或读书笔记').fontSize(Type.headline).fontColor(Palette.textPrimary)
            Text('阅读时打开书签与笔记面板，即可收藏当前段落并写下想法')
              .fontSize(Type.label).fontColor(Palette.textSecondary).textAlign(TextAlign.Center)
          }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center).padding(Spacing.xl)
        } else {
          List({ space: Spacing.md }) {
            ForEach(this.filteredNotes(), (item: ReadingNote) => {
              ListItem() {
                Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
                  Column().width(4).backgroundColor(item.color)
                  Column({ space: Spacing.xs }) {
                    Row({ space: Spacing.sm }) {
                      Text(item.bookTitle).fontSize(Type.body).fontWeight(FontWeight.Medium)
                        .fontColor(Palette.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Text(noteTypeLabel(item.type)).fontSize(Type.caption).fontColor(Palette.accent)
                    }.width('100%')
                    Text(item.chapter).fontSize(Type.caption).fontColor(Palette.textSecondary).maxLines(1)
                    if (item.excerpt) {
                      Text(item.excerpt).fontSize(Type.label).fontColor(Palette.textPrimary).maxLines(3)
                        .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                    }
                    if (item.note) {
                      Text(item.note).fontSize(Type.label).fontColor(Palette.textSecondary).maxLines(4)
                        .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                    }
                    Row({ space: Spacing.md }) {
                      Text(ReadingNoteCatalog.formatDate(item.updatedAt))
                        .fontSize(Type.caption).fontColor(Palette.textTertiary).layoutWeight(1)
                      Button('编辑').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.caption)
                        .onClick(() => this.openEdit(item))
                      Button('删除').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.caption).fontColor(Palette.warning)
                        .onClick(() => { void this.remove(item); })
                    }.width('100%')
                  }.flexGrow(1).flexShrink(1).alignItems(HorizontalAlign.Start).padding(Spacing.md)
                }
                .width('100%').backgroundColor(Palette.surface).borderRadius(Radius.card)
                .border({ width: 0.5, color: Palette.cardBorder }).clip(true)
                .onClick(() => { void this.openBook(item); })
              }
            }, (item: ReadingNote) => `${item.id}:${item.updatedAt}:${item.type}:${item.color}`)
          }
          .layoutWeight(1).width('100%').padding({ left: this.contentInset, right: this.contentInset, bottom: ResponsiveLayout.safeBottomVp + Spacing.lg })
          .scrollBar(BarState.Off)
        }
      }.width('100%').height('100%')
        .bindSheet($$this.showEditor, this.editorSheet(), NativeUI.sheetOptions('编辑笔记', Palette.bg, () => {
          this.showEditor = false;
          this.editing = undefined;
        }))
    }
  }
}
