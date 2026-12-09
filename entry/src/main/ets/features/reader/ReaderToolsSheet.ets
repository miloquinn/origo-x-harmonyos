import { common } from '@kit.AbilityKit';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ReadingBookmark } from '../../core/library/ReadingBookmark';
import { TextMatch } from '../../core/library/TextSearch';
import {
  DEFAULT_NOTE_COLOR,
  NOTE_COLOR_PRESETS,
  NoteColorOption,
  noteTypeLabel,
  ReadingNote,
  ReadingNoteType
} from '../../core/reading/ReadingNoteModels';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { ReaderPalette, ReaderThemes } from '../../core/theme/ReaderThemes';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { ReaderViewModel } from './ReaderViewModel';
import { ReaderToolsViewModel } from './ReaderToolsViewModel';

@ComponentV2
export struct ReaderToolsSheet {
  @Param vm: ReaderViewModel = new ReaderViewModel();
  @Param palette: ReaderPalette = ReaderThemes.day;
  @Param initialTab: number = 0;
  @Local selectedTab: number = 0;
  @Local library: LibraryStore = LibraryStore.shared;
  @Local noteStore: ReadingNoteStore = ReadingNoteStore.shared;
  @Local search: ReaderToolsViewModel = new ReaderToolsViewModel();
  @Local draftNote: string = '';
  @Local draftType: ReadingNoteType = 'highlight';
  @Local draftColor: string = DEFAULT_NOTE_COLOR;
  @Local noteSaving: boolean = false;
  @Event onSeek: (offset: number) => void = () => {};

