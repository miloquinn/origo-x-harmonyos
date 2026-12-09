import { common } from '@kit.AbilityKit';
import { AppEnv } from '../../app/AppEnv';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { BookItem } from '../../core/library/BookItem';
import { LibraryStore } from '../../core/library/LibraryStore';
import { AuthorizedFolder, FolderScanService, ScanReport } from '../../core/library/FolderScanService';
import { ShelfGroup, ShelfGroupStore } from '../../core/library/ShelfGroupStore';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { ShelfViewModel } from './ShelfViewModel';

@ComponentV2
struct GroupRow {
  @Param @Require group: ShelfGroup = new ShelfGroup('', '', 0, 0);
  @Param picking: boolean = false;
  @Param count: number = 0;
  @Param editing: boolean = false;
  @Param draft: string = '';
  @Param busy: boolean = false;
  @Event onPick: (id: string) => void = () => {};
  @Event onDraft: (name: string) => void = () => {};
  @Event onRename: (name: string) => void = () => {};
  @Event onStartRename: () => void = () => {};
  @Event onCancelRename: () => void = () => {};
  @Event onRemove: () => void = () => {};

  build() {
    Row({ space: Spacing.sm }) {
      SymbolGlyph($r('sys.symbol.folder')).fontSize(Size.icon).fontColor([Palette.accent])
      if (this.editing) {
        TextInput({ text: this.draft, placeholder: '分组名称' }).maxLength(ShelfGroupStore.maxNameLength).layoutWeight(1)
          .backgroundColor(Palette.surface).onChange((value: string) => this.onDraft(value))
        Button('保存').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
          .height(Size.iconButton).enabled(!this.busy && this.draft.trim().length > 0)
          .onClick(() => this.onRename(this.draft))
        Button('取消').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.textSecondary)
          .height(Size.iconButton).onClick(() => this.onCancelRename())
      } else {
        Column({ space: Spacing.xs }) {
          Text(this.group.name).fontSize(Type.body).fontColor(Palette.textPrimary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.count} 本`).fontSize(Type.caption).fontColor(Palette.textSecondary)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (!this.picking) {
          Button('重命名').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
            .height(Size.iconButton).enabled(!this.busy).onClick(() => this.onStartRename())
          Button('删除').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.warning)
            .height(Size.iconButton).enabled(!this.busy).onClick(() => this.onRemove())
        }
      }
    }.width('100%').height(Size.minimumTouch).padding({ left: Spacing.md, right: Spacing.sm })
      .backgroundColor(Palette.surface).borderRadius(Radius.card)
      .onClick(() => { if (this.picking && !this.editing) { this.onPick(this.group.id); } })
      .accessibilityGroup(true)
      .accessibilityText(this.picking ? `将所选书籍移入${this.group.name}` : `${this.group.name}，${this.count} 本`)
  }
}

/** Shelf groups: create, rename and delete them, or pick one for the books being organized. */
@ComponentV2
export struct FolderSheet {
  @Param @Require vm: ShelfViewModel = new ShelfViewModel();
  /** When set, tapping a group moves the selection into it instead of only listing groups. */
  @Param picking: boolean = false;
  @Event onDone: () => void = () => {};
  @Local groups: ShelfGroupStore = ShelfGroupStore.shared;
  @Local library: LibraryStore = LibraryStore.shared;
  @Local name: string = '';
  @Local editingId: string = '';
  @Local editingName: string = '';
  @Local busy: boolean = false;

  private toast(message: string): void {
    AppFeedback.show(this.getUIContext(), message);
  }

  private count(group: ShelfGroup): number {
    return this.library.books.filter((book: BookItem) => book.folderId === group.id).length;
  }

  private async perform(action: () => Promise<void>): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { await action(); }
    catch (error) { this.toast((error as Error).message || '操作失败，请重试'); }
    finally { this.busy = false; }
  }

  /** A group made while picking receives the selection, as the Flutter shelf's "new folder" does. */
  private async create(): Promise<void> {
    await this.perform(async () => {
      const group: ShelfGroup = await this.groups.create(this.name);
      this.name = '';
      if (this.picking) { await this.vm.moveSelectedToFolder(group.id); this.onDone(); }
    });
  }

  private pick(folderId: string): void {
    this.perform(async () => { await this.vm.moveSelectedToFolder(folderId); this.onDone(); });
  }

  private rename(groupId: string, name: string): void {
    this.perform(async () => {
      await this.groups.rename(groupId, name);
      this.editingId = '';
    });
  }

  private async remove(group: ShelfGroup): Promise<void> {
    const confirmed = await AppConfirm.ask(this.getUIContext(), {
      title: '删除分组',
      message: `删除「${group.name}」后，其中的 ${this.count(group)} 本书仍会保留。`,
      confirmText: '删除',
      cancelText: '取消',
      destructive: true
    });
    if (!confirmed) { return; }
    await this.perform(async () => {
      await this.groups.remove(group.id);
      await this.vm.releaseFolder(group.id);
      this.editingId = '';
    });
  }

  build() {
    Column({ space: Spacing.md }) {
      if (this.picking) {
        this.plainRow('移出分组', '', () => this.pick(''))
        Text(`选择分组移入这 ${this.vm.selectedCount} 本书，或直接新建分组。`)
          .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
      }
      Row({ space: Spacing.sm }) {
        TextInput({ text: this.name, placeholder: '输入分组名称' }).maxLength(ShelfGroupStore.maxNameLength)
          .layoutWeight(1).backgroundColor(Palette.surface).onChange((value: string) => { this.name = value; })
        Button('新建分组').buttonStyle(ButtonStyleMode.NORMAL).height(Size.minimumTouch).fontSize(Type.label)
          .enabled(this.groups.ready && !this.busy && this.name.trim().length > 0)
          .onClick(() => { this.create().catch((): void => {}); })
      }.width('100%')
      if (this.groups.error) {
        Text(this.groups.error).fontSize(Type.caption).fontColor(Palette.warning).width('100%')
      }
      ForEach(this.groups.groups, (group: ShelfGroup) => {
        GroupRow({
          group: group,
          picking: this.picking,
          count: this.count(group),
          editing: this.editingId === group.id,
          draft: this.editingId === group.id ? this.editingName : group.name,
          busy: this.busy,
          onPick: (id: string) => this.pick(id),
          onDraft: (value: string) => { this.editingName = value; },
          onRename: (value: string) => this.rename(group.id, value),
          onStartRename: () => { this.editingName = group.name; this.editingId = group.id; },
          onCancelRename: () => { this.editingId = ''; },
          onRemove: () => { this.remove(group).catch((): void => {}); }
        })
      }, (group: ShelfGroup) => group.id)
      if (!this.picking && this.groups.groups.length === 0 && !this.groups.error) {
        Text('还没有分组，新建后可在整理模式中将书籍归类。')
          .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
      }
    }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.sm, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }

  @Builder
  plainRow(title: string, hint: string, run: () => void) {
    Row({ space: Spacing.sm }) {
      SymbolGlyph($r('sys.symbol.xmark')).fontSize(Size.icon).fontColor([Palette.textSecondary])
      Column({ space: Spacing.xs }) {
        Text(title).fontSize(Type.body).fontColor(Palette.textPrimary)
        if (hint) {
          Text(hint).fontSize(Type.caption).fontColor(Palette.textSecondary)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }.width('100%').height(Size.minimumTouch).padding({ left: Spacing.md, right: Spacing.sm })
      .backgroundColor(Palette.surface).borderRadius(Radius.card).onClick(run)
      .accessibilityGroup(true).accessibilityText(title)
  }
}

@ComponentV2
struct FolderRow {
  @Param @Require folder: AuthorizedFolder = new AuthorizedFolder('', '', 0);
  @Param lost: boolean = false;
  @Param scanning: boolean = false;
  @Event onScan: () => void = () => {};
  @Event onForget: () => void = () => {};

  build() {
    Row({ space: Spacing.sm }) {
      SymbolGlyph($r('sys.symbol.folder')).fontSize(Size.icon)
        .fontColor([this.lost ? Palette.warning : Palette.accent])
      Column({ space: Spacing.xs }) {
        Text(this.folder.name).fontSize(Type.body).fontColor(Palette.textPrimary).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.lost ? '访问已失效，请重新选择' : '点击即可扫描新书').fontSize(Type.caption)
          .fontColor(this.lost ? Palette.warning : Palette.textSecondary)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Button('扫描').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
        .height(Size.iconButton).enabled(!this.scanning).onClick(() => this.onScan())
      Button('移除').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.textSecondary)
        .height(Size.iconButton).enabled(!this.scanning).onClick(() => this.onForget())
    }.width('100%').height(Size.minimumTouch).padding({ left: Spacing.md, right: Spacing.sm })
      .backgroundColor(Palette.surface).borderRadius(Radius.card)
      .onClick(() => { if (!this.scanning) { this.onScan(); } })
      .accessibilityGroup(true).accessibilityText(`${this.folder.name}，点按扫描`)
  }
}

/** Authorized folders for shelf import: add one and scan it, scan it again, or fall back to picking files. */
@ComponentV2
export struct FolderScanSheet {
  @Event onDone: () => void = () => {};
  /** The batch file picker, offered whenever a folder cannot be authorized or read. */
  @Event onImportFiles: () => void = () => {};
  @Local scan: FolderScanService = FolderScanService.shared;
  @Local library: LibraryStore = LibraryStore.shared;
  @Local report: string = '';

  private toast(message: string): void {
    AppFeedback.show(this.getUIContext(), message);
  }

  private async authorize(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const folder: AuthorizedFolder | undefined = await this.scan.authorize(context);
      if (folder) { await this.run(folder); }
    } catch (error) { this.toast((error as Error).message || '文件夹授权失败，请重试'); }
  }

  private async forget(folder: AuthorizedFolder): Promise<void> {
    try { await this.scan.forget(folder.uri); }
    catch (error) { this.toast((error as Error).message || '移除失败，请重试'); }
  }

  private async run(folder: AuthorizedFolder): Promise<void> {
    const outcome: ScanReport = await this.scan.scan(folder, this.library);
    const summary: string = outcome.message || outcome.summary();
    this.report = `${folder.name}：${summary}`;
    if (this.scan.isLost(folder.uri)) { this.toast(summary); }
  }

  build() {
    Column({ space: Spacing.md }) {
      Text('选择文件夹后，可扫描其中的 TXT、EPUB 和 PDF 书籍，重复文件会自动跳过。')
        .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
      Button(this.scan.scanning ? '正在扫描…' : '选择文件夹并扫描').buttonStyle(ButtonStyleMode.EMPHASIZED)
        .width('100%').height(Size.minimumTouch).enabled(this.scan.ready && !this.scan.scanning && this.library.ready)
        .onClick(() => { this.authorize().catch((): void => {}); })
      if (this.scan.error) {
        Text(this.scan.error).fontSize(Type.caption).fontColor(Palette.warning).width('100%')
      }
      if (this.scan.scanning) {
        Column({ space: Spacing.xs }) {
          Progress({ value: this.scan.total > 0 ? this.scan.done / this.scan.total * 100 : 0, total: 100, type: ProgressType.Linear })
            .color(Palette.accent).backgroundColor(Palette.surfaceAlt).width('100%')
          Row({ space: Spacing.sm }) {
            Text(this.scan.total > 0 ? `正在导入 ${Math.min(this.scan.done + 1, this.scan.total)} / ${this.scan.total}` : '正在读取文件夹…')
              .fontSize(Type.caption).fontColor(Palette.textSecondary).layoutWeight(1)
            Button('停止').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
              .height(Size.iconButton).onClick(() => this.scan.requestStop())
          }.width('100%')
        }.width('100%')
      }
      if (this.report) {
        Text(this.report).fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
      }
      ForEach(this.scan.folders, (folder: AuthorizedFolder) => {
        FolderRow({
          folder: folder,
          lost: this.scan.isLost(folder.uri),
          scanning: this.scan.scanning,
          onScan: () => { this.run(folder).catch((): void => {}); },
          onForget: () => { this.forget(folder).catch((): void => {}); }
        })
      }, (folder: AuthorizedFolder) => folder.uri)
      Divider().color(Palette.hairline)
      Button('手动选择书籍文件导入').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
        .height(Size.minimumTouch).enabled(!this.scan.scanning && this.library.ready).onClick(() => this.onImportFiles())
    }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.sm, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }
}
