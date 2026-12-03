import { LengthMetrics } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { ApiError, BlacklistUserItem, ErrorKind } from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { DraftPrefs } from '../store/DraftPrefs';
import { ForumOrderPrefs } from '../store/ForumOrderPrefs';
import { PunchPrefs } from '../store/PunchPrefs';
import { ReadingHistoryPrefs } from '../store/ReadingHistoryPrefs';
import {
  AppConfig,
  KEY_AUTO_PUNCH_ENABLED,
  KEY_AUTO_PUNCH_LAST_NOTE,
  KEY_BLOCKLIST_SEQ,
  KEY_SESSION_EPOCH
} from '../utils/AppConfig';
import { AppNavigator, Routes } from '../utils/AppRouter';
import {
  FontSizePreset,
  fontSizeLabel,
  getTheme,
  KEY_FONT_SIZE,
  KEY_IS_DARK,
  KEY_THEME_MODE,
  ThemeMode,
  themeModeLabel
} from '../utils/Theme';
import { getAppVersionName, getHostContext, showToast } from '../utils/UiUtils';

const THEME_OPTIONS: string[] = [ThemeMode.SYSTEM, ThemeMode.LIGHT, ThemeMode.DARK];
const FONT_OPTIONS: number[] = [
  FontSizePreset.SMALL,
  FontSizePreset.STANDARD,
  FontSizePreset.LARGE,
  FontSizePreset.XLARGE
];

