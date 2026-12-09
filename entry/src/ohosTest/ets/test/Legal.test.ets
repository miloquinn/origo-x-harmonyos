import { describe, it, expect } from '@ohos/hypium';
import { preferences } from '@kit.ArkData';
import { LegalStore } from '../../../main/ets/core/legal/LegalStore';
import { AppearanceTestContext } from './Appearance.test';

export default function legalTest(): void {
  describe('LegalNativeIntegration', () => {
    it('bundledDocumentsNativeHashDurableConsentAndWithdrawal', 0, async () => {
      await AppearanceTestContext.ready();
      // A test HAP is a feature module; select its packaged rawfile namespace explicitly.
      const context = AppearanceTestContext.context!.createModuleContext('entry_test');
      const name = 'legal_native_test_v1';
      const prefs = await preferences.getPreferences(context, { name });
      await prefs.put('acceptance', ''); await prefs.flush();
      try {
        const store = new LegalStore(); await store.initialize(context, name);
        expect(store.loaded).assertTrue(); expect(store.accepted).assertFalse();
        expect(store.documents.length).assertEqual(7);
        expect(store.document('privacy')!.sections.length > 5).assertTrue();
        expect(store.document('licenses')!.sections.length).assertEqual(6);
        await store.accept(); expect(store.accepted).assertTrue();
        const restored = new LegalStore(); await restored.initialize(context, name);
        expect(restored.accepted).assertTrue(); expect(restored.acceptedAt.length > 0).assertTrue();
        await restored.revoke();
        const withdrawn = new LegalStore(); await withdrawn.initialize(context, name);
        expect(withdrawn.accepted).assertFalse();
        await prefs.put('acceptance', '{"version":1}'); await prefs.flush();
        const damaged = new LegalStore(); await damaged.initialize(context, name);
        expect(damaged.loaded).assertTrue(); expect(damaged.accepted).assertFalse();
      } finally { await prefs.put('acceptance', ''); await prefs.flush(); }
    });
  });
}
