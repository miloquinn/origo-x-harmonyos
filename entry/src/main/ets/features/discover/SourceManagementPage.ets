import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { AppEnv } from '../../app/AppEnv';
import { LocalFiles } from '../../core/files/LocalFiles';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { SourceSummary } from '../../core/sources/SourceModels';
import { NativeUI } from '../../core/theme/NativeUI';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { AppPage } from '../../core/widgets/page/AppPage';
import { SourceDetailSheet } from './SourceDetailSheet';
import { SourceImportSheet } from './SourceImportSheet';
import { SourceManagementRow } from './SourceManagementRow';
import { SourceManagementViewModel } from './SourceManagementViewModel';
import { SourceSummarySource } from './SourceSummarySource';

const emptySummary: SourceSummary = new SourceSummary('', 'legado', '', '', [], 0, 0, false, '', [], 0, false, 0, 0);

@ComponentV2
export struct SourceManagementPage {
  @Param contentInset: number = Spacing.lg;
  @Param initialKey: string = '';
  @Local vm: SourceManagementViewModel = new SourceManagementViewModel();
  @Local showImport: boolean = false;
  @Local showDetail: boolean = false;
  @Local showSearch: boolean = false;
  @Local showFilters: boolean = false;
  private rows: SourceSummarySource = new SourceSummarySource();

  aboutToAppear(): void {
    this.vm.refresh(); this.rows.replace(this.vm.visible);
    const initial = this.initialKey ? this.vm.store.sources.find((source: SourceSummary) =>
      source.key === this.initialKey) : undefined;
    if (initial) { this.open(initial); }
  }
  aboutToDisappear(): void { this.vm.dispose(); }
  @Monitor('vm.visible')
  visibleChanged(): void { this.rows.replace(this.vm.visible); }

