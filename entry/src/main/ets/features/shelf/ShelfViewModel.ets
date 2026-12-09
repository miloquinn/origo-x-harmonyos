import { BookItem } from '../../core/library/BookItem';
import { LibraryStore } from '../../core/library/LibraryStore';
export { BookItem } from '../../core/library/BookItem';

/** One filter chip of the shelf. */
export interface ShelfFilterOption {
  index: number;
  label: string;
}

/** Shelf ordering, filtering and organize mode own no copies of shared book metadata. */
@ObservedV2
export class ShelfViewModel {
  /** The fourth sort choice shows the positions organize mode arranges. */
  static readonly manualSort: number = 3;
  static readonly sorts: string[] = ['最近阅读', '最近导入', '书名', '手动排序'];
  /** Chips in display order. Indexes keep their meaning: reading and finished predate the media classes. */
  static readonly filters: ShelfFilterOption[] = [
    { index: 0, label: '全部' }, { index: 3, label: '电子书' }, { index: 4, label: '书源' },
    { index: 1, label: '在读' }, { index: 2, label: '已读完' }
  ];
  /** Distance between two arranged books, so a new import lands on top without renumbering the shelf. */
  private static readonly orderStep: number = 1024;
  @Trace query: string = '';
  @Trace filterIndex: number = 0;
  @Trace sortIndex: number = 0;
  /** Group the shelf is filtered to, or '' for every group. */
  @Trace folderFilter: string = '';
  @Trace arranging: boolean = false;
  @Trace selectedIds: string[] = [];
  /** A shelf write is in flight; buttons wait for it instead of computing from a stale order. */
  @Trace busy: boolean = false;
  @Trace library: LibraryStore = LibraryStore.shared;
  private queue: Promise<void> = Promise.resolve();

  @Computed
  get books(): BookItem[] {
    return this.library.books;
  }

  @Computed
  get continueBook(): BookItem | undefined {
    return this.books.filter((book: BookItem) => book.lastReadAt > 0 && book.progress < 1)
      .sort((a: BookItem, b: BookItem) => b.lastReadAt - a.lastReadAt)[0];
  }

  /** Every book by position: unplaced imports first, then the arranged ones in their places. */
  @Computed
  get orderedBooks(): BookItem[] {
    return [...this.books].sort((a: BookItem, b: BookItem) => a.sortOrder - b.sortOrder || b.importedAt - a.importedAt);
  }

  @Computed
  get visibleBooks(): BookItem[] {
    const keyword: string = this.query.trim().toLowerCase();
    return this.books.filter((book: BookItem) => {
      const matchesQuery: boolean = `${book.title} ${book.author}`.toLowerCase().includes(keyword);
      return matchesQuery && this.matches(book) && (this.folderFilter === '' || book.folderId === this.folderFilter);
    }).sort((a: BookItem, b: BookItem) => this.sortIndex === ShelfViewModel.manualSort ? a.sortOrder - b.sortOrder ||
      b.importedAt - a.importedAt : this.sortIndex === 2 ? a.title.localeCompare(b.title, 'zh-CN') :
      this.sortIndex === 1 ? b.importedAt - a.importedAt : (b.lastReadAt - a.lastReadAt || b.importedAt - a.importedAt));
  }

  @Computed
  get selectedCount(): number {
    return this.selectedIds.length;
  }

  @Computed
  get allSelected(): boolean {
    const ids: string[] = this.visibleBooks.map((book: BookItem) => book.id);
    return ids.length > 0 && ids.every((id: string) => this.selectedIds.includes(id));
  }

  @Computed
  get canMoveUp(): boolean {
    return this.canMove(-1);
  }

  @Computed
  get canMoveDown(): boolean {
    return this.canMove(1);
  }

  private matches(book: BookItem): boolean {
    if (this.filterIndex === 1) { return book.lastReadAt > 0 && book.progress < 1; }
    if (this.filterIndex === 2) { return book.progress >= 1; }
    if (this.filterIndex === 3) { return book.mediaType === 'ebook'; }
    if (this.filterIndex === 4) { return book.mediaType === 'source'; }
    return true;
  }

  private indexes(): number[] {
    return this.selectedIds.map((id: string) => this.visibleBooks.findIndex((book: BookItem) => book.id === id))
      .filter((index: number) => index >= 0);
  }

  /** Whether a selected book has an unselected neighbour in that direction to swap with. */
  canMove(offset: number): boolean {
    const selected: number[] = this.indexes();
    return selected.some((index: number) => {
      const target: number = index + offset;
      return target >= 0 && target < this.visibleBooks.length && !selected.includes(target);
    });
  }

  toggle(id: string): void {
    this.selectedIds = this.selectedIds.includes(id)
      ? this.selectedIds.filter((item: string) => item !== id) : [...this.selectedIds, id];
  }

  toggleAll(): void {
    this.selectedIds = this.allSelected ? [] : this.visibleBooks.map((book: BookItem) => book.id);
  }

  /** Organizing always shows the whole shelf in manual order, so no move is ambiguous. */
  beginArrange(): void {
    this.arranging = true;
    this.query = '';
    this.filterIndex = 0;
    this.folderFilter = '';
    this.selectedIds = [];
    this.sortIndex = ShelfViewModel.manualSort;
  }

