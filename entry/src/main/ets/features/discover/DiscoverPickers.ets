import { SourceSummary, SourceExploreKind } from '../../core/sources/SourceModels';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { AppEnv } from '../../app/AppEnv';
import { sourceDate, sourceGroupsLabel } from './SourceFormat';

@ComponentV2
export struct SourcePickerSheet {
  @Param sources: SourceSummary[] = [];
  @Param selectedKey: string = '';
  @Event onSelect: (key: string) => void = () => {};
  @Event onManage: () => void = () => {};

  private subtitle(source: SourceSummary): string {
    const parts: string[] = [sourceGroupsLabel(source)];
    if (source.updatedAt > 0) { parts.push(sourceDate(source.updatedAt)); }
    const brief = source.description.replace(/\s+/g, ' ').trim();
    if (brief) { parts.push(brief); }
    return parts.join(' · ');
  }

  @Builder
  sourceRow(source: SourceSummary) {
    Row({ space: Spacing.md }) {
      Column({ space: 2 }) {
        Text(source.name).fontSize(Type.body)
          .fontWeight(source.key === this.selectedKey ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(source.key === this.selectedKey ? Palette.accent : Palette.textPrimary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        Text(this.subtitle(source)).fontSize(Type.caption).fontColor(Palette.textSecondary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (source.key === this.selectedKey) {
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.accent])
      }
    }.width('100%').constraintSize({ minHeight: 56 })
      .padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: Spacing.md })
      .backgroundColor(Palette.surface)
      .accessibilityText(`${source.name}${source.key === this.selectedKey ? '，当前选中' : ''}`)
      .onClick(() => this.onSelect(source.key))
  }

  build() {
    Column({ space: Spacing.md }) {
      if (this.sources.length === 0) {
        EmptyStateCard({
          icon: $r('sys.symbol.compass'), title: '还没有支持发现的书源',
          message: '去书源管理导入或启用支持发现的书源。',
          primaryLabel: '添加书源', onPrimary: () => this.onManage()
        })
      } else {
        List() {
          ForEach(this.sources, (source: SourceSummary) => {
            ListItem() { this.sourceRow(source) }
          }, (source: SourceSummary) => source.key)
        }.width('100%').constraintSize({ maxHeight: 380 }).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).backgroundColor(Palette.surface).borderRadius(Radius.card).clip(true)
          .divider({ strokeWidth: 0.5, color: Palette.hairline, startMargin: Spacing.lg, endMargin: Spacing.lg })
        Button('管理书源').buttonStyle(ButtonStyleMode.NORMAL).width('100%').height(Size.minimumTouch)
          .onClick(() => this.onManage())
      }
    }.width('100%')
      .padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.xs, bottom: AppEnv.safeBottomVp + Spacing.lg })
  }
}

@ComponentV2
export struct CategoryPickerSheet {
  @Param kinds: SourceExploreKind[] = [];
  @Param groupIds: string[] = [];
  @Param selected: SourceExploreKind | undefined = undefined;
  @Param sourceName: string = '';
  @Event onSelect: (kind: SourceExploreKind) => void = () => {};
  @Local query: string = '';

  private filtered(): SourceExploreKind[] {
    const query = this.query.trim();
    if (!query) { return this.kinds; }
    return this.kinds.filter((kind: SourceExploreKind) => kind.title.includes(query) || kind.group.includes(query));
  }
  private groupKinds(id: string): SourceExploreKind[] {
    return this.filtered().filter((kind: SourceExploreKind) => kind.groupId === id);
  }
  private groupTitle(id: string): string {
    return this.kinds.find((kind: SourceExploreKind) => kind.groupId === id)?.group || this.sourceName || '分类';
  }

  @Builder
  kindChip(kind: SourceExploreKind) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Spacing.xs }) {
        Text(kind.title).fontSize(Type.label)
          .fontColor(kind === this.selected ? Palette.accent : Palette.textPrimary)
          .fontWeight(kind === this.selected ? FontWeight.Medium : FontWeight.Regular)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        if (kind === this.selected) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(Size.smallIcon).fontColor([Palette.accent])
        }
      }.width('100%')
    }.width('100%').height(56).padding({ left: Spacing.md, right: Spacing.md })
      .borderRadius(Radius.cover)
      .backgroundColor(kind === this.selected ? Palette.accentSoft : Palette.surface)
      .accessibilityText(`${kind.title}${kind === this.selected ? '，已选中' : ''}`)
      .onClick(() => this.onSelect(kind))
  }

  build() {
    Column({ space: Spacing.md }) {
      Search({ value: this.query, placeholder: '搜索分类或分组' }).maxLength(200)
        .height(Size.search).textFont({ size: Type.label }).placeholderFont({ size: Type.label })
        .fontColor(Palette.textPrimary).placeholderColor(Palette.textSecondary)
        .backgroundColor(Palette.surface).borderRadius(Radius.pill)
        .margin({ left: Spacing.lg, right: Spacing.lg })
        .onChange((value: string) => { this.query = value; })
      if (this.filtered().length === 0) {
        Text('没有匹配的分类').fontSize(Type.label).fontColor(Palette.textSecondary)
          .width('100%').layoutWeight(1).textAlign(TextAlign.Center)
      } else {
        List({ space: Spacing.lg }) {
          ForEach(this.groupIds, (id: string) => {
            if (this.groupKinds(id).length > 0) {
              ListItem() {
                Column({ space: Spacing.md }) {
                  Row({ space: Spacing.sm }) {
                    Text(this.groupTitle(id)).fontSize(Type.body).fontWeight(FontWeight.Medium)
                      .fontColor(Palette.textPrimary).layoutWeight(1)
                    Text(`${this.groupKinds(id).length}`).fontSize(Type.caption).fontColor(Palette.textTertiary)
                  }.width('100%')
                  Grid() {
                    ForEach(this.groupKinds(id), (kind: SourceExploreKind) => {
                      GridItem() { this.kindChip(kind) }
                    }, (kind: SourceExploreKind) => `${kind.title}|${kind.url}`)
                  }.width('100%').height(Math.ceil(this.groupKinds(id).length / 3) * 64 - Spacing.sm)
                    .columnsTemplate('1fr 1fr 1fr').columnsGap(Spacing.sm).rowsGap(Spacing.sm)
                    .scrollBar(BarState.Off)
                }.width('100%')
              }
            }
          }, (id: string) => id)
          ListItem() { Column().width('100%').height(AppEnv.safeBottomVp + Spacing.lg) }
        }.width('100%').layoutWeight(1).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
          .padding({ left: Spacing.lg, right: Spacing.lg })
      }
    }.width('100%').height('100%').padding({ top: Spacing.sm })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}
