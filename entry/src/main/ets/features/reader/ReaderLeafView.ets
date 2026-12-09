import { ReaderType } from '../../core/theme/Tokens';
import { ReaderFragment, ReaderLeaf } from './ReaderPagination';
import { ReaderPalette, ReaderThemes } from '../../core/theme/ReaderThemes';
import { FontCatalog } from '../../core/fonts/FontCatalog';

/** A page is a native component so replacing its @Param also replaces its text nodes. */
@ComponentV2
export struct ReaderLeafView {
  @Param page: ReaderLeaf | undefined = undefined;
  @Param pageToken: number = 0;
  @Param fontSize: number = ReaderType.min;
  @Param topInset: number = 0;
  @Param bottomInset: number = 0;
  @Param horizontalMargin: number = 0;
  @Param lineHeight: number = ReaderType.lineHeightRatio;
  @Param paragraphGap: number = ReaderType.paragraphGap;
  @Param letterSpacing: number = 0;
  @Param fontWeight: number = FontWeight.Normal;
  @Param fontFamily: string = FontCatalog.systemFamily;
  @Param paragraphIndent: number = 0;
  @Param textJustify: boolean = false;
  @Param palette: ReaderPalette = ReaderThemes.day;

  build() {
    Column({ space: this.paragraphGap }) {
      if (this.page) {
        ForEach(this.page.fragments, (fragment: ReaderFragment) => {
          if (fragment.image) {
            Image(fragment.image).width('100%').height(fragment.height).objectFit(ImageFit.Contain)
          } else {
            Text(fragment.text)
              .fontFamily(this.fontFamily)
              .fontSize(fragment.heading ? Math.max(ReaderType.heading, this.fontSize) : this.fontSize)
              .fontWeight(fragment.heading ? Math.max(FontWeight.Medium, this.fontWeight) : this.fontWeight)
              .lineHeight(this.fontSize * this.lineHeight).letterSpacing(this.letterSpacing)
              .textIndent(!fragment.heading && fragment.firstLine && this.paragraphIndent > 0 ? this.fontSize * this.paragraphIndent : 0)
              .textAlign(fragment.heading ? TextAlign.Start : (this.textJustify ? TextAlign.JUSTIFY : TextAlign.Start))
              .fontColor(this.palette.text).width('100%')
              .padding({ top: fragment.top, bottom: fragment.bottom })
          }
        }, (fragment: ReaderFragment) => `${this.pageToken}:${fragment.offset}:${fragment.text.length}:${fragment.heading}:${fragment.firstLine}:${this.paragraphIndent}:${this.textJustify}`)
      }
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: this.horizontalMargin, right: this.horizontalMargin, top: this.topInset, bottom: this.bottomInset })
      .backgroundColor(this.palette.background).hitTestBehavior(HitTestMode.None)
  }
}
