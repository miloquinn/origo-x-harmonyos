import { AppEnv } from '../../app/AppEnv';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';

@ComponentV2
export struct SourceImportSheet {
  @Param busy: boolean = false;
  @Param progress: number = 0;
  @Param progressTotal: number = 0;
  @Param error: string = '';
  @Param notice: string = '';
  @Param warning: string = '';
  @Param issues: string[] = [];
  @Event onImportAddress: (address: string) => void = () => {};
  @Event onImportFile: () => void = () => {};
  @Event onCancel: () => void = () => {};
  @Local address: string = '';

  private submit(): void {
    const value = this.address.trim();
    if (!value || this.busy) { return; }
    this.onImportAddress(value);
  }
  private progressText(): string {
    return this.progressTotal > 0 ? `已处理 ${this.progress} / ${this.progressTotal} 项` : '正在读取书源…';
  }

  build() {
    Scroll() {
      Column({ space: Spacing.lg }) {
        TextInput({ text: this.address, placeholder: '粘贴书源网址或订阅链接' })
          .maxLength(2048).type(InputType.URL).enabled(!this.busy)
          .onChange((value: string) => { this.address = value; })
          .onSubmit(() => this.submit())
        Button(this.busy ? '正在导入…' : '从网址导入').buttonStyle(ButtonStyleMode.EMPHASIZED)
          .width('100%').height(Size.minimumTouch).enabled(!this.busy && !!this.address.trim())
          .onClick(() => this.submit())
        Button('从本地文件导入').buttonStyle(ButtonStyleMode.NORMAL)
          .width('100%').height(Size.minimumTouch).enabled(!this.busy).onClick(() => this.onImportFile())
        if (this.busy) {
          Column({ space: Spacing.sm }) {
            if (this.progressTotal > 0) {
              Progress({ value: this.progress, total: this.progressTotal, type: ProgressType.Linear }).width('100%')
            } else {
              LoadingProgress().width(Size.iconButton).height(Size.iconButton)
            }
            Text(this.progressText()).fontSize(Type.label).fontColor(Palette.textSecondary)
            Button('取消导入').height(Size.minimumTouch).backgroundColor(Palette.surfaceAlt)
              .fontColor(Palette.textSecondary).onClick(() => this.onCancel())
          }.width('100%').alignItems(HorizontalAlign.Start)
        }
        if (this.error) {
          Text(this.error).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }
        if (this.notice) {
          Text(this.notice).fontSize(Type.label).fontColor(Palette.textPrimary).width('100%')
        }
        if (this.warning) {
          Text(this.warning).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
        }
        if (this.issues.length > 0) {
          Column({ space: Spacing.xs }) {
            Text('部分书源未导入').fontSize(Type.label).fontColor(Palette.textPrimary).width('100%')
            ForEach(this.issues, (issue: string) => {
              Text(issue).fontSize(Type.caption).fontColor(Palette.textSecondary).width('100%')
            }, (issue: string) => issue)
          }.width('100%').padding(Spacing.md).backgroundColor(Palette.surfaceAlt).borderRadius(Radius.card)
        }
        Text('支持常见书源链接与本地 JSON 文件。单次最多导入 10,000 个；超过 64 个时新书源默认关闭，可按需开启。')
          .fontSize(Type.caption).fontColor(Palette.textTertiary).lineHeight(Type.headline).width('100%')
      }.width('100%').padding({ left: Spacing.xl, right: Spacing.xl, bottom: AppEnv.safeBottomVp + Spacing.xl })
        .alignItems(HorizontalAlign.Start)
    }.width('100%').height('100%').scrollBar(BarState.Auto)
  }
}
