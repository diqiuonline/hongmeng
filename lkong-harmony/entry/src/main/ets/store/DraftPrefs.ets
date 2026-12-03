import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { LocalDraft, QuickUserItem, UploadedImage } from '../model/Models';
import { asRecord, pickArray, pickNumber, pickString } from '../network/JsonUtils';

const PREF_NAME = 'lkong_local_drafts';
const KEY_INDEX = '__draft_keys__';
const MAX_DRAFT_COUNT = 30;
const MAX_DRAFT_AGE_MS = 30 * 24 * 60 * 60 * 1000;

/**
 * 仅本机保存的发帖/回帖草稿缓存（Preferences），按用户 UID 隔离并串行化写入。
 */
export class DraftPrefs {
  private static instance: DraftPrefs = new DraftPrefs();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private writeTail: Promise<void> = Promise.resolve();
  private memoryCache: Map<string, LocalDraft> = new Map<string, LocalDraft>();

  static getInstance(): DraftPrefs {
    return DraftPrefs.instance;
  }

  static buildNewThreadDraftKey(fid: number, uid: number = 0): string {
    return uid > 0 ? `u${uid}_new_${fid}` : `new_${fid}`;
  }

  static buildReplyDraftKey(tid: number, pid: string, uid: number = 0): string {
    const base = pid.length > 0 ? `reply_${tid}_${pid}` : `reply_${tid}`;
    return uid > 0 ? `u${uid}_${base}` : base;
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
      this.initialized = true;
    } catch (error) {
      this.prefs = null;
    }
  }

  private enqueueWrite(task: () => Promise<void>): Promise<void> {
    const next = this.writeTail.then(task, task);
    this.writeTail = next.catch(() => {
    });
    return next;
  }

  async getDraft(key: string): Promise<LocalDraft | null> {
    if (key.length === 0) {
      return null;
    }
    await this.writeTail;
    const cached = this.memoryCache.get(key);
    if (cached !== undefined) {
      if (cached.updatedAt > 0 && Date.now() - cached.updatedAt > MAX_DRAFT_AGE_MS) {
        this.memoryCache.delete(key);
        await this.clearDraft(key);
        return null;
      }
      return cached;
    }
    if (this.prefs === null) {
      return null;
    }
    try {
      const raw = String(await this.prefs.get(key, ''));
      if (raw.length === 0) {
        return null;
      }
      const parsed = JSON.parse(raw) as Object;
      const record = asRecord(parsed);
      const title = pickString(record, ['title']);
      const content = pickString(record, ['content']);
      const updatedAt = pickNumber(record, ['updatedAt']);
      if (updatedAt > 0 && Date.now() - updatedAt > MAX_DRAFT_AGE_MS) {
        await this.clearDraft(key);
        return null;
      }
      const rawImages = pickArray(record, ['images']);
      const images: UploadedImage[] = [];
      for (const rawImg of rawImages) {
        if (rawImg === null || rawImg === undefined || typeof rawImg !== 'object') {
          continue;
        }
        const imgRec = asRecord(rawImg);
        const imgKey = pickString(imgRec, ['key']);
        if (imgKey.length === 0) {
          continue;
        }
        images.push({
          key: imgKey,
          width: pickNumber(imgRec, ['width']),
          height: pickNumber(imgRec, ['height'])
        });
      }
      if (title.trim().length === 0 && content.trim().length === 0 && images.length === 0) {
        return null;
      }
      const rawMentions = pickArray(record, ['mentions']);
      const mentions: QuickUserItem[] = [];
      for (const rawMention of rawMentions) {
        if (rawMention === null || rawMention === undefined || typeof rawMention !== 'object') {
          continue;
        }
        const mRec = asRecord(rawMention);
        const mUid = pickNumber(mRec, ['uid']);
        const mName = pickString(mRec, ['name']);
        if (mUid > 0 && mName.length > 0 && mentions.length < 30) {
          mentions.push({
            uid: mUid,
            name: mName,
            avatarUrl: pickString(mRec, ['avatarUrl'])
          });
        }
      }
      const draft: LocalDraft = {
        title: title,
        content: content,
        images: images,
        mentions: mentions,
        updatedAt: updatedAt
      };
      this.memoryCache.set(key, draft);
      return draft;
    } catch (error) {
      return null;
    }
  }

  async saveDraft(key: string, draft: LocalDraft): Promise<void> {
    if (key.length === 0) {
      return;
    }
    if (draft.title.trim().length === 0 && draft.content.trim().length === 0 && draft.images.length === 0) {
      await this.clearDraft(key);
      return;
    }
    this.memoryCache.set(key, draft);
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.put(key, JSON.stringify(draft));
        const keys = await this.readKeyIndex();
        const nextKeys: string[] = [key];
        for (const k of keys) {
          if (k !== key) {
            nextKeys.push(k);
          }
        }
        while (nextKeys.length > MAX_DRAFT_COUNT) {
          const evicted = nextKeys.pop();
          if (evicted !== undefined) {
            this.memoryCache.delete(evicted);
            try {
              await this.prefs.delete(evicted);
            } catch (delErr) {
              // 忽略淘汰清理异常。
            }
          }
        }
        await this.prefs.put(KEY_INDEX, JSON.stringify(nextKeys));
        await this.prefs.flush();
      } catch (error) {
        // 内存缓存已保留，忽略持久化异常不影响编辑。
      }
    });
  }

  async clearDraft(key: string): Promise<void> {
    if (key.length === 0) {
      return;
    }
    this.memoryCache.delete(key);
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.delete(key);
        const keys = await this.readKeyIndex();
        const nextKeys: string[] = [];
        for (const k of keys) {
          if (k !== key) {
            nextKeys.push(k);
          }
        }
        await this.prefs.put(KEY_INDEX, JSON.stringify(nextKeys));
        await this.prefs.flush();
      } catch (error) {
        // 忽略本地草稿删除异常。
      }
    });
  }

  async clearAll(): Promise<void> {
    this.memoryCache.clear();
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.clear();
        await this.prefs.flush();
      } catch (error) {
        // 忽略全量清空草稿异常。
      }
    });
  }

  private async readKeyIndex(): Promise<string[]> {
    if (this.prefs === null) {
      return [];
    }
    try {
      const raw = String(await this.prefs.get(KEY_INDEX, '[]'));
      const parsed = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const result: string[] = [];
      for (const item of parsed as Object[]) {
        if (typeof item === 'string' && item.length > 0 && item !== KEY_INDEX) {
          result.push(item);
        }
      }
      return result;
    } catch (error) {
      return [];
    }
  }
}
