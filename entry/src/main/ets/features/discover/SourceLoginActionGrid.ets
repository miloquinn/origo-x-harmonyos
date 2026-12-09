import { SourceLoginControl, loginActionKind, loginActionLabel } from '../../core/sources/SourceLoginRules';
import { Palette, Size, Spacing, Type } from '../../core/theme/Tokens';

/** Native action grid; every declared action keeps its own row-major cell. */
@ComponentV2
export struct SourceLoginActionGrid {
  @Param actions: SourceLoginControl[] = [];
  @Param busyAction: string = '';
  @Param interactive: boolean = true;
  @Event onAction: (control: SourceLoginControl) => void = () => {};

  private icon(control: SourceLoginControl): Resource {
    const kind = loginActionKind(control);
    if (kind === 'login') { return $r('sys.symbol.key'); }
    if (kind === 'logout') { return $r('sys.symbol.xmark'); }
    if (kind === 'register') { return $r('sys.symbol.plus'); }
    if (kind === 'password') { return $r('sys.symbol.gearshape'); }
    if (kind === 'info') { return $r('sys.symbol.info_circle'); }
    if (kind === 'account') { return $r('sys.symbol.person'); }
    if (kind === 'search') { return $r('sys.symbol.magnifyingglass'); }
    if (kind === 'refresh') { return $r('sys.symbol.arrow_clockwise'); }
    if (kind === 'support') { return $r('sys.symbol.bookmark'); }
    if (kind === 'website') { return $r('sys.symbol.chevron_right'); }
    return $r('sys.symbol.arrow_right');
  }

  private color(control: SourceLoginControl): Resource {
    return loginActionKind(control) === 'logout' ? Palette.warning : Palette.textPrimary;
  }

  @Builder
  actionItem(control: SourceLoginControl) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: Spacing.xs }) {
        Stack() {
          if (this.busyAction === control.name) {
            LoadingProgress().width(Size.smallIcon + Spacing.xs).height(Size.smallIcon + Spacing.xs)
              .color(Palette.accent)
          } else {
            SymbolGlyph(this.icon(control)).fontSize(Size.icon).fontColor([this.color(control)])
          }
        }.width(Size.avatar).height(Size.avatar).borderRadius(Size.avatar / 2)
          .backgroundColor(Palette.surfaceAlt)
        Text(loginActionLabel(control)).fontSize(Type.caption).fontColor(this.color(control))
          .textAlign(TextAlign.Center).width('100%')
      }.width('100%').alignItems(HorizontalAlign.Center)
    }
    .width('100%').padding({ top: Spacing.xs, bottom: Spacing.xs }).backgroundColor(Color.Transparent)
    .enabled(this.interactive).opacity(this.interactive ? 1 : 0.45)
    .accessibilityText(control.label)
    .onClick(() => this.onAction(control))
  }

  build() {
    GridRow({ columns: 4, gutter: { x: Spacing.sm, y: Spacing.lg } }) {
      ForEach(this.actions, (control: SourceLoginControl) => {
        GridCol() { this.actionItem(control) }
      }, (control: SourceLoginControl, index: number) => `${index}:${control.name}:${control.action}`)
    }.width('100%')
  }
}
