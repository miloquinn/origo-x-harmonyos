/** Task states. `paused`, `failed` and `cancelled` can be resumed or retried; only `running` is in flight. */
export type DownloadState = 'queued' | 'running' | 'paused' | 'completed' | 'failed' | 'cancelled';
/** `source` saves a book offline from a book source; `cache` keeps chapters or covers for later. */
export type DownloadKind = 'source' | 'cache';
/** Finished units out of a total: the shape of the progress callback SourceDownload.save reports with. */
export type DownloadProgress = (completed: number, total: number) => void;

/** Work the queue runs one item at a time. */
export interface DownloadJob {
  title: string;
  kind: DownloadKind;
  /** Units of work when known, such as the chapter count of a source save. */
  total: number;
  /** Resolves with a warning to show ('' when there is none) and rejects when the save failed. */
  run: (report: DownloadProgress) => Promise<string>;
  /** Tells a running job to stop; its promise must then settle. */
  cancel?: () => void;
}

/** One download. The queue alone changes its state; the shelf only reads it. */
@ObservedV2
export class DownloadTask {
  readonly id: string;
  readonly title: string;
  readonly kind: DownloadKind;
  readonly createdAt: number;
  @Trace state: DownloadState = 'queued';
  /** Units finished so far, such as chapters. */
  @Trace completed: number = 0;
  @Trace total: number;
  /** A warning from a finished save, or the reason a save failed. */
  @Trace message: string = '';
  private readonly job: DownloadJob;
  /** Counts launches; a launch that pause or cancel superseded no longer matches it. */
  private attempt: number = 0;

  constructor(id: string, job: DownloadJob, createdAt: number = Date.now()) {
    this.id = id;
    this.title = job.title;
    this.kind = job.kind;
    this.createdAt = createdAt;
    this.total = Number.isFinite(job.total) && job.total > 0 ? Math.floor(job.total) : 0;
    this.job = job;
  }

  /** 0 to 1. A finished save reads as done even when its work had no unit count. */
  get progress(): number {
    if (this.state === 'completed') { return 1; }
    return this.total > 0 ? Math.min(1, Math.max(0, this.completed / this.total)) : 0;
  }

  get pending(): boolean {
    return this.state === 'queued' || this.state === 'running';
  }

  /** Starts one launch. Progress and the outcome of an older launch are ignored from here on. */
  begin(): number {
    this.attempt++;
    this.state = 'running';
    this.completed = 0;
    return this.attempt;
  }

  report(attempt: number, completed: number, total: number): void {
    if (this.attempt !== attempt || this.state !== 'running') { return; }
    this.completed = Math.max(0, completed);
    if (Number.isFinite(total) && total > 0) { this.total = total; }
  }

  owns(attempt: number): boolean {
    return this.attempt === attempt && this.state === 'running';
  }

  execute(attempt: number): Promise<string> {
    return this.job.run((completed: number, total: number): void => { this.report(attempt, completed, total); });
  }

  /** Leaves the running state for the one the user chose and tells the worker to stop. */
  stop(state: DownloadState): void {
    this.attempt++;
    this.state = state;
    if (this.job.cancel) { this.job.cancel(); }
  }

  settle(state: DownloadState, message: string): void {
    this.state = state;
    this.message = message;
  }
}

/**
 * Shelf downloads, run one at a time in the order they arrive.
 *
 * The queue lives for the session: a transfer that cannot survive the process is not shown as if it did.
 * Wrap a worker with `enqueue`, passing it the `report` callback as its progress hook:
 * `run: async (report) => { await SourceDownload.save(context, api, selection, chapters, report); return ''; }`.
 */
@ObservedV2
export class DownloadQueue {
  private static instance: DownloadQueue | undefined = undefined;
  static get shared(): DownloadQueue {
    if (!DownloadQueue.instance) {
      DownloadQueue.instance = new DownloadQueue();
    }
    return DownloadQueue.instance;
  }
  @Trace tasks: DownloadTask[] = [];
  /** Launches in flight, including one the user paused or cancelled that is still stopping. */
  private running: number = 0;
  private sequence: number = 0;

