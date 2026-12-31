import { LengthMetrics } from '@kit.ArkUI';
import {
  ApiError,
  ErrorKind,
  ForumDetailInfo,
  HotThread,
  ThreadSummary,
  TopThreadItem
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { ForumOrderPrefs } from '../store/ForumOrderPrefs';
import { BasicDataSource } from '../components/BasicDataSource';
import { HotThreadCard } from '../components/HotThreadCard';
import { PaginationBar } from '../components/PaginationBar';
import { StateView } from '../components/StateView';
import { ThreadRow } from '../components/ThreadRow';
import { KEY_BLOCKLIST_SEQ, KEY_FORUM_REFRESH_FID, KEY_SESSION_EPOCH } from '../utils/AppConfig';
import {
  AppNavigator,
  ComposeRouteParams,
  ForumRouteParams,
  Routes,
  ThreadRouteParams,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { formatTime } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

interface ForumFilterOption {
  index: number;
  value: string;
  label: string;
}

const FORUM_FILTERS: ForumFilterOption[] = [
  { index: 0, value: '', label: '全部' },
  { index: 1, value: 'hot', label: '热门' },
  { index: 2, value: 'new', label: '最新' },
  { index: 3, value: 'digest', label: '精华' }
];

@Component
struct ForumThreadTabView {
  @Prop fid: number = 0;
  @Prop action: string = '';
  @Prop emptyTitle: string = '暂无帖子';
  @Prop @Watch('onActiveChange') isActive: boolean = false;
  @Prop @Watch('onRefreshSignal') refreshSignal: number = 0;
  @Prop @Watch('onResetPageSignal') resetPageSignal: number = 0;
  @Prop @Watch('onAuthRecoverSignal') authRecoverSignal: number = 0;
  @Prop @Watch('onTopThreadsChange') topThreads: TopThreadItem[] = [];
  onForumMetaLoaded: (forumName: string, info: ForumDetailInfo | null, tops: TopThreadItem[]) => void = () => {
  };
  onOpenThread: (tid: number, title: string) => void = () => {
  };
  onOpenAuthor: (uid: number, name: string) => void = () => {
  };
  onGoLogin: () => void = () => {
  };
  onJumpRequest: (currentPage: number, callback: (targetPage: number) => void) => void = () => {
  };

  @State page: number = 1;
  @State hasMore: boolean = true;
  @State visibleCount: number = 0;
  @State loading: boolean = false;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State topExpanded: boolean = true;
  @State filteredTopThreads: TopThreadItem[] = [];

  @StorageProp(KEY_IS_DARK) @Watch('onThemeChange') isDark: boolean = false;
  @StorageProp(KEY_BLOCKLIST_SEQ) @Watch('onBlocklistChange') blocklistSeq: number = 0;

  private rawThreads: ThreadSummary[] = [];
  private dataSource: BasicDataSource<ThreadSummary> = new BasicDataSource<ThreadSummary>();
  private listScroller: Scroller = new Scroller();
  private loadedOnce: boolean = false;
  private disappeared: boolean = false;
  private requestSeq: number = 0;

  aboutToAppear(): void {
    this.syncFilteredTops(this.topThreads);
    if (this.isActive && this.fid > 0) {
      this.loadPage(1, false);
    }
  }

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onThemeChange(): void {
    this.dataSource.notifyDataReload();
  }

  onBlocklistChange(): void {
    this.applyFilterAndSync(this.rawThreads);
  }

  onTopThreadsChange(): void {
    this.applyFilterAndSync(this.rawThreads);
  }

  onActiveChange(): void {
    if (this.isActive && !this.loadedOnce && !this.loading && this.fid > 0) {
      this.loadPage(this.page, false);
    }
  }

  onRefreshSignal(): void {
    if (this.isActive && this.fid > 0) {
      this.loadPage(this.page, false);
    }
  }

  onResetPageSignal(): void {
    this.loadedOnce = false;
    this.page = 1;
    if (this.isActive && this.fid > 0) {
      this.loadPage(1, false);
    }
  }

  onAuthRecoverSignal(): void {
    if (this.isActive && this.needLogin && CookieStore.getInstance().hasCookie() && this.fid > 0) {
      this.loadPage(this.page, false);
    }
  }

  private syncFilteredTops(topSource: TopThreadItem[]): TopThreadItem[] {
    if (topSource.length === 0) {
      this.filteredTopThreads = [];
      return [];
    }
    const prefs = BlocklistPrefs.getInstance();
    const list: TopThreadItem[] = [];
    for (const top of topSource) {
      if (!prefs.matchBlockedKeyword(top.title)) {
        list.push(top);
      }
    }
    this.filteredTopThreads = list;
    return list;
  }

  private applyFilterAndSync(source: ThreadSummary[], explicitTops?: TopThreadItem[]): void {
    const prefs = BlocklistPrefs.getInstance();
    const topSource = explicitTops !== undefined ? explicitTops : this.topThreads;
    const filteredTops = this.syncFilteredTops(topSource);
    const topIds: Set<number> = new Set<number>();
    if (this.action.length === 0 && this.page === 1) {
      for (const top of filteredTops) {
        topIds.add(top.tid);
      }
    }
    const visible: ThreadSummary[] = [];
    for (const item of source) {
      if (topIds.has(item.tid)) {
        continue;
      }
      if (!prefs.isThreadBlocked(item.authorId, item.title)) {
        visible.push(item);
      }
    }
    this.visibleCount = visible.length;
    this.dataSource.setData(visible);
  }

  private async loadPage(targetPage: number, fromPull: boolean): Promise<void> {
    if (this.fid <= 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的版块 ID。';
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.requestSeq + 1;
    this.requestSeq = seq;
    if (!fromPull) {
      this.loading = true;
    }
    this.errorMessage = '';
    this.needLogin = false;

    const shouldContinue = (): boolean => !this.disappeared && this.requestSeq === seq;
    try {
      const useFullQuery = this.action.length === 0 && safePage === 1;
      const data = useFullQuery
        ? await LkongApi.getInstance().getForumFullPage(this.fid, safePage, '', shouldContinue)
        : await LkongApi.getInstance().getForumThreads(this.fid, safePage, this.action, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      if (useFullQuery) {
        this.onForumMetaLoaded(data.forumName, data.forumInfo, data.topThreads);
      } else if (data.forumName.length > 0) {
        this.onForumMetaLoaded(data.forumName, null, []);
      }
      this.page = safePage;
      this.rawThreads = data.threads;
      this.applyFilterAndSync(data.threads, useFullQuery ? data.topThreads : undefined);
      this.hasMore = data.threads.length > 0;
      this.loadedOnce = true;
      try {
        this.listScroller.scrollToIndex(0, false);
      } catch (e) {
        // 忽略。
      }
    } catch (error) {
      if (!shouldContinue()) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.needLogin = true;
        this.errorMessage = error.message;
      } else if (error instanceof ApiError) {
        this.errorMessage = error.message;
      } else {
        this.errorMessage = '版块加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.requestSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  build() {
    Column() {
      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(40)
            .height(40)
            .color(getTheme(this.isDark).accent)
          Text('正在加载帖子...')
            .fontSize(13)
            .fontColor(getTheme(this.isDark).textSecondary)
            .margin({ top: 8 })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.needLogin) {
        Column() {
          StateView({
            title: '需要登录',
            message: '龙空版块需要登录后才能浏览，请先登录账号。',
            actionText: '去登录',
            onAction: () => {
              this.onGoLogin();
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.errorMessage.length > 0) {
        Column() {
          StateView({
            title: '加载失败',
            message: this.errorMessage,
            actionText: '重试',
            onAction: () => {
              this.loadPage(this.page, false);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          if (this.visibleCount === 0 && (this.action.length > 0 || this.page > 1 || this.filteredTopThreads.length === 0)) {
            Column() {
              StateView({
                title: this.emptyTitle,
                message: this.page > 1
                  ? '当前页没有更多帖子，可点击下方按钮返回上一页。'
                  : (this.rawThreads.length > 0
                    ? '本页帖子均已被屏蔽规则隐藏，可翻看下一页。'
                    : '这个版块当前筛选下没有可显示的帖子。')
              })
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 10, scroller: this.listScroller }) {
              if (this.action.length === 0 && this.page === 1 && this.filteredTopThreads.length > 0) {
                ListItem() {
                  Column({ space: 6 }) {
                    Row() {
                      Text(`版块置顶 (${this.filteredTopThreads.length})`)
                        .fontSize(12)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(getTheme(this.isDark).accent)
                      Blank()
                      Text(this.topExpanded ? '收起' : '展开')
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textSecondary)
                        .onClick(() => {
                          this.topExpanded = !this.topExpanded;
                        })
                    }
                    .width('100%')

                    if (this.topExpanded) {
                      ForEach(this.filteredTopThreads, (top: TopThreadItem) => {
                        Row({ space: 6 }) {
                          Text('置顶')
                            .fontSize(10)
                            .fontColor(Color.White)
                            .backgroundColor('#E53935')
                            .borderRadius(3)
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          Text(top.title)
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(getTheme(this.isDark).textPrimary)
                            .layoutWeight(1)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .width('100%')
                        .padding({ top: 4, bottom: 4 })
                        .onClick(() => {
                          this.onOpenThread(top.tid, top.title);
                        })
                      }, (top: TopThreadItem) => `${this.isDark ? 'd' : 'l'}_top_${top.tid}`)
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                }
              }

              LazyForEach(this.dataSource, (thread: ThreadSummary) => {
                ListItem() {
                  ThreadRow({
                    title: thread.title,
                    authorName: thread.authorName,
                    authorId: thread.authorId,
                    replyCount: thread.replyCount,
                    viewCount: thread.viewCount,
                    lastPostTime: formatTime(thread.lastPostTime),
                    isDigest: thread.isDigest,
                    isTop: thread.isTop,
                    highlight: thread.highlight,
                    isLocked: thread.isLocked,
                    tags: thread.tags,
                    onOpen: () => {
                      this.onOpenThread(thread.tid, thread.title);
                    },
                    onAuthorClick: (uid: number, name: string) => {
                      this.onOpenAuthor(uid, name);
                    }
                  })
                }
              }, (thread: ThreadSummary) =>
                `${this.isDark ? 'd' : 'l'}_${this.action}_${this.page}_${thread.tid}_${thread.title}_${thread.replyCount}_${thread.viewCount}_${thread.isDigest}_${thread.highlight}_${thread.isLocked}`
              )
            }
            .width('100%')
            .height('100%')
            .padding({ left: 16, right: 16 })
            .cachedCount(6)
            .scrollBar(BarState.Auto)
          }
        }
        .layoutWeight(1)
        .onRefreshing(() => {
          this.loadPage(this.page, true);
        })

        if (this.visibleCount > 0 || this.page > 1 || (this.rawThreads.length > 0 && this.hasMore)) {
          PaginationBar({
            page: this.page,
            hasMore: this.hasMore,
            loading: this.loading,
            jumpable: true,
            onPrev: () => {
              this.loadPage(this.page - 1, false);
            },
            onNext: () => {
              this.loadPage(this.page + 1, false);
            },
            onJumpClick: () => {
              this.onJumpRequest(this.page, (targetPage: number) => {
                this.loadPage(targetPage, false);
              });
            }
          })
        }
      }
    }
    .width('100%')
    .height('100%')
  }
}

/**
 * 版块页：支持版块头信息、官方关注版块与本地常用置顶、真实置顶帖区、
 * 全部 / 热门 / 最新 / 精华 4 Tab 切换、屏蔽过滤、跳页与发新帖。
 */
@Component
export struct ForumPage {
  @State fid: number = 0;
  @State forumName: string = '';
  @State forumInfo: ForumDetailInfo | null = null;
  @State topThreads: TopThreadItem[] = [];
  @State forumAvatarFailed: boolean = false;
  @State isLocalPinned: boolean = false;
  @State togglingFollow: boolean = false;
  @State activeTab: number = 0;
  @State refreshSignal: number = 0;
  @State resetPageSignal: number = 0;
  @State authRecoverSignal: number = 0;

  @State hotThreads: HotThread[] = [];
  @State hotLoaded: boolean = false;
  @State hotLoading: boolean = false;
  @State hotRefreshing: boolean = false;
  @State hotError: string = '';
  @State hotNeedLogin: boolean = false;

  @State showJumpModal: boolean = false;
  @State jumpInput: string = '';
  @State jumpCurrentPage: number = 1;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_BLOCKLIST_SEQ) @Watch('onBlocklistChange') blocklistSeq: number = 0;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;

  private rawHotThreads: HotThread[] = [];
  private jumpSubmitCallback: ((targetPage: number) => void) | null = null;
  private tabsController: TabsController = new TabsController();
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private hotSeq: number = 0;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onBlocklistChange(): void {
    if (this.rawHotThreads.length > 0) {
      this.hotThreads = this.filterHotThreads(this.rawHotThreads);
    }
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped) {
      return;
    }
    this.hotLoaded = false;
    this.resetPageSignal = this.resetPageSignal + 1;
    if (this.activeTab === 1) {
      this.loadHotThreads(false);
    }
  }

  private filterHotThreads(source: HotThread[]): HotThread[] {
    const prefs = BlocklistPrefs.getInstance();
    const visible: HotThread[] = [];
    for (const item of source) {
      if (!prefs.isThreadBlocked(item.authorId, item.title)) {
        visible.push(item);
      }
    }
    return visible;
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    await ForumOrderPrefs.getInstance().ensureInit(ctx);
    await BlocklistPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.isLocalPinned = ForumOrderPrefs.getInstance().isPinned(this.fid);
    this.bootstrapped = true;
    this.refreshSignal = this.refreshSignal + 1;
  }

  private handleForumMetaLoaded(name: string, info: ForumDetailInfo | null, tops: TopThreadItem[]): void {
    if (name.length > 0) {
      this.forumName = name;
    }
    if (info !== null) {
      this.forumInfo = info;
      this.forumAvatarFailed = false;
      if (info.name.length > 0) {
        this.forumName = info.name;
      }
    }
    if (tops.length > 0 || info !== null) {
      this.topThreads = tops;
    }
  }

  private async toggleOfficialFollow(): Promise<void> {
    if (this.forumInfo === null || this.fid <= 0 || this.togglingFollow) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再关注版块');
      this.goLogin();
      return;
    }
    const cur = this.forumInfo;
    const nextFollow = !cur.isFollow;
    this.togglingFollow = true;
    try {
      const ok = await LkongApi.getInstance().followForum(this.fid, nextFollow);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.forumInfo = {
          fid: cur.fid,
          name: cur.name,
          avatarUrl: cur.avatarUrl,
          official: cur.official,
          isFollow: nextFollow,
          info: cur.info,
          followers: Math.max(0, cur.followers + (nextFollow ? 1 : -1)),
          threads: cur.threads,
          todayPostNum: cur.todayPostNum
        };
        showToast(this.getUIContext(), nextFollow ? `已关注「${this.forumName}」` : `已取消关注「${this.forumName}」`);
      } else {
        showToast(this.getUIContext(), '操作未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '操作失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.togglingFollow = false;
      }
    }
  }

  private async toggleLocalPin(): Promise<void> {
    if (this.fid <= 0) {
      return;
    }
    const nowPinned = await ForumOrderPrefs.getInstance().togglePinStandalone(this.fid);
    if (!this.disappeared) {
      this.isLocalPinned = nowPinned;
      showToast(this.getUIContext(), nowPinned ? '已置顶到首页常用版块' : '已从首页常用版块取消置顶');
    }
  }

  private async loadHotThreads(fromPull: boolean = false): Promise<void> {
    const seq = this.hotSeq + 1;
    this.hotSeq = seq;
    if (!fromPull) {
      this.hotLoading = true;
    }
    this.hotError = '';
    this.hotNeedLogin = false;
    try {
      const list = await LkongApi.getInstance().getForumHotThreads(
        this.fid,
        () => !this.disappeared && this.hotSeq === seq
      );
      if (this.disappeared || this.hotSeq !== seq) {
        return;
      }
      this.rawHotThreads = list;
      this.hotThreads = this.filterHotThreads(list);
      this.hotLoaded = true;
    } catch (error) {
      if (this.disappeared || this.hotSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.hotNeedLogin = true;
        this.hotError = error.message;
      } else if (error instanceof ApiError) {
        this.hotError = error.message;
      } else {
        this.hotError = '今日热帖加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.hotSeq === seq) {
        this.hotLoading = false;
        this.hotRefreshing = false;
      }
    }
  }

  private applyTabChange(index: number): void {
    if (index < 0 || index > 3 || this.activeTab === index) {
      return;
    }
    this.activeTab = index;
    if (index === 1 && !this.hotLoaded && !this.hotLoading) {
      this.loadHotThreads(false);
    }
  }

  private switchTab(index: number): void {
    if (this.activeTab === index) {
      return;
    }
    this.tabsController.changeIndex(index);
    this.applyTabChange(index);
  }

  private refreshCurrentTab(): void {
    if (this.activeTab === 1) {
      this.loadHotThreads(false);
      return;
    }
    this.refreshSignal = this.refreshSignal + 1;
  }

  private openJumpModal(currentPage: number, callback: (targetPage: number) => void): void {
    this.jumpCurrentPage = currentPage;
    this.jumpInput = '';
    this.jumpSubmitCallback = callback;
    this.showJumpModal = true;
  }

  private submitJumpModal(): void {
    const trimmed = this.jumpInput.trim();
    const parsed = Number(trimmed);
    if (!/^\d+$/.test(trimmed) || isNaN(parsed) || parsed < 1) {
      showToast(this.getUIContext(), '请输入大于 0 的页码');
      return;
    }
    const cb = this.jumpSubmitCallback;
    this.showJumpModal = false;
    this.jumpSubmitCallback = null;
    if (cb !== null) {
      cb(parsed);
    }
  }

  private goLogin(): void {
    AppNavigator.getInstance().push(Routes.LOGIN);
  }

  private openComposeNewThread(): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再发帖');
      this.goLogin();
      return;
    }
    const params: ComposeRouteParams = {
      mode: 'new',
      fid: this.fid,
      forumName: this.forumName
    };
    AppNavigator.getInstance().push(Routes.COMPOSE, params);
  }

  private openThread(tid: number, title: string): void {
    const params: ThreadRouteParams = {
      tid: tid,
      title: title
    };
    AppNavigator.getInstance().push(Routes.THREAD, params);
  }

  private openUserProfile(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = {
      uid: uid,
      name: name
    };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  @Builder
  private renderHotTab() {
    if (this.hotLoading) {
      Column() {
        LoadingProgress().width(40).height(40).color(getTheme(this.isDark).accent)
        Text('正在加载版块今日热门...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.hotNeedLogin) {
      Column() {
        StateView({
          title: '需要登录',
          message: '查看版块今日热门需要先登录账号。',
          actionText: '去登录',
          onAction: () => {
            this.goLogin();
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.hotError.length > 0) {
      Column() {
        StateView({
          title: '加载失败',
          message: this.hotError,
          actionText: '重试',
          onAction: () => {
            this.loadHotThreads(false);
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.hotThreads.length === 0) {
      Column() {
        StateView({
          title: '今日暂无热门帖子',
          message: '当前版块今天还没有进入今日热门的帖子。',
          actionText: '刷新',
          onAction: () => {
            this.loadHotThreads(false);
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Refresh({ refreshing: $$this.hotRefreshing }) {
        List({ space: 10 }) {
          ForEach(this.hotThreads, (item: HotThread, index: number) => {
            ListItem() {
              HotThreadCard({
                item: item,
                rank: index + 1,
                onOpenThread: (tid: number, title: string) => {
                  this.openThread(tid, title);
                },
                onOpenAuthor: (uid: number, name: string) => {
                  this.openUserProfile(uid, name);
                }
              })
            }
          }, (item: HotThread, index: number) =>
            `${this.isDark ? 'd' : 'l'}_fhot_${this.fid}_${item.tid}_${index}`
          )
        }
        .width('100%')
        .height('100%')
        .padding({ left: 16, right: 16, bottom: 12 })
        .scrollBar(BarState.Auto)
      }
      .layoutWeight(1)
      .onRefreshing(() => {
        this.loadHotThreads(true);
      })
    }
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          Row({ space: 6 }) {
            Button('返回')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                AppNavigator.getInstance().pop();
              })
            Text(this.forumName.length > 0 ? this.forumName : '版块')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('发帖')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentSolid)
              .fontColor(Color.White)
              .onClick(() => {
                this.openComposeNewThread();
              })
            Button('刷新')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                this.refreshCurrentTab();
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 8 })

          if (this.forumInfo !== null) {
            Column({ space: 6 }) {
              Row({ space: 10 }) {
                if (this.forumInfo.avatarUrl.length > 0 && !this.forumAvatarFailed) {
                  Image(this.forumInfo.avatarUrl)
                    .width(42)
                    .height(42)
                    .borderRadius(8)
                    .objectFit(ImageFit.Cover)
                    .onError(() => {
                      this.forumAvatarFailed = true;
                    })
                } else {
                  Text(safeAvatarInitial(this.forumName))
                    .width(42)
                    .height(42)
                    .borderRadius(8)
                    .backgroundColor(getTheme(this.isDark).accentBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .fontSize(17)
                    .fontWeight(FontWeight.Bold)
                    .textAlign(TextAlign.Center)
                }

                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    if (this.forumInfo.official) {
                      Text('官方')
                        .fontSize(10)
                        .fontColor(Color.White)
                        .backgroundColor('#1890FF')
                        .borderRadius(4)
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    }

                    Blank()

                    Button(this.isLocalPinned ? '已常用' : '置顶常用')
                      .fontSize(11)
                      .height(26)
                      .padding({ left: 8, right: 8 })
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(this.isLocalPinned ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        this.toggleLocalPin();
                      })

                    Button(
                      this.togglingFollow
                        ? '处理中'
                        : (this.forumInfo.isFollow ? '已关注' : '+ 关注')
                    )
                      .fontSize(11)
                      .height(26)
                      .padding({ left: 8, right: 8 })
                      .backgroundColor(
                        this.forumInfo.isFollow ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).accentSolid
                      )
                      .fontColor(this.forumInfo.isFollow ? getTheme(this.isDark).textPrimary : Color.White)
                      .enabled(!this.togglingFollow)
                      .onClick(() => {
                        this.toggleOfficialFollow();
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Flex({
                    wrap: FlexWrap.Wrap,
                    alignItems: ItemAlign.Center,
                    space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(2) }
                  }) {
                    Text(`关注 ${this.forumInfo.followers}`)
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).textSecondary)
                    Text(`主题 ${this.forumInfo.threads}`)
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).textSecondary)
                    Text(`今日 ${this.forumInfo.todayPostNum}`)
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).accent)
                  }
                  .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.forumInfo.info.length > 0) {
                Text(this.forumInfo.info)
                  .width('100%')
                  .fontSize(11)
                  .lineHeight(16)
                  .fontColor(getTheme(this.isDark).textMuted)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 8 })
            .alignItems(HorizontalAlign.Start)
          }

          Row({ space: 8 }) {
            ForEach(FORUM_FILTERS, (opt: ForumFilterOption) => {
              Button(opt.label)
                .fontSize(12)
                .height(28)
                .layoutWeight(1)
                .backgroundColor(
                  this.activeTab === opt.index
                    ? getTheme(this.isDark).accentSolid
                    : getTheme(this.isDark).surfaceMuted
                )
                .fontColor(
                  this.activeTab === opt.index
                    ? Color.White
                    : getTheme(this.isDark).textPrimary
                )
                .onClick(() => {
                  this.switchTab(opt.index);
                })
            }, (opt: ForumFilterOption) => `${this.isDark ? 'd' : 'l'}_ff_${this.activeTab}_${opt.index}`)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 10 })

          Tabs({ barPosition: BarPosition.Start, index: this.activeTab, controller: this.tabsController }) {
            TabContent() {
              ForumThreadTabView({
                fid: this.fid,
                action: '',
                emptyTitle: '暂无帖子',
                isActive: this.bootstrapped && this.activeTab === 0,
                refreshSignal: this.refreshSignal,
                resetPageSignal: this.resetPageSignal,
                authRecoverSignal: this.authRecoverSignal,
                topThreads: this.topThreads,
                onForumMetaLoaded: (name: string, info: ForumDetailInfo | null, tops: TopThreadItem[]) => {
                  this.handleForumMetaLoaded(name, info, tops);
                },
                onOpenThread: (tid: number, title: string) => {
                  this.openThread(tid, title);
                },
                onOpenAuthor: (uid: number, name: string) => {
                  this.openUserProfile(uid, name);
                },
                onGoLogin: () => {
                  this.goLogin();
                },
                onJumpRequest: (curPage: number, cb: (p: number) => void) => {
                  this.openJumpModal(curPage, cb);
                }
              })
            }

            TabContent() {
              Column() {
                this.renderHotTab()
              }
              .width('100%')
              .height('100%')
            }

            TabContent() {
              ForumThreadTabView({
                fid: this.fid,
                action: 'new',
                emptyTitle: '暂无最新帖子',
                isActive: this.bootstrapped && this.activeTab === 2,
                refreshSignal: this.refreshSignal,
                resetPageSignal: this.resetPageSignal,
                authRecoverSignal: this.authRecoverSignal,
                topThreads: [],
                onForumMetaLoaded: (name: string, info: ForumDetailInfo | null, tops: TopThreadItem[]) => {
                  this.handleForumMetaLoaded(name, info, tops);
                },
                onOpenThread: (tid: number, title: string) => {
                  this.openThread(tid, title);
                },
                onOpenAuthor: (uid: number, name: string) => {
                  this.openUserProfile(uid, name);
                },
                onGoLogin: () => {
                  this.goLogin();
                },
                onJumpRequest: (curPage: number, cb: (p: number) => void) => {
                  this.openJumpModal(curPage, cb);
                }
              })
            }

            TabContent() {
              ForumThreadTabView({
                fid: this.fid,
                action: 'digest',
                emptyTitle: '暂无精华帖子',
                isActive: this.bootstrapped && this.activeTab === 3,
                refreshSignal: this.refreshSignal,
                resetPageSignal: this.resetPageSignal,
                authRecoverSignal: this.authRecoverSignal,
                topThreads: [],
                onForumMetaLoaded: (name: string, info: ForumDetailInfo | null, tops: TopThreadItem[]) => {
                  this.handleForumMetaLoaded(name, info, tops);
                },
                onOpenThread: (tid: number, title: string) => {
                  this.openThread(tid, title);
                },
                onOpenAuthor: (uid: number, name: string) => {
                  this.openUserProfile(uid, name);
                },
                onGoLogin: () => {
                  this.goLogin();
                },
                onJumpRequest: (curPage: number, cb: (p: number) => void) => {
                  this.openJumpModal(curPage, cb);
                }
              })
            }
          }
          .barHeight(0)
          .scrollable(true)
          .animationDuration(220)
          .layoutWeight(1)
          .onChange((index: number) => {
            this.applyTabChange(index);
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.showJumpModal) {
          Column() {
            Column({ space: 12 }) {
              Text('版块跳页')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(getTheme(this.isDark).textPrimary)
              Text(`当前第 ${this.jumpCurrentPage} 页`)
                .fontSize(12)
                .fontColor(getTheme(this.isDark).textSecondary)

              Row({ space: 8 }) {
                Button('回到第 1 页')
                  .fontSize(12)
                  .height(34)
                  .width('100%')
                  .backgroundColor(getTheme(this.isDark).accentBg)
                  .fontColor(getTheme(this.isDark).accent)
                  .onClick(() => {
                    const cb = this.jumpSubmitCallback;
                    this.showJumpModal = false;
                    this.jumpSubmitCallback = null;
                    if (cb !== null) {
                      cb(1);
                    }
                  })
              }
              .width('100%')

              Row({ space: 8 }) {
                TextInput({
                  placeholder: '输入目标页码',
                  text: this.jumpInput
                })
                  .type(InputType.Number)
                  .height(38)
                  .fontSize(14)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .placeholderColor(getTheme(this.isDark).textMuted)
                  .backgroundColor(getTheme(this.isDark).inputBg)
                  .layoutWeight(1)
                  .onChange((val: string) => {
                    this.jumpInput = val;
                  })
                  .onSubmit(() => {
                    this.submitJumpModal();
                  })
                Button('跳转')
                  .fontSize(13)
                  .height(38)
                  .backgroundColor(getTheme(this.isDark).accentSolid)
                  .fontColor(Color.White)
                  .onClick(() => {
                    this.submitJumpModal();
                  })
              }
              .width('100%')

              Button('取消')
                .fontSize(13)
                .height(34)
                .width('100%')
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .fontColor(getTheme(this.isDark).textSecondary)
                .onClick(() => {
                  this.showJumpModal = false;
                })
            }
            .width('86%')
            .constraintSize({ maxWidth: 400 })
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
            this.showJumpModal = false;
          })
        }
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .onReady((ctx: NavDestinationContext) => {
      if (this.readyHandled) {
        return;
      }
      this.readyHandled = true;
      const params = ctx.pathInfo.param as ForumRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.fid = params.fid === undefined ? 0 : params.fid;
        this.forumName = params.name === undefined ? '' : params.name;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      this.isLocalPinned = ForumOrderPrefs.getInstance().isPinned(this.fid);
      const refreshFid = AppStorage.get<number>(KEY_FORUM_REFRESH_FID);
      if (refreshFid !== undefined && refreshFid === this.fid && this.fid > 0) {
        AppStorage.setOrCreate(KEY_FORUM_REFRESH_FID, 0);
        this.hotLoaded = false;
        this.resetPageSignal = this.resetPageSignal + 1;
        if (this.activeTab === 1) {
          this.loadHotThreads(false);
        }
        return;
      }
      if (CookieStore.getInstance().hasCookie()) {
        if (this.activeTab === 1 && this.hotNeedLogin) {
          this.loadHotThreads(false);
        } else if (this.activeTab !== 1) {
          this.authRecoverSignal = this.authRecoverSignal + 1;
        }
      }
    })
    .onBackPressed(() => {
      if (this.showJumpModal) {
        this.showJumpModal = false;
        return true;
      }
      return false;
    })
  }
}
