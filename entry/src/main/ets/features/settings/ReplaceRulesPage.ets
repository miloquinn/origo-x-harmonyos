import { common } from '@kit.AbilityKit';
import {
  applyReplaceRules, ReplaceRule, ReplaceRulesStore, ReplaceScope, rulesForScope
} from '../../core/content/ReplaceRulesStore';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { AppFeedback } from '../../core/widgets/feedback/AppFeedback';
import { AppPage } from '../../core/widgets/page/AppPage';

/** Replacement/purification rule editor with a live preview of the enabled rule chain. */
@ComponentV2
export struct ReplaceRulesPage {
  @Param contentInset: number = Spacing.lg;
  @Local store: ReplaceRulesStore = ReplaceRulesStore.shared;
  @Local showEditor: boolean = false;
  @Local draftId: string = '';
  @Local draftName: string = '';
  @Local draftPattern: string = '';
  @Local draftReplacement: string = '';
  @Local draftRegex: boolean = false;
  @Local draftScope: ReplaceScope = ReplaceScope.Reader;
  @Local previewText: string = '';

  @Computed
  get readerRules(): ReplaceRule[] { return rulesForScope(this.store.rules, ReplaceScope.Reader); }
  @Computed
  get previewOutput(): string { return applyReplaceRules(this.previewText, this.readerRules); }
  @Computed
  get activeCount(): number { return this.readerRules.filter((rule: ReplaceRule) => rule.enabled).length; }

  aboutToAppear(): void {
    this.initializeStore();
  }

