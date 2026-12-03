import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';

/**
 * 登录态只保存 Cookie 字符串，不保存账号、密码、验证码。
 * 优先使用系统关键资产存储（@kit.AssetStoreKit / HUKS）加密保存；
 * 在不支持关键资产的环境中自动回退至本机沙箱 Preferences（已禁用云备份）。
 */

const PREF_NAME = 'lkong_settings';
const KEY_COOKIE = 'session_cookie';
const ASSET_ALIAS = 'com.nihaoa.lkong.session_cookie';

function stringToBytes(value: string): Uint8Array {
  const encoder = new util.TextEncoder();
  return encoder.encodeInto(value);
}

function bytesToString(bytes: Uint8Array): string {
  const decoder = util.TextDecoder.create('utf-8');
  return decoder.decodeToString(bytes);
}

export class CookieStore {
  private static instance: CookieStore = new CookieStore();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private cookie: string = '';
  private cookieMutatedInMemory: boolean = false;
  private assetAvailable: boolean = true;
  private writeChain: Promise<void> = Promise.resolve();

  private enqueueWrite(task: () => Promise<void>): Promise<void> {
    const next = this.writeChain.then(task, task);
    this.writeChain = next.catch(() => {
    });
    return next;
  }

  static getInstance(): CookieStore {
    return CookieStore.instance;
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
    let loadedCookie = '';
    let fromAsset = false;

    // 1. 优先从 AssetStoreKit 读取加密存储的 Cookie
    try {
      const assetCookie = await this.readFromAsset();
      if (assetCookie.length > 0) {
        loadedCookie = assetCookie;
        fromAsset = true;
      }
    } catch (error) {
      this.assetAvailable = false;
    }

    // 2. 初始化 Preferences，用于兜底或从旧版迁移明文 Cookie 至 AssetStoreKit
    let prefsReady = false;
    try {
      this.prefs = await preferences.getPreferences(context, { name: PREF_NAME });
      prefsReady = true;
      const stored = String(await this.prefs.get(KEY_COOKIE, ''));
      if (loadedCookie.length === 0 && stored.length > 0) {
        loadedCookie = stored;
        if (this.assetAvailable) {
          // 迁移至关键资产存储后清理明文 Preferences 副本
          const migrated = await this.writeToAsset(stored);
          if (migrated) {
            try {
              await this.prefs.put(KEY_COOKIE, '');
              await this.prefs.flush();
            } catch (cleanErr) {
              // 忽略迁移清理异常。
            }
          }
        }
      } else if (fromAsset && stored.length > 0) {
        try {
          await this.prefs.put(KEY_COOKIE, '');
          await this.prefs.flush();
        } catch (cleanErr) {
          // 忽略旧副本清理异常。
        }
      }
    } catch (error) {
      this.prefs = null;
    }

    if (!this.cookieMutatedInMemory && loadedCookie.length > 0) {
      this.cookie = normalizeCookie(loadedCookie);
    }

    if (prefsReady || this.assetAvailable) {
      this.initialized = true;
    }

    if (this.cookieMutatedInMemory) {
      const pending = this.cookie;
      await this.enqueueWrite(async () => {
        if (this.cookie !== pending) {
          return;
        }
        if (pending.length === 0) {
          await this.removeFromAsset();
          if (this.prefs !== null) {
            try {
              await this.prefs.put(KEY_COOKIE, '');
              await this.prefs.flush();
            } catch (cleanErr) {
              // 忽略初始化前清空异常。
            }
          }
          return;
        }
        let savedToAsset = false;
        if (this.assetAvailable) {
          savedToAsset = await this.writeToAsset(pending);
        }
        if (this.prefs !== null) {
          try {
            await this.prefs.put(KEY_COOKIE, savedToAsset ? '' : pending);
            await this.prefs.flush();
          } catch (saveErr) {
            // 忽略初始化前补写异常。
          }
        }
      });
    }
  }

  getCookie(): string {
    return this.cookie;
  }

  hasCookie(): boolean {
    return this.cookie.length > 0;
  }

