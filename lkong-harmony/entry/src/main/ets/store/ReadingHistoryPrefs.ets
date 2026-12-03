import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { asRecord, pickNumber, pickString } from '../network/JsonUtils';

const PREF_NAME = 'lkong_reading_history';
const KEY_ITEMS = 'items';
const MAX_HISTORY_COUNT = 100;

export interface ReadingProgressItem {
  tid: number;
  page: number;
  pid: string;
  title: string;
  updatedAt: number;
}

/**
 * 本地帖子阅读进度记忆（LRU 上限 100 条），支持长帖续读。
 */
export class ReadingHistoryPrefs {
  private static instance: ReadingHistoryPrefs = new ReadingHistoryPrefs();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private items: ReadingProgressItem[] = [];
  private mutatedInMemory: boolean = false;
  private writeChain: Promise<void> = Promise.resolve();

  private enqueueWrite(task: () => Promise<void>): Promise<void> {
    const next = this.writeChain.then(task, task);
    this.writeChain = next.catch(() => {
    });
    return next;
  }

  static getInstance(): ReadingHistoryPrefs {
    return ReadingHistoryPrefs.instance;
  }

  async ensureInit(context: common.Context): Promise<void> {
    if (this.initialized) {
      return;
    }
    if (this.initPromise !== null) {
      await this.initPromise;
      return;
    }
    this.initPromise = this.doInit(context);
    try {
      await this.initPromise;
    } finally {
      this.initPromise = null;
    }
  }

  private async doInit(context: common.Context): Promise<void> {
    try {
      this.prefs = await preferences.getPreferences(context, { name: PREF_NAME });
      const raw = String(await this.prefs.get(KEY_ITEMS, '[]'));
      if (!this.mutatedInMemory) {
        this.items = parseProgressList(raw);
      }
      this.initialized = true;
      if (this.mutatedInMemory) {
        await this.save();
      }
    } catch (error) {
      this.prefs = null;
    }
  }

  getProgress(tid: number): ReadingProgressItem | null {
    for (const item of this.items) {
      if (item.tid === tid) {
        return item;
      }
    }
    return null;
  }

  getCount(): number {
    return this.items.length;
  }

  async record(tid: number, page: number, pid: string, title: string): Promise<void> {
    if (tid <= 0 || page < 1) {
      return;
    }
    const next: ReadingProgressItem[] = [{
      tid: tid,
      page: page,
      pid: pid,
      title: title,
      updatedAt: Date.now()
    }];
    for (const item of this.items) {
      if (item.tid !== tid && next.length < MAX_HISTORY_COUNT) {
        next.push(item);
      }
    }
    this.items = next;
    await this.save();
  }

  async clearAll(): Promise<void> {
    this.items = [];
    await this.save();
  }

  private async save(): Promise<void> {
    this.mutatedInMemory = true;
    const snapshot = JSON.stringify(this.items);
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.put(KEY_ITEMS, snapshot);
        await this.prefs.flush();
      } catch (error) {
        // 忽略阅读进度写入异常。
      }
    });
  }
}

function parseProgressList(raw: string): ReadingProgressItem[] {
  const list: ReadingProgressItem[] = [];
  const seen = new Set<number>();
  try {
    const parsed = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return list;
    }
    for (const rawItem of parsed as Object[]) {
      if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
        continue;
      }
      const rec = asRecord(rawItem);
      const tid = pickNumber(rec, ['tid']);
      const page = pickNumber(rec, ['page']);
      if (tid <= 0 || page < 1 || seen.has(tid)) {
        continue;
      }
      seen.add(tid);
      list.push({
        tid: tid,
        page: page,
        pid: pickString(rec, ['pid']),
        title: pickString(rec, ['title']),
        updatedAt: pickNumber(rec, ['updatedAt'])
      });
      if (list.length >= MAX_HISTORY_COUNT) {
        break;
      }
    }
  } catch (error) {
    return [];
  }
  return list;
}
