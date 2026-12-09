import { AppEnv } from '../../app/AppEnv';
import { Motion, ReaderLayoutLimits, ReaderMotion, ReaderType, Size, Spacing, Type } from '../../core/theme/Tokens';
import { NativeUI } from '../../core/theme/NativeUI';
import { ReaderLeaf, ReaderPagination } from './ReaderPagination';
import { ReaderLeafView } from './ReaderLeafView';
import { ReaderPageMotion } from './ReaderPageMotion';
import { ReaderSession } from './ReaderSession';
import { ReaderPalette, ReaderThemes } from '../../core/theme/ReaderThemes';
import { FontCatalog } from '../../core/fonts/FontCatalog';

@ComponentV2
export struct ReaderPagedSurface {
  @Param vm: ReaderSession = new ReaderSession();
  @Param fontFamily: string = FontCatalog.systemFamily;
  @Param palette: ReaderPalette = ReaderThemes.day;
  @Param contiguousChapters: boolean = false;
  @Param chromeVisible: boolean = false;
  @Event onToggleChrome: () => void = () => {};
  @Event onPreviousChapter: () => void = () => {};
  @Event onNextChapter: () => void = () => {};
  @Local current: ReaderLeaf | undefined = undefined;
  @Local previous: ReaderLeaf | undefined = undefined;
  @Local next: ReaderLeaf | undefined = undefined;
  @Local viewportWidth: number = 0;
  @Local viewportHeight: number = 0;
  @Local delta: number = 0;
  @Local busy: boolean = true;
  @Local failure: string = '';
  private paginator: ReaderPagination | undefined = undefined;
  private epoch: number = 0;
  private moving: boolean = false;
  private dragging: boolean = false;

  aboutToDisappear(): void {
    this.epoch++;
    this.paginator?.dispose();
  }

  @Monitor('vm.fontSize', 'vm.document', 'vm.layoutRevision', 'fontFamily')
  layoutChanged(): void { this.prepare(true); }

  @Monitor('vm.seekRevision')
  locationChanged(): void { this.prepare(false); }

  @Monitor('vm.turnMode')
  modeChanged(): void {
    // Cancel a settling gesture before swapping transition geometry.
    this.prepare(false);
  }

  private topInset(): number { return AppEnv.topAvoidVp + this.vm.layout.topMargin; }
  private bottomInset(): number {
    const infoBar = this.vm.layout.showInfoBar > 0 ? ReaderLayoutLimits.infoBarHeight : 0;
    return AppEnv.safeBottomVp + this.vm.layout.bottomMargin + infoBar;
  }

  private resized(width: number, height: number): void {
    if (width === this.viewportWidth && height === this.viewportHeight) { return; }
    this.viewportWidth = width;
    this.viewportHeight = height;
    this.prepare(true);
  }

  private async prepare(reset: boolean): Promise<void> {
    if (!this.vm.document) {
      this.current = undefined;
      this.previous = undefined;
      this.next = undefined;
      this.busy = false;
      this.failure = '';
      return;
    }
    if (this.viewportWidth <= 0 || this.viewportHeight <= 0) { return; }
    const token = ++this.epoch;
    this.dragging = false;
    this.moving = false;
    this.delta = 0;
    this.busy = true;
    this.failure = '';
    if (reset || !this.paginator) {
      this.paginator?.dispose();
      const fontSize = this.vm.fontSize;
      const contentWidth = this.viewportWidth - this.vm.layout.horizontalMargin * 2;
      const lineHeight = this.vm.layout.lineHeight;
      const letterSpacing = this.vm.layout.letterSpacing;
      const fontWeight = this.vm.layout.fontWeight;
      const fontFamily = this.fontFamily;
      const paragraphIndent = this.vm.layout.paragraphIndent;
      const textJustify = this.vm.layout.textJustify > 0;
      const ui = this.getUIContext();
      this.paginator = new ReaderPagination(this.vm.document,
        this.viewportHeight - this.topInset() - this.bottomInset(),
        (text: string, heading: boolean, indent: boolean = false): number => {
          const measured = ui.getMeasureUtils().measureTextSize({
            textContent: text, constraintWidth: `${contentWidth}vp`,
            fontSize: heading ? Math.max(ReaderType.heading, fontSize) : fontSize,
            fontWeight: heading ? Math.max(FontWeight.Medium, fontWeight) : fontWeight,
            fontFamily,
            lineHeight: `${fontSize * lineHeight}vp`, letterSpacing: `${letterSpacing}vp`,
            textIndent: !heading && indent && paragraphIndent > 0 ? `${fontSize * paragraphIndent}vp` : 0,
            textAlign: heading ? TextAlign.Start : (textJustify ? TextAlign.JUSTIFY : TextAlign.Start)
          });
          return ui.px2vp(Number(measured.height));
        }, this.vm.layout.paragraphGap);
    }
    const paginator = this.paginator;
    try {
      const leaf = await paginator.locate(this.vm.readOffset);
      await this.present(leaf, paginator, token);
    } catch (error) {
      if (token !== this.epoch) { return; }
      this.failure = (error as Error).message || '页面排版失败，请重试';
      this.busy = false;
    }
  }

