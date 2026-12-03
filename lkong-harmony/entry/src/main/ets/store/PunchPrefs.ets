import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { KEY_AUTO_PUNCH_ENABLED, KEY_AUTO_PUNCH_LAST_NOTE } from '../utils/AppConfig';

const PREF_NAME = 'lkong_punch';
const KEY_ENABLED = 'auto_punch_enabled';
const KEY_LAST_PUNCH_DATE = 'last_punch_date';
const KEY_LAST_PUNCH_UID = 'last_punch_uid';
const KEY_LAST_AUTO_NOTE = 'last_auto_note';

/**
 * 每日自动签到偏好与最近签到状态持久化（Preferences + AppStorage）。
 */
export class PunchPrefs {
  private static instance: PunchPrefs = new PunchPrefs();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private autoPunchEnabled: boolean = true;
  private enabledMutatedInMemory: boolean = false;
  private lastPunchDate: string = '';
  private lastPunchUid: number = 0;
  private lastAutoNote: string = '';
  private runtimeMutatedInMemory: boolean = false;
  private writeChain: Promise<void> = Promise.resolve();

  private enqueueWrite(task: () => Promise<void>): Promise<void> {
    const next = this.writeChain.then(task, task);
    this.writeChain = next.catch(() => {
    });
    return next;
  }

  private constructor() {
    this.syncAppStorage();
  }

  static getInstance(): PunchPrefs {
    return PunchPrefs.instance;
  }

  async ensureInit(context: common.Context): Promise<void> {
    if (this.initialized) {
      this.syncAppStorage();
      return;
    }
    if (this.initPromise !== null) {
      await this.initPromise;
      this.syncAppStorage();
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
      const rawEnabled = await this.prefs.get(KEY_ENABLED, true);
      if (!this.enabledMutatedInMemory) {
        if (typeof rawEnabled === 'boolean') {
          this.autoPunchEnabled = rawEnabled;
        } else {
          this.autoPunchEnabled = String(rawEnabled) !== 'false';
        }
      }
      if (!this.runtimeMutatedInMemory) {
        this.lastPunchDate = String(await this.prefs.get(KEY_LAST_PUNCH_DATE, ''));
        const rawUid = Number(await this.prefs.get(KEY_LAST_PUNCH_UID, 0));
        this.lastPunchUid = isNaN(rawUid) ? 0 : rawUid;
        this.lastAutoNote = String(await this.prefs.get(KEY_LAST_AUTO_NOTE, ''));
      }
      this.initialized = true;
      if (this.enabledMutatedInMemory) {
        const enabledVal = this.autoPunchEnabled;
        await this.enqueueWrite(async () => {
          if (this.prefs !== null) {
            try {
              await this.prefs.put(KEY_ENABLED, enabledVal);
              await this.prefs.flush();
            } catch (err) {
              // 忽略。
            }
          }
        });
      }
      if (this.runtimeMutatedInMemory) {
        await this.flushRuntimeState();
      }
    } catch (error) {
      this.prefs = null;
    }
    this.syncAppStorage();
  }

  isEnabled(): boolean {
    return this.autoPunchEnabled;
  }

  async setEnabled(enabled: boolean): Promise<void> {
    this.enabledMutatedInMemory = true;
    this.autoPunchEnabled = enabled;
    this.syncAppStorage();

    await this.enqueueWrite(async () => {
      if (this.prefs !== null) {
        try {
          await this.prefs.put(KEY_ENABLED, enabled);
          await this.prefs.flush();
        } catch (error) {
          // 内存中已生效，持久化失败不阻塞开关切换。
        }
      }
    });
  }

  isPunchedTodayForUid(uid: number, today: string): boolean {
    if (today.length === 0 || this.lastPunchDate !== today) {
      return false;
    }
    if (uid <= 0 || this.lastPunchUid <= 0) {
      return false;
    }
    return this.lastPunchUid === uid;
  }

  async recordPunched(uid: number, today: string, note?: string): Promise<void> {
    this.runtimeMutatedInMemory = true;
    this.lastPunchDate = today;
    if (uid > 0) {
      this.lastPunchUid = uid;
    }
    if (note !== undefined) {
      this.lastAutoNote = note;
    }
    this.syncAppStorage();
    await this.flushRuntimeState();
  }

  async recordAutoNote(note: string): Promise<void> {
    this.runtimeMutatedInMemory = true;
    this.lastAutoNote = note;
    this.syncAppStorage();
    await this.flushRuntimeState();
  }

  async clearRuntimeState(): Promise<void> {
    this.runtimeMutatedInMemory = true;
    this.lastPunchDate = '';
    this.lastPunchUid = 0;
    this.lastAutoNote = '';
    this.syncAppStorage();
    await this.flushRuntimeState();
  }

  private async flushRuntimeState(): Promise<void> {
    const dateSnapshot = this.lastPunchDate;
    const uidSnapshot = this.lastPunchUid;
    const noteSnapshot = this.lastAutoNote;
    await this.enqueueWrite(async () => {
      if (this.prefs === null) {
        return;
      }
      try {
        await this.prefs.put(KEY_LAST_PUNCH_DATE, dateSnapshot);
        await this.prefs.put(KEY_LAST_PUNCH_UID, uidSnapshot);
        await this.prefs.put(KEY_LAST_AUTO_NOTE, noteSnapshot);
        await this.prefs.flush();
      } catch (error) {
        // 忽略本地记录写入异常。
      }
    });
  }

  private syncAppStorage(): void {
    AppStorage.setOrCreate(KEY_AUTO_PUNCH_ENABLED, this.autoPunchEnabled);
    AppStorage.setOrCreate(KEY_AUTO_PUNCH_LAST_NOTE, this.lastAutoNote);
  }
}
