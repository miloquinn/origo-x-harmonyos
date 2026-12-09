import { AppEnv } from '../../app/AppEnv';
import { BookSource, SourceSummary } from '../../core/sources/SourceModels';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { sourceBadges, sourceDate, sourceGroupsLabel, sourceLoginLabel, sourceTypeLabel } from './SourceFormat';

@ComponentV2
export struct SourceDetailSheet {
  @Param @Require summary: SourceSummary = new SourceSummary('', 'legado', '', '', [], 0, 0, true, '', [], 0,
    false, 0, 0);
  @Param source: BookSource | undefined = undefined;
  @Param loading: boolean = false;
  @Param error: string = '';
  @Param busy: boolean = false;
  @Param canMoveUp: boolean = false;
  @Param canMoveDown: boolean = false;
  @Event onLogin: () => void = () => {};
  @Event onMove: (offset: number) => void = () => {};
  @Event onRemove: () => void = () => {};

  private address(): string {
    const location = this.source?.manifestUrl ?? this.summary.manifestUrl;
    return /^https?:\/\//i.test(location) ? location : '本地导入';
  }

  @Builder
  badge(label: string) {
    Text(label).fontSize(Type.caption).fontColor(Palette.accent).backgroundColor(Palette.accentSoft)
      .padding({ left: Spacing.sm, right: Spacing.sm, top: 2, bottom: 2 }).borderRadius(Radius.pill)
      .margin({ right: Spacing.xs, bottom: Spacing.xs })
  }

  @Builder
  info(label: string, value: string) {
    Column({ space: 2 }) {
      Text(label).fontSize(Type.caption).fontColor(Palette.textTertiary)
      Text(value).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        .copyOption(CopyOptions.LocalDevice)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  actions() {
    Column({ space: Spacing.md }) {
      if (this.summary.loginControlCount > 0) {
        Button(this.summary.lastLoginAt > 0 ? '重新登录书源' : '书源登录').width('100%')
          .enabled(this.source !== undefined && !this.loading && !this.busy).onClick(() => this.onLogin())
      } else if (this.summary.loginRequiresBrowser) {
        Text('该书源需在网页端登录，暂不支持直接登录。').fontSize(Type.label).fontColor(Palette.textSecondary)
          .width('100%')
      }
      Row({ space: Spacing.md }) {
        Button('上移').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
          .enabled(this.canMoveUp && !this.busy).onClick(() => this.onMove(-1))
        Button('下移').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
          .enabled(this.canMoveDown && !this.busy).onClick(() => this.onMove(1))
      }.width('100%')
      Button('移除书源', { role: ButtonRole.ERROR }).buttonStyle(ButtonStyleMode.NORMAL)
        .width('100%').height(Size.minimumTouch).enabled(!this.busy).onClick(() => this.onRemove())
    }.width('100%')
  }

  build() {
    Scroll() {
      Column({ space: Spacing.lg }) {
        Row({ space: Spacing.md }) {
          Stack() {
            SymbolGlyph($r('sys.symbol.compass')).fontSize(Size.icon).fontColor([Palette.accent])
          }.width(Size.avatar).height(Size.avatar).backgroundColor(Palette.accentSoft).borderRadius(Radius.card)
          Column({ space: 2 }) {
            Text(this.summary.name).fontSize(Type.headline).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`${sourceTypeLabel(this.summary.sourceType)}书源 · ${this.summary.enabled ? '已启用' : '已停用'}`)
              .fontSize(Type.caption).fontColor(Palette.textTertiary)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }.width('100%')
        if (sourceBadges(this.summary).length > 0) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(sourceBadges(this.summary), (label: string) => { this.badge(label) }, (label: string) => label)
          }.width('100%')
        }
        if (this.summary.description) {
          Text(this.summary.description).fontSize(Type.label).fontColor(Palette.textSecondary)
            .lineHeight(Type.headline).width('100%')
        }
        Divider().color(Palette.hairline)
        this.info('分组', sourceGroupsLabel(this.summary))
        if (this.summary.loginControlCount > 0 || this.summary.loginRequiresBrowser) {
          this.info('登录状态', sourceLoginLabel(this.summary))
        }
        this.info('书源地址', this.address())
        this.info('最近更新', sourceDate(this.summary.updatedAt))
        if (this.summary.sourceType !== 0) {
          Text('暂仅支持文本类书源，该书源无法直接阅读。')
            .fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
        }
        if (this.loading) {
          Row({ space: Spacing.sm }) {
            LoadingProgress().width(Size.smallIcon).height(Size.smallIcon)
            Text('正在加载书源信息…').fontSize(Type.label).fontColor(Palette.textSecondary)
          }.width('100%')
        }
        if (this.error) {
          Text(this.error).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }
        Divider().color(Palette.hairline)
        this.actions()
      }.width('100%').padding({ left: Spacing.xl, right: Spacing.xl, bottom: AppEnv.safeBottomVp + Spacing.xl })
        .alignItems(HorizontalAlign.Start)
    }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
  }
}