  private async present(leaf: ReaderLeaf, paginator: ReaderPagination, token: number): Promise<void> {
    // Keep page data stable throughout a gesture. Neighbours are prepared before input is enabled.
    const previous = await paginator.neighbour(leaf, -1);
    const next = await paginator.neighbour(leaf, 1);
    const count = await paginator.count(leaf.chapterIndex);
    if (token !== this.epoch) { return; }
    this.current = leaf;
    this.previous = previous;
    this.next = next;
    this.delta = 0;
    this.vm.updatePagedPosition(leaf.offset, leaf.lastParagraph, next === undefined, leaf.pageIndex + 1, count);
    this.busy = false;
    this.moving = false;
  }

  private drag(event: GestureEvent): void {
    if (!this.dragging || this.busy || this.moving) { return; }
    const neighbour = event.offsetX < 0 ? this.next : this.previous;
    this.delta = ReaderPageMotion.drag(event.offsetX, this.viewportWidth, neighbour !== undefined);
  }

  private finish(velocity: number, cancel: boolean = false): void {
    if (!this.dragging) { return; }
    this.dragging = false;
    const direction: -1 | 0 | 1 = this.delta < 0 ? -1 : this.delta > 0 ? 1 : 0;
    const neighbour = direction < 0 ? this.next : this.previous;
    if (!neighbour && this.contiguousChapters && !cancel && direction !== 0 &&
      (velocity * direction >= ReaderMotion.flingVelocity || Math.abs(this.delta) >= ReaderMotion.panDistance * 2.5)) {
      this.delta = 0;
      this.moving = false;
      if (direction < 0) { this.onNextChapter(); } else { this.onPreviousChapter(); }
      return;
    }
    const commit = !cancel && ReaderPageMotion.commits(this.delta, velocity, this.viewportWidth, neighbour !== undefined);
    this.settle(commit ? neighbour : undefined);
  }

  private settle(target: ReaderLeaf | undefined): void {
    if (this.moving || this.busy) { return; }
    this.moving = true;
    const token = this.epoch;
    const destination = target ? (target.offset > (this.current?.offset ?? 0) ? -this.viewportWidth : this.viewportWidth) : 0;
    this.getUIContext().animateTo({ duration: Motion.pageDuration, curve: NativeUI.spring(),
      onFinish: () => {
        if (token !== this.epoch) { return; }
        if (target && this.paginator) {
          this.busy = true;
          this.present(target, this.paginator, token).catch((error: Error) => {
            if (token !== this.epoch) { return; }
            this.delta = 0;
            this.failure = error.message;
            this.busy = false;
            this.moving = false;
          });
        } else {
          this.delta = 0;
          this.moving = false;
        }
      }
    }, () => { this.delta = destination; });
  }

