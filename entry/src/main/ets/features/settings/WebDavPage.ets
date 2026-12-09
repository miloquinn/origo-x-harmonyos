import { common } from '@kit.AbilityKit';
import { CacheCleaner } from '../../core/sync/CacheCleaner';
import { WebDavBackupFile, WebDavClient, WebDavConfig } from '../../core/sync/WebDavClient';
import { Palette, Radius, Size, Spacing, Type } from '../../core/theme/Tokens';
import { AppConfirm } from '../../core/widgets/feedback/AppConfirm';
import { SectionHeader } from '../../core/widgets/list/SectionHeader';
import { AppPage } from '../../core/widgets/page/AppPage';

@ComponentV2
export struct WebDavPage {
  @Param contentInset: number = Spacing.lg;
  @Local serverUrl: string = '';
  @Local username: string = '';
  @Local password: string = '';
  @Local remoteDir: string = 'OrigoX';
  @Local busy: boolean = false;
  @Local loadingList: boolean = false;
  @Local message: string = '';
  @Local backups: WebDavBackupFile[] = [];
  private active: boolean = true;

  aboutToAppear(): void {
    void this.loadSaved();
  }

  aboutToDisappear(): void {
    this.active = false;
  }

  private currentConfig(): WebDavConfig {
    return { serverUrl: this.serverUrl, username: this.username, remoteDir: this.remoteDir };
  }

