import { KeyboardAvoidMode, SymbolGlyphModifier } from '@kit.ArkUI';
import { AppRouter, RouteName, SourceWebTarget } from '../../core/router/AppRouter';
import { SourceApi, SourceLoginResult } from '../../core/sources/SourceApi';
import { SourceLoginBlock, SourceLoginControl, SourceLoginForm, isBrowserLoginAction,
  loginActionLabel } from '../../core/sources/SourceLoginRules';
import { BookSource } from '../../core/sources/SourceModels';
import { SourceStore } from '../../core/sources/SourceStore';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';
import { SourceLoginActionGrid } from './SourceLoginActionGrid';
import { SourceLoginFieldControl } from './SourceLoginFieldControl';

const primaryHeight: number = 52;

/** Native counterpart of the Flutter source login page, in source declaration order. */
@ComponentV2
export struct SourceLoginPage {
  @Param contentInset: number = Spacing.lg;
  @Param source: BookSource | undefined = undefined;
  @Local form: SourceLoginForm | undefined = undefined;
  @Local loading: boolean = true;
  @Local busy: boolean = false;
  @Local error: string = '';
  @Local activeAction: string = '';
  @Local formVersion: number = 0;
  @Local pickVersion: number = 0;
  private drafts: Map<string, string> = new Map<string, string>();
  private api: SourceApi = new SourceApi();
  private revision: number = 0;
  private alive: boolean = true;
  private keyboardMode: KeyboardAvoidMode | undefined = undefined;

  aboutToAppear(): void {
    this.alive = true;
    try {
      this.keyboardMode = this.getUIContext().getKeyboardAvoidMode();
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_) {}
    this.load(true, true);
  }
  aboutToDisappear(): void {
    this.alive = false; this.revision++; this.api.cancel();
    this.drafts.clear(); this.form = undefined;
    try {
      if (this.keyboardMode !== undefined) {
        this.getUIContext().setKeyboardAvoidMode(this.keyboardMode);
      }
    } catch (_) {}
    this.keyboardMode = undefined;
  }

  private async load(showLoading: boolean, reset: boolean): Promise<void> {
    const source = this.source;
    if (!source) { this.loading = false; this.error = '书源信息不可用，请返回后重试'; return; }
    const revision = ++this.revision;
    if (showLoading) { this.loading = true; }
    try {
      const form = await this.api.loginFields(source);
      if (!this.alive || this.revision !== revision) { return; }
      this.applyForm(form, reset);
      this.error = '';
    } catch (error) {
      if (this.alive && this.revision === revision) { this.error = this.message(error); }
    } finally {
      if (this.alive && this.revision === revision) { this.loading = false; }
    }
  }

  /** Keeps typed drafts when the refreshed source form did not change their saved value. */
  private applyForm(form: SourceLoginForm, reset: boolean): void {
    const previous = this.form;
    const next: Map<string, string> = new Map<string, string>();
    for (const control of form.controls) {
      if (control.isButton) { continue; }
      const restored = form.values[control.name] ?? control.defaultValue;
      const prior = previous?.controls.find((item: SourceLoginControl) => !item.isButton && item.name === control.name);
      const current = this.drafts.get(control.name);
      const priorSaved = prior && previous ? (previous.values[control.name] ?? prior.defaultValue) : undefined;
      const choiceValid = !control.isChoice || control.chars.includes(current ?? '');
      if (!reset && prior && current !== undefined && priorSaved === restored && choiceValid) {
        next.set(control.name, current);
      } else {
        next.set(control.name, restored);
      }
    }
    this.drafts = next;
    this.form = form;
    this.formVersion++;
    this.pickVersion++;
  }

  private draft(name: string): string { return this.drafts.get(name) ?? ''; }
  private update(control: SourceLoginControl, value: string): void {
    this.drafts.set(control.name, value);
    if (!control.isInput) { this.pickVersion++; }
  }
  private loginInfo(form: SourceLoginForm): Record<string, string> {
    const values: Record<string, string> = {};
    for (const control of form.controls) {
      if (!control.isButton) { values[control.name] = this.draft(control.name); }
    }
    return values;
  }

  private async submit(action: SourceLoginControl | undefined): Promise<void> {
    const source = this.source;
    const form = this.form;
    if (!source || !form || this.busy) { return; }
    if (action && isBrowserLoginAction(action)) {
      this.toast('该操作需在网页中完成，暂不支持直接执行'); return;
    }
    this.getUIContext().getFocusController().clearFocus();
    this.busy = true; this.activeAction = action?.name ?? ''; this.error = '';
    const revision = ++this.revision;
    try {
      const result = await this.api.login(source, this.loginInfo(form), action?.action ?? '');
      if (!this.alive || this.revision !== revision) { return; }
      try { await SourceStore.shared.noteLogin(source.key); } catch (_) {}
      await this.load(false, false);
      if (!this.alive) { return; }
      this.busy = false; this.activeAction = '';
      const feedback = this.feedback(result);
      if (result.openUrl) {
        this.openExternalUrl(result.openUrl, result.openTitle || action?.label || '打开网页');
      } else if (feedback) { await this.showResult(source.name, feedback); }
      else { this.toast(result.hasLoginHeader ? '已登录' : '操作已完成'); }
    } catch (error) {
      if (this.alive && this.revision === revision) {
        this.error = this.message(error); this.busy = false; this.activeAction = '';
      }
    }
  }

