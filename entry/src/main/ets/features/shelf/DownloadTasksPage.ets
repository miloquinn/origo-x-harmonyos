import { Palette, Radius, Spacing, Size, Type } from '../../core/theme/Tokens';
import { AppEnv } from '../../app/AppEnv';
import { EmptyStateCard } from '../../core/widgets/EmptyStateCard';
import { DownloadQueue, DownloadTask } from '../../core/library/DownloadQueue';
import { AppPage } from '../../core/widgets/page/AppPage';

/** Route name of the page. pages/Index.ets maps it to `DownloadTasksPage` in its navDestination builder. */
export const DownloadTasksRouteName: string = 'downloadTasks';

@ComponentV2
struct DownloadTaskRow {
  @Param @Require task: DownloadTask = new DownloadTask('dl-none',
    { title: '', kind: 'source', total: 0, run: (): Promise<string> => Promise.resolve('') });
  @Local queue: DownloadQueue = DownloadQueue.shared;

  private detail(): string {
    if (this.task.message) { return this.task.message; }
    return this.task.total > 0 ? `${this.task.completed} / ${this.task.total}` : '';
  }

  private stateColor(): ResourceColor {
    if (this.task.state === 'failed') { return Palette.warning; }
    return this.task.state === 'completed' ? Palette.accent : Palette.textSecondary;
  }

  build() {
    Column({ space: Spacing.xs }) {
      Row({ space: Spacing.sm }) {
        Text(this.task.title).fontSize(Type.body).fontColor(Palette.textPrimary).layoutWeight(1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(DownloadQueue.label(this.task.state)).fontSize(Type.caption).fontColor(this.stateColor())
      }.width('100%')
      Progress({ value: this.task.progress * 100, total: 100, type: ProgressType.Linear })
        .color(Palette.accent).backgroundColor(Palette.surfaceAlt).width('100%')
      Row({ space: Spacing.xs }) {
        Text(this.detail()).fontSize(Type.caption).fontColor(Palette.textTertiary).layoutWeight(1).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.task.state === 'running') {
          this.action('暂停', Palette.accent, () => { this.queue.pause(this.task.id); })
        } else if (this.task.state === 'paused') {
          this.action('继续', Palette.accent, () => { this.queue.resume(this.task.id); })
        } else if (this.task.state === 'failed' || this.task.state === 'cancelled') {
          this.action('重试', Palette.accent, () => { this.queue.retry(this.task.id); })
        }
        if (this.task.state === 'queued' || this.task.state === 'running' || this.task.state === 'paused') {
          this.action('取消', Palette.textSecondary, () => { this.queue.cancel(this.task.id); })
        } else {
          this.action('移除', Palette.textSecondary, () => { this.queue.remove(this.task.id); })
        }
      }.width('100%').justifyContent(FlexAlign.End)
    }.width('100%').padding(Spacing.md).backgroundColor(Palette.surface).borderRadius(Radius.card)
      .accessibilityGroup(true)
      .accessibilityText(`${this.task.title}，${DownloadQueue.label(this.task.state)}`)
  }

  @Builder
  action(label: string, color: ResourceColor, run: () => void) {
    Button(label).buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(color).height(Size.iconButton)
      .onClick(run)
  }
}

/** The task list. Outside Navigation it brings its own title and close control. */
@ComponentV2
export struct DownloadTasksView {
  @Param contentInset: number = Spacing.xl;
  /** Set when shown as a modal cover, before the route is registered. */
  @Param embedded: boolean = false;
  @Event onClose: () => void = () => {};
  @Local queue: DownloadQueue = DownloadQueue.shared;

  build() {
    Scroll() {
      Column({ space: Spacing.md }) {
        if (this.embedded) {
          Row() {
            Text('下载任务').fontSize(Type.pageTitle).fontWeight(FontWeight.Bold).fontColor(Palette.textPrimary)
              .layoutWeight(1)
            Button('关闭').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
              .height(Size.minimumTouch).onClick(() => this.onClose())
          }.width('100%')
        }
        Row({ space: Spacing.md }) {
          Text(`${this.queue.activeCount} 个进行中 · ${this.queue.finishedCount} 个已完成`).fontSize(Type.caption)
            .fontColor(Palette.textSecondary).layoutWeight(1)
          Button('清空已完成').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(Type.label).fontColor(Palette.accent)
            .height(Size.iconButton).enabled(this.queue.tasks.length > this.queue.activeCount)
            .onClick(() => this.queue.clearCompleted())
        }.width('100%')
        if (this.queue.tasks.length === 0) {
          EmptyStateCard({
            icon: $r('sys.symbol.arrow_down_circle'),
            title: '没有下载任务',
            message: '从书源离线保存书籍后，会显示在这里。'
          })
        }
        ForEach(this.queue.tasks.slice().reverse(), (task: DownloadTask) => {
          DownloadTaskRow({ task: task })
        }, (task: DownloadTask) => task.id)
      }.width('100%').padding({
        left: this.contentInset, right: this.contentInset,
        top: this.embedded ? AppEnv.topAvoidVp + Spacing.sm : Spacing.md,
        bottom: AppEnv.safeBottomVp + Spacing.lg
      })
    }.height('100%').width('100%').align(Alignment.TopStart).edgeEffect(EdgeEffect.Spring).scrollBar(BarState.Off)
      .backgroundColor(Palette.bg)
  }
}

/** Download task page for the Navigation stack. It takes no route parameter. */
@ComponentV2
export struct DownloadTasksPage {
  @Param contentInset: number = Spacing.xl;

  build() {
    AppPage({ title: '下载任务', scrollable: false, edgeToEdgeContent: true, contentInsetOverride: this.contentInset }) {
      DownloadTasksView({ contentInset: this.contentInset }).padding({ top: Size.navigationCompact })
    }
  }
}
