import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { ReadingDay, ReadingLedger, ReadingRange, ReadingStatsSummary } from './ReadingLedger';

@ObservedV2
export class ReadingStore {
  private static instance: ReadingStore | undefined = undefined;
  static get shared(): ReadingStore {
    if (!ReadingStore.instance) { ReadingStore.instance = new ReadingStore(); }
    return ReadingStore.instance;
  }
  @Trace records: ReadingDay[] = [];
  @Trace error: string = '';
  private prefs: preferences.Preferences | undefined = undefined;
  private bookId: string = '';
  private visible: boolean = false;
  @Trace foreground: boolean = true;
  private owner: string = '';
  private lastTick: number = 0;
  private timer: number = -1;
  private queue: Promise<void> = Promise.resolve();

  async initialize(context: common.Context, name: string = 'reading_activity_v1'): Promise<void> {
    try {
      this.prefs = await preferences.getPreferences(context, { name });
      this.records = ReadingLedger.restore(String(await this.prefs.get('days', '[]')));
    } catch (_) { this.error = '阅读记录暂时无法读取，请重启后重试'; }
  }

  setBook(bookId: string, visible: boolean, owner: string = bookId): void {
    if (!visible && this.owner !== owner) { return; }
    this.checkpoint();
    this.owner = owner; this.bookId = bookId; this.visible = visible;
    this.updateTimer();
  }
  setVisible(visible: boolean): void { this.checkpoint(); this.visible = visible; this.updateTimer(); }
  setForeground(value: boolean): void { this.checkpoint(); this.foreground = value; this.updateTimer(); }

  recordPageTurn(bookId: string, pagesDelta: number = 1, timestamp: number = Date.now()): void {
    const next = ReadingLedger.addPages(this.records, bookId, pagesDelta, timestamp);
    if (next === this.records) { return; }
    this.records = next;
    this.persist();
  }

  private updateTimer(): void {
    if (this.timer !== -1) { clearInterval(this.timer); this.timer = -1; }
    this.lastTick = this.visible && this.foreground && this.bookId ? Date.now() : 0;
    if (this.lastTick > 0) { this.timer = setInterval(() => this.checkpoint(), 15000); }
  }

  checkpoint(): void {
    if (this.lastTick <= 0) { return; }
    const now = Date.now();
    this.records = ReadingLedger.add(this.records, this.bookId, this.lastTick, now);
    this.lastTick = now;
    this.persist();
  }
  private persist(): void {
    const raw = JSON.stringify(this.records);
    this.queue = this.queue.catch(() => {}).then(async () => {
      if (!this.prefs) { return; }
      await this.prefs.put('days', raw); await this.prefs.flush(); this.error = '';
    }).catch(() => { this.error = '阅读时长保存失败，请检查设备存储空间'; });
  }
  async flush(): Promise<void> { this.checkpoint(); await this.queue; }
  async merge(records: ReadingDay[]): Promise<void> {
    const restored = ReadingLedger.restore(JSON.stringify(records));
    this.records = ReadingLedger.merge(this.records, restored);
    this.persist(); await this.queue;
    if (this.error) { throw new Error(this.error); }
  }

  seconds(day: string = '', bookId: string = ''): number {
    return this.records.reduce((total: number, record: ReadingDay) =>
      total + ((!day || record.day === day) && (!bookId || record.bookId === bookId) ? record.seconds : 0), 0);
  }
  pages(day: string = '', bookId: string = ''): number {
    return this.records.reduce((total: number, record: ReadingDay) =>
      total + ((!day || record.day === day) && (!bookId || record.bookId === bookId) ? record.pages : 0), 0);
  }
  summary(range: ReadingRange = '7d'): ReadingStatsSummary {
    return ReadingLedger.summarize(this.records, range);
  }
  recentDays(count: number = 7): string[] {
    const today = new Date();
    const days: string[] = [];
    for (let index = count - 1; index >= 0; index--) {
      days.push(ReadingLedger.day(new Date(today.getFullYear(), today.getMonth(), today.getDate() - index).getTime()));
    }
    return days;
  }
  streak(): number {
    return ReadingLedger.streak(this.records);
  }
}
