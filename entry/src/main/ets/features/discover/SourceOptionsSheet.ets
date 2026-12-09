import { AppEnv } from '../../app/AppEnv';
import { SourceExploreControl, SourceExploreOption } from '../../core/sources/SourceModels';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { DiscoverViewModel } from './DiscoverViewModel';
import { sourceControlLabel } from './SourceFormat';

@ComponentV2
export struct SourceOptionsSheet {
  @Param vm: DiscoverViewModel = new DiscoverViewModel();
  @Param sourceName: string = '';
  @Param hints: string = '';
  @Param loginAvailable: boolean = false;
  @Param loginLabel: string = '书源登录';
  @Event onExecute: (control: SourceExploreControl, value: string, values: Record<string, string>) => void =
    () => {};
  @Event onRefresh: () => void = () => {};
  @Event onLogin: () => void = () => {};
  @Event onSettings: () => void = () => {};
  @Event onSourceInfo: () => void = () => {};
  private inputs: Map<string, string> = new Map();
  private declared: Map<string, string> = new Map();

  aboutToAppear(): void { this.syncInputs(); }
  @Monitor('vm.controls')
  controlsChanged(): void { this.syncInputs(); }

  private filtered(type: string): SourceExploreControl[] {
    return this.vm.controls.filter((control: SourceExploreControl) => control.type === type);
  }
  private busy(): boolean { return this.vm.controlBusyId.length > 0; }
  private inputValue(control: SourceExploreControl): string {
    return this.inputs.get(control.title) ?? control.value;
  }
  private selectIndex(control: SourceExploreControl): number {
    const index = control.options.findIndex((option: SourceExploreOption) => option.value === control.value);
    return Math.max(0, index);
  }
  private selectLabel(control: SourceExploreControl): string {
    const option = control.options.find((item: SourceExploreOption) => item.value === control.value);
    return option ? option.label : (control.value || '未选择');
  }
  private values(): Record<string, string> {
    const values: Record<string, string> = {};
    for (const control of this.vm.controls) {
      values[control.title] = control.type === 'input' ? this.inputValue(control) : control.value;
    }
    return values;
  }
  private execute(control: SourceExploreControl, value: string): void {
    if (this.busy() || !control.canExecute) { return; }
    this.getUIContext().getFocusController().clearFocus();
    const values = this.values();
    if (control.type === 'input') { values[control.title] = this.inputValue(control); }
    else if (control.type === 'select') { values[control.title] = value; }
    this.onExecute(control, value, values);
  }
  private selectOptions(control: SourceExploreControl): SelectOption[] {
    const options: SelectOption[] = [];
    for (const option of control.options) { options.push({ value: option.label }); }
    return options;
  }
  private syncInputs(): void {
    const nextDeclared: Map<string, string> = new Map();
    for (const control of this.vm.controls) {
      if (control.type !== 'input') { continue; }
      const previous = this.declared.get(control.title);
      const draft = this.inputs.get(control.title);
      // A rebuilt catalog may change defaults; preserve an unsubmitted draft
      // only while that declared value itself stayed the same.
      this.inputs.set(control.title, previous !== undefined && previous !== control.value && draft !== undefined &&
        draft !== control.value ? draft : control.value);
      nextDeclared.set(control.title, control.value);
    }
    this.declared = nextDeclared;
  }

  @Builder
  inputControl(control: SourceExploreControl) {
    Row({ space: Spacing.sm }) {
      TextInput({ text: this.inputValue(control), placeholder: sourceControlLabel(control.title) })
        .layoutWeight(1).height(Size.search).fontSize(Type.body).backgroundColor(Palette.surfaceAlt)
        .borderRadius(Spacing.md).maxLength(2000).enabled(!this.busy())
        .accessibilityText(sourceControlLabel(control.title))
        .enterKeyType(control.canExecute ? EnterKeyType.Search : EnterKeyType.Next)
        .onChange((value: string) => { this.inputs.set(control.title, value); })
        .onSubmit(() => { this.execute(control, this.inputValue(control)); })
      if (control.canExecute) {
        Button({ type: ButtonType.Circle }) {
          if (this.vm.controlBusyId === control.id) {
            LoadingProgress().width(Size.smallIcon).height(Size.smallIcon)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(Size.smallIcon)
              .fontColor([Palette.onCover])
          }
        }.width(Size.search).height(Size.search).backgroundColor(Palette.accent).enabled(!this.busy())
          .accessibilityText(`执行${sourceControlLabel(control.title)}`)
          .onClick(() => this.execute(control, this.inputValue(control)))
      }
    }.width('100%')
  }

