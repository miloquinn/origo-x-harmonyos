import { SourceLoginControl } from '../../core/sources/SourceLoginRules';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';

/** One declared login control; selection and toggle values stay strings like Legado expects. */
@ComponentV2
export struct SourceLoginFieldControl {
  @Param @Require control: SourceLoginControl = new SourceLoginControl('', 'text');
  @Param value: string = '';
  @Param interactive: boolean = true;
  @Event onValue: (value: string) => void = () => {};

  private options(): SelectOption[] {
    const options: SelectOption[] = [];
    for (const option of this.control.chars) { options.push({ value: option }); }
    return options;
  }
  private selected(): number {
    const index = this.control.chars.indexOf(this.value);
    return index >= 0 ? index : 0;
  }

  @Builder
  label() {
    Text(this.control.label).fontSize(Type.label).fontColor(Palette.textSecondary)
      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
  }

  @Builder
  input() {
    TextInput({ text: this.value, placeholder: `输入${this.control.label}` })
      .type(this.control.type === 'password' ? InputType.Password : InputType.Normal)
      .showPasswordIcon(this.control.type === 'password')
      .height(Size.search + Spacing.xs).fontSize(Type.body).backgroundColor(Palette.surfaceAlt)
      .borderRadius(Radius.cover).maxLength(2000).enabled(this.interactive)
      .accessibilityText(this.control.label)
      .onChange((value: string) => this.onValue(value))
  }

  build() {
    Column({ space: Spacing.sm }) {
      if (this.control.isChoice) {
        this.label()
        Select(this.options()).selected(this.selected()).value(this.value)
          .width('100%').height(Size.search).enabled(this.interactive)
          .accessibilityText(this.control.label)
          .onSelect((index: number) => this.onValue(this.control.chars[index]))
      } else if (this.control.type === 'toggle') {
        Row({ space: Spacing.md }) {
          Text(this.control.label).fontSize(Type.body).fontColor(Palette.textPrimary).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.value === 'true' }).enabled(this.interactive)
            .accessibilityText(this.control.label)
            .onChange((value: boolean) => this.onValue(value ? 'true' : 'false'))
        }.width('100%').constraintSize({ minHeight: Size.minimumTouch })
      } else {
        this.label()
        this.input()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
