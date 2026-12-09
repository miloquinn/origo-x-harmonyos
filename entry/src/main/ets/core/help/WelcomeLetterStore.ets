import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'OrigoXWelcome';
const SEEN_VERSION_KEY: string = 'seen_version';

export class WelcomeLetterCopy {
  static readonly sheetTitle: string = '致读者的一封信';
  static readonly heading: string = '感谢一路陪伴，这里是新的起点';
  static readonly paragraphs: string[] = [
    '感谢大家一路陪伴元知，让它从最初的小作品，一步步成长为今天正式与你见面的阅读应用。',
    '这是元知鸿蒙版的新起点。我们会持续打磨细节与体验，如果你在使用中遇到问题或有想法，欢迎随时通过意见反馈告诉我们。',
    '后续我们还会不断丰富与完善各项体验，把阅读这件事一步步做得更好。',
    '再次谢谢大家一直以来的支持，愿你在一方书房里，读到喜欢的文字。'
  ];
  static readonly signature: string = '—— 元知开发者';
  static readonly confirmLabel: string = '开始使用';
}

/** Tracks first-launch welcome letter visibility per version without blocking startup. */
@ObservedV2
export class WelcomeLetterStore {
  private static instance: WelcomeLetterStore | undefined = undefined;
  static get shared(): WelcomeLetterStore {
    if (!WelcomeLetterStore.instance) { WelcomeLetterStore.instance = new WelcomeLetterStore(); }
    return WelcomeLetterStore.instance;
  }

  @Trace pending: boolean = false;
  private prefs: preferences.Preferences | undefined = undefined;
  private version: string = '';
  private persistQueue: Promise<void> = Promise.resolve();

  async initialize(context: common.Context, version: string, name: string = 'welcome_letter_v1'): Promise<void> {
    this.version = version;
    try {
      this.prefs = await preferences.getPreferences(context, { name });
      const seen = String(await this.prefs.get(SEEN_VERSION_KEY, ''));
      this.pending = seen !== version;
    } catch (error) {
      hilog.warn(0x0000, TAG, 'Welcome letter state unavailable: %{public}s', (error as Error).message);
      this.pending = false;
    }
  }

  markSeen(): Promise<void> {
    this.pending = false;
    const prefs = this.prefs;
    const version = this.version;
    if (!prefs || !version) { return Promise.resolve(); }
    const task = this.persistQueue.then(async () => {
      try {
        await prefs.put(SEEN_VERSION_KEY, version);
        await prefs.flush();
      } catch (error) {
        hilog.warn(0x0000, TAG, 'Failed to persist welcome letter state: %{public}s', (error as Error).message);
      }
    });
    this.persistQueue = task;
    return task;
  }
}
