import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

/** Last read point in one source book; no credentials or rule text is stored. */
export class SourceReadingMark {
  private readonly chapter: string;
  private readonly index: number;
  private readonly position: number;
  private readonly label: string;
  private readonly modifiedAt: number;
  constructor(chapter: string, index: number, position: number, label: string, modifiedAt: number) {
    this.chapter = chapter; this.index = index; this.position = position;
    this.label = label; this.modifiedAt = modifiedAt;
  }
  get chapterId(): string { return this.chapter; }
  get chapterIndex(): number { return this.index; }
  get offset(): number { return this.position; }
  get title(): string { return this.label; }
  get updatedAt(): number { return this.modifiedAt; }
}

/** Bounded per-book online reading positions, kept separate from the local library. */
export class SourceReadingStore {
  private static instance: SourceReadingStore | undefined = undefined;
  private static readonly maximumMarks: number = 500;
  static get shared(): SourceReadingStore {
    if (!SourceReadingStore.instance) { SourceReadingStore.instance = new SourceReadingStore(); }
    return SourceReadingStore.instance;
  }
  private prefs: preferences.Preferences | undefined = undefined;
  private marks: Map<string, SourceReadingMark> = new Map();
  private ready: boolean = false;
  private queue: Promise<void> = Promise.resolve();

  async initialize(context: common.Context, name: string = 'source_reading_v1'): Promise<void> {
    try {
      this.prefs = await preferences.getPreferences(context, { name });
      this.restore(String(await this.prefs.get('marks', '[]')));
      this.ready = true;
    } catch (_) {
      this.prefs = undefined;
      this.ready = false;
      this.marks.clear();
    }
  }

  mark(key: string): SourceReadingMark | undefined {
    return this.marks.get(key);
  }

  allMarks(): Map<string, SourceReadingMark> {
    return new Map<string, SourceReadingMark>(this.marks);
  }

  async save(key: string, chapterId: string, chapterIndex: number, offset: number, title: string,
    updatedAt: number = Date.now()): Promise<void> {
    if (!this.ready || !this.prefs || !key || key.length > 500 || !chapterId || chapterId.length > 200 ||
      !Number.isSafeInteger(chapterIndex) || chapterIndex < 0 || !Number.isFinite(offset) || offset < 0) { return; }
    const stamp = Number.isFinite(updatedAt) && updatedAt > 0 ? Math.floor(updatedAt) : Date.now();
    this.marks.set(key, new SourceReadingMark(chapterId, chapterIndex, offset, title.slice(0, 200), stamp));
    this.prune();
    const raw = this.serialize();
    this.queue = this.queue.catch((): void => {}).then(async (): Promise<void> => {
      if (!this.prefs) { return; }
      await this.prefs.put('marks', raw);
      await this.prefs.flush();
    });
    try {
      await this.queue;
    } catch (_) {
      throw new Error('阅读进度暂时无法保存');
    }
  }

  private prune(): void {
    while (this.marks.size > SourceReadingStore.maximumMarks) {
      let oldestKey = '';
      let oldest = Number.MAX_SAFE_INTEGER;
      this.marks.forEach((mark: SourceReadingMark, key: string) => {
        if (mark.updatedAt < oldest) { oldest = mark.updatedAt; oldestKey = key; }
      });
      if (!oldestKey) { return; }
      this.marks.delete(oldestKey);
    }
  }

  private serialize(): string {
    const rows: Object[] = [];
    this.marks.forEach((mark: SourceReadingMark, key: string) => {
      rows.push([key, mark.chapterId, mark.chapterIndex, mark.offset, mark.title, mark.updatedAt]);
    });
    return JSON.stringify(rows);
  }

  private restore(raw: string): void {
    this.marks.clear();
    let decoded: Object;
    try { decoded = JSON.parse(raw) as Object; } catch (_) { return; }
    if (!Array.isArray(decoded)) { return; }
    for (const item of decoded as Object[]) {
      if (!Array.isArray(item) || item.length !== 6) { continue; }
      const row = item as Object[];
      if (typeof row[0] !== 'string' || typeof row[1] !== 'string' || typeof row[2] !== 'number' ||
        typeof row[3] !== 'number' || typeof row[4] !== 'string' || typeof row[5] !== 'number') { continue; }
      const key = String(row[0]);
      const chapterId = String(row[1]);
      const index = Number(row[2]);
      const offset = Number(row[3]);
      const title = String(row[4]);
      const updatedAt = Number(row[5]);
      if (!key || key.length > 500 || !chapterId || chapterId.length > 200 || !Number.isSafeInteger(index) || index < 0 ||
        !Number.isFinite(offset) || offset < 0 || title.length > 200 || !Number.isFinite(updatedAt)) { continue; }
      this.marks.set(key, new SourceReadingMark(chapterId, index, offset, title, updatedAt));
    }
    this.prune();
  }
}