  private tap(x: number): void {
    if (this.busy || this.moving || this.dragging) { return; }
    if (this.chromeVisible) {
      this.onToggleChrome();
      return;
    }
    if (x < this.viewportWidth * ReaderMotion.tapEdgeFraction) {
      if (this.previous) { this.settle(this.previous); }
      else if (this.contiguousChapters) { this.onPreviousChapter(); }
    } else if (x > this.viewportWidth * (1 - ReaderMotion.tapEdgeFraction)) {
      if (this.next) { this.settle(this.next); }
      else if (this.contiguousChapters) { this.onNextChapter(); }
    } else { this.onToggleChrome(); }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      ReaderLeafView({ page: this.next, pageToken: this.vm.documentRevision, fontSize: this.vm.fontSize,
        fontFamily: this.fontFamily, palette: this.palette,
        topInset: this.topInset(), bottomInset: this.bottomInset(), horizontalMargin: this.vm.layout.horizontalMargin,
        lineHeight: this.vm.layout.lineHeight, paragraphGap: this.vm.layout.paragraphGap,
        letterSpacing: this.vm.layout.letterSpacing, fontWeight: this.vm.layout.fontWeight,
        paragraphIndent: this.vm.layout.paragraphIndent, textJustify: this.vm.layout.textJustify > 0 })
        .translate({ x: ReaderPageMotion.next(this.vm.turnMode, this.delta, this.viewportWidth) })
        .visibility(this.next && this.delta < 0 ? Visibility.Visible : Visibility.Hidden)
        .accessibilityLevel('no-hide-descendants')
      ReaderLeafView({ page: this.current, pageToken: this.vm.documentRevision, fontSize: this.vm.fontSize,
        fontFamily: this.fontFamily, palette: this.palette,
        topInset: this.topInset(), bottomInset: this.bottomInset(), horizontalMargin: this.vm.layout.horizontalMargin,
        lineHeight: this.vm.layout.lineHeight, paragraphGap: this.vm.layout.paragraphGap,
        letterSpacing: this.vm.layout.letterSpacing, fontWeight: this.vm.layout.fontWeight,
        paragraphIndent: this.vm.layout.paragraphIndent, textJustify: this.vm.layout.textJustify > 0 })
        .translate({ x: ReaderPageMotion.current(this.vm.turnMode, this.delta, this.previous !== undefined) })
      ReaderLeafView({ page: this.previous, pageToken: this.vm.documentRevision, fontSize: this.vm.fontSize,
        fontFamily: this.fontFamily, palette: this.palette,
        topInset: this.topInset(), bottomInset: this.bottomInset(), horizontalMargin: this.vm.layout.horizontalMargin,
        lineHeight: this.vm.layout.lineHeight, paragraphGap: this.vm.layout.paragraphGap,
        letterSpacing: this.vm.layout.letterSpacing, fontWeight: this.vm.layout.fontWeight,
        paragraphIndent: this.vm.layout.paragraphIndent, textJustify: this.vm.layout.textJustify > 0 })
        .translate({ x: ReaderPageMotion.previous(this.vm.turnMode, this.delta, this.viewportWidth) })
        .visibility(this.previous && this.delta > 0 ? Visibility.Visible : Visibility.Hidden)
        .accessibilityLevel('no-hide-descendants')
      if (this.busy && !this.current) {
        LoadingProgress().width(Size.iconButton).height(Size.iconButton)
          .position({ x: (this.viewportWidth - Size.iconButton) / 2, y: (this.viewportHeight - Size.iconButton) / 2 })
      }
      if (this.failure) {
        Column({ space: Spacing.lg }) {
          Text(this.failure).fontSize(Type.body).fontColor(this.palette.secondaryText)
          Button('重试').backgroundColor(this.palette.accent).fontColor(this.palette.onAccent)
            .onClick(() => this.prepare(true))
        }.width('100%').height('100%').justifyContent(FlexAlign.Center).padding(Spacing.xl)
          .backgroundColor(this.palette.background)
      }
    }.width('100%').height('100%').backgroundColor(this.palette.background).clip(true)
      .onSizeChange((_old: SizeOptions, size: SizeOptions) => this.resized(Number(size.width), Number(size.height)))
      .onClick((event: ClickEvent) => this.tap(event.x))
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: ReaderMotion.panDistance })
        .onActionStart((event: GestureEvent) => {
          if (this.chromeVisible || this.busy || this.moving || this.failure) { return; }
          this.dragging = true;
          this.drag(event);
        })
        .onActionUpdate((event: GestureEvent) => this.drag(event))
        .onActionEnd((event: GestureEvent) => this.finish(event.velocityX))
        .onActionCancel(() => this.finish(0, true)))
  }
}
