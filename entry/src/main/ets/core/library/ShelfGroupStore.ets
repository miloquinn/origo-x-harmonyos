import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

/** A shelf group. Books carry the group id themselves; `order` is the display position. */
export class ShelfGroup {
  readonly id: string;
  readonly name: string;
  readonly order: number;
  readonly createdAt: number;

  constructor(id: string, name: string, order: number, createdAt: number) {
    this.id = id;
    this.name = name;
    this.order = order;
    this.createdAt = createdAt;
  }
}

/** Shelf groups and their Preferences record. Books are not touched here: the shelf assigns them. */
@ObservedV2
export class ShelfGroupStore {
  static readonly maxNameLength: number = 60;
  private static instance: ShelfGroupStore | undefined = undefined;
  static get shared(): ShelfGroupStore {
    if (!ShelfGroupStore.instance) {
      ShelfGroupStore.instance = new ShelfGroupStore();
    }
    return ShelfGroupStore.instance;
  }
  @Trace groups: ShelfGroup[] = [];
  @Trace ready: boolean = false;
  @Trace error: string = '';
  private prefs: preferences.Preferences | undefined = undefined;
  /** The last record known to be on disk; it is restored when a flush fails. */
  private stored: string = '[]';

  /** Reads the saved groups once. Later calls only wait until the store is ready. */
  async load(context?: common.Context): Promise<void> {
    if (this.ready) { return; }
    try {
      if (!context) { throw new Error('no context'); }
      this.prefs = await preferences.getPreferences(context, { name: 'shelf_groups_v1' });
      this.adopt(String(await this.prefs.get('groups', '[]')));
      this.error = '';
      this.ready = true;
    } catch (_) {
      this.prefs = undefined;
      this.error = '分组加载失败，请重启应用后重试';
    }
  }

  private adopt(text: string): void {
    this.groups = ShelfGroupStore.restore(text);
    this.stored = ShelfGroupStore.serialize(this.groups);
  }

  static clean(name: string): string {
    const trimmed: string = name.trim();
    if (!trimmed) { throw new Error('请输入分组名称'); }
    if (trimmed.length > ShelfGroupStore.maxNameLength) {
      throw new Error(`分组名称最多 ${ShelfGroupStore.maxNameLength} 个字`);
    }
    return trimmed;
  }

  static serialize(groups: ShelfGroup[]): string {
    return JSON.stringify(groups);
  }

  /** Damaged entries are skipped; the groups around them stay usable. */
  static restore(text: string): ShelfGroup[] {
    const groups: ShelfGroup[] = [];
    let parsed: ShelfGroup[] = [];
    try { parsed = JSON.parse(text) as ShelfGroup[]; } catch (_) { return groups; }
    if (!Array.isArray(parsed)) { return groups; }
    for (const item of parsed) {
      if (typeof item?.id !== 'string' || !/^[a-z0-9-]{6,64}$/i.test(item.id) || typeof item.name !== 'string' ||
        !item.name.trim() || !Number.isFinite(item.createdAt)) { continue; }
      groups.push(new ShelfGroup(item.id, item.name.trim().slice(0, ShelfGroupStore.maxNameLength),
        Number.isFinite(item.order) ? item.order : groups.length, item.createdAt));
    }
    return groups.sort((a: ShelfGroup, b: ShelfGroup) => a.order - b.order || a.createdAt - b.createdAt);
  }

  async create(name: string): Promise<ShelfGroup> {
    const order: number = this.groups.reduce((largest: number, group: ShelfGroup) => Math.max(largest, group.order), 0) + 1;
    const group: ShelfGroup = new ShelfGroup(ShelfGroupStore.identifier(), ShelfGroupStore.clean(name), order, Date.now());
    await this.commit([...this.groups, group]);
    return group;
  }

  async rename(id: string, name: string): Promise<void> {
    const cleaned: string = ShelfGroupStore.clean(name);
    const next: ShelfGroup[] = this.groups.map((group: ShelfGroup) =>
      new ShelfGroup(group.id, group.id === id ? cleaned : group.name, group.order, group.createdAt));
    if (next.every((group: ShelfGroup, index: number) => group.name === this.groups[index].name)) { return; }
    await this.commit(next);
  }

  /** The books of a removed group keep their place; the shelf releases them from the id it no longer finds. */
  async remove(id: string): Promise<void> {
    if (!this.groups.some((group: ShelfGroup) => group.id === id)) { return; }
    await this.commit(this.groups.filter((group: ShelfGroup) => group.id !== id));
  }

  async upsertSynced(id: string, name: string, order: number, createdAt: number): Promise<void> {
    if (!this.prefs || !id.trim() || !name.trim()) { return; }
    const safeName = name.trim().slice(0, ShelfGroupStore.maxNameLength);
    const safeOrder = Number.isFinite(order) ? Math.max(0, Math.floor(order)) : this.groups.length + 1;
    const safeCreated = Number.isFinite(createdAt) && createdAt > 0 ? Math.floor(createdAt) : Date.now();
    const updated = new ShelfGroup(id.trim().slice(0, 64), safeName, safeOrder, safeCreated);
    const exists = this.groups.some((g: ShelfGroup) => g.id === updated.id);
    const next = exists ?
      this.groups.map((g: ShelfGroup) => g.id === updated.id ? updated : g) :
      [...this.groups, updated];
    next.sort((a: ShelfGroup, b: ShelfGroup) => a.order - b.order || a.createdAt - b.createdAt);
    await this.commit(next);
  }

  /** Saves first and changes the visible list only when the record is on disk. */
  private async commit(groups: ShelfGroup[]): Promise<void> {
    if (!this.prefs) { throw new Error('分组正在加载，请稍后再试'); }
    const text: string = ShelfGroupStore.serialize(groups);
    try {
      await this.prefs.put('groups', text);
      await this.prefs.flush();
      this.stored = text;
    } catch (_) {
      // A failed flush still changed the Preferences cache; put the last saved record back.
      try { await this.prefs.put('groups', this.stored); await this.prefs.flush(); } catch (_) { /* Retried by the next write. */ }
      throw new Error('分组保存失败，请检查设备存储空间后重试');
    }
    this.groups = groups;
  }

  private static identifier(): string {
    return `g${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
  }
}