  private async initializeStore(): Promise<void> {
    if (this.store.ready) { return; }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.store.initialize(context);
    } catch (error) {
      this.toast((error as Error).message || '替换规则加载失败');
    }
  }

  private toast(message: string): void {
    AppFeedback.show(this.getUIContext(), message);
  }

  private async run(work: Promise<void>, fallback: string): Promise<void> {
    try { await work; } catch (error) { this.toast((error as Error).message || fallback); }
  }

  private openEditor(rule: ReplaceRule | undefined): void {
    this.draftId = rule ? rule.id : '';
    this.draftName = rule ? rule.name : '';
    this.draftPattern = rule ? rule.pattern : '';
    this.draftReplacement = rule ? rule.replacement : '';
    this.draftRegex = rule ? rule.isRegex : false;
    this.draftScope = rule ? rule.scope : ReplaceScope.Reader;
    this.showEditor = true;
  }

  private async saveDraft(): Promise<void> {
    const current = this.store.rules.find((rule: ReplaceRule) => rule.id === this.draftId);
    try {
      await this.store.saveRule({
        id: this.draftId, name: this.draftName, pattern: this.draftPattern,
        replacement: this.draftReplacement, isRegex: this.draftRegex,
        enabled: current ? current.enabled : true, scope: this.draftScope
      });
      this.showEditor = false;
      this.toast('规则已保存');
    } catch (error) {
      this.toast((error as Error).message || '保存失败');
    }
  }

  private async confirmRemove(rule: ReplaceRule): Promise<void> {
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: `删除「${rule.name}」？`,
        message: '删除后无法恢复，阅读正文将不再应用这条规则。',
        confirmText: '删除',
        cancelText: '取消',
        destructive: true
      });
      if (confirmed) { await this.store.removeRule(rule.id); }
    } catch (error) {
      this.toast((error as Error).message || '删除失败');
    }
  }

  @Builder
  header() {
    Text(`阅读时自动净化正文，已启用 ${this.activeCount} 条`)
      .fontSize(Type.label).fontColor(Palette.textSecondary)
      .width('100%')
  }

  @Builder
  previewCard() {
    Column({ space: Spacing.md }) {
      Text('测试预览')
        .fontSize(Type.headline).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
      TextArea({ text: this.previewText, placeholder: '粘贴一段正文，实时查看净化结果' })
        .height(96).fontSize(Type.label)
        .backgroundColor(Palette.surfaceAlt).borderRadius(Radius.cover)
        .onChange((value: string) => { this.previewText = value; })
      if (this.previewText) {
        Text(this.previewOutput)
          .width('100%').fontSize(Type.label).fontColor(Palette.textPrimary)
          .padding(Spacing.md).borderRadius(Radius.cover).backgroundColor(Palette.surfaceAlt)
      } else {
        Text('输入正文后显示结果')
          .fontSize(Type.label).fontColor(Palette.textTertiary)
      }
    }
    .width('100%').padding(Spacing.lg).borderRadius(Radius.card).backgroundColor(Palette.surface)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ruleRow(rule: ReplaceRule) {
    Column({ space: Spacing.sm }) {
      Row({ space: Spacing.md }) {
        Column({ space: Spacing.xs }) {
          Text(rule.name).fontSize(Type.body).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
          Text(rule.isRegex ? '正则匹配' : '普通文本')
            .fontSize(Type.label).fontColor(Palette.textTertiary)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: rule.enabled })
          .onChange((isOn: boolean) => { this.run(this.store.setEnabled(rule.id, isOn), '切换失败'); })
      }.width('100%')
      Text(rule.pattern)
        .width('100%').fontSize(Type.label).fontColor(Palette.textSecondary)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      Row({ space: Spacing.lg }) {
        Button('编辑').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
          .onClick(() => this.openEditor(rule))
        Button('删除').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.warning)
          .onClick(() => this.confirmRemove(rule))
      }.width('100%').justifyContent(FlexAlign.End)
    }
    .width('100%').padding(Spacing.lg).borderRadius(Radius.card).backgroundColor(Palette.surface)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  footer() {
    Column({ space: Spacing.sm }) {
      Button('新增替换规则')
        .width('100%').height(Size.iconButton)
        .onClick(() => this.openEditor(undefined))
      Button('恢复内置示例')
        .buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.textSecondary)
        .onClick(() => { this.run(this.store.resetDefaults(), '恢复失败'); })
    }
    .width('100%')
  }

  @Builder
  editorSheet() {
    Scroll() {
      Column({ space: Spacing.lg }) {
        Column({ space: Spacing.xs }) {
          Text('规则名称').fontSize(Type.label).fontColor(Palette.textSecondary)
          TextInput({ text: this.draftName, placeholder: '例如：去除章末广告' })
            .onChange((value: string) => { this.draftName = value; })
        }.alignItems(HorizontalAlign.Start)
        Column({ space: Spacing.xs }) {
          Row({ space: Spacing.md }) {
            Text(this.draftRegex ? '正则表达式' : '要替换的文本')
              .fontSize(Type.label).fontColor(Palette.textSecondary).layoutWeight(1)
            Text('使用正则').fontSize(Type.label).fontColor(Palette.textSecondary)
            Toggle({ type: ToggleType.Switch, isOn: this.draftRegex })
              .onChange((isOn: boolean) => { this.draftRegex = isOn; })
          }.width('100%')
          TextArea({
            text: this.draftPattern,
            placeholder: this.draftRegex ? '例如：本章未完[^\\n]*' : '例如：请收藏本站'
          })
            .height(88).fontSize(Type.label)
            .onChange((value: string) => { this.draftPattern = value; })
        }.alignItems(HorizontalAlign.Start)
        Column({ space: Spacing.xs }) {
          Text('替换为').fontSize(Type.label).fontColor(Palette.textSecondary)
          TextInput({ text: this.draftReplacement, placeholder: '留空表示删除匹配内容' })
            .onChange((value: string) => { this.draftReplacement = value; })
        }.alignItems(HorizontalAlign.Start)
        Column({ space: Spacing.xs }) {
          Text('应用范围').fontSize(Type.label).fontColor(Palette.textSecondary)
          Row({ space: Spacing.sm }) {
            Button('仅正文')
              .buttonStyle(this.draftScope === ReplaceScope.Reader ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL)
              .onClick(() => { this.draftScope = ReplaceScope.Reader; })
            Button('全部')
              .buttonStyle(this.draftScope === ReplaceScope.All ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL)
              .onClick(() => { this.draftScope = ReplaceScope.All; })
          }.width('100%')
        }.alignItems(HorizontalAlign.Start)
        Row({ space: Spacing.md }) {
          Button('取消').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.textSecondary)
            .layoutWeight(1).onClick(() => { this.showEditor = false; })
          Button('保存').layoutWeight(1).onClick(() => this.saveDraft())
        }.width('100%')
      }
      .width('100%').padding({ left: Spacing.xl, right: Spacing.xl, top: Spacing.lg, bottom: Spacing.xxl })
      .alignItems(HorizontalAlign.Start)
    }
    .scrollBar(BarState.Off)
  }

  build() {
    AppPage({ title: '替换净化', contentInsetOverride: this.contentInset }) {
      Column({ space: Spacing.lg }) {
        this.header()
        this.previewCard()
        if (this.readerRules.length === 0) {
          EmptyStateCard({
            icon: $r('sys.symbol.doc_text'),
            title: '还没有替换规则',
            message: '添加规则后，阅读时会自动净化正文中的广告、章末提示或多余空行。',
            primaryLabel: '新增规则',
            onPrimary: () => this.openEditor(undefined)
          })
        } else {
          Column({ space: Spacing.sm }) {
            ForEach(this.readerRules, (rule: ReplaceRule) => {
              this.ruleRow(rule)
            }, (rule: ReplaceRule) => `${rule.id}-${rule.enabled}`)
          }.width('100%')
        }
        this.footer()
      }
      .width('100%')
      .bindSheet(this.showEditor, this.editorSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: true,
        title: { title: this.draftId ? '编辑替换规则' : '新增替换规则' },
        onDisappear: () => { this.showEditor = false; }
      })
    }
  }
}
