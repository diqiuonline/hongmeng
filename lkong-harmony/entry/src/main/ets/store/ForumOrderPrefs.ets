import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Forum } from '../model/Models';

const PREF_NAME = 'lkong_forum_prefs';
const KEY_PINNED_FIDS = 'pinned_fids';
const KEY_ORDER_FIDS = 'order_fids';
const KEY_SEARCH_HISTORY = 'search_history';
const MAX_SEARCH_HISTORY = 10;

/**
 * 版块常用置顶、自定义排序与最近搜索历史本地持久化。
 */
export class ForumOrderPrefs {
  private static instance: ForumOrderPrefs = new ForumOrderPrefs();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private pinnedFids: number[] = [];
  private orderFids: number[] = [];
  private searchHistory: string[] = [];
  private orderMutatedInMemory: boolean = false;
  private historyMutatedInMemory: boolean = false;
  private writeChain: Promise<void> = Promise.resolve();

  private enqueueWrite(task: () => Promise<void>): Promise<void> {
    const next = this.writeChain.then(task, task);
    this.writeChain = next.catch(() => {
    });
    return next;
  }

  static getInstance(): ForumOrderPrefs {
    return ForumOrderPrefs.instance;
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
      const rawPinned = String(await this.prefs.get(KEY_PINNED_FIDS, '[]'));
      const rawOrder = String(await this.prefs.get(KEY_ORDER_FIDS, '[]'));
      const rawHistory = String(await this.prefs.get(KEY_SEARCH_HISTORY, '[]'));
      if (!this.orderMutatedInMemory) {
        this.pinnedFids = parseNumberArray(rawPinned);
        this.orderFids = parseNumberArray(rawOrder);
      }
      if (!this.historyMutatedInMemory) {
        this.searchHistory = parseStringArray(rawHistory);
      }
      this.initialized = true;
      if (this.orderMutatedInMemory) {
        await this.saveForumOrder();
      }
      if (this.historyMutatedInMemory) {
        await this.saveSearchHistory();
      }
    } catch (error) {
      this.prefs = null;
    }
  }

  isPinned(fid: number): boolean {
    return containsNumber(this.pinnedFids, fid);
  }

  applyOrder(forums: Forum[]): Forum[] {
    const forumMap = new Map<number, Forum>();
    for (const forum of forums) {
      forumMap.set(forum.fid, forum);
    }

    const result: Forum[] = [];
    const added = new Set<number>();

    // 1. 已置顶版块排在最前面
    for (const fid of this.pinnedFids) {
      const target = forumMap.get(fid);
      if (target !== undefined && !added.has(fid)) {
        result.push(target);
        added.add(fid);
      }
    }

    // 2. 自定义排序区（仅非置顶且仍存在的版块）
    for (const fid of this.orderFids) {
      const target = forumMap.get(fid);
      if (target !== undefined && !added.has(fid)) {
        result.push(target);
        added.add(fid);
      }
    }

    // 3. 服务端新增版块按默认顺序追加到末尾
    for (const forum of forums) {
      if (!added.has(forum.fid)) {
        result.push(forum);
        added.add(forum.fid);
      }
    }

    return result;
  }

  getPinnedForums(forums: Forum[]): Forum[] {
    const ordered = this.applyOrder(forums);
    const result: Forum[] = [];
    for (const forum of ordered) {
      if (this.isPinned(forum.fid)) {
        result.push(forum);
      }
    }
    return result;
  }

  /**
   * 供版块详情页直接切换置顶状态（不依赖首页完整版块列表快照）。
   */
  async togglePinStandalone(fid: number): Promise<boolean> {
    if (fid <= 0) {
      return false;
    }
    if (this.isPinned(fid)) {
      const nextPinned: number[] = [];
      for (const item of this.pinnedFids) {
        if (item !== fid) {
          nextPinned.push(item);
        }
      }
      this.pinnedFids = nextPinned;
      const nextOrder: number[] = [fid];
      for (const item of this.orderFids) {
        if (item !== fid && !containsNumber(nextPinned, item)) {
          nextOrder.push(item);
        }
      }
      this.orderFids = nextOrder;
      await this.saveForumOrder();
      return false;
    } else {
      const nextPinned: number[] = [];
      for (const item of this.pinnedFids) {
        nextPinned.push(item);
      }
      nextPinned.push(fid);
      this.pinnedFids = nextPinned;
      await this.saveForumOrder();
      return true;
    }
  }

  async togglePin(fid: number, allForums: Forum[]): Promise<void> {
    const ordered = this.applyOrder(allForums);
    const visibleSet = new Set<number>();
    for (const forum of allForums) {
      visibleSet.add(forum.fid);
    }

    const currentlyPinned = this.isPinned(fid);
    if (currentlyPinned) {
      const nextPinned: number[] = [];
      for (const item of this.pinnedFids) {
        if (item !== fid) {
          nextPinned.push(item);
        }
      }
      // 取消置顶后排在普通区首位，不再向 orderFids 冗余写入置顶项
      const nextOrder: number[] = [fid];
      for (const forum of ordered) {
        if (forum.fid !== fid && !containsNumber(nextPinned, forum.fid)) {
          nextOrder.push(forum.fid);
        }
      }
      // 保留不在当前列表快照里的其他已排序 fid
      for (const oldFid of this.orderFids) {
        if (!visibleSet.has(oldFid) && !containsNumber(nextPinned, oldFid) && !containsNumber(nextOrder, oldFid)) {
          nextOrder.push(oldFid);
        }
      }
      this.pinnedFids = nextPinned;
      this.orderFids = nextOrder;
    } else {
      const nextPinned: number[] = [];
      for (const forum of ordered) {
        if (this.isPinned(forum.fid)) {
          nextPinned.push(forum.fid);
        }
      }
      // 保留不在当前列表快照里的隐藏置顶项
      for (const oldPin of this.pinnedFids) {
        if (!visibleSet.has(oldPin) && !containsNumber(nextPinned, oldPin)) {
          nextPinned.push(oldPin);
        }
      }
      if (!containsNumber(nextPinned, fid)) {
        nextPinned.push(fid);
      }
      this.pinnedFids = nextPinned;
    }

    await this.saveForumOrder();
  }

  /**
   * direction: -1 上移, 1 下移, -2 移至所在分组首位
   */
  async moveForum(
    fid: number,
    direction: number,
    allForums: Forum[],
    onlyPinnedScope: boolean
  ): Promise<void> {
    const ordered = this.applyOrder(allForums);
    const visibleSet = new Set<number>();
    const pinnedList: number[] = [];
    const unpinnedList: number[] = [];

    for (const forum of ordered) {
      visibleSet.add(forum.fid);
      if (this.isPinned(forum.fid)) {
        pinnedList.push(forum.fid);
      } else {
        unpinnedList.push(forum.fid);
      }
    }

    if (onlyPinnedScope || this.isPinned(fid)) {
      if (reorderNumberList(pinnedList, fid, direction)) {
        for (const oldPin of this.pinnedFids) {
          if (!visibleSet.has(oldPin) && !containsNumber(pinnedList, oldPin)) {
            pinnedList.push(oldPin);
          }
        }
        this.pinnedFids = pinnedList;
        await this.saveForumOrder();
      }
      return;
    }

    if (reorderNumberList(unpinnedList, fid, direction)) {
      for (const oldOrder of this.orderFids) {
        if (!visibleSet.has(oldOrder) && !this.isPinned(oldOrder) && !containsNumber(unpinnedList, oldOrder)) {
          unpinnedList.push(oldOrder);
        }
      }
      this.orderFids = unpinnedList;
      await this.saveForumOrder();
    }
  }

  async resetOrder(clearPinned: boolean = false): Promise<void> {
    this.orderFids = [];
    if (clearPinned) {
      this.pinnedFids = [];
    }
    await this.saveForumOrder();
  }

  getSearchHistory(): string[] {
    const copy: string[] = [];
    for (const item of this.searchHistory) {
      copy.push(item);
    }
    return copy;
  }

  async addSearchHistory(keyword: string): Promise<void> {
    const trimmed = keyword.trim();
    if (trimmed.length === 0) {
      return;
    }
    if (this.searchHistory.length > 0 && this.searchHistory[0] === trimmed) {
      return;
    }
    const next: string[] = [trimmed];
    for (const item of this.searchHistory) {
      if (item !== trimmed && next.length < MAX_SEARCH_HISTORY) {
        next.push(item);
      }
    }
    this.searchHistory = next;
    await this.saveSearchHistory();
  }

  async removeSearchHistoryItem(keyword: string): Promise<void> {
    const next: string[] = [];
    for (const item of this.searchHistory) {
      if (item !== keyword) {
        next.push(item);
      }
    }
    this.searchHistory = next;
    await this.saveSearchHistory();
  }

  async clearSearchHistory(): Promise<void> {
    this.searchHistory = [];
    await this.saveSearchHistory();
  }

  private async saveForumOrder(): Promise<void> {
    this.orderMutatedInMemory = true;
    const pinnedSnap = JSON.stringify(this.pinnedFids);
    const orderSnap = JSON.stringify(this.orderFids);
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.put(KEY_PINNED_FIDS, pinnedSnap);
        await this.prefs.put(KEY_ORDER_FIDS, orderSnap);
        await this.prefs.flush();
      } catch (error) {
        // 持久化失败不影响当前内存态生效。
      }
    });
  }

  private async saveSearchHistory(): Promise<void> {
    this.historyMutatedInMemory = true;
    const historySnap = JSON.stringify(this.searchHistory);
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.put(KEY_SEARCH_HISTORY, historySnap);
        await this.prefs.flush();
      } catch (error) {
        // 持久化失败不影响当前内存态生效。
      }
    });
  }
}

