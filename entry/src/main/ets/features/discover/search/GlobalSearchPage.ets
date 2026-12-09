import { BookItem } from '../../../core/library/BookItem';
import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { SourceSelection } from '../../../core/sources/SourceModels';
import { AppearanceStore } from '../../../core/theme/AppearanceStore';
import { GlassPanelStyle } from '../../../core/theme/GlassModifiers';
import { ResponsiveLayout } from '../../../core/theme/ResponsiveLayout';
import { Palette, Radius, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { BookCover } from '../../../core/widgets/book/BookCover';
import { EmptyStateCard } from '../../../core/widgets/EmptyStateCard';
import { GlassPill } from '../../../core/widgets/glass/GlassPill';
import { SectionHeader } from '../../../core/widgets/list/SectionHeader';
import { SegmentedControl, SegmentedOption } from '../../../core/widgets/list/SegmentedControl';
import { SettingsGroup } from '../../../core/widgets/list/SettingsGroup';
import { AppPage } from '../../../core/widgets/page/AppPage';
import { DiscoverBookRow } from '../DiscoverBookRow';
import { GlobalSearchViewModel } from './GlobalSearchViewModel';

const SEARCH_SCOPES: SegmentedOption[] = [
  { value: 'all', label: '全部' },
  { value: 'shelf', label: '书架' },
  { value: 'sources', label: '书源' }
];

@ComponentV2
export struct GlobalSearchPage {
  @Param contentInset: number = Spacing.lg;
  @Local private vm: GlobalSearchViewModel = new GlobalSearchViewModel();
  @Local private appearance: AppearanceStore = AppearanceStore.shared;

  aboutToDisappear(): void {
    this.vm.dispose();
  }

  private visibleShelf(): BookItem[] {
    if (this.vm.scope === 'sources') { return []; }
    return this.vm.shelfResults();
  }

  private visibleSources(): SourceSelection[] {
    if (this.vm.scope === 'shelf') { return []; }
    return this.vm.sourceResults();
  }

  private canFallbackFuzzy(): boolean {
    if (!this.vm.exactMode || !this.vm.query.trim()) { return false; }
    if (this.visibleShelf().length > 0 || this.visibleSources().length > 0) { return false; }
    return this.vm.fuzzyShelfCount() > 0 || this.vm.fuzzySourceCount() > 0;
  }

  @Builder
  private shelfBookRow(book: BookItem, showDivider: boolean) {
    Column() {
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Row({ space: Spacing.md }) {
          BookCover({ book: book, compact: true }).width(40)
          Column({ space: 3 }) {
            Text(book.title)
              .fontSize(15.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(book.author || '未知作者')
              .fontSize(12.5)
              .fontColor(Palette.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text(book.progress > 0 ? `${Math.round(book.progress * 100)}%` : '书架')
            .fontSize(Type.caption)
            .fontColor(Palette.textTertiary)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(Size.chevron)
            .fontColor([Palette.textTertiary])
        }
        .width('100%')
        .padding({ left: Spacing.lg, right: Spacing.lg, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .backgroundColor(Palette.surface)
      .onClick(() => AppRouter.push(RouteName.reader, book.id))

      if (showDivider) {
        Divider().color(Palette.hairline).margin({ left: Spacing.lg, right: Spacing.lg })
      }
    }
    .width('100%')
  }

  build() {
    AppPage({
      title: '全局搜索',
      maxWidth: ResponsiveLayout.discoverMax,
      scrollable: false,
      contentInsetOverride: this.contentInset
    }) {
      Column({ space: Spacing.md }) {
        Search({ value: this.vm.query, placeholder: '输入书名或作者' })
          .height(Size.search)
          .maxLength(200)
          .textFont({ size: Type.label })
          .placeholderFont({ size: Type.label })
          .fontColor(Palette.textPrimary)
          .placeholderColor(Palette.textSecondary)
          .backgroundColor(Palette.surface)
          .borderRadius(Radius.pill)
          .border({ width: 0.5, color: Palette.cardBorder, radius: Radius.pill })
          .searchButton('搜索')
          .id('globalSearchInput')
          .onChange((value: string) => this.vm.updateQuery(value))
          .onSubmit(() => { void this.vm.startSearch(); })

        Row({ space: Spacing.sm }) {
          GlassPill({
            label: '精准',
            selected: this.vm.exactMode,
            pillId: 'globalSearchExactPill',
            onActivate: () => { this.vm.exactMode = !this.vm.exactMode; }
          })
          Column() {
            SegmentedControl({
              options: SEARCH_SCOPES,
              selected: this.vm.scope,
              controlId: 'globalSearchScope',
              onSelect: (value: string) => { this.vm.scope = value; }
            })
          }.layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.vm.searching) {
          Row({ space: Spacing.md }) {
            Column({ space: 4 }) {
              Text(`正在搜索书源 ${this.vm.completedSources}/${this.vm.totalSources}`)
                .fontSize(Type.caption)
                .fontColor(Palette.textSecondary)
              Progress({
                value: this.vm.completedSources,
                total: Math.max(1, this.vm.totalSources),
                type: ProgressType.Linear
              })
                .color(Palette.accent)
                .backgroundColor(Palette.segmentTrack)
                .width('100%')
            }.layoutWeight(1)

            Button('停止')
              .buttonStyle(ButtonStyleMode.NORMAL)
              .controlSize(ControlSize.SMALL)
              .borderRadius(Radius.pill)
              .id('globalSearchStopButton')
              .onClick(() => this.vm.stopSearch())
          }
          .width('100%')
          .padding({ left: Spacing.lg, right: Spacing.md, top: Spacing.sm, bottom: Spacing.sm })
          .borderRadius(Radius.pill)
          .attributeModifier(new GlassPanelStyle({
            liquidGlassEnabled: this.appearance.liquidGlassEnabled,
            style: this.appearance.glassStyle,
            opacity: this.appearance.glassOpacity
          }))
        }

        if (this.canFallbackFuzzy()) {
          GlassPill({
            label: '精准匹配无结果，点按切换模糊搜索',
            selected: true,
            pillId: 'globalSearchFuzzyFallback',
            onActivate: () => { this.vm.exactMode = false; }
          })
        }

        List({ space: Spacing.md }) {
          if (!this.vm.query.trim() && !this.vm.searched) {
            if (this.vm.recentBooks().length > 0) {
              ListItem() {
                Column({ space: Spacing.sm }) {
                  SectionHeader({ title: '最近在读' })
                  SettingsGroup() {
                    ForEach(this.vm.recentBooks(), (book: BookItem, index: number) => {
                      this.shelfBookRow(book, index < this.vm.recentBooks().length - 1)
                    }, (book: BookItem) => book.id)
                  }
                }.width('100%')
              }
            }
            ListItem() {
              EmptyStateCard({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '搜索书架与书源',
                message: this.vm.searchableSources.length > 0
                  ? `输入关键词即刻筛选书架；点按「搜索」可并发检索 ${this.vm.searchableSources.length} 个书源。`
                  : '输入关键词可即刻筛选书架书籍；添加书源后支持全网搜书。',
                primaryLabel: this.vm.searchableSources.length === 0 ? '管理书源' : '',
                onPrimary: () => AppRouter.push(RouteName.sources)
              })
            }
          } else {
            if (this.visibleShelf().length > 0) {
              ListItem() {
                Column({ space: Spacing.sm }) {
                  SectionHeader({ title: '书架匹配', detail: `${this.visibleShelf().length} 本` })
                  SettingsGroup() {
                    ForEach(this.visibleShelf(), (book: BookItem, index: number) => {
                      this.shelfBookRow(book, index < this.visibleShelf().length - 1)
                    }, (book: BookItem) => book.id)
                  }
                }.width('100%')
              }
            }

            if (this.visibleSources().length > 0) {
              ListItem() {
                SectionHeader({ title: '书源结果', detail: `${this.visibleSources().length} 本` })
              }
              ForEach(this.visibleSources(), (selection: SourceSelection) => {
                ListItem() {
                  DiscoverBookRow({
                    selection: selection,
                    onActivate: () => AppRouter.push(RouteName.sourceDetail, selection)
                  })
                }
              }, (selection: SourceSelection) => selection.key)
            }

            if (this.vm.scope !== 'shelf' && !this.vm.searched && this.vm.searchableSources.length > 0) {
              ListItem() {
                Button(`搜书源「${this.vm.query.trim()}」`)
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .width('100%')
                  .height(Size.minimumTouch)
                  .borderRadius(Radius.pill)
                  .id('globalSearchTriggerSources')
                  .onClick(() => { void this.vm.startSearch(); })
              }
            }

            if (!this.vm.searching && this.vm.searched &&
              this.visibleShelf().length === 0 && this.visibleSources().length === 0) {
              ListItem() {
                EmptyStateCard({
                  icon: $r('sys.symbol.magnifyingglass'),
                  title: '没有找到相关书籍',
                  message: this.vm.errors.length > 0 ? this.vm.errors[0] : '换个关键词试试，或检查书源配置。'
                })
              }
            }
          }
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .layoutWeight(1)
    }
  }
}