function formatBytesSize(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

/**
 * 设置页：显示阅读偏好、自动签到、账号安全与登出确认、云端黑名单与本机关键词屏蔽管理、
 * 本地缓存/草稿/搜索历史/阅读进度清理，以及安全与开源说明。
 */
@Component
export struct SettingsPage {
  @State loggedIn: boolean = false;
  @State userSummary: string = '未登录';
  @State cookieSummary: string = '未登录';
  @State versionText: string = AppConfig.APP_VERSION;
  @State cacheSizeText: string = '计算中...';
  @State readingProgressCount: number = 0;
  @State clearingCache: boolean = false;
  @State confirmAction: string = ''; // '' | 'clearCache' | 'clearDrafts' | 'clearSearchHistory' | 'clearReadingProgress' | 'resetForumOrder'
  @State confirmBusy: boolean = false;

  @State showLogoutConfirm: boolean = false;
  @State loggingOut: boolean = false;

  // 屏蔽与黑名单弹窗
  @State showBlockModal: boolean = false;
  @State blockTab: number = 0; // 0: 云端黑名单, 1: 关键词屏蔽
  @State cloudBlacklist: BlacklistUserItem[] = [];
  @State blacklistLoading: boolean = false;
  @State blacklistLoadingMore: boolean = false;
  @State blacklistHasMore: boolean = false;
  @State blacklistPage: number = 1;
  @State blacklistError: string = '';
  @State unblockingUid: number = 0;
  @State blockedKeywords: string[] = [];
  @State keywordInput: string = '';

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_THEME_MODE) themeMode: string = ThemeMode.SYSTEM;
  @StorageProp(KEY_FONT_SIZE) bodyFontSize: number = FontSizePreset.STANDARD;
  @StorageProp(KEY_AUTO_PUNCH_ENABLED) autoPunchEnabled: boolean = true;
  @StorageProp(KEY_AUTO_PUNCH_LAST_NOTE) autoPunchLastNote: string = '';
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionChange') sessionEpoch: number = 0;
  @StorageProp(KEY_BLOCKLIST_SEQ) @Watch('onBlocklistChange') blocklistSeq: number = 0;

  private disappeared: boolean = false;
  private initialized: boolean = false;
  private cacheBusy: boolean = false;
  private blacklistSeq: number = 0;

  aboutToAppear(): void {
    this.init();
  }

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onSessionChange(): void {
    if (this.initialized && !this.disappeared) {
      this.refreshLoginState();
      if (!this.loggedIn) {
        this.cloudBlacklist = [];
        this.blacklistHasMore = false;
        this.blacklistPage = 1;
      }
    }
  }

  onBlocklistChange(): void {
    if (this.initialized && !this.disappeared) {
      this.blockedKeywords = BlocklistPrefs.getInstance().getKeywords();
      this.cloudBlacklist = BlocklistPrefs.getInstance().getBlockedUsers();
    }
  }

  private async init(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    await PunchPrefs.getInstance().ensureInit(ctx);
    await BlocklistPrefs.getInstance().ensureInit(ctx);
    await DraftPrefs.getInstance().ensureInit(ctx);
    await ForumOrderPrefs.getInstance().ensureInit(ctx);
    await ReadingHistoryPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.versionText = getAppVersionName();
    this.initialized = true;
    this.refreshLoginState();
    this.blockedKeywords = BlocklistPrefs.getInstance().getKeywords();
    this.cloudBlacklist = BlocklistPrefs.getInstance().getBlockedUsers();
    this.readingProgressCount = ReadingHistoryPrefs.getInstance().getCount();
    this.scanCacheSize();
  }

  private refreshLoginState(): void {
    this.loggedIn = CookieStore.getInstance().hasCookie();
    this.cookieSummary = CookieStore.getInstance().maskSummary();
    if (!this.loggedIn) {
      this.userSummary = '未登录';
      return;
    }
    const me = LkongApi.getInstance().getCachedCurrentUser();
    if (me !== null && me.uid > 0) {
      this.userSummary = `${me.name.length > 0 ? me.name : '已登录用户'}（UID ${me.uid}）`;
    } else {
      this.userSummary = '已登录（会话有效）';
    }
  }

  private collectCacheDirs(): string[] {
    const dirs: string[] = [];
    const ctx = getHostContext(this.getUIContext());
    if (ctx.cacheDir.length > 0) {
      dirs.push(ctx.cacheDir);
    }
    try {
      const appCtx = ctx.getApplicationContext();
      if (appCtx !== undefined && appCtx !== null && appCtx.cacheDir.length > 0 && dirs.indexOf(appCtx.cacheDir) < 0) {
        dirs.push(appCtx.cacheDir);
      }
    } catch (error) {
      // 忽略获取 applicationContext 异常。
    }
    return dirs;
  }

  private async scanCacheSize(): Promise<void> {
    try {
      const dirs = this.collectCacheDirs();
      let total = 0;
      for (const dir of dirs) {
        total += await this.computeDirSize(dir, 0);
      }
      if (!this.disappeared) {
        this.cacheSizeText = formatBytesSize(total);
      }
    } catch (error) {
      if (!this.disappeared) {
        this.cacheSizeText = '未知';
      }
    }
  }

  private async computeDirSize(dirPath: string, depth: number): Promise<number> {
    if (depth > 10) {
      return 0;
    }
    let total = 0;
    try {
      const names = await fileIo.listFile(dirPath);
      for (const name of names) {
        const fullPath = `${dirPath}/${name}`;
        try {
          const st = await fileIo.stat(fullPath);
          if (st.isDirectory()) {
            total += await this.computeDirSize(fullPath, depth + 1);
          } else {
            total += st.size;
          }
        } catch (e) {
          // 忽略单个文件读取异常。
        }
      }
    } catch (error) {
      return 0;
    }
    return total;
  }

  private async clearDirRecursive(dirPath: string, depth: number): Promise<number> {
    if (depth > 10) {
      return 0;
    }
    let failedCount = 0;
    try {
      const names = await fileIo.listFile(dirPath);
      for (const name of names) {
        const fullPath = `${dirPath}/${name}`;
        try {
          const st = await fileIo.stat(fullPath);
          if (st.isDirectory()) {
            failedCount += await this.clearDirRecursive(fullPath, depth + 1);
            try {
              await fileIo.rmdir(fullPath);
            } catch (e) {
              failedCount++;
            }
          } else {
            await fileIo.unlink(fullPath);
          }
        } catch (e) {
          failedCount++;
        }
      }
    } catch (error) {
      failedCount++;
    }
    return failedCount;
  }

  private async clearSandboxCache(): Promise<void> {
    if (this.clearingCache || this.cacheBusy) {
      return;
    }
    this.cacheBusy = true;
    this.clearingCache = true;
    try {
      const dirs = this.collectCacheDirs();
      let failedCount = 0;
      for (const dir of dirs) {
        failedCount += await this.clearDirRecursive(dir, 0);
      }
      await this.scanCacheSize();
      if (!this.disappeared) {
        showToast(
          this.getUIContext(),
          failedCount > 0 ? `应用缓存已清理（${failedCount} 项正在使用已跳过）` : '应用缓存已清理'
        );
      }
    } catch (error) {
      if (!this.disappeared) {
        showToast(this.getUIContext(), '缓存清理失败，请稍后重试');
      }
    } finally {
      this.cacheBusy = false;
      if (!this.disappeared) {
        this.clearingCache = false;
      }
    }
  }

  private async confirmLogout(): Promise<void> {
    if (this.loggingOut) {
      return;
    }
    this.loggingOut = true;
    try {
      const ctx = getHostContext(this.getUIContext());
      await LkongApi.getInstance().logoutAndClearSession(ctx, true);
      if (this.disappeared) {
        return;
      }
      this.showLogoutConfirm = false;
      this.refreshLoginState();
      showToast(this.getUIContext(), '已退出登录并清除本地会话与草稿');
    } catch (error) {
      if (!this.disappeared) {
        showToast(this.getUIContext(), '清除登录态失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.loggingOut = false;
      }
    }
  }

  private openBlocklistModal(): void {
    this.blockedKeywords = BlocklistPrefs.getInstance().getKeywords();
    this.cloudBlacklist = BlocklistPrefs.getInstance().getBlockedUsers();
    this.blacklistError = '';
    this.blacklistPage = 1;
    this.blacklistHasMore = false;
    this.showBlockModal = true;
    if (this.loggedIn) {
      this.loadCloudBlacklist(false);
    }
  }

  private async loadCloudBlacklist(loadMore: boolean = false): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    if (loadMore) {
      if (this.blacklistLoading || this.blacklistLoadingMore || !this.blacklistHasMore) {
        return;
      }
      this.blacklistLoadingMore = true;
    } else {
      this.blacklistLoading = true;
      this.blacklistError = '';
    }
    const seq = this.blacklistSeq + 1;
    this.blacklistSeq = seq;
    const targetPage = loadMore ? this.blacklistPage + 1 : 1;
    try {
      const list = await LkongApi.getInstance().getUserBlacklist(targetPage);
      if (this.disappeared || this.blacklistSeq !== seq) {
        return;
      }
      this.blacklistPage = targetPage;
      let addedCount = 0;
      if (loadMore) {
        const seen = new Set<number>();
        const merged: BlacklistUserItem[] = [];
        for (const u of this.cloudBlacklist) {
          merged.push(u);
          seen.add(u.uid);
        }
        for (const u of list) {
          if (!seen.has(u.uid)) {
            seen.add(u.uid);
            merged.push(u);
            addedCount++;
          }
        }
        this.cloudBlacklist = merged;
      } else {
        this.cloudBlacklist = list;
        addedCount = list.length;
      }
      this.blacklistHasMore = list.length >= 20 && (!loadMore || addedCount > 0);
    } catch (error) {
      if (this.disappeared || this.blacklistSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.blacklistError = error.message;
        showToast(this.getUIContext(), error.message);
      } else if (loadMore) {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '加载更多黑名单失败');
      } else {
        this.blacklistError = error instanceof ApiError ? error.message : '拉取云端黑名单失败';
      }
    } finally {
      if (!this.disappeared && this.blacklistSeq === seq) {
        this.blacklistLoading = false;
        this.blacklistLoadingMore = false;
      }
    }
  }

  private async removeCloudBlacklistUser(uid: number, name: string): Promise<void> {
    if (uid <= 0 || this.unblockingUid !== 0) {
      return;
    }
    this.unblockingUid = uid;
    try {
      const ok = await LkongApi.getInstance().deleteBlacklistUser(uid);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.cloudBlacklist = BlocklistPrefs.getInstance().getBlockedUsers();
        showToast(this.getUIContext(), `已将 ${name} 移出黑名单`);
      } else {
        showToast(this.getUIContext(), '移出黑名单未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      showToast(this.getUIContext(), error instanceof ApiError ? error.message : '操作失败，请重试');
    } finally {
      if (!this.disappeared) {
        this.unblockingUid = 0;
      }
    }
  }

  private async addBlockedKeyword(): Promise<void> {
    const trimmed = this.keywordInput.trim();
    if (trimmed.length === 0) {
      showToast(this.getUIContext(), '请输入屏蔽关键词');
      return;
    }
    const added = await BlocklistPrefs.getInstance().addKeyword(trimmed);
    if (this.disappeared) {
      return;
    }
    if (added) {
      this.keywordInput = '';
      this.blockedKeywords = BlocklistPrefs.getInstance().getKeywords();
      showToast(this.getUIContext(), `已添加屏蔽词「${trimmed}」`);
    } else {
      showToast(this.getUIContext(), '该关键词已存在或已达上限（50 条）');
    }
  }

  private confirmActionTitle(): string {
    if (this.confirmAction === 'clearCache') {
      return '清理应用缓存';
    }
    if (this.confirmAction === 'clearDrafts') {
      return '清空本地草稿';
    }
    if (this.confirmAction === 'clearSearchHistory') {
      return '清空搜索历史';
    }
    if (this.confirmAction === 'clearReadingProgress') {
      return '清空阅读进度';
    }
    if (this.confirmAction === 'resetForumOrder') {
      return '重置版块置顶排序';
    }
    return '确认操作';
  }

  private confirmActionMessage(): string {
    if (this.confirmAction === 'clearCache') {
      return `确定清理当前应用沙箱缓存（约 ${this.cacheSizeText}）吗？清理后图片与网页缓存将按需重新加载。`;
    }
    if (this.confirmAction === 'clearDrafts') {
      return '确定清空全部未发送的发帖与回帖本地草稿吗？此操作不可撤销。';
    }
    if (this.confirmAction === 'clearSearchHistory') {
      return '确定清空全部本地搜索记录吗？';
    }
    if (this.confirmAction === 'clearReadingProgress') {
      return `确定清空全部 ${this.readingProgressCount} 条帖子阅读进度记录吗？`;
    }
    if (this.confirmAction === 'resetForumOrder') {
      return '确定清除已保存的版块置顶与排序设置并恢复默认顺序吗？';
    }
    return '确定执行该操作吗？';
  }

  private async executeConfirmAction(): Promise<void> {
    if (this.confirmBusy || this.confirmAction.length === 0) {
      return;
    }
    const action = this.confirmAction;
    this.confirmBusy = true;
    try {
      if (action === 'clearCache') {
        this.confirmAction = '';
        await this.clearSandboxCache();
      } else if (action === 'clearDrafts') {
        await DraftPrefs.getInstance().clearAll();
        if (!this.disappeared) {
          this.confirmAction = '';
          showToast(this.getUIContext(), '本地草稿已清空');
        }
      } else if (action === 'clearSearchHistory') {
        await ForumOrderPrefs.getInstance().clearSearchHistory();
        if (!this.disappeared) {
          this.confirmAction = '';
          showToast(this.getUIContext(), '搜索历史已清空');
        }
      } else if (action === 'clearReadingProgress') {
        await ReadingHistoryPrefs.getInstance().clearAll();
        if (!this.disappeared) {
          this.readingProgressCount = 0;
          this.confirmAction = '';
          showToast(this.getUIContext(), '帖子阅读进度已清空');
        }
      } else if (action === 'resetForumOrder') {
        await ForumOrderPrefs.getInstance().resetOrder(true);
        if (!this.disappeared) {
          this.confirmAction = '';
          showToast(this.getUIContext(), '版块置顶与排序已恢复默认');
        }
      } else if (!this.disappeared) {
        this.confirmAction = '';
      }
    } catch (error) {
      if (!this.disappeared) {
        this.confirmAction = '';
        showToast(this.getUIContext(), '操作失败，请稍后重试');
      }
    } finally {
      if (!this.disappeared) {
        this.confirmBusy = false;
      }
    }
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          Row() {
            Button('返回')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .margin({ right: 8 })
              .onClick(() => {
                AppNavigator.getInstance().pop();
              })
            Text('设置')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })

          Scroll() {
            Column({ space: 12 }) {
              // 1. 显示与阅读
              Column({ space: 10 }) {
                Text('显示与阅读')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)

                Text('外观模式')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Row({ space: 8 }) {
                  ForEach(THEME_OPTIONS, (mode: string) => {
                    Button(themeModeLabel(mode))
                      .fontSize(12)
                      .height(32)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.themeMode === mode
                          ? getTheme(this.isDark).accentSolid
                          : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(
                        this.themeMode === mode
                          ? Color.White
                          : getTheme(this.isDark).textPrimary
                      )
                      .onClick(() => {
                        DisplayPrefs.getInstance().setThemeMode(getHostContext(this.getUIContext()), mode);
                      })
                  }, (mode: string) => `${this.isDark ? 'd' : 'l'}_${this.themeMode}_${mode}`)
                }
                .width('100%')

                Text(`正文字号（当前：${fontSizeLabel(this.bodyFontSize)} ${this.bodyFontSize}fp）`)
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                  .margin({ top: 4 })
                Row({ space: 8 }) {
                  ForEach(FONT_OPTIONS, (size: number) => {
                    Button(fontSizeLabel(size))
                      .fontSize(12)
                      .height(32)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.bodyFontSize === size
                          ? getTheme(this.isDark).accentSolid
                          : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(
                        this.bodyFontSize === size
                          ? Color.White
                          : getTheme(this.isDark).textPrimary
                      )
                      .onClick(() => {
                        DisplayPrefs.getInstance().setFontSize(size);
                      })
                  }, (size: number) => `${this.isDark ? 'd' : 'l'}_${this.bodyFontSize}_${size}`)
                }
                .width('100%')

                Column({ space: 4 }) {
                  Text('正文效果预览')
                    .fontSize(11)
                    .fontColor(getTheme(this.isDark).textMuted)
                  Text('在龙的天空看帖，深浅外观与字号会立即应用到所有楼层正文。')
                    .fontSize(this.bodyFontSize)
                    .lineHeight(Math.round(this.bodyFontSize * 1.5))
                    .fontColor(getTheme(this.isDark).textPrimary)
                }
                .width('100%')
                .padding(10)
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .borderRadius(8)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              // 2. 每日自动签到
              Column({ space: 8 }) {
                Row({ space: 12 }) {
                  Column({ space: 3 }) {
                    Text('每日自动签到')
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Text('登录状态下，启动应用或跨天切回前台时自动完成今日签到')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .lineHeight(17)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Toggle({ type: ToggleType.Switch, isOn: this.autoPunchEnabled })
                    .selectedColor(getTheme(this.isDark).accentSolid)
                    .onChange((isOn: boolean) => {
                      if (isOn === PunchPrefs.getInstance().isEnabled()) {
                        return;
                      }
                      PunchPrefs.getInstance().setEnabled(isOn).then(() => {
                        showToast(
                          this.getUIContext(),
                          isOn ? '已开启每日自动签到' : '已关闭每日自动签到'
                        );
                      });
                    })
                }
                .width('100%')

                if (this.autoPunchLastNote.length > 0) {
                  Text(`最近记录：${this.autoPunchLastNote}`)
                    .fontSize(11)
                    .fontColor(getTheme(this.isDark).textMuted)
                }
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              // 3. 屏蔽与黑名单管理
              Row({ space: 12 }) {
                Column({ space: 3 }) {
                  Text('屏蔽与黑名单管理')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Text(`云端黑名单 ${this.cloudBlacklist.length} 人 · 本机屏蔽词 ${this.blockedKeywords.length} 条`)
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).textSecondary)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Text('管理 ›')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).accent)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .onClick(() => {
                this.openBlocklistModal();
              })

              // 4. 账号与登录状态
              Column({ space: 8 }) {
                Text('账号与登录态')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)
                Text(`当前账号：${this.userSummary}`)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textPrimary)
                Text(`会话凭证：${this.cookieSummary}`)
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)

                Row({ space: 8 }) {
                  if (this.loggedIn) {
                    Button('账号安全与资料')
                      .fontSize(12)
                      .height(34)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).accentBg)
                      .fontColor(getTheme(this.isDark).accent)
                      .onClick(() => {
                        AppNavigator.getInstance().push(Routes.ACCOUNT_SECURITY);
                      })
                    Button('退出并清除登录态')
                      .fontSize(12)
                      .height(34)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .onClick(() => {
                        this.showLogoutConfirm = true;
                      })
                  } else {
                    Button('去登录')
                      .fontSize(13)
                      .height(36)
                      .width('100%')
                      .backgroundColor(getTheme(this.isDark).accentSolid)
                      .fontColor(Color.White)
                      .onClick(() => {
                        AppNavigator.getInstance().push(Routes.LOGIN);
                      })
                  }
                }
                .width('100%')

                Text(AppConfig.COOKIE_NOTICE)
                  .fontSize(11)
                  .fontColor(getTheme(this.isDark).textMuted)
                  .lineHeight(17)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              // 5. 本地数据与缓存管理
              Column({ space: 10 }) {
                Text('本地数据与缓存')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)

                Row({ space: 8 }) {
                  Text(`沙箱临时缓存：${this.cacheSizeText}`)
                    .fontSize(13)
                    .fontColor(getTheme(this.isDark).textSecondary)
                    .layoutWeight(1)
                  Button(this.clearingCache ? '清理中...' : '清理缓存')
                    .fontSize(12)
                    .height(30)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .enabled(!this.clearingCache && !this.confirmBusy)
                    .onClick(() => {
                      this.confirmAction = 'clearCache';
                    })
                }
                .width('100%')

                Row({ space: 8 }) {
                  Button('清空本地草稿')
                    .fontSize(11)
                    .height(30)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .onClick(() => {
                      this.confirmAction = 'clearDrafts';
                    })
                  Button('清空搜索历史')
                    .fontSize(11)
                    .height(30)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .onClick(() => {
                      this.confirmAction = 'clearSearchHistory';
                    })
                }
                .width('100%')

                Row({ space: 8 }) {
                  Button(`清空阅读进度 (${this.readingProgressCount})`)
                    .fontSize(11)
                    .height(30)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .onClick(() => {
                      this.confirmAction = 'clearReadingProgress';
                    })
                  Button('重置版块置顶排序')
                    .fontSize(11)
                    .height(30)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .onClick(() => {
                      this.confirmAction = 'resetForumOrder';
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              // 6. 关于
              Column({ space: 8 }) {
                Text('关于')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)
                Text(`应用：${AppConfig.APP_NAME}`)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text(`版本：${this.versionText}`)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text(`数据来源：${AppConfig.API_URL}`)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text(AppConfig.DISCLAIMER)
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textMuted)
                  .lineHeight(18)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              // 7. 安全与访问约束
              Column({ space: 8 }) {
                Text('安全与访问约束')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)
                Text('• 不保存账号密码，密码仅用于本次登录或改密请求。')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text('• 会话 Cookie 优先使用系统关键资产安全存储（AssetStore / HUKS），且禁止云备份恢复。')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text('• GraphQL 请求发往 api.lkong.com，图片上传发往 images.lkong.com/upload（看图与存图不携带 Cookie）。')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text('• 相册选图与看图保存分别采用系统 PhotoViewPicker 与 SaveButton 安全控件，无需申请存储读写权限。')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text('• 请求严格串行并保持至少 800ms 间隔，不进行批量抓取或绕过人机校验。')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)
            }
            .padding(16)
          }
          .layoutWeight(1)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        // 退出登录确认弹窗
        if (this.showLogoutConfirm) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('退出并清除登录态')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Text('确定退出当前龙空账号并清除本机保存的会话 Cookie、未发送草稿与搜索历史吗？')
                    .fontSize(13)
                    .lineHeight(20)
                    .fontColor(getTheme(this.isDark).textSecondary)
                  Row({ space: 10 }) {
                    Button('取消')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .enabled(!this.loggingOut)
                      .onClick(() => {
                        if (!this.loggingOut) {
                          this.showLogoutConfirm = false;
                        }
                      })
                    Button(this.loggingOut ? '退出中...' : '确认退出')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .enabled(!this.loggingOut)
                      .onClick(() => {
                        this.confirmLogout();
                      })
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxHeight: '82%' })
              .scrollBar(BarState.Auto)
            }
            .width('86%')
            .constraintSize({ maxWidth: 400, maxHeight: '86%' })
            .padding(16)
            .backgroundColor(getTheme(this.isDark).cardBg)
            .borderRadius(14)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            if (!this.loggingOut) {
              this.showLogoutConfirm = false;
            }
          })
        }

        // 本地数据操作二次确认弹窗
        if (this.confirmAction.length > 0) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text(this.confirmActionTitle())
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Text(this.confirmActionMessage())
                    .fontSize(13)
                    .lineHeight(20)
                    .fontColor(getTheme(this.isDark).textSecondary)
                  Row({ space: 10 }) {
                    Button('取消')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .enabled(!this.confirmBusy)
                      .onClick(() => {
                        if (!this.confirmBusy) {
                          this.confirmAction = '';
                        }
                      })
                    Button(this.confirmBusy ? '处理中...' : '确认执行')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .enabled(!this.confirmBusy)
                      .onClick(() => {
                        this.executeConfirmAction();
                      })
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxHeight: '82%' })
              .scrollBar(BarState.Auto)
            }
            .width('86%')
            .constraintSize({ maxWidth: 400, maxHeight: '86%' })
            .padding(16)
            .backgroundColor(getTheme(this.isDark).cardBg)
            .borderRadius(14)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            if (!this.confirmBusy) {
              this.confirmAction = '';
            }
          })
        }

        // 屏蔽与黑名单管理弹窗
        if (this.showBlockModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Row() {
                    Text('屏蔽与黑名单管理')
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Blank()
                    Text('关闭')
                      .fontSize(13)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        this.showBlockModal = false;
                      })
                  }
                  .width('100%')

                  Row({ space: 8 }) {
                    Button(`云端黑名单 (${this.cloudBlacklist.length})`)
                      .fontSize(12)
                      .height(32)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.blockTab === 0 ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(this.blockTab === 0 ? Color.White : getTheme(this.isDark).textPrimary)
                      .onClick(() => {
                        this.blockTab = 0;
                      })
                    Button(`本机屏蔽词 (${this.blockedKeywords.length})`)
                      .fontSize(12)
                      .height(32)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.blockTab === 1 ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(this.blockTab === 1 ? Color.White : getTheme(this.isDark).textPrimary)
                      .onClick(() => {
                        this.blockTab = 1;
                      })
                  }
                  .width('100%')

                  if (this.blockTab === 0) {
                    if (!this.loggedIn) {
                      Text('登录后可同步管理龙空官方云端黑名单。')
                        .fontSize(13)
                        .fontColor(getTheme(this.isDark).textMuted)
                        .padding({ top: 12, bottom: 12 })
                    } else if (this.blacklistLoading) {
                      Row({ space: 8 }) {
                        LoadingProgress().width(22).height(22).color(getTheme(this.isDark).accent)
                        Text('正在同步云端黑名单...').fontSize(12).fontColor(getTheme(this.isDark).textSecondary)
                      }
                      .padding({ top: 12, bottom: 12 })
                    } else if (this.blacklistError.length > 0) {
                      Column({ space: 8 }) {
                        Text(this.blacklistError).fontSize(12).fontColor(getTheme(this.isDark).dangerText)
                        Button('重试')
                          .fontSize(12)
                          .height(30)
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .fontColor(getTheme(this.isDark).accent)
                          .onClick(() => {
                            this.loadCloudBlacklist(false);
                          })
                      }
                    } else if (this.cloudBlacklist.length === 0) {
                      Text('当前云端黑名单为空。可在帖子楼层「更多」或用户主页将指定用户加入黑名单。')
                        .fontSize(12)
                        .lineHeight(18)
                        .fontColor(getTheme(this.isDark).textMuted)
                        .padding({ top: 8, bottom: 8 })
                    } else {
                      List({ space: 8 }) {
                        ForEach(this.cloudBlacklist, (u: BlacklistUserItem) => {
                          ListItem() {
                            Row({ space: 8 }) {
                              Column({ space: 2 }) {
                                Text(u.name.length > 0 ? u.name : `用户 #${u.uid}`)
                                  .fontSize(14)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(getTheme(this.isDark).textPrimary)
                                Text(`UID ${u.uid}${u.remark.length > 0 ? ` · ${u.remark}` : ''}`)
                                  .fontSize(11)
                                  .fontColor(getTheme(this.isDark).textMuted)
                              }
                              .layoutWeight(1)
                              .alignItems(HorizontalAlign.Start)

                              Button(this.unblockingUid === u.uid ? '移出中' : '移出')
                                .fontSize(11)
                                .height(28)
                                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                                .fontColor(getTheme(this.isDark).dangerText)
                                .enabled(this.unblockingUid === 0)
                                .onClick(() => {
                                  this.removeCloudBlacklistUser(u.uid, u.name);
                                })
                            }
                            .width('100%')
                            .padding(10)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(8)
                          }
                        }, (u: BlacklistUserItem) =>
                          `${this.isDark ? 'd' : 'l'}_bl_u_${u.uid}_${this.unblockingUid === u.uid ? '1' : '0'}_${this.unblockingUid === 0 ? '0' : '1'}`
                        )

                        if (this.blacklistHasMore) {
                          ListItem() {
                            Button(this.blacklistLoadingMore ? '加载中...' : '加载更多黑名单')
                              .fontSize(12)
                              .height(32)
                              .width('100%')
                              .backgroundColor(getTheme(this.isDark).surfaceMuted)
                              .fontColor(getTheme(this.isDark).accent)
                              .enabled(!this.blacklistLoadingMore)
                              .onClick(() => {
                                this.loadCloudBlacklist(true);
                              })
                          }
                        }
                      }
                      .width('100%')
                      .constraintSize({ maxHeight: 240 })
                    }
                  } else {
                    Row({ space: 8 }) {
                      TextInput({
                        placeholder: '输入屏蔽关键词（不区分大小写）',
                        text: this.keywordInput
                      })
                        .height(38)
                        .fontSize(13)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .layoutWeight(1)
                        .onChange((val: string) => {
                          this.keywordInput = val;
                        })
                        .onSubmit(() => {
                          this.addBlockedKeyword();
                        })
                      Button('添加')
                        .fontSize(12)
                        .height(38)
                        .backgroundColor(getTheme(this.isDark).accentSolid)
                        .fontColor(Color.White)
                        .onClick(() => {
                          this.addBlockedKeyword();
                        })
                    }
                    .width('100%')

                    if (this.blockedKeywords.length === 0) {
                      Text('添加屏蔽词后，命中关键词的帖子标题将在版块/热帖/搜索中自动隐藏，楼层将自动折叠。')
                        .fontSize(12)
                        .lineHeight(18)
                        .fontColor(getTheme(this.isDark).textMuted)
                    } else {
                      Scroll() {
                        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
                          ForEach(this.blockedKeywords, (kw: string) => {
                            Row({ space: 4 }) {
                              Text(kw)
                                .fontSize(12)
                                .fontColor(getTheme(this.isDark).textPrimary)
                                .maxLines(1)
                              Text('×')
                                .fontSize(13)
                                .fontColor(getTheme(this.isDark).dangerText)
                                .padding({ left: 4 })
                                .onClick(() => {
                                  BlocklistPrefs.getInstance().removeKeyword(kw);
                                })
                            }
                            .padding({ left: 10, right: 8, top: 5, bottom: 5 })
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(14)
                          }, (kw: string) => `${this.isDark ? 'd' : 'l'}_bkw_${kw}`)
                        }
                        .width('100%')
                      }
                      .width('100%')
                      .constraintSize({ maxHeight: 180 })
                    }
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxHeight: '82%' })
              .scrollBar(BarState.Auto)
            }
            .width('88%')
            .constraintSize({ maxWidth: 440, maxHeight: '86%' })
            .padding(16)
            .backgroundColor(getTheme(this.isDark).cardBg)
            .borderRadius(14)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.showBlockModal = false;
          })
        }
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .onShown(() => {
      if (!this.initialized || this.disappeared) {
        return;
      }
      this.refreshLoginState();
      this.readingProgressCount = ReadingHistoryPrefs.getInstance().getCount();
      this.blockedKeywords = BlocklistPrefs.getInstance().getKeywords();
      this.cloudBlacklist = BlocklistPrefs.getInstance().getBlockedUsers();
      this.scanCacheSize();
    })
    .onBackPressed(() => {
      if (this.confirmAction.length > 0) {
        if (!this.confirmBusy) {
          this.confirmAction = '';
        }
        return true;
      }
      if (this.showLogoutConfirm) {
        if (!this.loggingOut) {
          this.showLogoutConfirm = false;
        }
        return true;
      }
      if (this.showBlockModal) {
        this.showBlockModal = false;
        return true;
      }
      return false;
    })
  }
}