  @Builder
  selectControl(control: SourceExploreControl) {
    Column({ space: Spacing.xs }) {
      Text(sourceControlLabel(control.title)).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      Select(this.selectOptions(control)).selected(this.selectIndex(control)).value(this.selectLabel(control))
        .width('100%').height(Size.search).enabled(!this.busy() && control.canExecute)
        .font({ size: Type.body }).fontColor(Palette.textPrimary).backgroundColor(Palette.surfaceAlt)
        .borderRadius(Spacing.md).accessibilityText(sourceControlLabel(control.title))
        .onSelect((index: number) => {
          const option = control.options[index];
          if (option) { this.execute(control, option.value); }
        })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  buttonControl(control: SourceExploreControl) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Spacing.sm }) {
        if (this.vm.controlBusyId === control.id) {
          LoadingProgress().width(Size.smallIcon).height(Size.smallIcon)
        } else {
          SymbolGlyph(this.actionIcon(control)).fontSize(Size.smallIcon).fontColor([Palette.textPrimary])
        }
        Text(sourceControlLabel(control.title)).fontSize(Type.body).fontColor(Palette.textPrimary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.width('100%').height(Size.minimumTouch + Spacing.xs).backgroundColor(Palette.surfaceAlt)
      .borderRadius(Radius.card).enabled(!this.busy() && control.canExecute)
      .accessibilityText(sourceControlLabel(control.title))
      .onClick(() => this.execute(control, this.values()[control.title] ?? ''))
  }

  private actionIcon(control: SourceExploreControl): Resource {
    const label = sourceControlLabel(control.title).toLowerCase();
    if (label === '搜索' || label === 'search') { return $r('sys.symbol.magnifyingglass'); }
    if (label === '刷新' || label === 'refresh') { return $r('sys.symbol.arrow_clockwise'); }
    if (label === '登录' || label === 'login') { return $r('sys.symbol.key'); }
    return $r('sys.symbol.arrow_right');
  }

  @Builder
  actionRow(icon: Resource, label: string, enabled: boolean, onTap: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Spacing.md }) {
        SymbolGlyph(icon).fontSize(Size.smallIcon).fontColor([Palette.textSecondary])
        Text(label).fontSize(Type.body).fontColor(Palette.textPrimary).layoutWeight(1)
          .textAlign(TextAlign.Start)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(Size.smallIcon).fontColor([Palette.textTertiary])
      }.width('100%')
    }.width('100%').height(Size.minimumTouch).backgroundColor(Color.Transparent).enabled(enabled)
      .onClick(onTap)
  }

  build() {
    Scroll() {
      Column({ space: Spacing.lg }) {
        if (this.sourceName) {
          Row({ space: Spacing.sm }) {
            SymbolGlyph($r('sys.symbol.compass')).fontSize(Size.smallIcon).fontColor([Palette.accent])
            Text(this.sourceName).fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.busy()) { LoadingProgress().width(Size.smallIcon).height(Size.smallIcon) }
          }.width('100%')
        }
        if (this.hints) {
          Text(this.hints).fontSize(Type.caption).fontColor(Palette.textTertiary).width('100%')
        }
        if (this.vm.controls.length === 0) {
          Text('暂无可调选项')
            .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }
        ForEach(this.filtered('input'), (control: SourceExploreControl) => {
          this.inputControl(control)
        }, (control: SourceExploreControl) => `input:${control.id}`)
        ForEach(this.filtered('select'), (control: SourceExploreControl) => {
          this.selectControl(control)
        }, (control: SourceExploreControl) => `select:${control.id}:${control.value}`)
        ForEach(this.filtered('button'), (control: SourceExploreControl) => {
          this.buttonControl(control)
        }, (control: SourceExploreControl) => `button:${control.id}`)
        if (this.vm.controlError) {
          Text(this.vm.controlError).fontSize(Type.label).fontColor(Palette.accent).width('100%')
        }
        if (this.vm.controlNotice) {
          Text(this.vm.controlNotice).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }
        Divider().color(Palette.hairline)
        Column() {
          this.actionRow($r('sys.symbol.arrow_clockwise'), '刷新分类', !this.busy(), () => this.onRefresh())
          if (this.loginAvailable) {
            this.actionRow($r('sys.symbol.key'), this.loginLabel, !this.busy(), () => this.onLogin())
          }
          this.actionRow($r('sys.symbol.info_circle'), '书源信息', !this.busy(), () => this.onSourceInfo())
          this.actionRow($r('sys.symbol.gearshape'), '书源设置', !this.busy(), () => this.onSettings())
        }.width('100%')
      }.width('100%').padding({ left: Spacing.xl, right: Spacing.xl, top: Spacing.sm, bottom: AppEnv.safeBottomVp + Spacing.xl })
        .alignItems(HorizontalAlign.Start)
    }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
  }
}
