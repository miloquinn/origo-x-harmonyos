import { abilityDelegatorRegistry } from '@kit.TestKit';
import { LegalStore } from '../../../../main/ets/core/legal/LegalStore';
import { LegadoRuntimeHost } from '../../../../main/ets/core/sources/LegadoRuntimeHost';

@Entry
@ComponentV2
struct Index {
  @Local legal: LegalStore = LegalStore.shared;
  private message: string = 'Hello World';

  private testsLegado(): boolean {
    const parameters = abilityDelegatorRegistry.getArguments().parameters;
    const requested = String(parameters['-s class'] ?? parameters['class'] ?? '');
    return requested === '' || requested.split(',').includes('LegadoNativeIntegration');
  }

  build() {
    Row() {
      Column() {
        Text(this.message)
          .fontSize(50)
          .fontWeight(FontWeight.Bold)
        // Consent is the same production store and operation used by the
        // test; ArkWeb becomes available only after valid consent is accepted.
        if (this.testsLegado() && this.legal.loaded && this.legal.accepted) {
          LegadoRuntimeHost()
        }
      }
      .width('100%')
    }
    .height('100%')
  }
}
