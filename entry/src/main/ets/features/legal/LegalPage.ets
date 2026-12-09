import { LegalStore } from '../../core/legal/LegalStore';
import { Spacing } from '../../core/theme/Tokens';
import { AppPage } from '../../core/widgets/page/AppPage';
import { LegalDocumentBody } from './LegalDocumentBody';

@ComponentV2
export struct LegalPage {
  @Param documentId: string = 'privacy';
  @Param contentInset: number = Spacing.xl;
  build() {
    AppPage({
      title: LegalStore.shared.document(this.documentId)?.title ?? '协议详情',
      edgeToEdgeContent: true,
      contentInsetOverride: 0,
      bottomPadding: Spacing.md
    }) {
      LegalDocumentBody({ document: LegalStore.shared.document(this.documentId), contentInset: this.contentInset })
    }
  }
}
