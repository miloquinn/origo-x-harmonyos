import { TextDocument } from '../../core/library/TextDocument';
import { TextMatch, TextSearch } from '../../core/library/TextSearch';

@ObservedV2
export class ReaderToolsViewModel {
  @Trace query: string = '';
  @Trace matches: TextMatch[] = [];
  @Trace searching: boolean = false;
  private revision: number = 0;
  private timer: number = -1;

  search(document: TextDocument | undefined, query: string): void {
    const revision = ++this.revision;
    this.query = query; this.matches = [];
    if (this.timer !== -1) { clearTimeout(this.timer); this.timer = -1; }
    this.searching = !!document && query.trim().length > 0;
    if (!document || !this.searching) { return; }
    this.timer = setTimeout(async () => {
      this.timer = -1;
      const matches = await TextSearch.find(document, query, () => this.revision !== revision);
      if (this.revision !== revision) { return; }
      this.matches = matches; this.searching = false;
    }, 180);
  }
  dispose(): void { this.revision++; if (this.timer !== -1) { clearTimeout(this.timer); } }
}
