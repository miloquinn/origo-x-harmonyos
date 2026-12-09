import { Size, Spacing, Type } from '../../core/theme/Tokens';
import { ReaderPalette, ReaderThemes } from '../../core/theme/ReaderThemes';

@ComponentV2
export struct ReaderLayoutControl {
  @Param label: string = '';
  @Param value: number = 0;
  @Param minimum: number = 0;
  @Param maximum: number = 1;
  @Param step: number = 1;
  @Param suffix: string = '';
  @Param palette: ReaderPalette = ReaderThemes.day;
  @Event onChange: (value: number) => void = () => {};
  @Local dragging: boolean = false;
  @Local draft: number = 0;

  aboutToAppear(): void {
    this.draft = this.value;
  }

  @Monitor('value')
  valueChanged(): void {
    if (!this.dragging) {
      this.draft = this.value;
    }
  }

  private displayed(): number {
    return this.dragging ? this.draft : this.value;
  }

  private commit(value: number): void {
    this.dragging = false;
    this.draft = value;
    this.onChange(value);
  }

  build() {
    Column({ space: Spacing.sm }) {
      Row() {
        Text(this.label).fontSize(Type.body).fontColor(this.palette.text).layoutWeight(1)
        Text(`${this.displayed().toFixed(this.step < 0.1 ? 2 : this.step < 1 ? 1 : 0)}${this.suffix}`)
          .fontSize(Type.label).fontColor(this.palette.secondaryText)
      }.width('100%')
      Slider({ value: this.displayed(), min: this.minimum, max: this.maximum, step: this.step })
        .selectedColor(this.palette.accent).trackColor(this.palette.border).blockColor(this.palette.accent)
        .width('100%').height(Size.search).accessibilityText(this.label)
        .onChange((value: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
            this.dragging = true;
            this.draft = value;
          } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.commit(value);
          }
        })
        .onTouch((event: TouchEvent) => {
          if ((event.type === TouchType.Up || event.type === TouchType.Cancel) && this.dragging) {
            this.commit(this.draft);
          }
        })
    }.width('100%')
  }
}
