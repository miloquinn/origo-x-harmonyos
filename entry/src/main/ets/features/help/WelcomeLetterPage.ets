import { AppInfo } from '../../app/AppInfo';
import { WelcomeLetterCopy } from '../../core/help/WelcomeLetterStore';
import { ResponsiveLayout } from '../../core/theme/ResponsiveLayout';
import { Size, Spacing } from '../../core/theme/Tokens';
import { AppPage } from '../../core/widgets/page/AppPage';
import { WelcomeLetterSheetContent } from '../../core/widgets/WelcomeLetterSheetContent';

@ComponentV2
export struct WelcomeLetterPage {
  @Param contentInset: number = Spacing.lg;

  build() {
    AppPage({
      title: WelcomeLetterCopy.sheetTitle,
      scrollable: false,
      edgeToEdgeContent: true,
      contentInsetOverride: this.contentInset
    }) {
      WelcomeLetterSheetContent({
        heading: WelcomeLetterCopy.heading,
        subtitle: `元知 鸿蒙版 ${AppInfo.versionName}`,
        paragraphs: WelcomeLetterCopy.paragraphs,
        signature: WelcomeLetterCopy.signature,
        showAction: false,
        contentInset: this.contentInset,
        bottomInset: ResponsiveLayout.safeBottomVp + Spacing.xxl
      }).padding({ top: Size.navigationCompact })
    }
  }
}
