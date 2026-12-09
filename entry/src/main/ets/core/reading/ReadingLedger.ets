export type ReadingRange = '7d' | '30d' | '90d' | '1y' | 'all';

export interface ReadingHeatmapCell {
  day: string;
  seconds: number;
  pages: number;
  level: number;
}

export interface ReadingStatsSummary {
  range: ReadingRange;
  activeDays: number;
  totalDays: number;
  totalSeconds: number;
  totalPages: number;
  averageDailySeconds: number;
  averageDailyPages: number;
  streak: number;
  hourlySeconds: number[];
  peakHour: number;
  heatmap: ReadingHeatmapCell[];
}

export class ReadingDay {
  readonly day: string;
  readonly bookId: string;
  readonly seconds: number;
  readonly pages: number;
  readonly hourlySeconds: number[];

  constructor(day: string, bookId: string, seconds: number, pages: number = 0, hourlySeconds: number[] = []) {
    this.day = day;
    this.bookId = bookId;
    this.seconds = seconds;
    this.pages = Number.isFinite(pages) && pages > 0 ? Math.floor(pages) : 0;
    this.hourlySeconds = ReadingLedger.normalizeHours(hourlySeconds);
  }
}

/** Local calendar days; foreground heartbeat gaps never count suspended time. */
export class ReadingLedger {
  static emptyHours(): number[] {
    const hours: number[] = [];
    for (let index = 0; index < 24; index++) { hours.push(0); }
    return hours;
  }

  static normalizeHours(input?: number[]): number[] {
    const out = ReadingLedger.emptyHours();
    if (!Array.isArray(input)) { return out; }
    for (let index = 0; index < 24 && index < input.length; index++) {
      const value = Number(input[index]);
      if (Number.isFinite(value) && value > 0) {
        out[index] = Math.min(3600, value);
      }
    }
    return out;
  }

  static mergeHours(first?: number[], second?: number[]): number[] {
    const a = ReadingLedger.normalizeHours(first);
    const b = ReadingLedger.normalizeHours(second);
    const out: number[] = [];
    for (let index = 0; index < 24; index++) {
      out.push(Math.min(3600, a[index] + b[index]));
    }
    return out;
  }

  static day(timestamp: number): string {
    const date = new Date(timestamp);
    return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
  }

  static add(records: ReadingDay[], bookId: string, from: number, to: number): ReadingDay[] {
    if (!bookId || !Number.isFinite(from) || !Number.isFinite(to) || to <= from || to - from > 30000) { return records; }
    const result = records.slice();
    let cursor = from;
    while (cursor < to) {
      const date = new Date(cursor);
      const nextHour = new Date(date.getFullYear(), date.getMonth(), date.getDate(), date.getHours() + 1).getTime();
      const end = Math.min(to, nextHour);
      const day = ReadingLedger.day(cursor);
      const hour = date.getHours();
      const seconds = (end - cursor) / 1000;
      const index = result.findIndex((record: ReadingDay) => record.day === day && record.bookId === bookId);
      if (index >= 0) {
        const current = result[index];
        const hours = current.hourlySeconds.slice();
        hours[hour] = Math.min(3600, hours[hour] + seconds);
        result[index] = new ReadingDay(day, bookId, current.seconds + seconds, current.pages, hours);
      } else {
        const hours = ReadingLedger.emptyHours();
        hours[hour] = seconds;
        result.push(new ReadingDay(day, bookId, seconds, 0, hours));
      }
      cursor = end;
    }
    return result;
  }

  static addPages(records: ReadingDay[], bookId: string, pagesDelta: number, timestamp: number = Date.now()): ReadingDay[] {
    if (!bookId || !Number.isFinite(pagesDelta) || pagesDelta <= 0 || !Number.isFinite(timestamp)) { return records; }
    const safeDelta = Math.min(500, Math.floor(pagesDelta));
    if (safeDelta <= 0) { return records; }
    const day = ReadingLedger.day(timestamp);
    const result = records.slice();
    const index = result.findIndex((record: ReadingDay) => record.day === day && record.bookId === bookId);
    if (index >= 0) {
      const current = result[index];
      result[index] = new ReadingDay(day, bookId, current.seconds, current.pages + safeDelta, current.hourlySeconds);
    } else {
      result.push(new ReadingDay(day, bookId, 0, safeDelta, ReadingLedger.emptyHours()));
    }
    return result;
  }

  static restore(raw: string): ReadingDay[] {
    const values = JSON.parse(raw) as ReadingDay[];
    if (!Array.isArray(values) || values.length > 100000) { throw new Error('阅读记录无法读取'); }
    const records: ReadingDay[] = [];
    for (const value of values) {
      if (!value || !/^\d{4}-\d{2}-\d{2}$/.test(value.day) || !/^[a-f0-9]{64}$/i.test(value.bookId) ||
        !Number.isFinite(value.seconds) || value.seconds < 0 || value.seconds > 86400) { continue; }
      const pages = typeof value.pages === 'number' && Number.isFinite(value.pages) && value.pages >= 0 && value.pages <= 100000
        ? Math.floor(value.pages) : 0;
      const hours = ReadingLedger.normalizeHours(value.hourlySeconds);
      const existing = records.findIndex((record: ReadingDay) => record.day === value.day && record.bookId === value.bookId);
      if (existing < 0) { records.push(new ReadingDay(value.day, value.bookId, value.seconds, pages, hours)); }
    }
    return records;
  }

