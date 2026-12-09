import { Palette, Size, Spacing, Type } from '../../theme/Tokens';
import { EmptyStateCard } from '../EmptyStateCard';

export type AsyncViewState = 'loading' | 'empty' | 'error' | 'offline' | 'content';

/**
 * Shared five-state view container for loading, empty, error, offline, and content states.
 */
@ComponentV2
export struct AsyncStateView {
  @Param state: AsyncViewState = 'content';
  @Param loadingText: string = '正在加载…';
  @Param emptyIcon: Resource = $r('sys.symbol.bookshelf');
  @Param emptyTitle: string = '暂无内容';
  @Param emptyMessage: string = '';
  @Param primaryLabel: string = '';
  @Param errorTitle: string = '加载失败';
  @Param errorMessage: string = '';
  @Event onRetry: () => void = () => {};
  @Event onPrimary: () => void = () => {};
  @BuilderParam content: () => void = this.emptyBuilder;

  @Builder
  private emptyBuilder() {}

  build() {
    if (this.state === 'loading') {
      Column({ space: Spacing.md }) {
        LoadingProgress()
          .width(Size.iconButton)
          .height(Size.iconButton)
          .color(Palette.accent)
        if (this.loadingText) {
          Text(this.loadingText)
            .fontSize(Type.label)
            .fontColor(Palette.textSecondary)
        }
      }
      .width('100%')
      .padding({ top: Spacing.xxl * 2, bottom: Spacing.xxl * 2 })
      .alignItems(HorizontalAlign.Center)
    } else if (this.state === 'empty') {
      EmptyStateCard({
        icon: this.emptyIcon,
        title: this.emptyTitle,
        message: this.emptyMessage,
        primaryLabel: this.primaryLabel,
        onPrimary: () => this.onPrimary()
      })
    } else if (this.state === 'error' || this.state === 'offline') {
      EmptyStateCard({
        icon: this.state === 'offline' ? $r('sys.symbol.wifi_slash') : $r('sys.symbol.exclamationmark_circle'),
        title: this.state === 'offline' ? '当前处于离线状态' : this.errorTitle,
        message: this.errorMessage || (this.state === 'offline' ? '请检查网络连接后重试' : ''),
        primaryLabel: '重试',
        onPrimary: () => this.onRetry()
      })
    } else {
      this.content()
    }
  }
}
