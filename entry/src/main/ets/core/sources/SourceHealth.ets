/**
 * Source health: what happened the last time a source was actually used.
 *
 * Why this exists: real-link evidence shows most failures are not engine bugs but sources
 * drifting from their sites (404 search endpoints, expired certificates, changed catalog
 * markup). A reader cannot tell those apart from "the app is broken" unless the app
 * remembers and shows it.
 *
 * This file is deliberately pure: no RDB, no network, no clock assumptions. That keeps the
 * rules testable and lets the store decide how to persist the outcome.
 */

/** A single observed attempt, from the user's point of view. */
export enum SourceHealth {
  /** Never used since import; we know nothing and must not imply it works. */
  unknown = 'unknown',
  /** Last use produced readable content. */
  healthy = 'healthy',
  /** Reachable but produced no usable output (empty list, empty catalog, empty chapter). */
  empty = 'empty',
  /** Transport failed: DNS, TLS, timeout, refused, HTTP error. */
  unreachable = 'unreachable',
  /** The engine refused: missing DOM host, webView, unsupported java member, rule error. */
  unsupported = 'unsupported'
}

/** Stage where the attempt stopped; shown to the user as "搜索/目录/正文失败". */
export enum SourceHealthStage {
  none = '',
  search = 'search',
  catalog = 'catalog',
  content = 'content'
}

export class SourceHealthRecord {
  readonly state: SourceHealth;
  readonly stage: SourceHealthStage;
  readonly checkedAt: number;
  /** Machine-stable reason label (same vocabulary as the compatibility matrix). */
  readonly reason: string;
  constructor(state: SourceHealth, stage: SourceHealthStage, checkedAt: number, reason: string = '') {
    this.state = state;
    this.stage = stage;
    this.checkedAt = checkedAt;
    this.reason = reason;
  }
  static unknown(): SourceHealthRecord {
    return new SourceHealthRecord(SourceHealth.unknown, SourceHealthStage.none, 0, '');
  }
  get known(): boolean { return this.state !== SourceHealth.unknown; }
  /** A result older than this is stale enough to retry silently on next use. */
  isStale(now: number, maxAgeMs: number = SourceHealthPolicy.staleAfterMs): boolean {
    return !this.known || now - this.checkedAt > maxAgeMs;
  }
}

export class SourceHealthPolicy {
  /** A week-old success is not evidence about today. */
  static readonly staleAfterMs: number = 7 * 24 * 60 * 60 * 1000;

  /**
   * Classifies a failure into a health state.
   *
   * Callers should prefer `fromReason` with a stable engine/transport label. This
   * message-based fallback exists for paths that only have an Error, and is deliberately
   * coarse: users need "can I read from this source", not an error taxonomy.
   */
  static fromError(message: string): SourceHealth {
    const text = String(message || '').toLowerCase();
    if (!text) { return SourceHealth.unreachable; }
    if (SourceHealthPolicy.looksUnsupported(text)) { return SourceHealth.unsupported; }
    if (SourceHealthPolicy.looksTransport(text)) { return SourceHealth.unreachable; }
    return SourceHealth.empty;
  }

  /** Engine refusals: the transport worked, the app cannot serve this source. */
  private static looksUnsupported(text: string): boolean {
    const needles: string[] = ['webview', 'domparser', 'unsupported', '暂不支持', '不支持',
      'not a function', 'not defined', '不支持这个书源'];
    return needles.some((needle: string) => text.includes(needle));
  }

  /** Transport failures: the site could not be read at all. */
  private static looksTransport(text: string): boolean {
    const needles: string[] = ['超时', 'timeout', '连接', '失败', 'network', '403', '404',
      '证书', 'tls', 'ssl', 'dns', 'refused', 'reset',
      // A JSON rule receiving HTML means an interstitial/anti-bot page: the site answered
      // but not with data. Observed repeatedly in live runs.
      'is not valid json', 'unexpected token', 'unexpected end of json'];
    return needles.some((needle: string) => text.includes(needle));
  }

  /** Preferred entry point: map a stable reason label (same vocabulary as the matrix). */
  static fromReason(reason: string): SourceHealth {
    const label = String(reason || '');
    if (label === 'ok') { return SourceHealth.healthy; }
    if (label.startsWith('unsupported:') || label.startsWith('missing:')) { return SourceHealth.unsupported; }
    // Transport labels must be checked BEFORE the generic `empty` prefix: "empty-reply"
    // means the server refused the connection, not that the page returned no data.
    if (label === 'empty-reply' || label.startsWith('network') || label === 'timeout' ||
      label === 'dns' || label === 'tls' || label === 'http-403' || label === 'http-404' ||
      label === 'too-large' || label === 'no-headers' || label === 'decode') {
      return SourceHealth.unreachable;
    }
    if (label.startsWith('empty') || label === 'no-books' || label === 'no-chapters' ||
      label === 'no-result') { return SourceHealth.empty; }
    return SourceHealth.unreachable;
  }

  /**
   * Ordering weight used when presenting sources: healthy first, unknown in the middle
   * (they may work), then empty, then unreachable/unsupported.
   * A source must never be removed because of health; the user decides.
   */
  static rank(record: SourceHealthRecord, now: number): number {
    switch (record.state) {
      case SourceHealth.healthy: return record.isStale(now) ? 2 : 0;
      case SourceHealth.unknown: return 2;
      case SourceHealth.empty: return 3;
      case SourceHealth.unreachable: return 4;
      case SourceHealth.unsupported: return 5;
      default: return 2;
    }
  }

  /**
   * Stable ordering for presenting sources: health first, then the caller's original
   * order. This never hides a source; it only decides who appears first.
   */
  static sort<T>(items: T[], keyOf: (item: T) => string, healthOf: (key: string) => SourceHealthRecord,
    now: number): T[] {
    const ranked: T[] = items.slice();
    ranked.sort((first: T, second: T): number => {
      const firstRank: number = SourceHealthPolicy.rank(healthOf(keyOf(first)), now);
      const secondRank: number = SourceHealthPolicy.rank(healthOf(keyOf(second)), now);
      return firstRank - secondRank;
    });
    return ranked;
  }

  /** Short user-facing label; deliberately avoids raw error text. */
  static label(record: SourceHealthRecord): string {
    switch (record.state) {
      case SourceHealth.healthy: return '最近可用';
      case SourceHealth.empty: return SourceHealthPolicy.emptyLabel(record.stage);
      case SourceHealth.unreachable: return SourceHealthPolicy.unreachableLabel(record.stage);
      case SourceHealth.unsupported: return '暂不兼容';
      default: return '尚未使用';
    }
  }

  private static emptyLabel(stage: SourceHealthStage): string {
    if (stage === SourceHealthStage.search) { return '搜索无结果'; }
    if (stage === SourceHealthStage.catalog) { return '目录为空'; }
    if (stage === SourceHealthStage.content) { return '正文为空'; }
    return '暂无内容';
  }

  private static unreachableLabel(stage: SourceHealthStage): string {
    if (stage === SourceHealthStage.search) { return '搜索连接失败'; }
    if (stage === SourceHealthStage.catalog) { return '目录连接失败'; }
    if (stage === SourceHealthStage.content) { return '正文连接失败'; }
    return '连接失败';
  }
}
