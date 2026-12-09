import { common } from '@kit.AbilityKit';
import { pdfService, pdfViewManager, PdfView } from '@kit.PDFKit';
import { AppEnv } from '../../app/AppEnv';
import { BookItem } from '../../core/library/BookItem';
import { LibraryStore } from '../../core/library/LibraryStore';
import {
  DEFAULT_NOTE_COLOR,
  NOTE_COLOR_PRESETS,
  NoteColorOption
} from '../../core/reading/ReadingNoteModels';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { NativeUI } from '../../core/theme/NativeUI';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';

@ComponentV2
export struct PdfReaderPage {
  @Param bookId: string = '';
  @Local library: LibraryStore = LibraryStore.shared;
  @Local reading: ReadingStore = ReadingStore.shared;
  @Local noteStore: ReadingNoteStore = ReadingNoteStore.shared;
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local book: BookItem | undefined = undefined;
  @Local loading: boolean = true;
  @Local error: string = '';
  @Local currentPage: number = 0;
  @Local totalPages: number = 0;
  @Local doublePage: boolean = false;
  @Local fitWidth: boolean = true;
  @Local chromeVisible: boolean = true;
  @Local showNoteSheet: boolean = false;
  @Local noteDraft: string = '';
  @Local noteColor: string = DEFAULT_NOTE_COLOR;
  @Local noteSaving: boolean = false;
  private controller: pdfViewManager.PdfController = new pdfViewManager.PdfController();
  private readingOwner: string = `pdf-reader-${Date.now()}-${Math.random()}`;
  private loaded: boolean = false;
  private opened: boolean = false;

  aboutToAppear(): void {
    this.book = this.library.find(this.bookId);
    if (!this.book) {
      this.error = '找不到这本书，请返回重试';
      this.loading = false;
    } else if (!this.library.bookFilePath(this.book.id)) {
      this.error = 'PDF 文件已丢失，请重新导入';
      this.loading = false;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context && !this.noteStore.ready) {
      void this.noteStore.initialize(context);
    }
  }

