import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { BookSource, SourceManifestData, SourceSummary } from './SourceModels';
import { SourceRepository, SourceOrder, parseLegacySnapshot, sourceKeyForSelection } from './SourceRepository';

const databaseName: string = 'origo_sources.db';
const schemaVersion: number = 2;
const maximumDefinitionChars: number = 2 * 1024 * 1024;
const summaryColumns: string = `source_key, kind, name, description, source_group, source_type, custom_order,
  enabled, manifest_url, capabilities, login_controls, login_browser, updated_at, last_login_at`;
const sourceUpsertSql: string = `INSERT INTO book_sources
(source_key, kind, name, description, source_group, source_type, custom_order, enabled, manifest_url,
 capabilities, login_controls, login_browser, updated_at, definition_json)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(source_key) DO UPDATE SET kind = excluded.kind, name = excluded.name,
 description = excluded.description, source_group = excluded.source_group, source_type = excluded.source_type,
 custom_order = excluded.custom_order, enabled = excluded.enabled, manifest_url = excluded.manifest_url,
 capabilities = excluded.capabilities, login_controls = excluded.login_controls,
 login_browser = excluded.login_browser, updated_at = excluded.updated_at,
 definition_json = excluded.definition_json`;
const savedBookUpsertSql: string = `INSERT INTO source_saved_books
(selection_key, source_key, book_id, updated_at) VALUES (?, ?, ?, ?)
ON CONFLICT(selection_key) DO UPDATE SET source_key = excluded.source_key,
 book_id = excluded.book_id, updated_at = excluded.updated_at`;

export class RdbSourceRepository implements SourceRepository {
  private store: relationalStore.RdbStore | undefined = undefined;
  private context: common.Context;
  constructor(context: common.Context) { this.context = context; }

