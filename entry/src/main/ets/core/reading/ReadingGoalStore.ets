import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export const DAILY_READING_GOAL_KEY: string = 'daily_reading_goal_minutes_v1';
export const DEFAULT_DAILY_GOAL_MINUTES: number = 30;
export const DAILY_GOAL_OPTIONS: number[] = [15, 30, 45, 60, 90, 120];

export function normalizeGoalMinutes(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0) { return 0; }
  return Math.max(5, Math.min(480, Math.round(raw)));
}

@ObservedV2
export class ReadingGoalStore {
  private static instance: ReadingGoalStore | undefined = undefined;
  static get shared(): ReadingGoalStore {
    if (!ReadingGoalStore.instance) { ReadingGoalStore.instance = new ReadingGoalStore(); }
    return ReadingGoalStore.instance;
  }

  @Trace targetMinutes: number = 0;
  @Trace ready: boolean = false;
  private prefs: preferences.Preferences | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();

  get isConfigured(): boolean {
    return this.targetMinutes > 0;
  }

  get effectiveMinutes(): number {
    return this.targetMinutes > 0 ? this.targetMinutes : DEFAULT_DAILY_GOAL_MINUTES;
  }

  async initialize(context: common.Context): Promise<void> {
    if (this.prefs) { return; }
    try {
      this.prefs = await preferences.getPreferences(context, { name: 'origo_reading_goal_v1' });
      const stored = Number(await this.prefs.get(DAILY_READING_GOAL_KEY, 0));
      this.targetMinutes = normalizeGoalMinutes(stored);
      this.ready = true;
    } catch (_) {
      this.ready = true;
    }
  }

  async setGoalMinutes(minutes: number): Promise<void> {
    const normalized = normalizeGoalMinutes(minutes);
    this.targetMinutes = normalized;
    this.queue = this.queue.catch(() => {}).then(async () => {
      if (!this.prefs) { return; }
      await this.prefs.put(DAILY_READING_GOAL_KEY, normalized);
      await this.prefs.flush();
    });
    await this.queue;
  }
}
