import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BlacklistUserItem } from '../model/Models';
import { asRecord, pickNumber, pickString } from '../network/JsonUtils';
import { KEY_BLOCKLIST_SEQ } from '../utils/AppConfig';

const PREF_NAME = 'lkong_blocklist';
const KEY_KEYWORDS = 'blocked_keywords';
const KEY_CLOUD_USERS = 'cloud_blocked_users';
const MAX_KEYWORDS = 50;

/**
 * 屏蔽管理存储：同步龙空官方云端黑名单用户缓存 + 本机关键词屏蔽列表。
 */
export class BlocklistPrefs {
  private static instance: BlocklistPrefs = new BlocklistPrefs();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private keywords: string[] = [];
  private cloudUsers: BlacklistUserItem[] = [];
  private blockedUidSet: Set<number> = new Set<number>();

  private constructor() {
    AppStorage.setOrCreate(KEY_BLOCKLIST_SEQ, 0);
  }

  static getInstance(): BlocklistPrefs {
    return BlocklistPrefs.instance;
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
      const rawKeywords = String(await this.prefs.get(KEY_KEYWORDS, '[]'));
      const rawUsers = String(await this.prefs.get(KEY_CLOUD_USERS, '[]'));
      this.keywords = parseKeywordArray(rawKeywords);
      this.cloudUsers = parseBlockedUsers(rawUsers);
      this.rebuildUidSet();
      this.initialized = true;
    } catch (error) {
      this.prefs = null;
    }
  }

  getKeywords(): string[] {
    const copy: string[] = [];
    for (const kw of this.keywords) {
      copy.push(kw);
    }
    return copy;
  }

  getBlockedUsers(): BlacklistUserItem[] {
    const copy: BlacklistUserItem[] = [];
    for (const u of this.cloudUsers) {
      copy.push(u);
    }
    return copy;
  }

  isUserBlocked(uid: number): boolean {
    if (uid <= 0) {
      return false;
    }
    return this.blockedUidSet.has(uid);
  }

  matchBlockedKeyword(text: string): string {
    if (text.length === 0 || this.keywords.length === 0) {
      return '';
    }
    const lower = text.toLowerCase();
    for (const kw of this.keywords) {
      if (lower.includes(kw.toLowerCase())) {
        return kw;
      }
    }
    return '';
  }

  isThreadBlocked(authorId: number, title: string): boolean {
    if (this.isUserBlocked(authorId)) {
      return true;
    }
    return this.matchBlockedKeyword(title).length > 0;
  }

  getPostBlockReason(authorId: number, plainText: string): string {
    if (this.isUserBlocked(authorId)) {
      return '已拉黑该用户';
    }
    const kw = this.matchBlockedKeyword(plainText);
    if (kw.length > 0) {
      return `命中屏蔽关键词「${kw}」`;
    }
    return '';
  }

  async replaceCloudBlockedUsers(users: BlacklistUserItem[]): Promise<void> {
    this.cloudUsers = [];
    const seen = new Set<number>();
    for (const u of users) {
      if (u.uid > 0 && !seen.has(u.uid)) {
        seen.add(u.uid);
        this.cloudUsers.push(u);
      }
    }
    this.rebuildUidSet();
    this.bumpSeq();
    await this.saveCloudUsers();
  }

  async setUserBlockedLocal(item: BlacklistUserItem, blocked: boolean): Promise<void> {
    if (item.uid <= 0) {
      return;
    }
    const next: BlacklistUserItem[] = [];
    if (blocked) {
      next.push(item);
    }
    for (const existing of this.cloudUsers) {
      if (existing.uid !== item.uid) {
        next.push(existing);
      }
    }
    this.cloudUsers = next;
    this.rebuildUidSet();
    this.bumpSeq();
    await this.saveCloudUsers();
  }

  async addKeyword(rawKeyword: string): Promise<boolean> {
    const trimmed = rawKeyword.trim();
    if (trimmed.length === 0) {
      return false;
    }
    const lower = trimmed.toLowerCase();
    for (const existing of this.keywords) {
      if (existing.toLowerCase() === lower) {
        return false;
      }
    }
    if (this.keywords.length >= MAX_KEYWORDS) {
      return false;
    }
    const next: string[] = [trimmed];
    for (const existing of this.keywords) {
      next.push(existing);
    }
    this.keywords = next;
    this.bumpSeq();
    await this.saveKeywords();
    return true;
  }

  async removeKeyword(keyword: string): Promise<void> {
    const next: string[] = [];
    for (const existing of this.keywords) {
      if (existing !== keyword) {
        next.push(existing);
      }
    }
    this.keywords = next;
    this.bumpSeq();
    await this.saveKeywords();
  }

  async clearCloudCache(): Promise<void> {
    this.cloudUsers = [];
    this.blockedUidSet.clear();
    this.bumpSeq();
    await this.saveCloudUsers();
  }

  async clearKeywords(): Promise<void> {
    this.keywords = [];
    this.bumpSeq();
    await this.saveKeywords();
  }

  private rebuildUidSet(): void {
    this.blockedUidSet.clear();
    for (const u of this.cloudUsers) {
      if (u.uid > 0) {
        this.blockedUidSet.add(u.uid);
      }
    }
  }

  private bumpSeq(): void {
    const prev = AppStorage.get<number>(KEY_BLOCKLIST_SEQ);
    AppStorage.setOrCreate(KEY_BLOCKLIST_SEQ, (prev === undefined ? 0 : prev) + 1);
  }

  private async saveKeywords(): Promise<void> {
    if (this.prefs === null) {
      return;
    }
    try {
      await this.prefs.put(KEY_KEYWORDS, JSON.stringify(this.keywords));
      await this.prefs.flush();
    } catch (error) {
      // 忽略写入异常。
    }
  }

  private async saveCloudUsers(): Promise<void> {
    if (this.prefs === null) {
      return;
    }
    try {
      await this.prefs.put(KEY_CLOUD_USERS, JSON.stringify(this.cloudUsers));
      await this.prefs.flush();
    } catch (error) {
      // 忽略写入异常。
    }
  }
}

function parseKeywordArray(raw: string): string[] {
  const result: string[] = [];
  const seen = new Set<string>();
  try {
    const parsed = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return result;
    }
    for (const item of parsed as Object[]) {
      if (typeof item === 'string') {
        const trimmed = item.trim();
        const lower = trimmed.toLowerCase();
        if (trimmed.length > 0 && !seen.has(lower) && result.length < MAX_KEYWORDS) {
          seen.add(lower);
          result.push(trimmed);
        }
      }
    }
  } catch (error) {
    return [];
  }
  return result;
}

function parseBlockedUsers(raw: string): BlacklistUserItem[] {
  const result: BlacklistUserItem[] = [];
  const seen = new Set<number>();
  try {
    const parsed = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return result;
    }
    for (const item of parsed as Object[]) {
      if (item === null || item === undefined || typeof item !== 'object') {
        continue;
      }
      const rec = asRecord(item);
      const uid = pickNumber(rec, ['uid']);
      if (uid <= 0 || seen.has(uid)) {
        continue;
      }
      seen.add(uid);
      result.push({
        uid: uid,
        name: pickString(rec, ['name']),
        avatarUrl: pickString(rec, ['avatarUrl']),
        dateline: pickString(rec, ['dateline']),
        remark: pickString(rec, ['remark'])
      });
    }
  } catch (error) {
    return [];
  }
  return result;
}