  async initialize(): Promise<void> {
    if (this.store) { return; }
    const config: relationalStore.StoreConfig = { name: databaseName, securityLevel: relationalStore.SecurityLevel.S2 };
    const store = await relationalStore.getRdbStore(this.context, config);
    if (store.version < 1) {
      await this.createSchema(store);
      await this.ensureColumns(store);
      store.version = schemaVersion;
    } else if (store.version < schemaVersion) {
      this.store = store;
      try {
        await this.upgradeFromV1(store);
        store.version = schemaVersion;
      } catch (error) {
        this.store = undefined;
        throw error instanceof Error ? error : new Error('书源数据更新失败，请重启重试');
      }
    }
    this.store = store;
  }
  private async createSchema(store: relationalStore.RdbStore): Promise<void> {
    await store.executeSql(`CREATE TABLE IF NOT EXISTS book_sources (
      source_key TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '', source_group TEXT NOT NULL DEFAULT '',
      source_type INTEGER NOT NULL DEFAULT 0, custom_order INTEGER NOT NULL DEFAULT 0,
      enabled INTEGER NOT NULL DEFAULT 1, manifest_url TEXT NOT NULL DEFAULT '',
      capabilities TEXT NOT NULL DEFAULT '', login_controls INTEGER NOT NULL DEFAULT 0,
      login_browser INTEGER NOT NULL DEFAULT 0, updated_at INTEGER NOT NULL,
      last_login_at INTEGER NOT NULL DEFAULT 0, definition_json TEXT NOT NULL)`);
    await store.executeSql('CREATE INDEX IF NOT EXISTS book_sources_order ON book_sources (custom_order, name)');
    await store.executeSql(`CREATE TABLE IF NOT EXISTS source_saved_books (
      selection_key TEXT PRIMARY KEY, source_key TEXT NOT NULL DEFAULT '',
      book_id TEXT NOT NULL, updated_at INTEGER NOT NULL)`);
    await store.executeSql('CREATE INDEX IF NOT EXISTS source_saved_books_source ON source_saved_books (source_key)');
    await store.executeSql('CREATE TABLE IF NOT EXISTS source_meta (meta_key TEXT PRIMARY KEY, meta_value TEXT NOT NULL)');
  }
  private async ensureColumns(store: relationalStore.RdbStore): Promise<void> {
    const rows = await store.querySql('PRAGMA table_info(book_sources)');
    const existing = new Set<string>();
    try { while (rows.goToNextRow()) { existing.add(rows.getString(rows.getColumnIndex('name'))); } }
    finally { rows.close(); }
    const columns: string[][] = [['description', `TEXT NOT NULL DEFAULT ''`], ['source_group', `TEXT NOT NULL DEFAULT ''`],
      ['source_type', 'INTEGER NOT NULL DEFAULT 0'], ['custom_order', 'INTEGER NOT NULL DEFAULT 0'],
      ['capabilities', `TEXT NOT NULL DEFAULT ''`], ['login_controls', 'INTEGER NOT NULL DEFAULT 0'],
      ['login_browser', 'INTEGER NOT NULL DEFAULT 0'], ['last_login_at', 'INTEGER NOT NULL DEFAULT 0']];
    for (const column of columns) {
      if (!existing.has(column[0])) { await store.executeSql(`ALTER TABLE book_sources ADD COLUMN ${column[0]} ${column[1]}`); }
    }
  }
  private async upgradeFromV1(store: relationalStore.RdbStore): Promise<void> {
    await this.ensureColumns(store);
    const rows = await store.querySql('SELECT source_key, kind, manifest_url, definition_json, enabled, updated_at FROM book_sources');
    const pending: BookSource[] = [];
    const stamps: number[] = [];
    try {
      while (rows.goToNextRow()) {
        const kind = rows.getString(rows.getColumnIndex('kind'));
        const location = rows.getString(rows.getColumnIndex('manifest_url'));
        const definition = rows.getString(rows.getColumnIndex('definition_json'));
        try {
          pending.push(kind === 'legado' ? BookSource.legado(definition, false, location) :
            new BookSource(JSON.parse(definition) as SourceManifestData, location, false));
          stamps.push(rows.getLong(rows.getColumnIndex('updated_at')));
        } catch (_) { /* A corrupt row stays visible until the user replaces or removes it. */ }
      }
    } finally { rows.close(); }
    await this.transaction(async (tx: relationalStore.Transaction) => {
      for (let index = 0; index < pending.length; index++) {
        const summary = SourceSummary.of(pending[index], stamps[index]);
        await tx.execute(`UPDATE book_sources SET description = ?, source_group = ?, source_type = ?,
          custom_order = ?, capabilities = ?, login_controls = ?, login_browser = ?
          WHERE source_key = ?`, [summary.description, summary.groups.join(','), summary.sourceType,
          summary.customOrder, summary.capabilities.join(','), summary.loginControlCount,
          summary.loginRequiresBrowser, summary.key]);
      }
    });
  }
  private db(): relationalStore.RdbStore {
    if (!this.store) { throw new Error('书源数据尚未就绪'); }
    return this.store;
  }
  private async transaction(run: (tx: relationalStore.Transaction) => Promise<void>): Promise<void> {
    const tx = await this.db().createTransaction({ transactionType: relationalStore.TransactionType.IMMEDIATE });
    try { await run(tx); await tx.commit(); }
    catch (error) {
      try { await tx.rollback(); } catch (_) { /* The original failure stays visible. */ }
      throw error instanceof Error ? error : new Error(`${error}`);
    }
  }
  private definition(source: BookSource): string {
    if (source.kind === 'legado') { return source.definition; }
    const manifest = source.manifest;
    if (!manifest) { throw new Error('书源信息无法读取'); }
    return JSON.stringify(manifest);
  }
  private async write(tx: relationalStore.Transaction, source: BookSource, now: number): Promise<void> {
    const definition = this.definition(source);
    if (definition.length > maximumDefinitionChars) {
      throw new Error(`书源「${source.name}」内容过大，暂无法保存`);
    }
    const summary = SourceSummary.of(source, now);
    await tx.execute(sourceUpsertSql, [summary.key, summary.kind, summary.name, summary.description,
      summary.groups.join(','), summary.sourceType, summary.customOrder, summary.enabled, summary.manifestUrl,
      summary.capabilities.join(','), summary.loginControlCount, summary.loginRequiresBrowser, now, definition]);
  }
  private sourceFrom(row: relationalStore.ResultSet): BookSource {
    const kind = row.getString(row.getColumnIndex('kind'));
    const location = row.getString(row.getColumnIndex('manifest_url'));
    const definition = row.getString(row.getColumnIndex('definition_json'));
    const enabled = row.getLong(row.getColumnIndex('enabled')) !== 0;
    if (kind === 'legado') {
      return BookSource.legado(definition, enabled, /^https?:\/\//i.test(location) ? location : '');
    }
    return new BookSource(JSON.parse(definition) as SourceManifestData, location, enabled);
  }
  private summaryFrom(row: relationalStore.ResultSet): SourceSummary {
    const text = (name: string): string => row.getString(row.getColumnIndex(name));
    return new SourceSummary(text('source_key'), text('kind'), text('name'), text('description'),
      text('source_group') ? text('source_group').split(',') : [], row.getLong(row.getColumnIndex('source_type')),
      row.getLong(row.getColumnIndex('custom_order')), row.getLong(row.getColumnIndex('enabled')) !== 0,
      text('manifest_url'), text('capabilities') ? text('capabilities').split(',') : [],
      row.getLong(row.getColumnIndex('login_controls')), row.getLong(row.getColumnIndex('login_browser')) !== 0,
      row.getLong(row.getColumnIndex('updated_at')), row.getLong(row.getColumnIndex('last_login_at')));
  }
  async summaries(): Promise<SourceSummary[]> {
    const rows = await this.db().querySql(`SELECT ${summaryColumns} FROM book_sources ORDER BY custom_order, name`);
    const sources: SourceSummary[] = [];
    try { while (rows.goToNextRow()) { sources.push(this.summaryFrom(rows)); } }
    finally { rows.close(); }
    return sources;
  }
  async find(key: string): Promise<BookSource | undefined> {
    const rows = await this.db().querySql(
      'SELECT kind, manifest_url, definition_json, enabled FROM book_sources WHERE source_key = ?', [key]);
    try { return rows.goToFirstRow() ? this.sourceFrom(rows) : undefined; }
    finally { rows.close(); }
  }
  async savedBooks(): Promise<Record<string, string>> {
    const rows = await this.db().querySql('SELECT selection_key, book_id FROM source_saved_books LIMIT 50000');
    const saved: Record<string, string> = {};
    try {
      while (rows.goToNextRow()) {
        const key = rows.getString(rows.getColumnIndex('selection_key'));
        const bookId = rows.getString(rows.getColumnIndex('book_id'));
        if (key.length < 2400 && /^[a-f0-9]{64}$/i.test(bookId)) { saved[key] = bookId; }
      }
    } finally { rows.close(); }
    return saved;
  }
  async upsert(sources: BookSource[]): Promise<void> {
    if (sources.length === 0) { return; }
    const now = Date.now();
    await this.transaction(async (tx: relationalStore.Transaction) => {
      for (const source of sources) { await this.write(tx, source, now); }
    });
  }
  async setEnabledMany(keys: string[], enabled: boolean): Promise<void> {
    if (keys.length === 0) { return; }
    await this.transaction(async (tx: relationalStore.Transaction) => {
      for (const key of keys) { await tx.execute('UPDATE book_sources SET enabled = ? WHERE source_key = ?', [enabled, key]); }
    });
  }
  async setOrders(orders: SourceOrder[]): Promise<void> {
    if (orders.length === 0) { return; }
    await this.transaction(async (tx: relationalStore.Transaction) => {
      for (const order of orders) {
        await tx.execute('UPDATE book_sources SET custom_order = ? WHERE source_key = ?', [order.order, order.key]);
      }
    });
  }
  async noteLogin(key: string, at: number): Promise<void> {
    await this.db().executeSql('UPDATE book_sources SET last_login_at = ? WHERE source_key = ?', [at, key]);
  }
  async clearLogin(key: string): Promise<void> {
    await this.db().executeSql('UPDATE book_sources SET last_login_at = 0 WHERE source_key = ?', [key]);
  }
  async removeMany(keys: string[]): Promise<void> {
    if (keys.length === 0) { return; }
    await this.transaction(async (tx: relationalStore.Transaction) => {
      for (const key of keys) {
        const prefix = `${key}|`;
        await tx.execute('DELETE FROM source_saved_books WHERE source_key = ? OR substr(selection_key, 1, ?) = ?',
          [key, prefix.length, prefix]);
        await tx.execute('DELETE FROM book_sources WHERE source_key = ?', [key]);
      }
    });
  }
  async saveBook(selectionKey: string, sourceKey: string, bookId: string): Promise<void> {
    if (!/^[a-f0-9]{64}$/i.test(bookId) || selectionKey.length >= 2400) { throw new Error('书库记录格式有误'); }
    await this.db().executeSql(savedBookUpsertSql, [selectionKey, sourceKey, bookId, Date.now()]);
  }
  async migrateFromPreferences(context: common.Context, name: string): Promise<void> {
    const marker = await this.db().querySql('SELECT meta_value FROM source_meta WHERE meta_key = ?', ['preferences_migrated']);
    let migrated = false;
    try { migrated = marker.goToFirstRow(); } finally { marker.close(); }
    if (migrated) { return; }
    const legacy = await preferences.getPreferences(context, { name });
    const snapshot = parseLegacySnapshot(String(await legacy.get('sources', '[]')),
      String(await legacy.get('saved_books', '{}')));
    const now = Date.now();
    await this.transaction(async (tx: relationalStore.Transaction) => {
      for (const source of snapshot.sources) { await this.write(tx, source, now); }
      for (const selectionKey of Object.keys(snapshot.savedBooks)) {
        await tx.execute(savedBookUpsertSql, [selectionKey, sourceKeyForSelection(selectionKey, snapshot.sources),
          snapshot.savedBooks[selectionKey], now]);
      }
      await tx.execute('INSERT OR REPLACE INTO source_meta (meta_key, meta_value) VALUES (?, ?)',
        ['preferences_migrated', '1']);
    });
  }
}
