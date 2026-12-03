import { preferences } from '@kit.ArkData';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import {
  FontSizePreset,
  KEY_FONT_SIZE,
  KEY_IS_DARK,
  KEY_THEME_MODE,
  ThemeMode
} from '../utils/Theme';
import { WindowHelper } from '../utils/WindowHelper';

const PREF_NAME = 'lkong_display';
const KEY_STORED_THEME = 'theme_mode';
const KEY_STORED_FONT_SIZE = 'font_size';

/**
 * 显示与阅读偏好存储（主题模式、正文字号），通过 Preferences 持久化并同步到 AppStorage。
 */
export class DisplayPrefs {
  private static instance: DisplayPrefs = new DisplayPrefs();
  private prefs: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private systemIsDark: boolean = false;
  private themeMode: string = ThemeMode.SYSTEM;
  private fontSize: number = FontSizePreset.STANDARD;
  private themeMutatedInMemory: boolean = false;
  private fontMutatedInMemory: boolean = false;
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

  static getInstance(): DisplayPrefs {
    return DisplayPrefs.instance;
  }

  async ensureInit(context: common.Context, initialColorMode?: ConfigurationConstant.ColorMode): Promise<void> {
    if (initialColorMode !== undefined) {
      this.systemIsDark = initialColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      this.syncAppStorage();
    }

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
    let loadedOk = false;
    try {
      this.prefs = await preferences.getPreferences(context, { name: PREF_NAME });
      const storedTheme = String(await this.prefs.get(KEY_STORED_THEME, ThemeMode.SYSTEM));
      if (!this.themeMutatedInMemory) {
        this.themeMode = normalizeThemeMode(storedTheme);
      }
      const storedFont = Number(await this.prefs.get(KEY_STORED_FONT_SIZE, FontSizePreset.STANDARD));
      if (!this.fontMutatedInMemory) {
        this.fontSize = normalizeFontSize(storedFont);
      }
      loadedOk = true;
    } catch (error) {
      this.prefs = null;
    }

    if (loadedOk) {
      this.initialized = true;
    }
    if (this.themeMutatedInMemory && this.prefs !== null) {
      const targetTheme = this.themeMode;
      await this.enqueueWrite(async () => {
        if (this.prefs === null || this.themeMode !== targetTheme) {
          return;
        }
        try {
          await this.prefs.put(KEY_STORED_THEME, targetTheme);
          await this.prefs.flush();
        } catch (saveErr) {
          // 忽略补写异常。
        }
      });
    }
    if (this.fontMutatedInMemory && this.prefs !== null) {
      const targetFont = this.fontSize;
      await this.enqueueWrite(async () => {
        if (this.prefs === null || this.fontSize !== targetFont) {
          return;
        }
        try {
          await this.prefs.put(KEY_STORED_FONT_SIZE, targetFont);
          await this.prefs.flush();
        } catch (saveErr) {
          // 忽略补写异常。
        }
      });
    }
    this.applyColorMode(context);
    this.syncAppStorage();
  }

  async setThemeMode(context: common.Context, mode: string): Promise<void> {
    this.themeMutatedInMemory = true;
    this.themeMode = normalizeThemeMode(mode);
    this.applyColorMode(context);
    this.syncAppStorage();

    const targetTheme = this.themeMode;
    await this.enqueueWrite(async () => {
      if (this.prefs !== null && this.themeMode === targetTheme) {
        try {
          await this.prefs.put(KEY_STORED_THEME, targetTheme);
          await this.prefs.flush();
        } catch (error) {
          // 内存中已生效，持久化失败不阻塞切换。
        }
      }
    });
  }

  async setFontSize(size: number): Promise<void> {
    this.fontMutatedInMemory = true;
    this.fontSize = normalizeFontSize(size);
    this.syncAppStorage();

    const targetFont = this.fontSize;
    await this.enqueueWrite(async () => {
      if (this.prefs !== null && this.fontSize === targetFont) {
        try {
          await this.prefs.put(KEY_STORED_FONT_SIZE, targetFont);
          await this.prefs.flush();
        } catch (error) {
          // 内存中已生效，持久化失败不阻塞切换。
        }
      }
    });
  }

  onSystemColorModeChanged(colorMode: ConfigurationConstant.ColorMode | undefined): void {
    if (colorMode === undefined || this.themeMode !== ThemeMode.SYSTEM) {
      return;
    }
    this.systemIsDark = colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    this.syncAppStorage();
  }

  getThemeMode(): string {
    return this.themeMode;
  }

  getFontSize(): number {
    return this.fontSize;
  }

  isDarkEffective(): boolean {
    if (this.themeMode === ThemeMode.DARK) {
      return true;
    }
    if (this.themeMode === ThemeMode.LIGHT) {
      return false;
    }
    return this.systemIsDark;
  }

  private applyColorMode(context: common.Context): void {
    try {
      const appContext = context.getApplicationContext();
      if (this.themeMode === ThemeMode.DARK) {
        appContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else if (this.themeMode === ThemeMode.LIGHT) {
        appContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else {
        appContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (error) {
      // 忽略异常上下文下的颜色模式设置失败。
    }
  }

  private syncAppStorage(): void {
    const dark = this.isDarkEffective();
    AppStorage.setOrCreate(KEY_THEME_MODE, this.themeMode);
    AppStorage.setOrCreate(KEY_FONT_SIZE, this.fontSize);
    AppStorage.setOrCreate(KEY_IS_DARK, dark);
    WindowHelper.getInstance().applyThemeSystemBar(dark);
  }
}

function normalizeThemeMode(value: string): string {
  if (value === ThemeMode.LIGHT || value === ThemeMode.DARK || value === ThemeMode.SYSTEM) {
    return value;
  }
  return ThemeMode.SYSTEM;
}

function normalizeFontSize(value: number): number {
  if (
    value === FontSizePreset.SMALL ||
    value === FontSizePreset.STANDARD ||
    value === FontSizePreset.LARGE ||
    value === FontSizePreset.XLARGE
  ) {
    return value;
  }
  return FontSizePreset.STANDARD;
}
