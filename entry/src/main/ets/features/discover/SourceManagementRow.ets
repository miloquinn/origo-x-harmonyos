import { SourceSummary } from '../../core/sources/SourceModels';
import { SourceHealthRecord } from '../../core/sources/SourceHealth';
import { Palette, Size, Spacing, Type } from '../../core/theme/Tokens';
import { sourceCompactTags, sourceDate, sourceGroupsLabel } from './SourceFormat';

@ComponentV2
export struct SourceManagementRow {
  @Param @Require source: SourceSummary = new SourceSummary('', 'legado', '', '', [], 0, 0, true, '', [], 0,
    false, 0, 0);
  /** Advisory observation; undefined means "never checked", which shows no label. */
  @Param health: SourceHealthRecord | undefined = undefined;
  @Param selecting: boolean = false;
  @Param selected: boolean = false;
  @Event onOpen: () => void = () => {};
  @Event onToggleSelected: () => void = () => {};
  @Event onEnabled: (enabled: boolean) => void = () => {};

  private subtitle(): string {
    const parts: string[] = [sourceGroupsLabel(this.source)];
    for (const tag of sourceCompactTags(this.source, this.health)) {
      if (tag && !parts.includes(tag)) {
        parts.push(tag);
      }
    }
    if (this.source.updatedAt > 0) { parts.push(`${sourceDate(this.source.updatedAt)} 更新`); }
    return parts.join(' · ');
  }

  build() {
    Row({ space: Spacing.md }) {
      if (this.selecting) {
        Checkbox({ name: this.source.key }).select(this.selected).width(Size.icon).height(Size.icon)
          .accessibilityText(`选择${this.source.name}`)
          .onChange(() => this.onToggleSelected())
      }
      Column({ space: 4 }) {
        Text(this.source.name)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.source.enabled ? Palette.textPrimary : Palette.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.source.description) {
          Text(this.source.description).fontSize(Type.caption).fontColor(Palette.textSecondary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }
        Text(this.subtitle())
          .fontSize(Type.caption).fontColor(Palette.textTertiary).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        .accessibilityText(`${this.source.name}，${this.source.enabled ? '已启用' : '已停用'}，查看详情`)
        .onClick(() => { if (this.selecting) { this.onToggleSelected(); } else { this.onOpen(); } })
      if (!this.selecting) {
        Toggle({ type: ToggleType.Switch, isOn: this.source.enabled })
          .selectedColor(Palette.accent)
          .accessibilityText(`${this.source.name}，${this.source.enabled ? '已启用' : '已停用'}`)
          .onChange((value: boolean) => this.onEnabled(value))
      }
    }.width('100%').padding({ left: Spacing.lg, right: Spacing.lg, top: Spacing.md, bottom: Spacing.md })
      .backgroundColor(Palette.surface)
      .constraintSize({ minHeight: 64 })
  }
}