  endArrange(): void {
    this.arranging = false;
    this.selectedIds = [];
  }

  /** Moves every selected book one place; a neighbour that is selected too blocks the swap. */
  moveSelected(offset: number): Promise<void> {
    const selected: string[] = this.selectedIds;
    return this.reorder((ids: string[]) => ShelfViewModel.moved(ids, selected, offset));
  }

  /** Grid edit-mode drop: `to` is the position the dragged book was released on. */
  drop(from: number, to: number, success: boolean): Promise<void> {
    if (!success || to < 0 || to > this.visibleBooks.length) { return Promise.resolve(); }
    return this.reorder((ids: string[]) => ShelfViewModel.dropped(ids, from, to));
  }

  moveSelectedToFolder(folderId: string): Promise<void> {
    return this.assignFolder(this.selectedIds, folderId);
  }

  /** A deleted group releases its books back to the ungrouped shelf. */
  releaseFolder(folderId: string): Promise<void> {
    return this.assignFolder(this.library.books.filter((book: BookItem) => book.folderId === folderId)
      .map((book: BookItem) => book.id), '');
  }

  async removeSelected(): Promise<void> {
    const ids: string[] = this.selectedIds.slice();
    this.busy = true;
    try {
      await this.library.removeBooks(ids);
      this.selectedIds = this.selectedIds.filter((id: string) => !ids.includes(id));
    } finally { this.busy = false; }
  }

  /** Order writes run one after another: each step reads the order the previous step committed. */
  private reorder(apply: (ids: string[]) => string[]): Promise<void> {
    const pending: Promise<void> = this.queue.then(async () => {
      const ids: string[] = this.visibleBooks.map((book: BookItem) => book.id);
      const next: string[] = apply(ids);
      if (next.join(',') === ids.join(',')) { return; }
      const order: Map<string, number> = ShelfViewModel.orderAfter(this.library.books, ids, next);
      this.busy = true;
      try {
        await this.library.arrange((book: BookItem) => order.has(book.id) ? book.withShelf(order.get(book.id)!) : book);
      } finally { this.busy = false; }
    });
    this.queue = pending.catch((): void => {});
    return pending;
  }

  private async assignFolder(ids: string[], folderId: string): Promise<void> {
    const moving: Set<string> = new Set<string>(ids);
    this.busy = true;
    try {
      await this.library.arrange((book: BookItem) => moving.has(book.id) && book.folderId !== folderId
        ? book.withShelf(book.sortOrder, folderId) : book);
    } finally { this.busy = false; }
  }

  /** Each run of adjacent selected books shifts one place, swapping with the unselected book in its way. */
  static moved(ids: string[], selected: string[], offset: number): string[] {
    const chosen: Set<string> = new Set<string>(selected.filter((id: string) => ids.includes(id)));
    const next: string[] = [...ids];
    let start = 0;
    while (start < ids.length) {
      if (!chosen.has(ids[start])) { start++; continue; }
      let end = start;
      while (end + 1 < ids.length && chosen.has(ids[end + 1])) { end++; }
      if (offset < 0 && start > 0) {
        for (let index = start; index <= end; index++) { next[index - 1] = ids[index]; }
        next[end] = ids[start - 1];
      } else if (offset > 0 && end + 1 < ids.length) {
        for (let index = start; index <= end; index++) { next[index + 1] = ids[index]; }
        next[start] = ids[end + 1];
      }
      start = end + 1;
    }
    return next;
  }

  static dropped(ids: string[], from: number, to: number): string[] {
    const next: string[] = [...ids];
    if (from < 0 || from >= ids.length) { return next; }
    const moving: string[] = next.splice(from, 1);
    next.splice(to, 0, moving[0]);
    return next;
  }

  /**
   * New positions for every book a reorder touches. A shelf with distinct positions only permutes the values
   * of the slots it rearranges; a shelf that was never arranged gets real positions first.
   */
  static orderAfter(books: BookItem[], ids: string[], next: string[]): Map<string, number> {
    const full: BookItem[] = [...books].sort((a: BookItem, b: BookItem) => a.sortOrder - b.sortOrder || b.importedAt - a.importedAt);
    const arranged: Set<string> = new Set<string>(ids);
    const slots: number[] = [];
    let placed: boolean = true;
    for (let index = 0; index < full.length; index++) {
      if (index > 0 && full[index].sortOrder === full[index - 1].sortOrder) { placed = false; }
      if (arranged.has(full[index].id)) { slots.push(index); }
    }
    const order: Map<string, number> = new Map<string, number>();
    for (let rank = 0; rank < next.length && rank < slots.length; rank++) {
      order.set(next[rank], placed ? full[slots[rank]].sortOrder : (slots[rank] + 1) * ShelfViewModel.orderStep);
    }
    if (placed) { return order; }
    for (let index = 0; index < full.length; index++) {
      if (!arranged.has(full[index].id)) { order.set(full[index].id, (index + 1) * ShelfViewModel.orderStep); }
    }
    return order;
  }
}
