@ObservedV2
class WindowInsets {
  @Trace top: number = 0;
  @Trace bottom: number = 0;
}

/** Window insets stay observable when rotating or entering split screen. */
export class AppEnv {
  private static insets: WindowInsets = new WindowInsets();
  /** 状态栏高度（vp），页面顶部避让用 */
  static get topAvoidVp(): number { return AppEnv.insets.top; }
  static set topAvoidVp(value: number) { AppEnv.insets.top = value; }
  /** 底部导航指示条高度（vp），悬浮控件底部避让用 */
  static get bottomAvoidVp(): number { return AppEnv.insets.bottom; }
  static set bottomAvoidVp(value: number) { AppEnv.insets.bottom = value; }
  /** 存在系统底部导航条时，确保避让高度满足鸿蒙 UX 规范的 28vp 下限 */
  static get safeBottomVp(): number {
    return AppEnv.insets.bottom > 0 ? Math.max(AppEnv.insets.bottom, 28) : 0;
  }
}