  async setCookie(cookie: string): Promise<void> {
    this.cookieMutatedInMemory = true;
    this.cookie = normalizeCookie(cookie);
    if (this.cookie.length === 0) {
      await this.clearCookie();
      return;
    }

    const target = this.cookie;
    await this.enqueueWrite(async () => {
      if (this.cookie !== target) {
        return;
      }
      let savedToAsset = false;
      if (this.assetAvailable) {
        savedToAsset = await this.writeToAsset(target);
      }

      if (this.prefs !== null) {
        try {
          // 已写入 AssetStoreKit 时清空明文 Preferences；否则回退至 Preferences
          await this.prefs.put(KEY_COOKIE, savedToAsset ? '' : target);
          await this.prefs.flush();
        } catch (error) {
          // 内存中的登录态仍可用于本次会话，持久化失败不阻塞浏览。
        }
      }
    });
  }

  async clearCookie(): Promise<void> {
    this.cookieMutatedInMemory = true;
    this.cookie = '';
    await this.enqueueWrite(async () => {
      // 无条件清理 AssetStore，避免写入异常降级后旧账号密钥残留并在冷启动时恢复
      await this.removeFromAsset();
      if (this.prefs !== null) {
        try {
          await this.prefs.put(KEY_COOKIE, '');
          await this.prefs.flush();
        } catch (error) {
          // 内存中已清除，持久化失败不阻塞用户操作。
        }
      }
    });
  }

  maskSummary(): string {
    if (this.cookie.length === 0) {
      return '未登录';
    }
    return `已安全保存登录态（${this.cookie.length} 字符）`;
  }

  private async readFromAsset(): Promise<string> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, stringToBytes(ASSET_ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const results: Array<asset.AssetMap> = await asset.query(query);
      if (results.length === 0) {
        return '';
      }
      const secretVal = results[0].get(asset.Tag.SECRET);
      if (secretVal instanceof Uint8Array && secretVal.byteLength > 0) {
        return bytesToString(secretVal);
      }
      return '';
    } catch (error) {
      // 未找到记录（code 24000002）属于正常未登录状态，不关闭 assetAvailable
      const errObj = error as Record<string, Object>;
      const code = typeof errObj['code'] === 'number' ? (errObj['code'] as number) : 0;
      if (code === 24000002) {
        return '';
      }
      throw new Error('AssetStore unavailable');
    }
  }

  private async writeToAsset(cookieValue: string): Promise<boolean> {
    try {
      const attr: asset.AssetMap = new Map();
      attr.set(asset.Tag.ALIAS, stringToBytes(ASSET_ALIAS));
      attr.set(asset.Tag.SECRET, stringToBytes(cookieValue));
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attr);
      return true;
    } catch (error) {
      const errObj = error as Record<string, Object>;
      const code = typeof errObj['code'] === 'number' ? (errObj['code'] as number) : 0;
      if (code === 24000001 || code === 24000017 || code === 201) {
        this.assetAvailable = false;
      }
      await this.removeFromAsset();
      return false;
    }
  }

  private async removeFromAsset(): Promise<void> {
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, stringToBytes(ASSET_ALIAS));
      await asset.remove(query);
    } catch (error) {
      // 忽略记录不存在或系统清理异常。
    }
  }
}

/**
 * 兼容用户从浏览器直接复制 "Cookie: xxx" 的情况。
 * 剔除全部 CR/LF 换行符，防止 HTTP 请求头注入。
 */
export function normalizeCookie(value: string): string {
  let cookie = value.trim();
  if (cookie.toLowerCase().startsWith('cookie:')) {
    cookie = cookie.substring(7).trim();
  }
  return cookie.replace(/[\r\n]+/g, ' ').trim();
}

/**
 * 从 Set-Cookie / response.cookies 中提取 EGG_SESS 会话令牌。
 * 要求键名边界匹配，避免子串误匹配；优先匹配排在前面的最新 Set-Cookie。
 */
export function extractEggSession(cookies: string): string {
  if (cookies.length === 0) {
    return '';
  }
  const match = /(?:^|[;,\s])EGG_SESS=([^;,\s]+)/.exec(cookies);
  if (match === null || match[1].length === 0) {
    return '';
  }
  return `EGG_SESS=${match[1]}`;
}