  static label(state: DownloadState): string {
    if (state === 'running') { return '正在下载'; }
    if (state === 'paused') { return '已暂停'; }
    if (state === 'completed') { return '下载完成'; }
    if (state === 'failed') { return '下载失败'; }
    if (state === 'cancelled') { return '已取消'; }
    return '等待下载';
  }

  find(id: string): DownloadTask | undefined {
    return this.tasks.find((task: DownloadTask) => task.id === id);
  }

  @Computed
  get activeCount(): number {
    return this.tasks.filter((task: DownloadTask) => task.pending).length;
  }

  @Computed
  get finishedCount(): number {
    return this.tasks.filter((task: DownloadTask) => task.state === 'completed').length;
  }

  /** Adds work at the end of the queue and starts it as soon as nothing else is in flight. */
  enqueue(job: DownloadJob): DownloadTask {
    this.sequence++;
    const task: DownloadTask = new DownloadTask(`dl-${Date.now().toString(36)}-${this.sequence.toString(36)}`, job);
    this.tasks = [...this.tasks, task];
    this.pump();
    return task;
  }

  /** A queued task parks; a running one is told to stop and keeps the progress it made. */
  pause(id: string): boolean {
    const task: DownloadTask | undefined = this.find(id);
    if (!task) { return false; }
    if (task.state === 'running') { task.stop('paused'); return true; }
    if (task.state === 'queued') { task.state = 'paused'; return true; }
    return false;
  }

  resume(id: string): boolean {
    const task: DownloadTask | undefined = this.find(id);
    if (!task || task.state !== 'paused') { return false; }
    task.completed = 0;
    task.state = 'queued';
    this.pump();
    return true;
  }

  retry(id: string): boolean {
    const task: DownloadTask | undefined = this.find(id);
    if (!task || (task.state !== 'failed' && task.state !== 'cancelled')) { return false; }
    task.completed = 0;
    task.message = '';
    task.state = 'queued';
    this.pump();
    return true;
  }

  cancel(id: string): boolean {
    const task: DownloadTask | undefined = this.find(id);
    if (!task) { return false; }
    if (task.state === 'running' || task.state === 'queued') { task.stop('cancelled'); return true; }
    if (task.state === 'paused') { task.state = 'cancelled'; return true; }
    return false;
  }

  /** Removes a task nothing is waiting for; one still queued or running must be paused or cancelled first. */
  remove(id: string): boolean {
    const task: DownloadTask | undefined = this.find(id);
    if (!task || task.state === 'queued' || task.state === 'running') { return false; }
    this.tasks = this.tasks.filter((item: DownloadTask) => item.id !== id);
    return true;
  }

  /** Forgets every settled outcome; failed work stays until it is retried or removed. */
  clearCompleted(): void {
    this.tasks = this.tasks.filter((task: DownloadTask) => task.state !== 'completed' && task.state !== 'cancelled');
  }

  private pump(): void {
    if (this.running > 0) { return; }
    const next: DownloadTask | undefined = this.tasks.find((task: DownloadTask) => task.state === 'queued');
    if (!next) { return; }
    this.launch(next).catch((): void => {});
  }

  private async launch(task: DownloadTask): Promise<void> {
    const attempt: number = task.begin();
    this.running++;
    try {
      const warning: string = await task.execute(attempt);
      if (task.owns(attempt)) { task.settle('completed', warning); }
    } catch (error) {
      if (task.owns(attempt)) { task.settle('failed', (error as Error).message || '下载失败，请重试'); }
    } finally {
      // A paused or cancelled launch only releases the queue once its worker has stopped.
      this.running--;
      this.pump();
    }
  }
}
