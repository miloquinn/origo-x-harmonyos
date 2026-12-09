import { AppEnv } from '../../app/AppEnv';
import { NativeHeaderStyle, NativeUI } from '../../core/theme/NativeUI';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { AppRouter, RouteName } from '../../core/router/AppRouter';
import { SourceSummary, SourceSelection, SourceExploreKind, SourceExploreControl, SourceExploreOption,
  SourceExploreRequest } from '../../core/sources/SourceModels';
import { DiscoverBookRow } from './DiscoverBookRow';
import { DiscoverKindBar } from './DiscoverKindBar';
import { DiscoverViewModel } from './DiscoverViewModel';
import { SourceOptionsSheet } from './SourceOptionsSheet';
import { CategoryPickerSheet, SourcePickerSheet } from './DiscoverPickers';
import { DiscoverToolButton } from './DiscoverToolButton';
import { sourceControlLabel } from './SourceFormat';

@ComponentV2
export struct DiscoverPage {
  @Param topInset: number = 0;
  @Param contentInset: number = Spacing.lg;
  @Param scroller: Scroller = new Scroller();
  @Local vm: DiscoverViewModel = new DiscoverViewModel();
  @Local showSourceSheet: boolean = false;
  @Local showKindSheet: boolean = false;
  @Local showOptionsSheet: boolean = false;
  private exploreScroller: Scroller = new Scroller();
  private headerStyle: NativeHeaderStyle = new NativeHeaderStyle();

  aboutToAppear(): void { this.vm.switchMode('explore'); }
  aboutToDisappear(): void { this.vm.dispose(); }
  @Monitor('vm.store.sources')
  sourcesChanged(): void {
    if (!this.vm.store.enabled.some((source: SourceSummary) => source.key === this.vm.sourceKey)) { this.vm.sourceKey = ''; }
    this.vm.reset();
    this.vm.syncExploreSources();
  }

  private switchMode(mode: string): void { this.vm.switchMode(mode); }
  private loginAvailable(): boolean { return this.vm.exploreSource !== undefined && this.vm.exploreSource.loginDeclared; }
  private openSourceSettings(): void { if (this.vm.exploreSource) { AppRouter.push(RouteName.sources, this.vm.exploreSource.key); } }
  private openLoginOrSettings(): void {
    const source = this.vm.exploreSource;
    if (!source) { return; }
    if (this.loginAvailable()) { AppRouter.push(RouteName.sourceLogin, source); } else { this.openSourceSettings(); }
  }
  private showSourceInfo(): void {
    const source = this.vm.exploreSource;
    if (!source) { return; }
    this.getUIContext().getPromptAction().showDialog({ title: source.name,
      message: source.description || '暂无书源简介',
      buttons: [{ text: '知道了', color: Palette.accent }] });
  }
  private async executeControl(control: SourceExploreControl, value: string, values: Record<string, string>): Promise<void> {
    const requests: SourceExploreRequest[] = await this.vm.runExploreControl(control, value, values);
    if (requests.some((request: SourceExploreRequest) => request.kind === 'search' || request.kind === 'open')) {
      this.showOptionsSheet = false;
    }
    if (requests.some((request: SourceExploreRequest) => request.kind === 'open' && request.mode.trim().toLowerCase() === 'login') && this.vm.exploreSource) {
      AppRouter.push(RouteName.sourceLogin, this.vm.exploreSource);
    }
  }
  private selectKind(index: number): void {
    if (index === this.vm.kindIndex) { return; }
    this.vm.selectKind(index);
    this.exploreScroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }
  private selectControls(): SourceExploreControl[] { return this.vm.controls.filter((c: SourceExploreControl) => c.type === 'select'); }
  private controlSummary(): string {
    const parts: string[] = [];
    for (const control of this.selectControls()) {
      const option = control.options.find((item: SourceExploreOption) => item.value === control.value);
      parts.push(`${sourceControlLabel(control.title)} · ${option ? option.label : (control.value || '未选择')}`);
    }
    return parts.join('　');
  }
  private options(): SelectOption[] {
    const options: SelectOption[] = [{ value: '全部书源' }];
    for (const source of this.vm.searchableSources) { options.push({ value: source.name }); }
    return options;
  }
  private needsSourceLogin(): boolean {
    return !this.vm.kindsError && this.loginAvailable() && /登录|token|认证|授权|非法请求/i.test(this.vm.hints);
  }
  private activeSourceName(): string {
    return this.vm.exploreSource?.name ??
      this.vm.exploreSources.find((s: SourceSummary) => s.key === this.vm.exploreSourceKey)?.name ?? '发现';
  }
  private headerHeight(): number {
    return Math.max(Size.navigationCompact, this.topInset);
  }

