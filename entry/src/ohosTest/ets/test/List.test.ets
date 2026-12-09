import abilityTest from './Ability.test';
import epubTest from './Epub.test';
import appearanceTest from './Appearance.test';
import coreFeaturesTest from './CoreFeatures.test';
import responsiveTest from './Responsive.test';
import legalTest from './Legal.test';
import legadoTest from './Legado.test';
import readingWorkerTest from './ReadingWorker.test';
import readerSmokeTest from './ReaderSmoke.test';

export default function testsuite() {
  abilityTest();
  epubTest();
  readingWorkerTest();
  appearanceTest();
  coreFeaturesTest();
  responsiveTest();
  legalTest();
  legadoTest();
  readerSmokeTest();
}
