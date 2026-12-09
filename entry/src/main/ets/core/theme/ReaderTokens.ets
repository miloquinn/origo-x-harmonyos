export class ReaderType {
  static readonly imageHeight: number = 220;
  static readonly defaultSize: number = 20;
  static readonly title: number = 18;
  static readonly heading: number = 24;
  static readonly paragraphGap: number = 10;
  static readonly min: number = 16;
  static readonly max: number = 28;
  static readonly step: number = 2;
  static readonly lineHeightRatio: number = 1.8;
}

export class ReaderMotion {
  static readonly commitFraction: number = 0.3;
  static readonly flingVelocity: number = 320;
  static readonly rubberFraction: number = 0.07;
  static readonly rubberResistance: number = 2.2;
  static readonly panDistance: number = 8;
  static readonly tapEdgeFraction: number = 0.3;
}

export class ReaderLayoutLimits {
  static readonly defaultLineHeight: number = 1.75;
  static readonly defaultParagraphGap: number = 10;
  static readonly defaultLetterSpacing: number = 0;
  static readonly defaultHorizontalMargin: number = 18;
  static readonly defaultTopMargin: number = 4;
  static readonly defaultBottomMargin: number = 0;
  static readonly defaultFontWeight: number = 400;
  static readonly defaultParagraphIndent: number = 0;
  static readonly defaultTextJustify: number = 0;
  static readonly defaultShowInfoBar: number = 1;
  static readonly infoBarHeight: number = 24;
  static readonly minLineHeight: number = 1.2;
  static readonly maxLineHeight: number = 2.4;
  static readonly lineHeightStep: number = 0.05;
  static readonly maxParagraphGap: number = 32;
  static readonly maxLetterSpacing: number = 4;
  static readonly letterSpacingStep: number = 0.5;
  static readonly maxHorizontalMargin: number = 72;
  static readonly maxVerticalMargin: number = 80;
  static readonly marginStep: number = 2;
}