  private feedback(result: SourceLoginResult): string {
    const feedback: string[] = [...result.messages];
    if (feedback.length === 0 && result.result && !/^(true|false|-?\d+(?:\.\d+)?)$/.test(result.result)) {
      feedback.push(result.result);
    }
    return feedback.join('\n').trim();
  }

  private async clear(): Promise<void> {
    const source = this.source;
    if (!source || this.busy) { return; }
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: '清除登录信息？',
        message: '将清除该书源保存的账号和登录状态，不会移除书源或书库中的书籍。',
        confirmText: '清除',
        cancelText: '取消',
        destructive: true
      });
      if (!confirmed) { return; }
      this.busy = true; this.activeAction = ''; this.error = '';
      const revision = ++this.revision;
      await SourceStore.shared.clearLogin(source.key);
      if (!this.alive || this.revision !== revision) { return; }
      await this.load(false, true);
      if (!this.alive) { return; }
      this.busy = false;
      this.toast('登录信息已清除');
    } catch (error) {
      if (this.alive) { this.error = this.message(error); this.busy = false; }
    }
  }

  private message(error: Object): string {
    const text = error instanceof Error ? error.message : '';
    return text.trim() || '书源登录操作失败，请重试';
  }
  private toast(message: string): void {
    AppFeedback.show(this.getUIContext(), message);
  }
  private async showResult(title: string, message: string): Promise<void> {
    try {
      await this.getUIContext().getPromptAction().showDialog({ title,
        message, buttons: [{ text: '知道了', color: Palette.accent }] });
    } catch (_) {}
  }
  private async explain(): Promise<void> {
    try {
      await this.getUIContext().getPromptAction().showDialog({ title: '书源登录说明',
        message: '登录信息仅在本机加密保存，供当前书源使用，不会上传至元知账号。清除后不影响书源本身及书库书籍。',
        buttons: [{ text: '知道了', color: Palette.accent }] });
    } catch (_) {}
  }
  private openExternalUrl(uri: string, title: string): void {
    const target: SourceWebTarget = { url: uri, title };
    AppRouter.push(RouteName.sourceWeb, target);
  }

  private blocks(): SourceLoginBlock[] { return this.form ? this.form.blocks : []; }
  private hasFields(): boolean { return this.form?.hasFields === true; }
  private showSave(): boolean {
    return !this.loading && this.source !== undefined && !this.source.loginRequiresBrowser &&
      this.form !== undefined && this.form.hasFields;
  }
  private horizontalInset(): number { return Math.max(this.contentInset, Spacing.xl); }
  private fieldKey(control: SourceLoginControl, index: number): string {
    return `field:${this.formVersion}:${this.pickVersion}:${index}:${control.name}`;
  }

  @Builder
  header() {
    Row({ space: Spacing.md }) {
      Column({ space: Spacing.xs }) {
        Text(this.source?.name ?? '书源登录').fontSize(Type.headline).fontWeight(FontWeight.Medium)
          .fontColor(Palette.textPrimary).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text('仅保存在本地，供当前书源使用，与元知账号独立。')
          .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.info_circle')).fontSize(Size.smallIcon).fontColor([Palette.textSecondary])
      }.width(Size.minimumTouch).height(Size.minimumTouch).backgroundColor(Palette.surfaceAlt)
        .accessibilityText('书源登录说明').onClick(() => { this.explain(); })
    }.width('100%')
  }

  @Builder
  browserSection() {
    Column({ space: Spacing.md }) {
      Text('网页登录').fontSize(Type.body).fontWeight(FontWeight.Medium)
        .fontColor(Palette.textPrimary).width('100%')
      Text(this.source?.loginUrl ?? '').fontSize(Type.label).fontColor(Palette.accent)
        .copyOption(CopyOptions.LocalDevice).width('100%')
      Text('该书源暂不支持网页直接登录，可先使用下方选项操作。')
        .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
    }.width('100%').padding(Spacing.xl).backgroundColor(Palette.surface).borderRadius(Radius.card)
      .alignItems(HorizontalAlign.Start)
  }

  @Builder
  loadingBlock() {
    Column({ space: Spacing.md }) {
      LoadingProgress().width(Size.iconButton).height(Size.iconButton).color(Palette.accent)
      Text('正在加载…').fontSize(Type.label).fontColor(Palette.textSecondary)
    }.width('100%').padding(Spacing.xxl)
  }

  @Builder
  primaryAction(control: SourceLoginControl) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: Spacing.sm }) {
        if (this.busy && this.activeAction === control.name) {
          LoadingProgress().width(Size.smallIcon + Spacing.xs).height(Size.smallIcon + Spacing.xs)
            .color(Palette.onCover)
        }
        Text(loginActionLabel(control)).fontSize(Type.body).fontColor(Palette.onCover).textAlign(TextAlign.Center)
      }
    }.width('100%').height(primaryHeight).backgroundColor(Palette.accent).enabled(!this.busy)
      .accessibilityText(control.label).onClick(() => { this.submit(control); })
  }

  @Builder
  blockItem(block: SourceLoginBlock) {
    if (block.kind === 'fields') {
      Column({ space: Spacing.lg }) {
        ForEach(block.controls, (control: SourceLoginControl, index: number) => {
          SourceLoginFieldControl({ control, value: this.draft(control.name), interactive: !this.busy,
            onValue: (value: string) => { this.update(control, value); } })
        }, (control: SourceLoginControl, index: number) => this.fieldKey(control, index))
      }.width('100%').padding(Spacing.xl).backgroundColor(Palette.surface).borderRadius(Radius.card)
        .alignItems(HorizontalAlign.Start)
    } else if (block.kind === 'heading' && block.control) {
      Text(block.control.label).fontSize(Type.body).fontWeight(FontWeight.Medium)
        .fontColor(Palette.textPrimary).width('100%').padding({ left: Spacing.xs, right: Spacing.xs, top: Spacing.sm })
    } else if (block.kind === 'primary' && block.control) {
      this.primaryAction(block.control)
    } else {
      Column({ space: Spacing.md }) {
        Text('更多操作').fontSize(Type.body).fontWeight(FontWeight.Medium)
          .fontColor(Palette.textPrimary).width('100%')
        SourceLoginActionGrid({ actions: block.controls, busyAction: this.activeAction, interactive: !this.busy,
          onAction: (control: SourceLoginControl) => { this.submit(control); } })
      }.width('100%').padding(Spacing.xl).backgroundColor(Palette.surface).borderRadius(Radius.card)
        .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  errorBlock() {
    Column({ space: Spacing.xs }) {
      Text('未能完成操作').fontSize(Type.label).fontColor(Palette.warning).width('100%')
      Text(this.error).fontSize(Type.label).fontColor(Palette.textSecondary)
        .copyOption(CopyOptions.LocalDevice).width('100%')
    }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.cover)
      .alignItems(HorizontalAlign.Start)
  }

  @Builder
  formContent() {
    Column({ space: Spacing.lg }) {
      ForEach(this.blocks(), (block: SourceLoginBlock, index: number) => {
        this.blockItem(block)
      }, (block: SourceLoginBlock, index: number) =>
        `block:${this.formVersion}:${this.pickVersion}:${index}:${block.kind}:${block.control?.name ?? ''}`)
      if (!this.form || this.form.controls.length === 0) {
        Text('该书源无需填写登录信息，如有需要可清除已保存的登录状态。')
          .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
      }
      if (this.showSave() && !this.form?.hasActions) {
        this.saveButton()
      }
      if (this.error) { this.errorBlock() }
      Column({ space: Spacing.sm }) {
        Button('清除登录信息').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.warning)
          .enabled(!this.busy).onClick(() => { this.clear(); })
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private navMenus(): Array<NavigationMenuItem> {
    if (!this.showSave() || !this.form?.hasActions) { return []; }
    return [{ value: '保存', symbolIcon: new SymbolGlyphModifier($r('sys.symbol.checkmark')),
      isEnabled: !this.busy, action: () => { void this.submit(undefined); } }];
  }

  @Builder
  saveButton() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: Spacing.sm }) {
        if (this.busy && this.activeAction === '') {
          LoadingProgress().width(Size.smallIcon + Spacing.xs).height(Size.smallIcon + Spacing.xs)
            .color(Palette.onCover)
        }
        Text('保存登录信息').fontSize(Type.body).fontColor(Palette.onCover).textAlign(TextAlign.Center)
      }
    }.width('100%').height(primaryHeight).backgroundColor(Palette.accent)
      .enabled(!this.busy).onClick(() => { this.submit(undefined); })
  }

  build() {
    AppPage({
      title: '书源登录',
      contentInsetOverride: 0,
      contentPaddingTop: 0,
      bottomPadding: 0,
      menus: this.navMenus()
    }) {
      Column() {
        Column({ space: Spacing.lg }) {
          this.header()
          if (this.loading) {
            this.loadingBlock()
          } else {
            if (this.source?.loginRequiresBrowser) { this.browserSection() }
            this.formContent()
          }
        }.width('100%').constraintSize({ maxWidth: 560 })
          .padding({ left: this.horizontalInset(), right: this.horizontalInset(), top: Spacing.lg, bottom: Spacing.xxl })
          .alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(HorizontalAlign.Center)
    }
  }
}
