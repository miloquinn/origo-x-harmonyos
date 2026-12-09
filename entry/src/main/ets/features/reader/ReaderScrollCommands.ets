export interface ReaderScrollTarget {
  anchor: number;
  documentRevision: number;
  active: boolean;
}

/** A callback keeps the document revision from the list instance that created it. */
export class ReaderScrollCallback {
  private sink: (start: number, end: number, documentRevision: number) => void;
  private documentRevision: number;

  update(start: number, end: number): void {
    this.sink(start, end, this.documentRevision);
  }

  constructor(sink: (start: number, end: number, documentRevision: number) => void, documentRevision: number) {
    this.sink = sink;
    this.documentRevision = documentRevision;
  }
}

/** Keeps delayed layout restoration from overwriting a newer reader jump. */
export class ReaderScrollCommands {
  private timer: number = -1;
  private generation: number = 0;

  cancel(): void {
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.generation++;
  }

  jump(anchor: number, getTarget: () => ReaderScrollTarget | undefined,
    scrollToAnchor: (anchor: number) => void): void {
    this.cancel();
    const target = getTarget();
    if (target?.active) { scrollToAnchor(anchor); }
  }

  schedule(anchor: number, delay: number, getTarget: () => ReaderScrollTarget | undefined,
    scrollToAnchor: (anchor: number) => void): void {
    this.cancel();
    const generation = this.generation;
    const documentRevision = getTarget()?.documentRevision ?? -1;
    this.timer = setTimeout(() => {
      this.timer = -1;
      if (generation !== this.generation) { return; }
      const target = getTarget();
      if (!target?.active || target.documentRevision !== documentRevision || target.anchor !== anchor) { return; }
      scrollToAnchor(anchor);
    }, delay);
  }
}