  aboutToDisappear(): void {
    this.saveCurrentPage();
    this.reading.setBook(this.bookId, false, this.readingOwner);
    void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), false);
    if (this.loaded) {
      try {
        this.controller.releaseDocument();
      } catch (_) {
        // Ignore release errors when the native view is already torn down.
      }
      this.loaded = false;
    }
  }

  private async openDocument(): Promise<void> {
    if (this.opened || this.error) { return; }
    this.opened = true;
    this.loading = true;
    const item = this.library.find(this.bookId);
    this.book = item;
    if (!item) {
      this.error = '找不到这本书，请返回重试';
      this.loading = false;
      return;
    }
    const filePath = this.library.bookFilePath(item.id);
    if (!filePath) {
      this.error = 'PDF 文件已丢失，请重新导入';
      this.loading = false;
      return;
    }
    try {
      const refreshed = this.library.find(this.bookId) ?? item;
      this.book = refreshed;
      const initialPage = Math.max(0, refreshed.readOffset);
      this.controller.registerPageCountChangedListener((count: number) => {
        if (count > 0) {
          this.totalPages = count;
          this.saveCurrentPage();
        }
      });
      this.controller.registerPageChangedListener((pageIndex: number) => {
        if (pageIndex !== this.currentPage) {
          this.reading.recordPageTurn(this.bookId, 1);
          this.currentPage = Math.max(0, pageIndex);
          this.saveCurrentPage();
        }
      });
      const result = await this.controller.loadDocument(filePath, undefined, initialPage);
      if (result !== pdfService.ParseResult.PARSE_SUCCESS) {
        this.error = '打不开这份 PDF，可能已加密或文件已损坏';
        this.loading = false;
        return;
      }
      this.loaded = true;
      this.totalPages = Math.max(1, this.controller.getPageCount());
      this.currentPage = Math.min(initialPage, this.totalPages - 1);
      this.loading = false;
      this.reading.setBook(this.bookId, true, this.readingOwner);
      if (this.appearance.keepScreenOn) {
        void NativeUI.setKeepScreenOn(this.getUIContext().getHostContext(), true);
      }
      this.saveCurrentPage();
    } catch (err) {
      this.error = (err as Error).message || '无法打开这份 PDF，请稍后重试';
      this.loading = false;
    }
  }

  private saveCurrentPage(): void {
    if (!this.bookId || this.totalPages <= 0) { return; }
    const finished = this.currentPage >= this.totalPages - 1;
    void this.library.savePdfProgress(this.bookId, this.currentPage, this.totalPages, finished);
  }

  private toggleLayout(): void {
    this.doublePage = !this.doublePage;
    try {
      this.controller.setPageLayout(this.doublePage ? pdfService.PageLayout.LAYOUT_DOUBLE : pdfService.PageLayout.LAYOUT_SINGLE);
    } catch (_) {
      // Some compact viewports keep single-page layout.
    }
  }

  private toggleFit(): void {
    this.fitWidth = !this.fitWidth;
    try {
      this.controller.setPageFit(this.fitWidth ? pdfService.PageFit.FIT_WIDTH : pdfService.PageFit.FIT_PAGE);
    } catch (_) {
      // Safe fallback when controller is not ready.
    }
  }

  private jumpToPage(page: number): void {
    if (this.totalPages <= 0) { return; }
    const target = Math.max(0, Math.min(this.totalPages - 1, Math.round(page)));
    if (target !== this.currentPage) {
      this.controller.goToPage(target);
      this.currentPage = target;
      this.saveCurrentPage();
    }
  }

  private async savePageNote(): Promise<void> {
    if (this.noteSaving || !this.book || !this.noteDraft.trim()) { return; }
    this.noteSaving = true;
    try {
      const chapter = `第 ${this.currentPage + 1} 页`;
      await this.noteStore.addNote(
        this.book.id,
        this.book.title,
        chapter,
        `第 ${this.currentPage + 1} / ${Math.max(1, this.totalPages)} 页`,
        this.noteDraft,
        'note',
        this.noteColor,
        this.currentPage
      );
      this.noteDraft = '';
      this.showNoteSheet = false;
      this.getUIContext().getPromptAction().showToast({ message: `已记录 ${chapter} 笔记` });
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: (error as Error).message || '保存失败，请重试' });
    } finally {
      this.noteSaving = false;
    }
  }

  @Builder
  noteSheet() {
    Column({ space: Spacing.lg }) {
      Row({ space: Spacing.sm }) {
        Text(`第 ${this.currentPage + 1} 页笔记`).fontSize(Type.body).fontWeight(FontWeight.Medium)
          .fontColor(Palette.textPrimary).layoutWeight(1)
        Button('查看全部笔记').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.caption)
          .onClick(() => {
            this.showNoteSheet = false;
            AppRouter.push(RouteName.notesCenter, this.bookId);
          })
      }.width('100%')
      Row({ space: Spacing.md }) {
        ForEach(NOTE_COLOR_PRESETS, (option: NoteColorOption) => {
          Button({ type: ButtonType.Circle }) {
            if (this.noteColor === option.hex) {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.systemBarDark])
            }
          }
          .width(30).height(30).backgroundColor(option.hex)
          .accessibilityText(option.label)
          .onClick(() => { this.noteColor = option.hex; })
        }, (option: NoteColorOption) => option.id)
      }.width('100%')
      TextArea({ text: this.noteDraft, placeholder: '记录这一页的要点或想法…' })
        .height(120).width('100%').backgroundColor(Palette.surface).borderRadius(Radius.cover)
        .onChange((val: string) => { this.noteDraft = val; })
      Button(this.noteSaving ? '保存中…' : '保存笔记').buttonStyle(ButtonStyleMode.EMPHASIZED)
        .width('100%').height(Size.minimumTouch)
        .enabled(!this.noteSaving && this.noteDraft.trim().length > 0)
        .onClick(() => { void this.savePageNote(); })
    }
    .width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.error) {
          Column({ space: Spacing.lg }) {
            SymbolGlyph($r('sys.symbol.doc_text')).fontSize(Size.avatar).fontColor([Palette.warning])
            Text(this.error).fontSize(Type.body).fontColor(Palette.textPrimary).textAlign(TextAlign.Center)
            Button('返回').buttonStyle(ButtonStyleMode.EMPHASIZED).height(Size.minimumTouch)
              .onClick(() => AppRouter.pop())
          }.width('100%').height('100%').justifyContent(FlexAlign.Center).padding(Spacing.xl)
        } else {
          PdfView({
            controller: this.controller,
            pageLayout: this.doublePage ? pdfService.PageLayout.LAYOUT_DOUBLE : pdfService.PageLayout.LAYOUT_SINGLE,
            isContinuous: true,
            showScroll: true,
            pageFit: this.fitWidth ? pdfService.PageFit.FIT_WIDTH : pdfService.PageFit.FIT_PAGE
          })
            .width('100%').height('100%')
            .onAppear(() => { void this.openDocument(); })
            .onClick(() => { this.chromeVisible = !this.chromeVisible; })
        }

        if (this.loading) {
          Column({ space: Spacing.md }) {
            LoadingProgress().width(Size.iconButton).height(Size.iconButton)
            Text('正在打开…').fontSize(Type.label).fontColor(Palette.textSecondary)
          }.width('100%').height('100%').justifyContent(FlexAlign.Center).backgroundColor(Palette.bg)
        }

        if (this.chromeVisible && !this.error) {
          Row({ space: Spacing.sm }) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(Size.icon).fontColor([Palette.textPrimary])
            }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Palette.surface)
              .accessibilityText('返回').onClick(() => AppRouter.pop())
            Column({ space: 2 }) {
              Text(this.book?.title ?? 'PDF 阅读').fontSize(Type.body).fontWeight(FontWeight.Medium)
                .fontColor(Palette.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.totalPages > 0) {
                Text(`第 ${this.currentPage + 1} / ${this.totalPages} 页`)
                  .fontSize(Type.caption).fontColor(Palette.textSecondary)
              }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Button(this.doublePage ? '单页' : '双页').buttonStyle(ButtonStyleMode.NORMAL).height(34)
              .onClick(() => this.toggleLayout())
            Button(this.fitWidth ? '整页' : '适配宽度').buttonStyle(ButtonStyleMode.NORMAL).height(34)
              .onClick(() => this.toggleFit())
            Button('记笔记').buttonStyle(ButtonStyleMode.NORMAL).height(34)
              .onClick(() => { this.showNoteSheet = true; })
          }
          .width('100%')
          .padding({ left: Spacing.md, right: Spacing.md, top: AppEnv.topAvoidVp + Spacing.sm, bottom: Spacing.sm })
          .backgroundColor(Palette.surface)
        }

        if (this.chromeVisible && !this.error && this.totalPages > 1) {
          Column({ space: Spacing.xs }) {
            Slider({ value: this.currentPage + 1, min: 1, max: this.totalPages, step: 1 })
              .selectedColor(Palette.accent)
              .width('100%')
              .onChange((value: number, mode: SliderChangeMode) => {
                if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                  this.jumpToPage(Math.round(value) - 1);
                }
              })
            Row({ space: Spacing.md }) {
              Button('上一页').buttonStyle(ButtonStyleMode.NORMAL).height(Size.search)
                .enabled(this.currentPage > 0)
                .onClick(() => this.jumpToPage(this.currentPage - 1))
              Text(`${this.currentPage + 1} / ${this.totalPages} · ${Math.round(((this.currentPage + 1) / Math.max(1, this.totalPages)) * 100)}%`)
                .fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1).textAlign(TextAlign.Center)
              Button('下一页').buttonStyle(ButtonStyleMode.NORMAL).height(Size.search)
                .enabled(this.currentPage < this.totalPages - 1)
                .onClick(() => this.jumpToPage(this.currentPage + 1))
            }.width('100%')
          }
          .width('100%').position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
          .padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.sm, bottom: AppEnv.safeBottomVp + Spacing.md })
          .backgroundColor(Palette.surface).borderRadius({ topLeft: Radius.card, topRight: Radius.card })
        }
      }.width('100%').height('100%').backgroundColor(Palette.bg)
    }
    .hideTitleBar(true).backgroundColor(Palette.bg)
    .bindSheet($$this.showNoteSheet, this.noteSheet(), NativeUI.compactSheetOptions('记笔记', Palette.bg, () => {
      this.showNoteSheet = false;
    }))
  }
}
