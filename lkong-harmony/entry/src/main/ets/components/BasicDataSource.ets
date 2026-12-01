/**
 * 通用 LazyForEach 数据源封装，支持全量替换、尾部追加与前插通知。
 */
export class BasicDataSource<T> implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private items: T[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  getAll(): T[] {
    return this.items;
  }

  setData(nextItems: T[]): void {
    const copied: T[] = [];
    for (const item of nextItems) {
      copied.push(item);
    }
    this.items = copied;
    this.notifyDataReload();
  }

  appendItems(extra: T[]): void {
    if (extra.length === 0) {
      return;
    }
    const startIndex = this.items.length;
    for (const item of extra) {
      this.items.push(item);
    }
    for (let i = 0; i < extra.length; i++) {
      this.notifyDataAdd(startIndex + i);
    }
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  notifyDataReload(): void {
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }

  notifyDataAdd(index: number): void {
    for (const listener of this.listeners) {
      listener.onDataAdd(index);
    }
  }

  notifyDataChange(index: number): void {
    for (const listener of this.listeners) {
      listener.onDataChange(index);
    }
  }
}
