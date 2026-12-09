import { ReaderLayoutLimits } from '../theme/Tokens';

export enum ReaderLayoutField {
  LineHeight = 'lineHeight', ParagraphGap = 'paragraphGap', LetterSpacing = 'letterSpacing',
  HorizontalMargin = 'horizontalMargin', TopMargin = 'topMargin', BottomMargin = 'bottomMargin',
  FontWeight = 'fontWeight', ParagraphIndent = 'paragraphIndent', TextJustify = 'textJustify',
  ShowInfoBar = 'showInfoBar'
}

interface LayoutSnapshot {
  lineHeight: number;
  paragraphGap: number;
  letterSpacing: number;
  horizontalMargin: number;
  topMargin: number;
  bottomMargin: number;
  fontWeight: number;
  paragraphIndent?: number;
  textJustify?: number;
  showInfoBar?: number;
}

@ObservedV2
export class ReaderLayout {
  @Trace lineHeight: number = ReaderLayoutLimits.defaultLineHeight;
  @Trace paragraphGap: number = ReaderLayoutLimits.defaultParagraphGap;
  @Trace letterSpacing: number = ReaderLayoutLimits.defaultLetterSpacing;
  @Trace horizontalMargin: number = ReaderLayoutLimits.defaultHorizontalMargin;
  @Trace topMargin: number = ReaderLayoutLimits.defaultTopMargin;
  @Trace bottomMargin: number = ReaderLayoutLimits.defaultBottomMargin;
  @Trace fontWeight: number = ReaderLayoutLimits.defaultFontWeight;
  @Trace paragraphIndent: number = ReaderLayoutLimits.defaultParagraphIndent;
  @Trace textJustify: number = ReaderLayoutLimits.defaultTextJustify;
  @Trace showInfoBar: number = ReaderLayoutLimits.defaultShowInfoBar;

  set(field: ReaderLayoutField, value: number): void {
    if (!Number.isFinite(value)) { return; }
    switch (field) {
      case ReaderLayoutField.LineHeight:
        this.lineHeight = Math.max(ReaderLayoutLimits.minLineHeight, Math.min(ReaderLayoutLimits.maxLineHeight, value)); break;
      case ReaderLayoutField.ParagraphGap:
        this.paragraphGap = Math.max(0, Math.min(ReaderLayoutLimits.maxParagraphGap, value)); break;
      case ReaderLayoutField.LetterSpacing:
        this.letterSpacing = Math.max(0, Math.min(ReaderLayoutLimits.maxLetterSpacing, value)); break;
      case ReaderLayoutField.HorizontalMargin:
        this.horizontalMargin = Math.max(0, Math.min(ReaderLayoutLimits.maxHorizontalMargin, value)); break;
      case ReaderLayoutField.TopMargin:
        this.topMargin = Math.max(0, Math.min(ReaderLayoutLimits.maxVerticalMargin, value)); break;
      case ReaderLayoutField.BottomMargin:
        this.bottomMargin = Math.max(0, Math.min(ReaderLayoutLimits.maxVerticalMargin, value)); break;
      case ReaderLayoutField.FontWeight:
        this.fontWeight = value >= 700 ? 700 : value >= 500 ? 500 : 400; break;
      case ReaderLayoutField.ParagraphIndent:
        this.paragraphIndent = value >= 2 ? 2 : 0; break;
      case ReaderLayoutField.TextJustify:
        this.textJustify = value >= 1 ? 1 : 0; break;
      case ReaderLayoutField.ShowInfoBar:
        this.showInfoBar = value >= 1 ? 1 : 0; break;
    }
  }

  reset(): void {
    this.lineHeight = ReaderLayoutLimits.defaultLineHeight;
    this.paragraphGap = ReaderLayoutLimits.defaultParagraphGap;
    this.letterSpacing = ReaderLayoutLimits.defaultLetterSpacing;
    this.horizontalMargin = ReaderLayoutLimits.defaultHorizontalMargin;
    this.topMargin = ReaderLayoutLimits.defaultTopMargin;
    this.bottomMargin = ReaderLayoutLimits.defaultBottomMargin;
    this.fontWeight = ReaderLayoutLimits.defaultFontWeight;
    this.paragraphIndent = ReaderLayoutLimits.defaultParagraphIndent;
    this.textJustify = ReaderLayoutLimits.defaultTextJustify;
    this.showInfoBar = ReaderLayoutLimits.defaultShowInfoBar;
  }

  serialize(): string {
    const snapshot: LayoutSnapshot = {
      lineHeight: this.lineHeight, paragraphGap: this.paragraphGap, letterSpacing: this.letterSpacing,
      horizontalMargin: this.horizontalMargin, topMargin: this.topMargin, bottomMargin: this.bottomMargin,
      fontWeight: this.fontWeight, paragraphIndent: this.paragraphIndent, textJustify: this.textJustify,
      showInfoBar: this.showInfoBar
    };
    return JSON.stringify(snapshot);
  }

  static restore(stored: string): ReaderLayout {
    const layout = new ReaderLayout();
    try {
      const snapshot = JSON.parse(stored) as LayoutSnapshot;
      layout.set(ReaderLayoutField.LineHeight, snapshot.lineHeight);
      layout.set(ReaderLayoutField.ParagraphGap, snapshot.paragraphGap);
      layout.set(ReaderLayoutField.LetterSpacing, snapshot.letterSpacing);
      layout.set(ReaderLayoutField.HorizontalMargin, snapshot.horizontalMargin);
      layout.set(ReaderLayoutField.TopMargin, snapshot.topMargin);
      layout.set(ReaderLayoutField.BottomMargin, snapshot.bottomMargin);
      layout.set(ReaderLayoutField.FontWeight, snapshot.fontWeight);
      if (snapshot.paragraphIndent !== undefined) {
        layout.set(ReaderLayoutField.ParagraphIndent, snapshot.paragraphIndent);
      }
      if (snapshot.textJustify !== undefined) {
        layout.set(ReaderLayoutField.TextJustify, snapshot.textJustify);
      }
      if (snapshot.showInfoBar !== undefined) {
        layout.set(ReaderLayoutField.ShowInfoBar, snapshot.showInfoBar);
      }
    } catch (_error) {
      // An invalid optional preference must not make the local library inaccessible.
    }
    return layout;
  }
}