  private async loadSaved(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (!context) { return; }
      const config = await WebDavClient.shared.loadConfig(context);
      const savedPassword = await WebDavClient.shared.loadPassword(context);
      if (this.active) {
        this.serverUrl = config.serverUrl;
        this.username = config.username;
        this.remoteDir = config.remoteDir;
        this.password = savedPassword;
      }
      if (config.serverUrl.trim()) {
        await this.refreshList();
      }
    } catch (_) {}
  }

  private async saveAndTest(testOnly: boolean): Promise<void> {
    if (this.busy) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) { return; }
    this.busy = true;
    this.message = testOnly ? '正在测试 WebDAV 连接…' : '正在保存配置…';
    try {
      const config = this.currentConfig();
      await WebDavClient.shared.saveConfig(context, config, this.password);
      if (testOnly) {
        await WebDavClient.shared.testConnection(config, this.password);
        if (this.active) { this.message = '连接成功'; }
        await this.refreshList();
      } else if (this.active) {
        this.message = '配置已保存';
      }
    } catch (error) {
      if (this.active) { this.message = (error as Error).message || 'WebDAV 操作未完成，请检查配置'; }
    } finally {
      if (this.active) { this.busy = false; }
    }
  }

  private async refreshList(): Promise<void> {
    if (this.loadingList || !this.serverUrl.trim()) { return; }
    this.loadingList = true;
    try {
      const list = await WebDavClient.shared.listBackups(this.currentConfig(), this.password);
      if (this.active) { this.backups = list; }
    } catch (error) {
      if (this.active) { this.message = (error as Error).message || '无法读取备份列表'; }
    } finally {
      if (this.active) { this.loadingList = false; }
    }
  }

  private async uploadNow(): Promise<void> {
    if (this.busy) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) { return; }
    this.busy = true;
    this.message = '正在上传备份…';
    try {
      const config = this.currentConfig();
      await WebDavClient.shared.saveConfig(context, config, this.password);
      const name = await WebDavClient.shared.uploadBackup(context, config, this.password);
      if (this.active) { this.message = `已上传备份 ${name}`; }
      await this.refreshList();
    } catch (error) {
      if (this.active) { this.message = (error as Error).message || '上传未完成，请重试'; }
    } finally {
      if (this.active) { this.busy = false; }
    }
  }

  private async restoreFile(item: WebDavBackupFile): Promise<void> {
    if (this.busy) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) { return; }
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: '从 WebDAV 恢复备份？',
        message: `将下载「${item.name}」并合并书籍、书签与阅读记录，现有书籍与进度会保留。`,
        confirmText: '开始恢复',
        cancelText: '取消'
      });
      if (!confirmed) { return; }
      this.busy = true;
      this.message = '正在下载并恢复备份…';
      const result = await WebDavClient.shared.downloadAndRestore(context, this.currentConfig(), this.password, item.name);
      if (this.active) {
        this.message = `已恢复 ${result.added} 本书，保留 ${result.duplicates} 本已有书籍。`;
      }
    } catch (error) {
      if (this.active) { this.message = (error as Error).message || '恢复未完成，请重试'; }
    } finally {
      if (this.active) { this.busy = false; }
    }
  }

  private async removeFile(item: WebDavBackupFile): Promise<void> {
    if (this.busy) { return; }
    try {
      const confirmed = await AppConfirm.ask(this.getUIContext(), {
        title: '删除服务器上的备份？',
        message: `确认从 WebDAV 服务器删除「${item.name}」？此操作不可撤销。`,
        confirmText: '删除',
        cancelText: '取消',
        destructive: true
      });
      if (!confirmed) { return; }
      this.busy = true;
      await WebDavClient.shared.deleteBackup(this.currentConfig(), this.password, item.name);
      if (this.active) { this.message = `已删除备份 ${item.name}`; }
      await this.refreshList();
    } catch (error) {
      if (this.active) { this.message = (error as Error).message || '删除失败，请重试'; }
    } finally {
      if (this.active) { this.busy = false; }
    }
  }

  build() {
    AppPage({ title: 'WebDAV 备份', contentInsetOverride: this.contentInset }) {
      Column({ space: Spacing.lg }) {
          Column({ space: Spacing.md }) {
            SectionHeader({ title: '服务器设置' })
            Column({ space: Spacing.md }) {
              TextInput({ placeholder: '服务器地址，如 https://dav.example.com/dav', text: this.serverUrl })
                .height(Size.search).fontSize(Type.body).backgroundColor(Palette.bg).borderRadius(Spacing.md)
                .enabled(!this.busy).onChange((value: string) => { this.serverUrl = value; })
              TextInput({ placeholder: '用户名', text: this.username })
                .height(Size.search).fontSize(Type.body).backgroundColor(Palette.bg).borderRadius(Spacing.md)
                .enabled(!this.busy).onChange((value: string) => { this.username = value; })
              TextInput({ placeholder: '密码或应用专用密码', text: this.password }).type(InputType.Password)
                .height(Size.search).fontSize(Type.body).backgroundColor(Palette.bg).borderRadius(Spacing.md)
                .enabled(!this.busy).onChange((value: string) => { this.password = value; })
              TextInput({ placeholder: '备份目录（默认 OrigoX）', text: this.remoteDir })
                .height(Size.search).fontSize(Type.body).backgroundColor(Palette.bg).borderRadius(Spacing.md)
                .enabled(!this.busy).onChange((value: string) => { this.remoteDir = value; })
              Row({ space: Spacing.sm }) {
                Button('保存配置').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
                  .enabled(!this.busy).onClick(() => { void this.saveAndTest(false); })
                Button('测试连接').buttonStyle(ButtonStyleMode.NORMAL).layoutWeight(1).height(Size.minimumTouch)
                  .enabled(!this.busy).onClick(() => { void this.saveAndTest(true); })
              }.width('100%')
              Button(this.busy ? '正在处理…' : '立即备份到 WebDAV').buttonStyle(ButtonStyleMode.EMPHASIZED)
                .width('100%').height(Size.minimumTouch).enabled(!this.busy)
                .onClick(() => { void this.uploadNow(); })
            }.width('100%').padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
          }.width('100%')

          if (this.message.length > 0) {
            Text(this.message).fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
          }

          Column({ space: Spacing.sm }) {
            SectionHeader({
              title: '服务器备份',
              actionLabel: this.loadingList ? '刷新中…' : '刷新',
              onAction: () => { void this.refreshList(); }
            })
            if (this.backups.length === 0) {
              Text(this.loadingList ? '正在加载…' : '暂无备份')
                .fontSize(Type.label).fontColor(Palette.textSecondary).width('100%')
                .padding(Spacing.lg).backgroundColor(Palette.surface).borderRadius(Radius.card)
            } else {
              Column({ space: Spacing.sm }) {
                ForEach(this.backups, (item: WebDavBackupFile) => {
                  Row({ space: Spacing.sm }) {
                    Column({ space: Spacing.xs }) {
                      Text(item.name).fontSize(Type.label).fontWeight(FontWeight.Medium).fontColor(Palette.textPrimary)
                        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(`${CacheCleaner.formatBytes(item.size)}${item.lastModified ? ' · ' + item.lastModified : ''}`)
                        .fontSize(Type.caption).fontColor(Palette.textTertiary).maxLines(1)
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                    Button('恢复').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.accent)
                      .enabled(!this.busy).onClick(() => { void this.restoreFile(item); })
                    Button('删除').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(Palette.warning)
                      .enabled(!this.busy).onClick(() => { void this.removeFile(item); })
                  }.width('100%').padding(Spacing.md).backgroundColor(Palette.surface).borderRadius(Radius.card)
                }, (item: WebDavBackupFile) => item.name)
              }.width('100%')
            }
          }.width('100%')
      }.width('100%')
    }
  }
}