  aboutToAppear(): void {
    this.selectedTab = this.initialTab;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context && !this.noteStore.ready) {
      void this.noteStore.initialize(context);
    }
  }
  aboutToDisappear(): void { this.search.dispose(); }

  private tabStyle(title: string): SubTabBarStyle {
    return SubTabBarStyle.of(title).selectedMode(SelectedMode.INDICATOR)
      .indicator({ color: this.palette.accent, height: Spacing.xs })
      .padding({ left: Spacing.sm, right: Spacing.sm, top: 0, bottom: 0 })
      .labelStyle({ selectedColor: this.palette.accent, unselectedColor: this.palette.secondaryText,
        font: { size: Type.body } });
  }

  private async remove(key: string): Promise<void> {
    try { await this.library.removeBookmark(key); }
    catch (_) { this.getUIContext().getPromptAction().showToast({ message: '书签删除失败，请重试' }); }
  }

  private async addCurrentNote(): Promise<void> {
    if (this.noteSaving || !this.vm.document || !this.vm.book) { return; }
    this.noteSaving = true;
    try {
      const paragraph = this.vm.document.paragraphs[this.vm.paragraphIndex];
      const excerpt = paragraph && !paragraph.image ? paragraph.text.trim().slice(0, 240) : '';
      const chapter: string = this.vm.chapterTitle || '正文';
      await this.noteStore.addNote(
        this.vm.book.id,
        this.vm.book.title,
        chapter,
        excerpt,
        this.draftNote,
        this.draftType,
        this.draftColor,
        this.vm.readOffset
      );
      this.draftNote = '';
      this.getUIContext().getPromptAction().showToast({ message: '已保存到划线与笔记' });
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: (error as Error).message || '保存失败，请重试' });
    } finally {
      this.noteSaving = false;
    }
  }

  private async removeNote(id: string): Promise<void> {
    try { await this.noteStore.removeNote(id); }
    catch (_) { this.getUIContext().getPromptAction().showToast({ message: '笔记删除失败，请重试' }); }
  }

  @Builder
  notesPanel() {
    Column({ space: Spacing.md }) {
      Column({ space: Spacing.sm }) {
        Row({ space: Spacing.sm }) {
          Row({ space: Spacing.xs }) {
            ForEach(['highlight', 'underline', 'note'] as ReadingNoteType[], (kind: ReadingNoteType) => {
              Text(noteTypeLabel(kind))
                .fontSize(Type.caption)
                .fontWeight(this.draftType === kind ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.draftType === kind ? this.palette.onAccent : this.palette.secondaryText)
                .backgroundColor(this.draftType === kind ? this.palette.accent : Color.Transparent)
                .borderRadius(Radius.pill)
                .padding({ left: Spacing.sm + 2, right: Spacing.sm + 2, top: 5, bottom: 5 })
                .onClick(() => { this.draftType = kind; })
            }, (kind: ReadingNoteType) => kind)
          }
          .padding(2)
          .backgroundColor(this.palette.surface)
          .borderRadius(Radius.pill)

          Blank()

          Row({ space: 6 }) {
            ForEach(NOTE_COLOR_PRESETS, (option: NoteColorOption) => {
              Button({ type: ButtonType.Circle }) {
                if (this.draftColor === option.hex) {
                  SymbolGlyph($r('sys.symbol.checkmark')).fontSize(10).fontColor([Palette.systemBarDark])
                }
              }
              .width(22).height(22).backgroundColor(option.hex)
              .accessibilityText(option.label)
              .onClick(() => { this.draftColor = option.hex; })
            }, (option: NoteColorOption) => option.id)
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        Row({ space: Spacing.sm }) {
          TextInput({ text: this.draftNote, placeholder: '写点想法（可留空）' })
            .layoutWeight(1).height(40).backgroundColor(this.palette.surface)
            .fontColor(this.palette.text).borderRadius(Radius.pill)
            .onChange((val: string) => { this.draftNote = val; })
          Button('记录').buttonStyle(ButtonStyleMode.EMPHASIZED).height(40)
            .enabled(!this.noteSaving && this.vm.document !== undefined)
            .onClick(() => { void this.addCurrentNote(); })
        }.width('100%')
      }
      .width('100%')
      .padding(Spacing.md)
      .backgroundColor(this.palette.controlFill)
      .borderRadius(Radius.card)

      Row({ space: Spacing.sm }) {
        Text(`${this.noteStore.notesFor(this.vm.book?.id ?? '').length} 条笔记`)
          .fontSize(Type.label).fontColor(this.palette.secondaryText).layoutWeight(1)
        Button('笔记中心')
          .buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.palette.accent).fontSize(Type.caption)
          .onClick(() => AppRouter.push(RouteName.notesCenter, this.vm.book?.id ?? ''))
      }.width('100%')

      if (this.noteStore.notesFor(this.vm.book?.id ?? '').length === 0) {
        Column({ space: Spacing.md }) {
          SymbolGlyph($r('sys.symbol.doc_text')).fontSize(Size.avatar).fontColor([this.palette.accent])
          Text('把打动你的句子留下来').fontSize(Type.headline).fontColor(this.palette.text)
          Text('点击上方「记录」保存当前段落')
            .fontSize(Type.label).fontColor(this.palette.secondaryText).textAlign(TextAlign.Center)
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else {
        List({ space: Spacing.sm }) {
          ForEach(this.noteStore.notesFor(this.vm.book?.id ?? ''), (item: ReadingNote) => {
            ListItem() {
              Row({ space: Spacing.sm }) {
                Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
                  Column().width(4).backgroundColor(item.color)
                  Column({ space: Spacing.xs }) {
                    Text(`${noteTypeLabel(item.type)} · ${item.chapter}`).fontSize(Type.caption)
                      .fontColor(this.palette.accent).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (item.excerpt) {
                      Text(item.excerpt).fontSize(Type.label).fontColor(this.palette.text).maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    if (item.note) {
                      Text(item.note).fontSize(Type.label).fontColor(this.palette.secondaryText).maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }.flexGrow(1).flexShrink(1).alignItems(HorizontalAlign.Start)
                    .padding({ left: Spacing.md, right: Spacing.md, top: Spacing.sm, bottom: Spacing.sm })
                }
                .layoutWeight(1)
                .backgroundColor(this.palette.controlFill)
                .borderRadius(Radius.cover)
                .clip(true)
                .onClick(() => this.onSeek(item.offset))

                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.trash')).fontSize(Size.smallIcon).fontColor([this.palette.secondaryText])
                }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Color.Transparent)
                  .accessibilityText('删除笔记').onClick(() => { void this.removeNote(item.id); })
              }.width('100%').alignItems(VerticalAlign.Center)
            }
          }, (item: ReadingNote) => `${item.id}:${item.updatedAt}:${item.type}:${item.color}`)
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
      }
    }.width('100%').height('100%').padding({ top: Spacing.lg })
  }
  @Builder
  bookmarksPanel() {
    Column({ space: Spacing.md }) {
      Text(`${this.library.bookmarksFor(this.vm.book?.id ?? '').length} 个书签`).fontSize(Type.label)
        .fontColor(this.palette.secondaryText).width('100%')
      if (this.library.bookmarksFor(this.vm.book?.id ?? '').length === 0) {
        Column({ space: Spacing.lg }) {
          SymbolGlyph($r('sys.symbol.bookmark')).fontSize(Size.avatar).fontColor([this.palette.accent])
          Text('留住想再读的一页').fontSize(Type.headline).fontColor(this.palette.text)
          Text('点击阅读页右上角的书签按钮添加书签').fontSize(Type.label).fontColor(this.palette.secondaryText)
            .textAlign(TextAlign.Center)
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else {
        List({ space: Spacing.sm }) {
          ForEach(this.library.bookmarksFor(this.vm.book?.id ?? ''), (bookmark: ReadingBookmark) => {
            ListItem() {
              Row({ space: Spacing.md }) {
                Button({ type: ButtonType.Normal }) {
                  Column({ space: Spacing.sm }) {
                    Text(bookmark.chapter).fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(bookmark.excerpt).fontSize(Type.label).fontColor(this.palette.secondaryText).maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${Math.round(bookmark.offset / Math.max(1, this.vm.book?.characterCount ?? 1) * 100)}%`)
                      .fontSize(Type.caption).fontColor(this.palette.accent)
                  }.width('100%').alignItems(HorizontalAlign.Start).padding(Spacing.md)
                }.layoutWeight(1).backgroundColor(this.palette.controlFill).borderRadius(Radius.cover)
                  .onClick(() => this.onSeek(bookmark.offset))
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.trash')).fontSize(Size.smallIcon).fontColor([this.palette.secondaryText])
                }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(this.palette.controlFill)
                  .accessibilityText('删除书签').onClick(() => this.remove(bookmark.key))
              }.width('100%')
            }
          }, (bookmark: ReadingBookmark) => bookmark.key)
        }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      }
    }.width('100%').height('100%').padding({ top: Spacing.lg })
  }
  @Builder
  searchPanel() {
    Column({ space: Spacing.lg }) {
      Search({ value: this.search.query, placeholder: '搜索这本书的正文' }).maxLength(100).height(Size.search)
        .fontColor(this.palette.text).backgroundColor(this.palette.controlFill)
        .onChange((value: string) => this.search.search(this.vm.document, value))
      if (this.search.searching) {
        LoadingProgress().width(Size.iconButton).height(Size.iconButton)
      } else if (this.search.query.trim()) {
        Text(this.search.matches.length === 200 ? '仅显示前 200 处结果，可输入更具体的词' : `${this.search.matches.length} 处匹配`)
          .fontSize(Type.label).fontColor(this.palette.secondaryText).width('100%')
      }
      List({ space: Spacing.sm }) {
        ForEach(this.search.matches, (match: TextMatch) => {
          ListItem() {
            Button({ type: ButtonType.Normal }) {
              Column({ space: Spacing.sm }) {
                Text(match.chapter).fontSize(Type.caption).fontColor(this.palette.secondaryText).maxLines(1)
                Text() {
                  Span(match.before).fontColor(this.palette.text)
                  Span(match.match).fontColor(this.palette.accent).fontWeight(FontWeight.Bold)
                  Span(match.after).fontColor(this.palette.text)
                }.fontSize(Type.body).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              }.width('100%').alignItems(HorizontalAlign.Start).padding(Spacing.md)
            }.width('100%').backgroundColor(this.palette.controlFill).borderRadius(Radius.cover)
              .onClick(() => this.onSeek(match.offset))
          }
        }, (match: TextMatch) => `${match.offset}`)
      }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
    }.width('100%').height('100%').padding({ top: Spacing.lg })
  }
  build() {
    Column() {
      Tabs({ index: this.selectedTab }) {
        TabContent() { this.bookmarksPanel() }.tabBar(this.tabStyle('书签'))
        TabContent() { this.notesPanel() }.tabBar(this.tabStyle('笔记'))
        TabContent() { this.searchPanel() }.tabBar(this.tabStyle('正文搜索'))
      }.width('100%').height('100%').barMode(BarMode.Fixed).barHeight(Size.search).scrollable(false)
        .onChange((index: number) => { this.selectedTab = index; })
    }.width('100%').height('100%').padding({ left: Spacing.lg, right: Spacing.lg, bottom: Spacing.lg })
  }
}
