import { SourceExploreKind } from '../../core/sources/SourceModels';
import { Palette, Radius, Size, Spacing } from '../../core/theme/Tokens';

/**
 * Explore category bar: primary group text tabs with lightweight 32vp sub-category pills
 * when grouped, or a single scrollable tab row when ungrouped.
 */
@ComponentV2
export struct DiscoverKindBar {
  @Param contentInset: number = Spacing.lg;
  @Param hasGroups: boolean = false;
  @Param groupIds: string[] = [];
  @Param groupIndex: number = 0;
  @Param groupLabels: string[] = [];
  @Param kinds: SourceExploreKind[] = [];
  @Param selectedKindIndex: number = 0;
  @Event onSelectGroup: (index: number) => void = () => {};
  @Event onSelectKind: (kind: SourceExploreKind) => void = () => {};
  @Event onOpenAllKinds: () => void = () => {};

  build() {
    Column() {
      Row({ space: Spacing.sm }) {
        if (this.hasGroups) {
          Tabs({ index: Math.max(0, this.groupIndex) }) {
            ForEach(this.groupIds, (id: string, index: number) => {
              TabContent() {}.tabBar(this.groupLabels[index] ?? id)
            }, (id: string) => id)
          }.layoutWeight(1).height(Size.minimumTouch).barHeight(Size.minimumTouch)
            .barMode(BarMode.Scrollable).scrollable(false)
            .onChange((index: number) => this.onSelectGroup(index))
        } else {
          Tabs({ index: Math.max(0, this.selectedKindIndex) }) {
            ForEach(this.kinds, (kind: SourceExploreKind) => {
              TabContent() {}.tabBar(kind.title)
            }, (kind: SourceExploreKind) => `${kind.title}|${kind.url}`)
          }.layoutWeight(1).height(Size.minimumTouch).barHeight(Size.minimumTouch)
            .barMode(BarMode.Scrollable).scrollable(false)
            .onChange((index: number) => {
              if (index >= 0 && index < this.kinds.length) {
                this.onSelectKind(this.kinds[index]);
              }
            })
        }
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.square_grid_2x2')).fontSize(20).fontColor([Palette.textSecondary])
        }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Color.Transparent)
          .accessibilityText('全部分类').onClick(() => this.onOpenAllKinds())
      }.width('100%').height(Size.minimumTouch)
        .padding({ left: this.contentInset, right: Math.max(Spacing.sm, this.contentInset - Spacing.sm) })

      if (this.hasGroups) {
        Scroll() {
          Row({ space: Spacing.sm }) {
            ForEach(this.kinds, (kind: SourceExploreKind, index: number) => {
              Text(kind.title)
                .fontSize(12.5)
                .fontWeight(index === this.selectedKindIndex ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(index === this.selectedKindIndex ? Palette.accent : Palette.textSecondary)
                .backgroundColor(index === this.selectedKindIndex ? Palette.accentSoft : Palette.surface)
                .border({ width: 0.5, color: index === this.selectedKindIndex ? Palette.accent : Palette.cardBorder })
                .height(Size.chipHeight)
                .borderRadius(Radius.pill)
                .padding({ left: Spacing.md, right: Spacing.md })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .textAlign(TextAlign.Center)
                .onClick(() => this.onSelectKind(kind))
            }, (kind: SourceExploreKind) => `${kind.title}|${kind.url}`)
          }.padding({ left: this.contentInset, right: this.contentInset })
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          .align(Alignment.Start).padding({ top: Spacing.xs, bottom: Spacing.sm })
      }
    }.width('100%')
  }
}