function containsNumber(list: number[], target: number): boolean {
  for (const item of list) {
    if (item === target) {
      return true;
    }
  }
  return false;
}

function reorderNumberList(list: number[], target: number, direction: number): boolean {
  let index = -1;
  for (let i = 0; i < list.length; i++) {
    if (list[i] === target) {
      index = i;
      break;
    }
  }
  if (index < 0) {
    return false;
  }
  if (direction === -2) {
    if (index === 0) {
      return false;
    }
    list.splice(index, 1);
    list.unshift(target);
    return true;
  }
  if (direction === -1) {
    if (index <= 0) {
      return false;
    }
    const prev = list[index - 1];
    list[index - 1] = list[index];
    list[index] = prev;
    return true;
  }
  if (direction === 1) {
    if (index >= list.length - 1) {
      return false;
    }
    const next = list[index + 1];
    list[index + 1] = list[index];
    list[index] = next;
    return true;
  }
  return false;
}

function parseNumberArray(raw: string): number[] {
  const result: number[] = [];
  const seen = new Set<number>();
  try {
    const parsed = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return result;
    }
    const list = parsed as Object[];
    for (const item of list) {
      if (typeof item === 'number' && isFinite(item) && item > 0 && !seen.has(item)) {
        result.push(item);
        seen.add(item);
      }
    }
  } catch (error) {
    return [];
  }
  return result;
}

function parseStringArray(raw: string): string[] {
  const result: string[] = [];
  const seen = new Set<string>();
  try {
    const parsed = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return result;
    }
    const list = parsed as Object[];
    for (const item of list) {
      if (typeof item === 'string') {
        const trimmed = item.trim();
        if (trimmed.length > 0 && !seen.has(trimmed) && result.length < MAX_SEARCH_HISTORY) {
          result.push(trimmed);
          seen.add(trimmed);
        }
      }
    }
  } catch (error) {
    return [];
  }
  return result;
}
