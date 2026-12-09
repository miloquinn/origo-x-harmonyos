import { Palette, Size } from '../../core/theme/Tokens';

@ComponentV2
export struct DiscoverToolButton {
  @Param icon: Resource = $r('sys.symbol.gearshape');
  @Param label: string = '';
  @Param active: boolean = true;
  @Event onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Circle, stateEffect: this.active }) {
      SymbolGlyph(this.icon).fontSize(Size.icon)
        .fontColor([this.active ? Palette.textPrimary : Palette.textTertiary])
    }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Color.Transparent)
      .opacity(this.active ? 1 : 0.45)
      .enabled(this.active).accessibilityText(this.label)
      .onClick(() => { if (this.active) { this.onTap(); } })
  }
}
