import { RouteName } from '../../../core/router/AppRouter';
import { AboutSupportPage } from '../../../features/help/AboutSupportPage';
import { GettingStartedPage } from '../../../features/help/GettingStartedPage';
import { WelcomeLetterPage } from '../../../features/help/WelcomeLetterPage';
import { LegalHubPage } from '../../../features/legal/LegalHubPage';
import { LegalPage } from '../../../features/legal/LegalPage';

@Builder
export function buildHelpRoute(name: string, param: Object, inset: number): void {
  if (name === RouteName.gettingStarted) {
    GettingStartedPage({ contentInset: inset })
  } else if (name === RouteName.welcomeLetter) {
    WelcomeLetterPage({ contentInset: inset })
  } else if (name === RouteName.legal) {
    LegalHubPage({ contentInset: inset })
  } else if (name === RouteName.legalDocument) {
    LegalPage({ documentId: param as string, contentInset: inset })
  } else if (name === RouteName.aboutSupport) {
    AboutSupportPage({ contentInset: inset })
  }
}