  /** Floating translucent header aligned with ShelfPage, StatsPage and MinePage. */
  @Builder
  toolbarRow() {
    Row({ space: Spacing.xs }) {
      if (this.vm.mode === 'search') {
        DiscoverToolButton({ icon: $r('sys.symbol.chevron_left'), label: '返回发现', active: true,
          onTap: () => this.switchMode('explore') })
        Search({ value: this.vm.query, placeholder: '搜索书名或作者' }).maxLength(200)
          .height(Size.search).layoutWeight(1)
          .textFont({ size: Type.label }).placeholderFont({ size: Type.label })
          .fontColor(Palette.textPrimary).placeholderColor(Palette.textSecondary)
          .backgroundColor(Palette.surface).borderRadius(Radius.pill)
          .border({ width: 0.5, color: Palette.cardBorder }).searchButton('搜索')
          .onChange((value: string) => this.vm.reset(value)).onSubmit(() => this.vm.search())
        DiscoverToolButton({ icon: $r('sys.symbol.gearshape'), label: '管理书源', active: true,
          onTap: () => AppRouter.push(RouteName.sources) })
      } else if (this.vm.store.enabled.length === 0) {
        Text('发现').fontSize(Type.pageTitle).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary).layoutWeight(1)
        DiscoverToolButton({ icon: $r('sys.symbol.gearshape'), label: '管理书源', active: true, onTap: () => AppRouter.push(RouteName.sources) })
      } else {
        Row({ space: Spacing.xs }) {
          Text(this.activeSourceName()).fontSize(Type.pageTitle).fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '86%' })
          if (this.vm.exploreSources.length > 0) {
            SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(16).fontColor([Palette.textSecondary])
          }
        }.layoutWeight(1).height(Size.iconButton).alignItems(VerticalAlign.Center)
          .accessibilityText('选择书源')
          .onClick(() => { if (this.vm.exploreSources.length > 0) { this.showSourceSheet = true; } })
        if (this.vm.exploreSource !== undefined && !this.vm.kindsLoading) {
          DiscoverToolButton({ icon: $r('sys.symbol.slider_horizontal_2'), label: '书源选项', active: true,
            onTap: () => { this.showOptionsSheet = true; } })
        }
        DiscoverToolButton({ icon: $r('sys.symbol.magnifyingglass'), label: '搜索',
          active: true, onTap: () => AppRouter.push(RouteName.globalSearch) })
        DiscoverToolButton({ icon: $r('sys.symbol.gearshape'), label: '管理书源', active: true,
          onTap: () => AppRouter.push(RouteName.sources) })
      }
    }.width('100%').height(this.headerHeight())
      .padding({ left: this.contentInset, right: Math.max(Spacing.sm, this.contentInset - Spacing.sm),
        top: Math.max(0, this.topInset - Size.navigationCompact) })
      .attributeModifier(this.headerStyle)
      .bindSheet($$this.showOptionsSheet, this.optionsSheet(),
        NativeUI.sheetOptions('书源选项', Palette.bg, () => { this.vm.controlError = ''; this.vm.controlNotice = ''; }))
  }

  @Builder
  resultItems() {
    ForEach(this.vm.errors, (message: string) => {
      Text(message).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
    }, (message: string) => message)
    if (this.vm.searched && this.vm.results.length > 0) {
      Text(`${this.vm.results.length} 本书籍`).fontSize(Type.caption).fontColor(Palette.textTertiary).padding({ left: Spacing.xs }).width('100%')
    }
    ForEach(this.vm.results, (selection: SourceSelection) => {
      DiscoverBookRow({ selection: selection, onActivate: () => AppRouter.push(RouteName.sourceDetail, selection) })
    }, (selection: SourceSelection) => selection.key)
    if (this.vm.loading) {
      Column({ space: Spacing.sm }) {
        LoadingProgress().width(Size.iconButton).height(Size.iconButton)
        Text(this.vm.mode === 'explore' ? '正在加载分类书籍…' : '正在搜索书源…').fontSize(Type.label).fontColor(Palette.textSecondary)
      }.width('100%').padding({ top: Spacing.xl })
    } else if (this.vm.searched && this.vm.results.length === 0 && this.vm.errors.length === 0) {
      Text(this.vm.mode === 'explore' ? '这个分类暂无书籍，换个分类或稍后再试' : '没有找到匹配书籍，试试其他关键词。')
        .fontSize(Type.label).fontColor(Palette.textSecondary).textAlign(TextAlign.Center).padding({ top: Spacing.xl }).width('100%')
    }
    if (!this.vm.loading && (this.vm.hasMore || this.vm.errors.length > 0)) {
      Button(this.vm.hasMore ? '加载更多' : (this.vm.mode === 'explore' ? '重新加载' : '重试失败的书源'))
        .buttonStyle(ButtonStyleMode.NORMAL).width('100%').height(Size.minimumTouch)
        .onClick(() => this.vm.loadMore())
    }
  }

  @Builder
  resultListBody(scroller: Scroller) {
    Scroll(scroller) {
      Column({ space: Spacing.md }) {
        if (this.vm.hints) {
          Text(this.vm.hints).fontSize(Type.caption).fontColor(Palette.textTertiary).width('100%')
        }
        this.resultItems()
      }.width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: this.contentInset, right: this.contentInset, top: Spacing.sm, bottom: AppEnv.safeBottomVp + Spacing.pageBottom })
    }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  searchBody() {
    Scroll(this.scroller) {
      Column({ space: Spacing.md }) {
        Select(this.options()).selected(this.vm.searchableSources.findIndex((source: SourceSummary) => source.key === this.vm.sourceKey) + 1)
          .value(this.vm.searchableSources.find((source: SourceSummary) => source.key === this.vm.sourceKey)?.name ?? '全部书源')
          .font({ size: 13 }).backgroundColor(Palette.surface).fontColor(Palette.textSecondary)
          .height(Size.chipHeight).borderRadius(Radius.pill).border({ width: 0.5, color: Palette.cardBorder })
          .onSelect((index: number) => { this.vm.sourceKey = this.vm.searchableSources[index - 1]?.key ?? ''; this.vm.reset(); })
        if (this.vm.searchableSources.length === 0) {
          this.emptyCard(this.vm.store.enabled.length === 0 ? '还没有可用的书源' : '没有可搜索的书源',
            this.vm.store.enabled.length === 0 ? '添加书源后，即可搜书、在线阅读或保存到书库。' : '已启用的书源暂不支持搜索，请去书源管理开启或添加其他书源。', '管理书源')
        } else if (!this.vm.searched) {
          EmptyStateCard({ icon: $r('sys.symbol.magnifyingglass'), title: '搜索书籍',
            message: `已启用 ${this.vm.searchableSources.length} 个书源，输入书名或作者即可搜索。` })
        }
        this.resultItems()
      }.width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: this.contentInset, right: this.contentInset, top: this.headerHeight() + Spacing.sm,
          bottom: AppEnv.safeBottomVp + Spacing.pageBottom })
    }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  emptyCard(title: string, message: string, action: string) {
    EmptyStateCard({
      icon: $r('sys.symbol.compass'), title: title, message: message, primaryLabel: action,
      onPrimary: () => AppRouter.push(RouteName.sources)
    })
  }

  @Builder
  optionsSheet() {
    SourceOptionsSheet({
      vm: this.vm,
      sourceName: this.vm.exploreSource?.name ?? '',
      hints: this.vm.hints,
      loginAvailable: this.loginAvailable(),
      onExecute: (control: SourceExploreControl, value: string, values: Record<string, string>) => {
        this.executeControl(control, value, values);
      },
      onRefresh: () => { this.showOptionsSheet = false; this.vm.refreshExplore(); },
      onLogin: () => { this.showOptionsSheet = false; this.openLoginOrSettings(); },
      onSettings: () => { this.showOptionsSheet = false; this.openSourceSettings(); },
      onSourceInfo: () => this.showSourceInfo()
    })
  }

  @Builder
  controlSummaryBar() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Spacing.sm }) {
        SymbolGlyph($r('sys.symbol.slider_horizontal_2')).fontSize(Size.chevron).fontColor([Palette.accent])
        Text(this.controlSummary()).fontSize(Type.caption).fontColor(Palette.textSecondary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1).textAlign(TextAlign.Start)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.chevron).fontColor([Palette.textTertiary])
      }.width('100%').padding({ left: Spacing.md, right: Spacing.md })
    }.width('100%').height(34).backgroundColor(Palette.surface)
      .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.pill }).borderRadius(Radius.pill)
      .margin({ top: Spacing.xs, bottom: Spacing.xs })
      .accessibilityText('书源选项').onClick(() => { this.showOptionsSheet = true; })
  }

  @Builder
  exploreBody() {
    Column() {
      if (this.selectControls().length > 0 && !this.vm.kindsError) {
        Column() { this.controlSummaryBar() }.width('100%').padding({ left: this.contentInset, right: this.contentInset })
      }
      if (this.vm.exploreSources.length === 0) {
        Scroll() {
          Column() {
            this.emptyCard('还没有支持发现的书源', '导入支持发现的书源后，即可按分类找书。', '添加书源')
          }.width('100%').constraintSize({ minHeight: '100%' }).justifyContent(FlexAlign.Center)
            .padding({ left: this.contentInset, right: this.contentInset, bottom: AppEnv.safeBottomVp + Spacing.pageBottom })
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      } else if (this.vm.kindsLoading) {
        Column({ space: Spacing.md }) {
          LoadingProgress().width(Size.icon).height(Size.icon).color(Palette.accent)
          Text('正在加载发现分类…').fontSize(Type.label).fontColor(Palette.textSecondary)
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.vm.kindsError || this.vm.kinds.length === 0) {
        Scroll() {
          Column() {
            EmptyStateCard({
              icon: this.vm.kindsError ? $r('sys.symbol.exclamationmark_circle') : (this.needsSourceLogin() ? $r('sys.symbol.key') : $r('sys.symbol.compass')),
              title: this.vm.kindsError ? '分类加载失败' : (this.needsSourceLogin() ? '该书源需要先登录' : '暂无发现分类'),
              message: this.vm.kindsError || this.vm.hints || '暂时没有获取到分类，可刷新或切换其他书源。',
              primaryLabel: this.needsSourceLogin() ? '书源登录' : '重新加载',
              secondaryLabel: this.needsSourceLogin() ? '重新加载' : (this.loginAvailable() ? '书源登录' : '管理书源'),
              onPrimary: () => { if (this.needsSourceLogin()) { this.openLoginOrSettings(); } else { this.vm.loadKinds(); } },
              onSecondary: () => {
                if (this.needsSourceLogin()) { this.vm.loadKinds(); }
                else if (this.loginAvailable()) { this.openLoginOrSettings(); }
                else { AppRouter.push(RouteName.sources); }
              }
            })
          }.width('100%').constraintSize({ minHeight: '100%' }).justifyContent(FlexAlign.Center)
            .padding({ left: this.contentInset, right: this.contentInset, bottom: AppEnv.safeBottomVp + Spacing.pageBottom })
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      } else {
        DiscoverKindBar({
          contentInset: this.contentInset,
          hasGroups: this.vm.hasKindGroups,
          groupIds: this.vm.kindGroupIds,
          groupIndex: this.vm.kindGroupIndex,
          groupLabels: this.vm.kindGroupIds.map((id: string) => this.vm.kindGroupTitle(id)),
          kinds: this.vm.visibleKinds,
          selectedKindIndex: this.vm.visibleKindIndex,
          onSelectGroup: (index: number) => {
            this.vm.selectKindGroup(index);
            this.exploreScroller.scrollTo({ xOffset: 0, yOffset: 0 });
          },
          onSelectKind: (kind: SourceExploreKind) => this.selectKind(this.vm.kinds.indexOf(kind)),
          onOpenAllKinds: () => { this.showKindSheet = true; }
        })
        Column() {
          this.resultListBody(this.exploreScroller)
        }.width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%').padding({ top: this.headerHeight() })
  }

  @Builder
  sourceSheet() {
    SourcePickerSheet({
      sources: this.vm.exploreSources,
      selectedKey: this.vm.exploreSourceKey,
      onSelect: (key: string) => {
        this.showSourceSheet = false;
        if (key !== this.vm.exploreSourceKey) { this.vm.selectExploreSource(key); }
      },
      onManage: () => { this.showSourceSheet = false; AppRouter.push(RouteName.sources); }
    })
  }

  @Builder
  kindSheet() {
    CategoryPickerSheet({
      kinds: this.vm.kinds,
      groupIds: this.vm.kindGroupIds,
      selected: this.vm.selectedKind,
      sourceName: this.vm.exploreSource?.name ?? '',
      onSelect: (kind: SourceExploreKind) => {
        this.showKindSheet = false;
        this.selectKind(this.vm.kinds.indexOf(kind));
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.vm.mode === 'search') { this.searchBody() } else { this.exploreBody() }
      }.width('100%').height('100%')
        .bindSheet($$this.showKindSheet, this.kindSheet(), NativeUI.sheetOptions('全部分类', Palette.bg))
      this.toolbarRow()
    }.width('100%').height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showSourceSheet, this.sourceSheet(),
        NativeUI.compactSheetOptions('选择书源', Palette.bg, () => this.vm.syncExploreSources()))
  }
}