  private options(labels: string[]): SelectOption[] {
    const options: SelectOption[] = [];
    for (const label of labels) { options.push({ value: label }); }
    return options;
  }
  private async importAddress(address: string): Promise<void> {
    this.getUIContext().getFocusController().clearFocus();
    await this.vm.importAddress(address);
  }
  private async importFile(): Promise<void> {
    if (this.vm.busy) { return; }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const uris = await new picker.DocumentViewPicker(context).select({
        fileSuffixFilters: ['书源文件|.json'], maxSelectNumber: 1
      });
      if (uris.length === 0) { return; }
      const raw = LocalFiles.decode(await LocalFiles.read(uris[0], 64 * 1024 * 1024));
      await this.vm.importText(raw);
    } catch (error) { this.vm.error = (error as Error).message || '书源文件未能导入'; }
  }
  private enable(source: SourceSummary, enabled: boolean): void { this.vm.setEnabled(source, enabled); }
  private open(source: SourceSummary): void { this.vm.openDetail(source); this.showDetail = true; }
  private detailKey(): string { return this.vm.detail?.key ?? ''; }
  private detailName(): string { return this.vm.detail?.name ?? ''; }
  private canMove(offset: number): boolean {
    const key = this.detailKey();
    const index = key ? this.vm.store.sources.findIndex((source: SourceSummary) => source.key === key) : -1;
    const target = index + offset;
    return index >= 0 && target >= 0 && target < this.vm.store.sources.length;
  }
  private async move(offset: number): Promise<void> {
    const key = this.detailKey();
    if (key) { await this.vm.move(key, offset); }
  }
  private login(): void {
    const source = this.vm.detailSource;
    if (!source) { return; }
    this.showDetail = false;
    AppRouter.push(RouteName.sourceLogin, source);
  }
  private async confirmRemove(keys: string[], title: string): Promise<void> {
    if (this.vm.busy || keys.length === 0) { return; }
    const detail = this.showDetail;
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title,
        message: '移除后不影响已保存到书库的书籍。',
        confirmText: '移除',
        cancelText: '取消',
        destructive: true
      });
      if (!confirmed) { return; }
      this.showDetail = false;
      if (detail) { await this.vm.removeDetail(keys[0]); } else { await this.vm.removeSelected(); }
    } catch (_) { this.vm.error = '书源未能移除，请重试'; }
  }
  private toggleSelection(): void {
    this.vm.toggleSelectionMode();
    this.rows.replace(this.vm.visible);
  }
  private toggleSelected(key: string): void {
    this.vm.toggleSelected(key);
    const index = this.vm.visible.findIndex((source: SourceSummary) => source.key === key);
    if (index >= 0) { this.rows.notify(index); }
  }
  private selectAll(): void {
    this.vm.selectAllVisible();
    this.rows.replace(this.vm.visible);
  }
  private allSelected(): boolean {
    return this.vm.visible.length > 0 &&
      this.vm.visible.every((source: SourceSummary) => this.vm.isSelected(source.key));
  }
  private async bulkEnable(enabled: boolean): Promise<void> {
    await this.vm.enableSelected(enabled);
    this.rows.replace(this.vm.visible);
  }

  private navMenus(): Array<NavigationMenuItem> {
    const menus: Array<NavigationMenuItem> = [
      { value: '导入书源', symbolIcon: new SymbolGlyphModifier($r('sys.symbol.plus')),
        action: () => { this.showImport = true; } }
    ];
    if (this.vm.store.sources.length > 0) {
      menus.push(
        { value: '搜索书源', symbolIcon: new SymbolGlyphModifier($r('sys.symbol.magnifyingglass')),
          action: () => {
            if (this.showSearch) { this.vm.setQuery(''); }
            this.showSearch = !this.showSearch;
          } },
        { value: '筛选', symbolIcon: new SymbolGlyphModifier($r('sys.symbol.slider_horizontal_2')),
          action: () => { this.showFilters = !this.showFilters; } },
        { value: this.vm.selectionMode ? '完成' : '批量管理',
          symbolIcon: new SymbolGlyphModifier($r('sys.symbol.list_bullet')),
          action: () => this.toggleSelection() }
      );
    }
    return menus;
  }

  private hasActiveFilter(): boolean {
    return this.vm.statusIndex > 0 || this.vm.groupIndex > 0;
  }

  private summaryText(): string {
    const total = this.vm.store.sources.length;
    const shown = this.vm.visible.length;
    return shown === total
      ? `${total} 个书源 · ${this.vm.enabledCount} 个已启用`
      : `显示 ${shown} / ${total} 个 · ${this.vm.enabledCount} 个已启用`;
  }

  @Builder
  searchBar() {
    Row({ space: Spacing.sm }) {
      Search({ value: this.vm.query, placeholder: '搜索名称、分组或简介' }).maxLength(200)
        .height(Size.search).layoutWeight(1)
        .textFont({ size: Type.label }).placeholderFont({ size: Type.label })
        .fontColor(Palette.textPrimary).placeholderColor(Palette.textSecondary)
        .backgroundColor(Palette.surface).borderRadius(Radius.pill)
        .border({ width: 0.5, color: Palette.cardBorder })
        .onChange((value: string) => this.vm.setQuery(value))
      Button('取消').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
        .onClick(() => { this.vm.setQuery(''); this.showSearch = false; })
    }.width('100%')
  }

  @Builder
  filters() {
    Row({ space: Spacing.sm }) {
      Select(this.options(this.vm.statusLabels())).selected(this.vm.statusIndex)
        .value(this.vm.statusLabels()[this.vm.statusIndex]).layoutWeight(1).height(Size.search)
        .font({ size: Type.label }).fontColor(Palette.textPrimary)
        .backgroundColor(Palette.surface).borderRadius(Radius.pill)
        .onSelect((index: number) => this.vm.setStatus(index))
      Select(this.options(this.vm.groupLabels())).selected(this.vm.groupIndex)
        .value(this.vm.groupLabels()[this.vm.groupIndex]).layoutWeight(1).height(Size.search)
        .font({ size: Type.label }).fontColor(Palette.textPrimary)
        .backgroundColor(Palette.surface).borderRadius(Radius.pill)
        .onSelect((index: number) => this.vm.setGroup(index))
    }.width('100%')
  }
  @Builder
  selectionBar() {
    Column({ space: Spacing.sm }) {
      Row({ space: Spacing.sm }) {
        Text(`已选 ${this.vm.selectedCount} 个`).fontSize(Type.label).fontColor(Palette.textPrimary).layoutWeight(1)
        Button(this.allSelected() ? '取消全选' : '全选').buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor(Palette.textSecondary).onClick(() => this.selectAll())
        Button('完成').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
          .onClick(() => this.toggleSelection())
      }.width('100%')
      Row({ space: Spacing.md }) {
        Button('启用').buttonStyle(ButtonStyleMode.EMPHASIZED).layoutWeight(1).height(Size.minimumTouch)
          .enabled(!this.vm.busy && this.vm.selectedCount > 0).onClick(() => this.bulkEnable(true))
        Button('停用').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
          .enabled(!this.vm.busy && this.vm.selectedCount > 0).onClick(() => this.bulkEnable(false))
        Button('移除', { role: ButtonRole.ERROR }).buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
          .enabled(!this.vm.busy && this.vm.selectedCount > 0)
          .onClick(() => this.confirmRemove(this.vm.selectedKeys, `移除所选的 ${this.vm.selectedCount} 个书源？`))
      }.width('100%')
    }.width('100%').padding(Spacing.md).backgroundColor(Palette.surface).borderRadius(Radius.card)
  }
  @Builder
  messages() {
    if (this.vm.error) {
      Text(this.vm.error).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
    }
    if (this.vm.notice) {
      Text(this.vm.notice).fontSize(Type.label).fontColor(Palette.textPrimary).width('100%')
    }
    if (this.vm.warning) {
      Text(this.vm.warning).fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
    }
    if (this.vm.busy && !this.showImport) {
      Row({ space: Spacing.md }) {
        Text(this.vm.progressTotal > 0 ? `正在导入 ${this.vm.progress} / ${this.vm.progressTotal}` : '正在读取书源…')
          .fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1)
        Button('取消').height(Size.minimumTouch).backgroundColor(Palette.surfaceAlt)
          .fontColor(Palette.textSecondary).onClick(() => this.vm.cancelImport())
      }.width('100%')
    }
  }
  @Builder
  empty() {
    EmptyStateCard({
      icon: $r('sys.symbol.compass'),
      title: this.vm.store.sources.length === 0 ? '还没有书源' : '没有匹配的书源',
      message: this.vm.store.sources.length === 0 ? '支持通过网址或本地 JSON 文件导入书源。' : '试试调整搜索词或筛选条件。',
      primaryLabel: this.vm.store.sources.length === 0 ? '导入书源' : '清除筛选',
      onPrimary: () => {
        if (this.vm.store.sources.length === 0) { this.showImport = true; }
        else { this.vm.setQuery(''); this.vm.setStatus(0); this.vm.setGroup(0); this.showSearch = false; this.showFilters = false; }
      }
    }).margin({ top: Spacing.lg })
  }
  @Builder
  importSheet() {
    SourceImportSheet({ busy: this.vm.busy, progress: this.vm.progress, progressTotal: this.vm.progressTotal,
      error: this.vm.error, notice: this.vm.notice, warning: this.vm.warning, issues: this.vm.issues,
      onImportAddress: (address: string) => this.importAddress(address), onImportFile: () => this.importFile(),
      onCancel: () => this.vm.cancelImport() })
  }
  @Builder
  detailSheet() {
    SourceDetailSheet({ summary: this.vm.detail ?? emptySummary, source: this.vm.detailSource,
      loading: this.vm.detailLoading, error: this.vm.detailError, busy: this.vm.busy,
      canMoveUp: this.canMove(-1), canMoveDown: this.canMove(1),
      onLogin: () => this.login(), onMove: (offset: number) => this.move(offset),
      onRemove: () => this.confirmRemove([this.detailKey()], `移除「${this.detailName()}」？`) })
  }

  build() {
    AppPage({
      title: '书源管理',
      scrollable: false,
      edgeToEdgeContent: true,
      contentInsetOverride: this.contentInset,
      menus: this.navMenus(),
      onBackPress: () => {
        if (this.vm.selectionMode) { this.toggleSelection(); return true; }
        if (this.showSearch) { this.vm.setQuery(''); this.showSearch = false; return true; }
        return this.vm.busy;
      }
    }) {
      Column() {
        Column({ space: Spacing.md }) {
          if (this.showSearch || this.vm.query) { this.searchBar() }
          if (this.vm.selectionMode) {
            this.selectionBar()
          } else if (this.vm.store.sources.length > 0 && (this.showFilters || this.hasActiveFilter())) {
            this.filters()
          }
          this.messages()
          if (this.vm.visible.length === 0) {
            Scroll() {
              this.empty()
            }.width('100%').layoutWeight(1).align(Alignment.TopStart).scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
          } else {
            SectionHeader({
              title: this.summaryText(),
              actionLabel: this.hasActiveFilter() ? '重置筛选' : '',
              onAction: () => { this.vm.setStatus(0); this.vm.setGroup(0); this.showFilters = false; }
            })
            List() {
              ListItemGroup() {
                LazyForEach(this.rows, (source: SourceSummary) => {
                  ListItem() {
                    SourceManagementRow({ source: source, health: this.vm.healthOf(source.key),
                      selecting: this.vm.selectionMode,
                      selected: this.vm.isSelected(source.key),
                      onOpen: () => this.open(source), onToggleSelected: () => this.toggleSelected(source.key),
                      onEnabled: (enabled: boolean) => this.enable(source, enabled) })
                  }
                }, (source: SourceSummary) => `${source.key}|${source.enabled}|${source.lastLoginAt}|${source.updatedAt}`)
              }.divider({ strokeWidth: 0.5, color: Palette.hairline, startMargin: Spacing.lg, endMargin: Spacing.lg })
                .borderRadius(Radius.card).backgroundColor(Palette.surface)
                .border({ width: 0.5, color: Palette.cardBorder }).clip(true)
            }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
              .contentEndOffset(ResponsiveLayout.safeBottomVp + Spacing.lg)
          }
        }.width('100%').height('100%')
          .padding({
            left: this.contentInset,
            right: this.contentInset,
            top: Size.navigationCompact + Spacing.sm,
            bottom: this.vm.visible.length === 0 ? ResponsiveLayout.safeBottomVp + Spacing.md : 0
          })
          .bindSheet($$this.showImport, this.importSheet(), NativeUI.sheetOptions('导入书源'))
      }.width('100%').height('100%')
        .bindSheet($$this.showDetail, this.detailSheet(),
          NativeUI.sheetOptions('书源详情', undefined, () => this.vm.closeDetail()))
    }
  }
}
