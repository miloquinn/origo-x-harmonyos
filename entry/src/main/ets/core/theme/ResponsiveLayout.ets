/** Sizes are in vp and follow the current window, including split screen. */
export class ResponsiveLayout {
  /**
   * Latest window size, written by the shell (Index) on resize. core cannot import app,
   * so the shell pushes the value down instead of core reading it upward.
   */
  private static currentWidth: number = 0;
  private static currentHeight: number = 0;
  private static currentTopAvoid: number = 0;
  private static currentBottomAvoid: number = 0;
  static updateWindow(width: number, height: number): void {
    ResponsiveLayout.currentWidth = width;
    ResponsiveLayout.currentHeight = height;
  }
  static updateAvoidArea(topVp: number, bottomVp: number): void {
    ResponsiveLayout.currentTopAvoid = Number.isFinite(topVp) && topVp > 0 ? topVp : 0;
    ResponsiveLayout.currentBottomAvoid = Number.isFinite(bottomVp) && bottomVp > 0 ? bottomVp : 0;
  }
  static get windowWidth(): number { return ResponsiveLayout.currentWidth; }
  static get windowHeight(): number { return ResponsiveLayout.currentHeight; }
  static get topAvoidVp(): number { return ResponsiveLayout.currentTopAvoid; }
  static get safeBottomVp(): number {
    return ResponsiveLayout.currentBottomAvoid > 0 ? Math.max(ResponsiveLayout.currentBottomAvoid, 28) : 0;
  }
  static readonly wide: number = 600;
  static readonly shelfMax: number = 1280;
  static readonly discoverMax: number = 880;
  static readonly statsMax: number = 960;
  static readonly settingsMax: number = 720;
  static readonly readerMax: number = 720;
  static readonly tabsMax: number = 480;

  static isWideLayout(windowWidth: number, windowHeight: number): boolean {
    if (!Number.isFinite(windowWidth) || !Number.isFinite(windowHeight)) { return false; }
    if (windowWidth < ResponsiveLayout.wide || windowHeight <= 0) { return false; }
    return windowWidth > windowHeight;
  }

  private static width(windowWidth: number): number {
    return Number.isFinite(windowWidth) && windowWidth > 0 ? windowWidth : 360;
  }

  static inset(windowWidth: number, contentMax: number): number {
    const width = ResponsiveLayout.width(windowWidth);
    return Math.max(width >= ResponsiveLayout.wide ? 24 : 16, (width - contentMax) / 2);
  }

  static shelfGap(windowWidth: number): number {
    return ResponsiveLayout.width(windowWidth) >= ResponsiveLayout.wide ? 20 : 12;
  }

  static shelfColumns(windowWidth: number): number {
    const width = ResponsiveLayout.width(windowWidth);
    if (width < ResponsiveLayout.wide) { return 3; }
    const content = width - ResponsiveLayout.inset(width, ResponsiveLayout.shelfMax) * 2;
    return Math.max(4, Math.min(8, Math.ceil((content + ResponsiveLayout.shelfGap(width)) / (180 + ResponsiveLayout.shelfGap(width)))));
  }

  static tabsWidth(windowWidth: number): number {
    return Math.min(ResponsiveLayout.tabsMax, Math.max(0, ResponsiveLayout.width(windowWidth) - 32));
  }

  static readerWidth(windowWidth: number, horizontalMargin: number): number {
    return Math.min(ResponsiveLayout.width(windowWidth), ResponsiveLayout.readerMax + horizontalMargin * 2);
  }

  static readerInset(windowWidth: number, horizontalMargin: number): number {
    return Math.max(horizontalMargin, (ResponsiveLayout.width(windowWidth) - ResponsiveLayout.readerMax) / 2);
  }

  /**
   * Half-sheet height. Phones cap at half the window so the page behind stays readable
   * while adjusting it; tablets get 75%. Mirrors the Flutter sheet geometry.
   */
  static sheetHeightPx(windowWidth: number, windowHeight: number): number {
    const height = Number.isFinite(windowHeight) && windowHeight > 0 ? windowHeight : 640;
    const shortest = Math.min(ResponsiveLayout.width(windowWidth), height);
    return Math.round(height * (shortest >= 600 ? 0.75 : 0.5));
  }

  static sheetHeight(windowWidth: number, windowHeight: number): string {
    return `${ResponsiveLayout.sheetHeightPx(windowWidth, windowHeight)}vp`;
  }
}