  static merge(currentRecords: ReadingDay[], incoming: ReadingDay[]): ReadingDay[] {
    const merged = currentRecords.slice();
    for (const record of incoming) {
      const index = merged.findIndex((item: ReadingDay) => item.day === record.day && item.bookId === record.bookId);
      if (index < 0) {
        merged.push(record);
      } else {
        const current = merged[index];
        const nextSeconds = Math.max(current.seconds, record.seconds);
        const nextPages = Math.max(current.pages, record.pages);
        const currentHoursTotal = current.hourlySeconds.reduce((a: number, b: number) => a + b, 0);
        const recordHoursTotal = record.hourlySeconds.reduce((a: number, b: number) => a + b, 0);
        const nextHours = recordHoursTotal > currentHoursTotal ? record.hourlySeconds : current.hourlySeconds;
        merged[index] = new ReadingDay(current.day, current.bookId, nextSeconds, nextPages, nextHours);
      }
    }
    return merged;
  }

  static rangeDays(range: ReadingRange): number {
    if (range === '7d') { return 7; }
    if (range === '30d') { return 30; }
    if (range === '90d') { return 90; }
    if (range === '1y') { return 365; }
    return 0;
  }

  static filterByRange(records: ReadingDay[], range: ReadingRange, nowMs: number = Date.now()): ReadingDay[] {
    const span = ReadingLedger.rangeDays(range);
    if (span <= 0) { return records.slice(); }
    const today = new Date(nowMs);
    const startMs = new Date(today.getFullYear(), today.getMonth(), today.getDate() - (span - 1)).getTime();
    const startDay = ReadingLedger.day(startMs);
    const endDay = ReadingLedger.day(nowMs);
    return records.filter((record: ReadingDay) => record.day >= startDay && record.day <= endDay);
  }

  static streak(records: ReadingDay[], nowMs: number = Date.now()): number {
    const byDay = new Map<string, number>();
    for (const record of records) {
      if (record.seconds >= 1 || record.pages >= 1) {
        byDay.set(record.day, (byDay.get(record.day) ?? 0) + Math.max(1, record.seconds));
      }
    }
    const today = new Date(nowMs);
    const todayKey = ReadingLedger.day(nowMs);
    let offset = byDay.has(todayKey) ? 0 : 1;
    let count = 0;
    for (; offset < 3660; offset++) {
      const dayKey = ReadingLedger.day(new Date(today.getFullYear(), today.getMonth(), today.getDate() - offset).getTime());
      if (!byDay.has(dayKey)) { break; }
      count++;
    }
    return count;
  }

  static heatmapLevel(seconds: number): number {
    if (seconds <= 0) { return 0; }
    if (seconds < 15 * 60) { return 1; }
    if (seconds < 45 * 60) { return 2; }
    if (seconds < 90 * 60) { return 3; }
    return 4;
  }

  static buildHeatmap(records: ReadingDay[], daysCount: number = 91, nowMs: number = Date.now()): ReadingHeatmapCell[] {
    const secondsByDay = new Map<string, number>();
    const pagesByDay = new Map<string, number>();
    for (const record of records) {
      secondsByDay.set(record.day, (secondsByDay.get(record.day) ?? 0) + record.seconds);
      pagesByDay.set(record.day, (pagesByDay.get(record.day) ?? 0) + record.pages);
    }
    const today = new Date(nowMs);
    const cells: ReadingHeatmapCell[] = [];
    for (let offset = daysCount - 1; offset >= 0; offset--) {
      const day = ReadingLedger.day(new Date(today.getFullYear(), today.getMonth(), today.getDate() - offset).getTime());
      const seconds = secondsByDay.get(day) ?? 0;
      const pages = pagesByDay.get(day) ?? 0;
      cells.push({ day, seconds, pages, level: ReadingLedger.heatmapLevel(seconds) });
    }
    return cells;
  }

  static summarize(records: ReadingDay[], range: ReadingRange, nowMs: number = Date.now()): ReadingStatsSummary {
    const scoped = ReadingLedger.filterByRange(records, range, nowMs);
    const activeDaySet = new Set<string>();
    const hourlySeconds = ReadingLedger.emptyHours();
    let totalSeconds = 0;
    let totalPages = 0;
    for (const record of scoped) {
      totalSeconds += record.seconds;
      totalPages += record.pages;
      if (record.seconds >= 1 || record.pages >= 1) {
        activeDaySet.add(record.day);
      }
      for (let hour = 0; hour < 24; hour++) {
        hourlySeconds[hour] += record.hourlySeconds[hour] ?? 0;
      }
    }
    let peakHour = -1;
    let peakSeconds = 0;
    for (let hour = 0; hour < 24; hour++) {
      if (hourlySeconds[hour] > peakSeconds) {
        peakSeconds = hourlySeconds[hour];
        peakHour = hour;
      }
    }
    const span = ReadingLedger.rangeDays(range);
    const totalDays = span > 0 ? span : Math.max(1, activeDaySet.size);
    return {
      range,
      activeDays: activeDaySet.size,
      totalDays,
      totalSeconds,
      totalPages,
      averageDailySeconds: totalSeconds / totalDays,
      averageDailyPages: totalPages / totalDays,
      streak: ReadingLedger.streak(records, nowMs),
      hourlySeconds,
      peakHour,
      heatmap: ReadingLedger.buildHeatmap(records, 91, nowMs)
    };
  }

  static peakWindowLabel(peakHour: number): string {
    if (peakHour < 0 || peakHour > 23) { return '暂无记录'; }
    const start = String(peakHour).padStart(2, '0');
    const end = String((peakHour + 1) % 24).padStart(2, '0');
    return `常在 ${start}:00–${end}:00 阅读`;
  }
}
