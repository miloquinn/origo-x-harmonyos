import { SourceSummary } from '../../core/sources/SourceModels';

/** Lazy list source for management rows; selection only notifies the affected row. */
export class SourceSummarySource implements IDataSource {
  private values: SourceSummary[] = [];
  private listeners: Set<DataChangeListener> = new Set();
  totalCount(): number { return this.values.length; }
  getData(index: number): SourceSummary { return this.values[index]; }
  replace(values: SourceSummary[]): void {
    this.values = values;
    this.listeners.forEach((listener: DataChangeListener) => listener.onDataReloaded());
  }
  notify(index: number): void {
    if (index < 0 || index >= this.values.length) { return; }
    this.listeners.forEach((listener: DataChangeListener) => listener.onDataChange(index));
  }
  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener); }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener); }
}
