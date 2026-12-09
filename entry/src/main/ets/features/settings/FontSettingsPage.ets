import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { FontCatalog, FontDomain, FontOption } from '../../core/fonts/FontCatalog';
import { FontStore } from '../../core/fonts/FontStore';
import { AppearanceStore } from '../../core/theme/AppearanceStore';
import { Palette, Radius, Size, Spacing, ThemeSize, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct FontSettingsPage {
  @Param contentInset: number = Spacing.lg;
  @Param domain: FontDomain = FontDomain.App;
  @Local fonts: FontStore = FontStore.shared;
  @Local appearance: AppearanceStore = AppearanceStore.shared;
  @Local picking: boolean = false;

  private selectedId(): string { return this.domain === FontDomain.App ? this.fonts.appFontId : this.fonts.readerFontId; }
  private async select(id: string): Promise<void> {
    try { await this.fonts.select(id, this.domain); }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '字体切换失败'); }
  }
  private async importFont(): Promise<void> {
    if (this.picking || this.fonts.busyId) { return; }
    this.picking = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const documentPicker = new picker.DocumentViewPicker(context);
      const uris = await documentPicker.select({ maxSelectNumber: 1, fileSuffixFilters: ['字体文件|.ttf,.otf'] });
      if (uris.length > 0) { await this.fonts.importFile(uris[0], this.domain); }
    } catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '字体导入失败，请重试'); }
    finally { this.picking = false; }
  }
  private async removeFont(option: FontOption): Promise<void> {
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: `删除 ${option.label}？`,
        message: '使用此字体的界面或正文将恢复系统字体。',
        confirmText: '删除',
        cancelText: '取消',
        destructive: true
      });
      if (confirmed) { await this.fonts.removeCustom(option.id); }
    } catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '字体删除失败'); }
  }
  private status(option: FontOption): string {
    if (this.fonts.busyId === option.id) { return `下载中 ${this.fonts.progress}%`; }
    if (this.selectedId() === option.id) { return '已选中'; }
    if (this.fonts.available(option.id)) { return option.url ? '已下载' : ''; }
    const bytes = option.bytes + (option.id === 'newsreader' && !this.fonts.available('source_han_serif') ? FontCatalog.serif.bytes : 0);
    return `下载并使用 · ${(bytes / 1024 / 1024).toFixed(1)} MB`;
  }
  private previewFamily(option: FontOption): string {
    if (!this.fonts.available(option.id)) { return FontCatalog.systemFamily; }
    if (option.id === 'newsreader') { return `${option.family},${FontCatalog.serif.family},${FontCatalog.systemFamily}`; }
    return `${option.family},${FontCatalog.systemFamily}`;
  }

  private async saved(work: Promise<void>): Promise<void> {
    try { await work; }
    catch (error) { AppFeedback.show(this.getUIContext(), (error as Error).message || '字体设置保存失败'); }
  }
  private epubOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: '跟随阅读字体' }];
    for (const option of this.fonts.options(FontDomain.Reader)) {
      options.push({ value: option.label });
    }
    return options;
  }
  private epubSelected(): number {
    const index = this.fonts.options(FontDomain.Reader)
      .findIndex((option: FontOption) => option.family === this.appearance.epubFontFamily);
    return index < 0 ? 0 : index + 1;
  }
  private epubLabel(): string {
    const option = this.fonts.options(FontDomain.Reader)
      .find((item: FontOption) => item.family === this.appearance.epubFontFamily);
    return option ? option.label : '跟随阅读字体';
  }
  private setEpubFont(index: number): void {
    const options = this.fonts.options(FontDomain.Reader);
    const family = index > 0 && index <= options.length ? options[index - 1].family : '';
    this.saved(this.appearance.setEpubFontFamily(family));
  }

  @Builder
  fontRow(option: FontOption) {
    Row({ space: Spacing.md }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: Spacing.md }) {
          Text('阅 Aa').fontSize(Type.body).fontFamily(this.previewFamily(option)).fontColor(Palette.textPrimary)
            .width(Size.avatar).height(Size.avatar).textAlign(TextAlign.Center)
          Column({ space: Spacing.xs }) {
            Text(option.label).fontSize(Type.body).fontColor(Palette.textPrimary).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.status(option)) {
              Text(this.status(option)).fontSize(Type.caption)
                .fontColor(this.selectedId() === option.id ? Palette.accent : Palette.textSecondary)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.selectedId() === option.id) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.accent])
          }
        }.width('100%').padding({ left: Spacing.md, right: Spacing.md, top: Spacing.sm, bottom: Spacing.sm })
      }.layoutWeight(1).backgroundColor(Palette.transparent).borderRadius(Radius.cover)
        .enabled(this.fonts.busyId.length === 0 && !this.picking).id(`fontOption-${option.id}`)
        .accessibilityText(this.status(option) ? `${option.label}，${this.status(option)}` : option.label)
        .onClick(() => this.select(option.id))
      if (option.custom) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.trash')).fontSize(Size.smallIcon).fontColor([Palette.textSecondary])
        }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Palette.transparent)
          .enabled(this.fonts.busyId.length === 0 && !this.picking).accessibilityText(`删除 ${option.label}`)
          .onClick(() => this.removeFont(option))
      }
    }.width('100%')
  }

  @Builder
  sectionTitle(title: string) {
    Text(title).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      .padding({ top: Spacing.xl, bottom: Spacing.md })
  }

  build() {
    AppPage({
      title: this.domain === FontDomain.App ? '应用字体' : '阅读字体',
      scrollable: false,
      contentInsetOverride: this.contentInset,
      bottomPadding: Spacing.lg
    }) {
      Column({ space: Spacing.md }) {
        Row({ space: Spacing.md }) {
          Text(this.fonts.option(this.selectedId()).label).fontSize(Type.body).fontColor(Palette.textPrimary)
            .maxLines(1).layoutWeight(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Button(this.picking || this.fonts.busyId === 'import' ? '正在导入…' : '导入字体').fontSize(Type.label)
            .enabled(!this.picking && this.fonts.busyId.length === 0).onClick(() => this.importFont())
        }.width('100%')
        Text('把好书留在身边，慢慢读。\nRead slowly. 0123456789')
          .fontSize(Type.headline).fontFamily(this.fonts.familyFor(this.selectedId())).fontColor(Palette.textPrimary)
          .lineHeight(Type.headline + Spacing.sm).width('100%').padding(Spacing.lg)
          .backgroundColor(Palette.surface).borderRadius(Radius.card)
          .border({ width: 0.5, color: Palette.cardBorder })
        if (this.fonts.busyId.length > 0) {
          Progress({ value: this.fonts.progress, total: 100, type: ProgressType.Linear }).width('100%')
        }
        if (this.fonts.error) {
          Text(this.fonts.error).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }
        List() {
          ListItemGroup({ header: this.sectionTitle('可选字体') }) {
            ForEach(this.fonts.options(this.domain).filter((option: FontOption) => !option.custom), (option: FontOption) => {
              ListItem() { this.fontRow(option) }
            }, (option: FontOption) => option.id)
          }
          if (this.fonts.options(this.domain).some((option: FontOption) => option.custom)) {
            ListItemGroup({ header: this.sectionTitle('导入的字体') }) {
              ForEach(this.fonts.options(this.domain).filter((option: FontOption) => option.custom), (option: FontOption) => {
                ListItem() { this.fontRow(option) }
              }, (option: FontOption) => option.id)
            }
          }
          if (this.domain === FontDomain.Reader) {
            ListItemGroup({ header: this.sectionTitle('EPUB 专用字体') }) {
              ListItem() {
                Row({ space: Spacing.md }) {
                  Column({ space: Spacing.xs }) {
                    Text('EPUB 正文').fontSize(Type.body).fontColor(Palette.textPrimary)
                    Text('仅对 EPUB 书籍生效')
                      .fontSize(Type.caption).fontColor(Palette.textSecondary)
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Select(this.epubOptions()).selected(this.epubSelected()).value(this.epubLabel())
                    .width(ThemeSize.modeSelect)
                    .arrowModifier(new SymbolGlyphModifier($r('sys.symbol.chevron_down'))
                      .fontColor([Palette.textSecondary]))
                    .accessibilityText('EPUB 专用字体')
                    .onSelect((index: number) => this.setEpubFont(index))
                }.width('100%').padding({ top: Spacing.sm, bottom: Spacing.lg })
              }
            }
          }
          ListItem() {
            Text('支持 TTF / OTF，单文件不超过 32 MB。下载后可离线使用。')
              .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%').padding({ top: Spacing.lg, bottom: Spacing.lg })
          }
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      }.width('100%').height('100%')
    }
  }
}
