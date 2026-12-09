import { Palette, Radius, Type } from '../../theme/Tokens';

export interface SegmentedOption {
  value: string;
  label: string;
}

/** Restrained pill segmented selector; accepts custom colors for ReaderPalette sheets. */
@ComponentV2
export struct SegmentedControl {
  @Param options: SegmentedOption[] = [];
  @Param selected: string = '';
  @Param trackColor: ResourceColor = Palette.segmentTrack;
  @Param activeBg: ResourceColor = Palette.surface;
  @Param activeText: ResourceColor = Palette.textPrimary;
  @Param inactiveText: ResourceColor = Palette.textSecondary;
  @Param controlHeight: number = 36;
  @Param controlId: string = '';
  @Event onSelect: (value: string) => void = () => {};

  build() {
    Row({ space: 2 }) {
      ForEach(this.options, (option: SegmentedOption) => {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Text(option.label)
            .fontSize(Type.label)
            .fontWeight(this.selected === option.value ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selected === option.value ? this.activeText : this.inactiveText)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .height(this.controlHeight - 6)
        .borderRadius(Radius.pill)
        .backgroundColor(this.selected === option.value ? this.activeBg : Palette.transparent)
        .shadow(this.selected === option.value ? ShadowStyle.OUTER_DEFAULT_XS : undefined)
        .onClick(() => {
          if (this.selected !== option.value) {
            this.onSelect(option.value);
          }
        })
      }, (option: SegmentedOption) => option.value)
    }
    .width('100%')
    .height(this.controlHeight)
    .padding(3)
    .borderRadius(Radius.pill)
    .backgroundColor(this.trackColor)
    .id(this.controlId)
  }
}
