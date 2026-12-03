import {
  ApiError,
  BookListSummary,
  ErrorKind,
  FavoriteGroup,
  PostItem,
  ThreadImageItem,
  ThreadSummary,
  UserPostItem,
  UserProfile
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { ImageViewerOverlay } from '../components/ImageViewerOverlay';
import { LinkActionDialog } from '../components/LinkActionDialog';
import { PaginationBar } from '../components/PaginationBar';
import { StateView } from '../components/StateView';
import { ThreadRow } from '../components/ThreadRow';
import { formatUserPostTypeLabel, UserPostCard } from '../components/UserPostCard';
import {
  KEY_ASSETS_DIRTY,
  KEY_BLOCKLIST_SEQ,
  KEY_FAVORITES_DIRTY,
  KEY_SESSION_EPOCH,
  KEY_USER_FOLLOW_SEQ
} from '../utils/AppConfig';
import {
  AppNavigator,
  BookDetailRouteParams,
  BookListDetailRouteParams,
  FavoriteDetailRouteParams,
  ForumRouteParams,
  MessageChatRouteParams,
  Routes,
  ThreadRouteParams,
  UserProfileRouteParams,
  UserRelationRouteParams
} from '../utils/AppRouter';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { extractImagesFromPosts } from '../utils/ContentUtils';
import { formatTime } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { copyTextToClipboard, formatGems, getHostContext, showToast } from '../utils/UiUtils';

const ITEMS_PER_PAGE: number = 20;
const USER_REPORT_PRESETS: string[] = ['恶意攻击/辱骂', '广告/垃圾营销账号', '冒充他人/违规资料', '恶意刷屏灌水'];

/**
 * 个人资料页：展示资料统计（含积分、头衔颜色、管理员标识）、关注/粉丝/关注版块入口、
 * 主题 / 帖子 / 精华 / 云端收藏夹 4 Tab 切换、全局展开收起、下拉刷新、关注/取关、发私信、官方拉黑与举报用户。
 */
@Component
export struct UserProfilePage {
  @State targetUid: number = 0;
  @State resolvedUid: number = 0;
  @State myUid: number = 0;
  @State fallbackName: string = '';
  @State profile: UserProfile | null = null;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State avatarFailed: boolean = false;
  @State followSubmitting: boolean = false;
  @State blockSubmitting: boolean = false;

  @State activeSubTab: number = 0;

  @State threads: ThreadSummary[] = [];
  @State page: number = 1;
  @State hasMoreThreads: boolean = false;
  @State threadsLoading: boolean = false;
  @State threadsError: string = '';

  @State posts: UserPostItem[] = [];
  @State postsPage: number = 1;
  @State hasMorePosts: boolean = false;
  @State postsLoaded: boolean = false;
  @State postsLoading: boolean = false;
  @State postsError: string = '';
  @State postsExpandAll: boolean = false;

  @State digests: UserPostItem[] = [];
  @State digestsPage: number = 1;
  @State hasMoreDigests: boolean = false;
  @State digestsLoaded: boolean = false;
  @State digestsLoading: boolean = false;
  @State digestsError: string = '';
  @State digestsExpandAll: boolean = false;

  @State favGroups: FavoriteGroup[] = [];
  @State favLoaded: boolean = false;
  @State favLoading: boolean = false;
  @State favError: string = '';

  @State bookLists: BookListSummary[] = [];
  @State bookListsPage: number = 1;
  @State hasMoreBookLists: boolean = false;
  @State bookListsLoaded: boolean = false;
  @State bookListsLoading: boolean = false;
  @State bookListsError: string = '';

  @State showReportModal: boolean = false;
  @State reportReason: string = '';
  @State reportSubmitting: boolean = false;

  @State showImageViewer: boolean = false;
  @State previewImages: ThreadImageItem[] = [];
  @State previewIndex: number = 0;
  @State activeLinkUrl: string = '';

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_BLOCKLIST_SEQ) blocklistSeq: number = 0;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_USER_FOLLOW_SEQ) @Watch('onUserFollowSeqChange') userFollowSeq: number = 0;
  @StorageProp(KEY_FAVORITES_DIRTY) @Watch('onFavoritesDirtyChange') favoritesDirty: boolean = false;
  @StorageProp(KEY_ASSETS_DIRTY) @Watch('onAssetsDirtyChange') assetsDirty: boolean = false;

  private tabsController: TabsController = new TabsController();
  private outerScroller: Scroller = new Scroller();
  private threadsScroller: Scroller = new Scroller();
  private postsScroller: Scroller = new Scroller();
  private digestsScroller: Scroller = new Scroller();
  private favScroller: Scroller = new Scroller();
  private bookListsScroller: Scroller = new Scroller();
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private profileSeq: number = 0;
  private threadsSeq: number = 0;
  private postsSeq: number = 0;
  private digestsSeq: number = 0;
  private favSeq: number = 0;
  private bookListsSeq: number = 0;
  private selfFollowBump: boolean = false;
  private followStateDirty: boolean = false;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.syncMyUid().then(() => {
      if (!this.disappeared) {
        this.loadProfile(false);
      }
    });
  }

  onUserFollowSeqChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    if (this.selfFollowBump) {
      this.selfFollowBump = false;
      return;
    }
    this.followStateDirty = true;
  }

  onFavoritesDirtyChange(): void {
    if (!this.bootstrapped || this.disappeared || !this.favoritesDirty || !this.isSelf()) {
      return;
    }
    if (this.activeSubTab === 3) {
      AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, false);
      this.loadFavoriteGroups();
    } else {
      this.favLoaded = false;
    }
  }

  onAssetsDirtyChange(): void {
    if (!this.bootstrapped || this.disappeared || !this.assetsDirty || !this.isSelf()) {
      return;
    }
    if (this.profile !== null) {
      const shouldContinue = (): boolean => !this.disappeared;
      this.fillSelfMoneyIfMissing(shouldContinue, true);
    }
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    await BlocklistPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    await this.syncMyUid();
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadProfile(false);
  }

  private async syncMyUid(): Promise<void> {
    const cached = LkongApi.getInstance().getCachedCurrentUser();
    if (cached !== null && cached.uid > 0) {
      this.myUid = cached.uid;
      return;
    }
    if (CookieStore.getInstance().hasCookie()) {
      try {
        const me = await LkongApi.getInstance().ensureCurrentUser();
        if (!this.disappeared) {
          this.myUid = me.uid;
        }
      } catch (error) {
        // 忽略。
      }
    } else {
      this.myUid = 0;
    }
  }

  private async loadProfile(fromPull: boolean): Promise<void> {
    const seq = this.profileSeq + 1;
    this.profileSeq = seq;
    this.threadsSeq = this.threadsSeq + 1;
    this.postsSeq = this.postsSeq + 1;
    this.digestsSeq = this.digestsSeq + 1;
    this.favSeq = this.favSeq + 1;
    this.bookListsSeq = this.bookListsSeq + 1;
    if (!fromPull) {
      this.loading = true;
    }
    this.errorMessage = '';
    this.needLogin = false;
    this.threadsLoading = false;
    this.threadsError = '';
    this.avatarFailed = false;
    this.postsLoaded = false;
    this.postsLoading = false;
    this.posts = [];
    this.postsPage = 1;
    this.hasMorePosts = false;
    this.postsError = '';
    this.digestsLoaded = false;
    this.digestsLoading = false;
    this.digests = [];
    this.digestsPage = 1;
    this.hasMoreDigests = false;
    this.digestsError = '';
    this.favLoaded = false;
    this.favLoading = false;
    this.favGroups = [];
    this.favError = '';
    this.bookListsLoaded = false;
    this.bookListsLoading = false;
    this.bookLists = [];
    this.bookListsPage = 1;
    this.hasMoreBookLists = false;
    this.bookListsError = '';

    const shouldContinue = (): boolean => !this.disappeared && this.profileSeq === seq;
    try {
      const data = await LkongApi.getInstance().getUserProfilePage(this.targetUid, 1, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      this.profile = data.profile;
      this.resolvedUid = data.profile.uid;
      if (this.isSelf() && !data.profile.hasMoney) {
        this.fillSelfMoneyIfMissing(shouldContinue, false);
      }
      this.threads = data.threads;
      this.page = 1;
      this.hasMoreThreads = this.computeHasMore(data.threads.length, 1, data.profile.threads);
      if (this.activeSubTab === 1) {
        this.loadPostsPage(1, false);
      } else if (this.activeSubTab === 2) {
        this.loadPostsPage(1, true);
      } else if (this.activeSubTab === 3) {
        this.loadFavoriteGroups();
      } else if (this.activeSubTab === 4) {
        this.loadBookListsPage(1);
      }
      // 重新挂载 Tabs 后恢复选中索引
      const targetTab = this.activeSubTab;
      setTimeout(() => {
        if (!this.disappeared) {
          try {
            this.tabsController.changeIndex(targetTab);
          } catch (e) {
            // 忽略。
          }
        }
      }, 30);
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
        this.errorMessage = '用户资料加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.profileSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private computeHasMore(loadedCount: number, currentPage: number, totalCount: number): boolean {
    if (loadedCount === 0) {
      return false;
    }
    if (totalCount > 0) {
      return currentPage * ITEMS_PER_PAGE < totalCount && loadedCount >= ITEMS_PER_PAGE;
    }
    return loadedCount >= ITEMS_PER_PAGE;
  }

  private async loadThreadsPage(targetPage: number): Promise<void> {
    if (this.resolvedUid <= 0) {
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.threadsSeq + 1;
    this.threadsSeq = seq;
    this.threadsLoading = true;
    this.threadsError = '';
    try {
      const list = await LkongApi.getInstance().getUserThreads(
        this.resolvedUid,
        safePage,
        () => !this.disappeared && this.threadsSeq === seq
      );
      if (this.disappeared || this.threadsSeq !== seq) {
        return;
      }
      this.page = safePage;
      this.threads = list;
      const totalCount = this.profile !== null ? this.profile.threads : 0;
      this.hasMoreThreads = this.computeHasMore(list.length, safePage, totalCount);
      try {
        this.threadsScroller.scrollToIndex(0, false);
      } catch (e) {
        // 忽略。
      }
    } catch (error) {
      if (this.disappeared || this.threadsSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.needLogin = true;
        this.errorMessage = error.message;
      } else if (error instanceof ApiError) {
        this.threadsError = error.message;
      } else {
        this.threadsError = '主题列表加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.threadsSeq === seq) {
        this.threadsLoading = false;
      }
    }
  }

  private async loadPostsPage(targetPage: number, isDigest: boolean): Promise<void> {
    if (this.resolvedUid <= 0) {
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = isDigest ? (this.digestsSeq + 1) : (this.postsSeq + 1);
    if (isDigest) {
      this.digestsSeq = seq;
      this.digestsLoading = true;
      this.digestsError = '';
    } else {
      this.postsSeq = seq;
      this.postsLoading = true;
      this.postsError = '';
    }
    const shouldContinue = (): boolean => !this.disappeared && (isDigest ? this.digestsSeq === seq : this.postsSeq === seq);
    try {
      const list = await LkongApi.getInstance().getUserPosts(this.resolvedUid, safePage, isDigest, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      if (isDigest) {
        this.digestsPage = safePage;
        this.digests = list;
        this.digestsLoaded = true;
        const totalDigests = this.profile !== null ? this.profile.digests : 0;
        this.hasMoreDigests = this.computeHasMore(list.length, safePage, totalDigests);
        try {
          this.digestsScroller.scrollToIndex(0, false);
        } catch (e) {
          // 忽略。
        }
      } else {
        this.postsPage = safePage;
        this.posts = list;
        this.postsLoaded = true;
        const totalPosts = this.profile !== null ? this.profile.posts : 0;
        this.hasMorePosts = this.computeHasMore(list.length, safePage, totalPosts);
        try {
          this.postsScroller.scrollToIndex(0, false);
        } catch (e) {
          // 忽略。
        }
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
      } else {
        const msg = error instanceof ApiError
          ? error.message
          : (isDigest ? '精华列表加载失败，请稍后重试。' : '帖子列表加载失败，请稍后重试。');
        if (isDigest) {
          this.digestsError = msg;
        } else {
          this.postsError = msg;
        }
      }
    } finally {
      if (!this.disappeared && (isDigest ? this.digestsSeq === seq : this.postsSeq === seq)) {
        if (isDigest) {
          this.digestsLoading = false;
        } else {
          this.postsLoading = false;
        }
      }
    }
  }

  private async loadFavoriteGroups(): Promise<void> {
    if (this.resolvedUid <= 0) {
      return;
    }
    const seq = this.favSeq + 1;
    this.favSeq = seq;
    this.favLoading = true;
    this.favError = '';
    try {
      const groups = await LkongApi.getInstance().getUserFavoriteGroups(
        this.resolvedUid,
        () => !this.disappeared && this.favSeq === seq
      );
      if (this.disappeared || this.favSeq !== seq) {
        return;
      }
      this.favGroups = groups;
      this.favLoaded = true;
      try {
        this.favScroller.scrollToIndex(0, false);
      } catch (e) {
        // 忽略。
      }
    } catch (error) {
      if (this.disappeared || this.favSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.needLogin = true;
        this.errorMessage = error.message;
      } else if (error instanceof ApiError) {
        this.favError = error.message;
      } else {
        this.favError = '收藏夹加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.favSeq === seq) {
        this.favLoading = false;
      }
    }
  }

  private async loadBookListsPage(targetPage: number): Promise<void> {
    if (this.resolvedUid <= 0) {
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.bookListsSeq + 1;
    this.bookListsSeq = seq;
    this.bookListsLoading = true;
    this.bookListsError = '';
    try {
      const res = await LkongApi.getInstance().getUserBookLists(
        this.resolvedUid,
        safePage,
        () => !this.disappeared && this.bookListsSeq === seq
      );
      if (this.disappeared || this.bookListsSeq !== seq) {
        return;
      }
      this.bookListsPage = safePage;
      this.bookLists = res.items;
      this.hasMoreBookLists = res.hasMore;
      this.bookListsLoaded = true;
      try {
        this.bookListsScroller.scrollToIndex(0, false);
      } catch (e) {
        // 忽略。
      }
    } catch (error) {
      if (this.disappeared || this.bookListsSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.needLogin = true;
        this.errorMessage = error.message;
      } else if (error instanceof ApiError) {
        this.bookListsError = error.message;
      } else {
        this.bookListsError = '书单加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.bookListsSeq === seq) {
        this.bookListsLoading = false;
      }
    }
  }

  private applySubTabChange(index: number): void {
    if (index < 0 || index > 4) {
      return;
    }
    this.activeSubTab = index;
    if (this.resolvedUid <= 0) {
      return;
    }
    if (index === 1 && !this.postsLoaded && !this.postsLoading) {
      this.loadPostsPage(1, false);
    } else if (index === 2 && !this.digestsLoaded && !this.digestsLoading) {
      this.loadPostsPage(1, true);
    } else if (index === 3 && !this.favLoaded && !this.favLoading) {
      this.loadFavoriteGroups();
    } else if (index === 4 && !this.bookListsLoaded && !this.bookListsLoading) {
      this.loadBookListsPage(1);
    }
  }

  private switchSubTab(index: number, scrollDown: boolean = false): void {
    this.tabsController.changeIndex(index);
    this.applySubTabChange(index);
    if (scrollDown) {
      try {
        this.outerScroller.scrollEdge(Edge.Bottom);
      } catch (e) {
        // 忽略。
      }
    }
  }

  private displayName(): string {
    if (this.profile !== null && this.profile.name.length > 0) {
      return this.profile.name;
    }
    if (this.fallbackName.length > 0) {
      return this.fallbackName;
    }
    return '个人资料';
  }

  private isSelf(): boolean {
    if (this.myUid > 0 && this.resolvedUid > 0 && this.myUid === this.resolvedUid) {
      return true;
    }
    const me = LkongApi.getInstance().getCachedCurrentUser();
    return me !== null && me.uid > 0 && this.resolvedUid > 0 && me.uid === this.resolvedUid;
  }

  private isUserBlocked(): boolean {
    const _seq = this.blocklistSeq;
    return _seq >= 0 && this.resolvedUid > 0 && BlocklistPrefs.getInstance().isUserBlocked(this.resolvedUid);
  }

  private adminBadgeText(): string {
    if (this.profile === null || this.profile.adminLevel <= 0) {
      return '';
    }
    return this.profile.adminLevel >= 2 ? '管理员' : '版主';
  }

  private safeLevelColor(): string {
    if (this.profile !== null && /^#[0-9a-fA-F]{6}$/.test(this.profile.levelColor)) {
      const hex = this.profile.levelColor;
      const r = parseInt(hex.slice(1, 3), 16);
      const g = parseInt(hex.slice(3, 5), 16);
      const b = parseInt(hex.slice(5, 7), 16);
      const lum = 0.299 * r + 0.587 * g + 0.114 * b;
      if (this.isDark && lum < 110) {
        return getTheme(true).accent;
      }
      if (!this.isDark && lum > 215) {
        return getTheme(false).accent;
      }
      return hex;
    }
    return getTheme(this.isDark).accent;
  }

  private goLogin(): void {
    AppNavigator.getInstance().push(Routes.LOGIN);
  }

  private openRelationPage(initialTab: number): void {
    if (this.resolvedUid <= 0) {
      return;
    }
    const params: UserRelationRouteParams = {
      uid: this.resolvedUid,
      name: this.displayName(),
      initialTab: initialTab
    };
    AppNavigator.getInstance().push(Routes.USER_RELATION, params);
  }

  private openThread(tid: number, title: string, pid: string = ''): void {
    if (tid <= 0) {
      showToast(this.getUIContext(), '该条内容暂无可跳转的原帖');
      return;
    }
    const params: ThreadRouteParams = {
      tid: tid,
      title: title,
      pid: pid
    };
    AppNavigator.getInstance().push(Routes.THREAD, params);
  }

  private openForum(fid: number, name: string): void {
    if (fid <= 0) {
      return;
    }
    const params: ForumRouteParams = { fid: fid, name: name };
    AppNavigator.getInstance().push(Routes.FORUM, params);
  }

  private openBookDetail(bid: number, title: string): void {
    if (bid <= 0) {
      return;
    }
    const params: BookDetailRouteParams = { bid: bid, title: title };
    AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
  }

  private openBookListDetail(list: BookListSummary): void {
    if (list.listId.length === 0) {
      return;
    }
    const params: BookListDetailRouteParams = { listId: list.listId, title: list.title };
    AppNavigator.getInstance().push(Routes.BOOK_LIST_DETAIL, params);
  }

  private openOtherUserProfile(uid: number, name: string): void {
    if (uid <= 0 || uid === this.resolvedUid) {
      return;
    }
    const params: UserProfileRouteParams = { uid: uid, name: name };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  private openUserPostImageViewer(item: UserPostItem, clickedUrl: string): void {
    const label = formatUserPostTypeLabel(item.typeName);
    const tempPost: PostItem = {
      pid: item.pid,
      floor: label,
      authorName: this.displayName(),
      authorId: this.resolvedUid,
      authorAvatarUrl: this.profile !== null ? this.profile.avatarUrl : '',
      postTime: item.dateline,
      contentHtml: item.contentHtml,
      isAuthor: true,
      quote: null,
      rates: [],
      longjing: 0
    };
    const images = extractImagesFromPosts([tempPost]);
    let idx = -1;
    for (let i = 0; i < images.length; i++) {
      if (images[i].url === clickedUrl) {
        idx = i;
        break;
      }
    }
    if (images.length === 0) {
      images.push({
        url: clickedUrl,
        pid: item.pid,
        floor: label,
        authorName: this.displayName()
      });
      idx = 0;
    }
    this.previewImages = images;
    this.previewIndex = idx >= 0 ? idx : 0;
    this.showImageViewer = true;
  }

  private openFavoriteGroup(group: FavoriteGroup): void {
    const params: FavoriteDetailRouteParams = {
      groupId: group.id,
      title: group.title,
      isMine: this.isSelf()
    };
    AppNavigator.getInstance().push(Routes.FAVORITE_DETAIL, params);
  }

  private openMyFavoritesManager(): void {
    AppNavigator.getInstance().push(Routes.FAVORITES);
  }

  private openSettings(): void {
    AppNavigator.getInstance().push(Routes.SETTINGS);
  }

  private openMessageChat(): void {
    if (this.profile === null || this.profile.uid <= 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再发送私信');
      this.goLogin();
      return;
    }
    const params: MessageChatRouteParams = {
      uid: this.profile.uid,
      name: this.displayName(),
      avatarUrl: this.profile.avatarUrl
    };
    AppNavigator.getInstance().push(Routes.MESSAGE_CHAT, params);
  }

  private cloneUserProfile(
    source: UserProfile,
    isFollow: boolean,
    followers: number,
    hasMoney: boolean,
    money: number
  ): UserProfile {
    return {
      uid: source.uid,
      name: source.name,
      avatarUrl: source.avatarUrl,
      dateline: source.dateline,
      points: source.points,
      gender: source.gender,
      status: source.status,
      adminLevel: source.adminLevel,
      isFollow: isFollow,
      verifyInfo: source.verifyInfo,
      verifyType: source.verifyType,
      followings: source.followings,
      followers: followers,
      digests: source.digests,
      posts: source.posts,
      threads: source.threads,
      hasMoney: hasMoney,
      money: money,
      gems: source.gems,
      levelName: source.levelName,
      levelColor: source.levelColor,
      levelNum: source.levelNum
    };
  }

  private async fillSelfMoneyIfMissing(shouldContinue: () => boolean, clearDirty: boolean): Promise<void> {
    try {
      const info = await LkongApi.getInstance().getMyAccountBindInfo();
      if (!shouldContinue() || this.profile === null) {
        return;
      }
      if (info.money >= 0) {
        this.profile = this.cloneUserProfile(
          this.profile,
          this.profile.isFollow,
          this.profile.followers,
          true,
          info.money
        );
      }
      if (clearDirty) {
        AppStorage.setOrCreate(KEY_ASSETS_DIRTY, false);
      }
    } catch (error) {
      // 本人兜底拉取失败时保留现有展示，不弹出报错打扰浏览。
    }
  }

  private async toggleFollow(): Promise<void> {
    if (this.profile === null || this.profile.uid <= 0 || this.followSubmitting) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再关注');
      this.goLogin();
      return;
    }
    const current = this.profile;
    const nextFollow = !current.isFollow;
    this.followSubmitting = true;
    try {
      const ok = await LkongApi.getInstance().followUser(current.uid, nextFollow);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const nextFollowers = nextFollow
          ? current.followers + 1
          : Math.max(0, current.followers - 1);
        this.profile = this.cloneUserProfile(
          current,
          nextFollow,
          nextFollowers,
          current.hasMoney,
          current.money
        );
        this.selfFollowBump = true;
        const prevSeq = AppStorage.get<number>(KEY_USER_FOLLOW_SEQ);
        AppStorage.setOrCreate(KEY_USER_FOLLOW_SEQ, (prevSeq === undefined ? 0 : prevSeq) + 1);
        showToast(this.getUIContext(), nextFollow ? `已关注 ${this.displayName()}` : `已取消关注 ${this.displayName()}`);
      } else {
        showToast(this.getUIContext(), '操作未生效，请稍后重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        const msg = error instanceof ApiError ? error.message : '操作失败，请稍后重试。';
        showToast(this.getUIContext(), msg);
      }
    } finally {
      if (!this.disappeared) {
        this.followSubmitting = false;
      }
    }
  }

  private async toggleBlockUser(): Promise<void> {
    if (this.profile === null || this.profile.uid <= 0 || this.blockSubmitting) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再管理黑名单');
      this.goLogin();
      return;
    }
    const target = this.profile;
    const currentlyBlocked = BlocklistPrefs.getInstance().isUserBlocked(target.uid);
    this.blockSubmitting = true;
    try {
      const ok = currentlyBlocked
        ? await LkongApi.getInstance().deleteBlacklistUser(target.uid)
        : await LkongApi.getInstance().blockUser(target.uid, true, '', target.name, target.avatarUrl);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        showToast(
          this.getUIContext(),
          currentlyBlocked ? `已将 ${target.name} 移出黑名单` : `已拉黑 ${target.name}`
        );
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
        this.blockSubmitting = false;
      }
    }
  }

  private async submitReportUser(): Promise<void> {
    if (this.profile === null || this.profile.uid <= 0 || this.reportSubmitting) {
      return;
    }
    const reason = this.reportReason.trim();
    if (reason.length === 0) {
      showToast(this.getUIContext(), '请选择或填写举报原因');
      return;
    }
    this.reportSubmitting = true;
    try {
      const ok = await LkongApi.getInstance().reportUser(this.profile.uid, reason);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.showReportModal = false;
        showToast(this.getUIContext(), '已提交用户举报，感谢反馈');
      } else {
        showToast(this.getUIContext(), '举报未生效，请稍后重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.showReportModal = false;
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '举报失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.reportSubmitting = false;
      }
    }
  }

  private statValueText(kind: string): string {
    if (this.profile === null) {
      return '0';
    }
    if (kind === 'threads') {
      return `${this.profile.threads}`;
    }
    if (kind === 'posts') {
      return `${this.profile.posts}`;
    }
    if (kind === 'digests') {
      return `${this.profile.digests}`;
    }
    if (kind === 'followings') {
      return `${this.profile.followings}`;
    }
    if (kind === 'followers') {
      return `${this.profile.followers}`;
    }
    if (this.profile.hasMoney) {
      return `${this.profile.money} / ${formatGems(this.profile.gems)}`;
    }
    return formatGems(this.profile.gems);
  }

  private subTabLabelText(index: number): string {
    if (index === 0) {
      return this.profile !== null ? `主题 ${this.profile.threads}` : '主题';
    }
    if (index === 1) {
      return this.profile !== null ? `帖子 ${this.profile.posts}` : '帖子';
    }
    if (index === 2) {
      return this.profile !== null ? `精华 ${this.profile.digests}` : '精华';
    }
    if (index === 3) {
      return '收藏夹';
    }
    return '书单';
  }

  @Builder
  private renderStatCell(label: string, kind: string, clickable: boolean, onTap?: () => void) {
    Column({ space: 2 }) {
      Text(this.statValueText(kind))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(getTheme(this.isDark).textPrimary)
        .maxLines(1)
      Text(label)
        .fontSize(11)
        .fontColor(clickable ? getTheme(this.isDark).accent : getTheme(this.isDark).textMuted)
    }
    .layoutWeight(1)
    .padding({ top: 6, bottom: 6 })
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      if (onTap !== undefined) {
        onTap();
      }
    })
  }

  @Builder
  private renderSubTabBtn(index: number) {
    Button() {
      Text(this.subTabLabelText(index))
        .fontSize(11)
        .fontColor(
          this.activeSubTab === index
            ? Color.White
            : getTheme(this.isDark).textPrimary
        )
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .height(34)
    .layoutWeight(1)
    .padding({ left: 4, right: 4 })
    .backgroundColor(
      this.activeSubTab === index
        ? getTheme(this.isDark).accentSolid
        : getTheme(this.isDark).cardBg
    )
    .onClick(() => {
      this.switchSubTab(index, false);
    })
  }

  @Builder
  private renderThreadsTab() {
    if (this.threadsLoading) {
      Column({ space: 8 }) {
        LoadingProgress().width(32).height(32).color(getTheme(this.isDark).accent)
        Text('正在加载主题...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.threadsError.length > 0) {
      Column() {
        StateView({
          title: '主题加载失败',
          message: this.threadsError,
          actionText: '重试',
          onAction: () => {
            this.loadThreadsPage(this.page);
          }
        })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        if (this.threads.length === 0) {
          Column() {
            StateView({
              title: '暂无主题',
              message: this.page > 1 ? '当前页没有更多主题，可返回上一页。' : '该用户还没有公开发表的主题。'
            })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10, scroller: this.threadsScroller }) {
            ForEach(this.threads, (thread: ThreadSummary) => {
              ListItem() {
                ThreadRow({
                  title: thread.title,
                  authorName: thread.authorName.length > 0 ? thread.authorName : this.displayName(),
                  authorId: 0,
                  forumName: thread.forumName,
                  fid: thread.fid,
                  replyCount: thread.replyCount,
                  viewCount: thread.viewCount,
                  lastPostTime: formatTime(thread.lastPostTime),
                  isDigest: thread.isDigest,
                  isTop: thread.isTop,
                  highlight: thread.highlight,
                  isLocked: thread.isLocked,
                  tags: thread.tags,
                  onOpen: () => {
                    this.openThread(thread.tid, thread.title);
                  },
                  onForumClick: (fid: number, name: string) => {
                    this.openForum(fid, name);
                  }
                })
              }
            }, (thread: ThreadSummary) =>
              `${this.isDark ? 'd' : 'l'}_ut_${this.page}_${thread.tid}_${thread.replyCount}_${thread.highlight}`
            )
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 4 })
          .scrollBar(BarState.Auto)
          .nestedScroll({
            scrollForward: NestedScrollMode.PARENT_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
        }

        if (this.threads.length > 0 || this.page > 1) {
          PaginationBar({
            page: this.page,
            hasMore: this.hasMoreThreads,
            loading: this.threadsLoading,
            onPrev: () => {
              this.loadThreadsPage(this.page - 1);
            },
            onNext: () => {
              this.loadThreadsPage(this.page + 1);
            }
          })
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  @Builder
  private renderUserPostsTab(isDigest: boolean) {
    if (isDigest ? this.digestsLoading : this.postsLoading) {
      Column({ space: 8 }) {
        LoadingProgress().width(32).height(32).color(getTheme(this.isDark).accent)
        Text(isDigest ? '正在加载精华...' : '正在加载帖子...')
          .fontSize(13)
          .fontColor(getTheme(this.isDark).textSecondary)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if ((isDigest ? this.digestsError : this.postsError).length > 0) {
      Column() {
        StateView({
          title: isDigest ? '精华加载失败' : '帖子加载失败',
          message: isDigest ? this.digestsError : this.postsError,
          actionText: '重试',
          onAction: () => {
            this.loadPostsPage(isDigest ? this.digestsPage : this.postsPage, isDigest);
          }
        })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        if ((isDigest ? this.digests : this.posts).length === 0) {
          Column() {
            StateView({
              title: isDigest ? '暂无精华' : '暂无帖子',
              message: (isDigest ? this.digestsPage : this.postsPage) > 1
                ? '当前页没有更多记录，可返回上一页。'
                : (isDigest ? '该用户还没有公开的精华内容。' : '该用户还没有公开发表的帖子与回复。')
            })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Row() {
            Text(`第 ${isDigest ? this.digestsPage : this.postsPage} 页 · ${(isDigest ? this.digests : this.posts).length} 条`)
              .fontSize(11)
              .fontColor(getTheme(this.isDark).textMuted)
            Blank()
            Text((isDigest ? this.digestsExpandAll : this.postsExpandAll) ? '全部收起' : '全部展开')
              .fontSize(12)
              .fontColor(getTheme(this.isDark).accent)
              .padding({ left: 8, right: 4, top: 2, bottom: 2 })
              .onClick(() => {
                if (isDigest) {
                  this.digestsExpandAll = !this.digestsExpandAll;
                } else {
                  this.postsExpandAll = !this.postsExpandAll;
                }
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 6 })

          List({ space: 10, scroller: isDigest ? this.digestsScroller : this.postsScroller }) {
            ForEach(isDigest ? this.digests : this.posts, (item: UserPostItem) => {
              ListItem() {
                UserPostCard({
                  item: item,
                  authorName: this.displayName(),
                  defaultExpanded: isDigest ? this.digestsExpandAll : this.postsExpandAll,
                  onOpenThread: (target: UserPostItem) => {
                    this.openThread(target.tid, target.title, target.pid);
                  },
                  onOpenBook: (bid: number, title: string) => {
                    this.openBookDetail(bid, title);
                  },
                  onOpenForum: (fid: number, name: string) => {
                    this.openForum(fid, name);
                  },
                  onOpenImage: (target: UserPostItem, url: string) => {
                    this.openUserPostImageViewer(target, url);
                  },
                  onOpenLink: (url: string) => {
                    this.activeLinkUrl = url;
                  },
                  onOpenAuthor: (uid: number, name: string) => {
                    this.openOtherUserProfile(uid, name);
                  }
                })
              }
            }, (item: UserPostItem) =>
              `${this.isDark ? 'd' : 'l'}_${isDigest ? 'dg' : 'ps'}_${isDigest ? this.digestsPage : this.postsPage}_${item.pid}_${item.tid}_${isDigest ? (this.digestsExpandAll ? '1' : '0') : (this.postsExpandAll ? '1' : '0')}`
            )
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 4 })
          .scrollBar(BarState.Auto)
          .nestedScroll({
            scrollForward: NestedScrollMode.PARENT_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
        }

        if ((isDigest ? this.digests : this.posts).length > 0 || (isDigest ? this.digestsPage : this.postsPage) > 1) {
          PaginationBar({
            page: isDigest ? this.digestsPage : this.postsPage,
            hasMore: isDigest ? this.hasMoreDigests : this.hasMorePosts,
            loading: isDigest ? this.digestsLoading : this.postsLoading,
            onPrev: () => {
              const cur = isDigest ? this.digestsPage : this.postsPage;
              this.loadPostsPage(cur - 1, isDigest);
            },
            onNext: () => {
              const cur = isDigest ? this.digestsPage : this.postsPage;
              this.loadPostsPage(cur + 1, isDigest);
            }
          })
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  @Builder
  private renderFavoritesTab() {
    if (this.favLoading) {
      Column({ space: 8 }) {
        LoadingProgress().width(32).height(32).color(getTheme(this.isDark).accent)
        Text('正在加载云端收藏夹...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.favError.length > 0) {
      Column() {
        StateView({
          title: '收藏夹加载失败',
          message: this.favError,
          actionText: '重试',
          onAction: () => {
            this.loadFavoriteGroups();
          }
        })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.favGroups.length === 0) {
      Column() {
        StateView({
          title: '暂无收藏夹',
          message: this.isSelf() ? '你还没有创建云端收藏夹。' : '该用户没有公开的云端收藏夹。'
        })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: 10, scroller: this.favScroller }) {
        ForEach(this.favGroups, (group: FavoriteGroup) => {
          ListItem() {
            Column({ space: 6 }) {
              Row({ space: 8 }) {
                Text(group.title)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(group.isPublic ? '公开' : '私密')
                  .fontSize(11)
                  .fontColor(
                    group.isPublic ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                  )
                  .backgroundColor(
                    group.isPublic ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
                  )
                  .borderRadius(4)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              }
              .width('100%')

              if (group.description.length > 0) {
                Text(group.description)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textSecondary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }

              Text(`共 ${group.count} 条收藏`)
                .fontSize(12)
                .fontColor(getTheme(this.isDark).textMuted)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(getTheme(this.isDark).cardBg)
            .borderRadius(12)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.openFavoriteGroup(group);
            })
          }
        }, (group: FavoriteGroup) =>
          `${this.isDark ? 'd' : 'l'}_ufav_${group.id}_${group.count}`
        )
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, bottom: 16 })
      .scrollBar(BarState.Auto)
      .nestedScroll({
        scrollForward: NestedScrollMode.PARENT_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
    }
  }

  @Builder
  private renderBookListsTab() {
    if (this.bookListsLoading) {
      Column({ space: 8 }) {
        LoadingProgress().width(32).height(32).color(getTheme(this.isDark).accent)
        Text('正在加载书单...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.bookListsError.length > 0) {
      Column() {
        StateView({
          title: '书单加载失败',
          message: this.bookListsError,
          actionText: '重试',
          onAction: () => {
            this.loadBookListsPage(this.bookListsPage);
          }
        })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        if (this.bookLists.length === 0) {
          Column() {
            StateView({
              title: '暂无书单',
              message: this.bookListsPage > 1
                ? '当前页没有更多书单，可返回上一页。'
                : (this.isSelf() ? '你还没有创建公开书单。' : '该用户还没有创建公开书单。')
            })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10, scroller: this.bookListsScroller }) {
            ForEach(this.bookLists, (bl: BookListSummary) => {
              ListItem() {
                Row({ space: 12 }) {
                  if (bl.coverUrl.length > 0) {
                    Image(bl.coverUrl)
                      .width(46)
                      .height(62)
                      .borderRadius(6)
                      .objectFit(ImageFit.Cover)
                  } else {
                    Column() {
                      Text(safeAvatarInitial(bl.title))
                        .fontSize(17)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(getTheme(this.isDark).accent)
                    }
                    .width(46)
                    .height(62)
                    .borderRadius(6)
                    .backgroundColor(getTheme(this.isDark).accentBg)
                    .justifyContent(FlexAlign.Center)
                  }

                  Column({ space: 5 }) {
                    Row({ space: 6 }) {
                      Text(bl.title)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (bl.category.length > 0) {
                        Text(bl.category)
                          .fontSize(10)
                          .fontColor(getTheme(this.isDark).accent)
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .borderRadius(4)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      }
                    }
                    .width('100%')

                    if (bl.description.length > 0) {
                      Text(bl.description)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textSecondary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }

                    Row({ space: 8 }) {
                      Text(`${bl.bookCount} 本`)
                        .fontSize(11)
                        .fontColor(getTheme(this.isDark).textMuted)
                      Text(`收藏 ${bl.favoritedCount}`)
                        .fontSize(11)
                        .fontColor(getTheme(this.isDark).textMuted)
                      if (bl.lastActiveAt.length > 0) {
                        Blank()
                        Text(formatTime(bl.lastActiveAt))
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                      }
                    }
                    .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .alignItems(VerticalAlign.Top)
                .onClick(() => {
                  this.openBookListDetail(bl);
                })
              }
            }, (bl: BookListSummary) =>
              `${this.isDark ? 'd' : 'l'}_ubl_${this.bookListsPage}_${bl.listId}_${bl.coverUrl}_${bl.favoritedCount}`
            )
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 4 })
          .scrollBar(BarState.Auto)
          .nestedScroll({
            scrollForward: NestedScrollMode.PARENT_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
        }

        if (this.bookLists.length > 0 || this.bookListsPage > 1) {
          PaginationBar({
            page: this.bookListsPage,
            hasMore: this.hasMoreBookLists,
            loading: this.bookListsLoading,
            onPrev: () => {
              this.loadBookListsPage(this.bookListsPage - 1);
            },
            onNext: () => {
              this.loadBookListsPage(this.bookListsPage + 1);
            }
          })
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          Row({ space: 8 }) {
            Button('返回')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                AppNavigator.getInstance().pop();
              })
            Text(this.displayName())
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('刷新')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                this.loadProfile(false);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })

          if (this.loading) {
            Column() {
              LoadingProgress().width(40).height(40).color(getTheme(this.isDark).accent)
              Text('正在加载用户资料...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.needLogin) {
            Column() {
              StateView({
                title: '需要登录',
                message: '查看用户资料和主页需要登录，请先登录账号。',
                actionText: '去登录',
                onAction: () => {
                  this.goLogin();
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.errorMessage.length > 0 || this.profile === null) {
            Column() {
              StateView({
                title: '加载失败',
                message: this.errorMessage.length > 0 ? this.errorMessage : '未获取到用户资料。',
                actionText: '重试',
                onAction: () => {
                  this.loadProfile(false);
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            Refresh({ refreshing: $$this.refreshing }) {
              Scroll(this.outerScroller) {
                Column({ space: 10 }) {
                  Column() {
                    Column({ space: 12 }) {
                      Row({ space: 12 }) {
                        if (this.profile.avatarUrl.length > 0 && !this.avatarFailed) {
                          Image(this.profile.avatarUrl)
                            .width(56)
                            .height(56)
                            .borderRadius(28)
                            .objectFit(ImageFit.Cover)
                            .onError(() => {
                              this.avatarFailed = true;
                            })
                        } else {
                          Text(safeAvatarInitial(this.displayName()))
                            .width(56)
                            .height(56)
                            .borderRadius(28)
                            .backgroundColor(getTheme(this.isDark).accentBg)
                            .fontColor(getTheme(this.isDark).accent)
                            .fontSize(24)
                            .fontWeight(FontWeight.Medium)
                            .textAlign(TextAlign.Center)
                        }

                        Column({ space: 4 }) {
                          Row({ space: 6 }) {
                            Text(this.displayName())
                              .fontSize(17)
                              .fontWeight(FontWeight.Bold)
                              .fontColor(getTheme(this.isDark).textPrimary)
                              .layoutWeight(1)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            if (this.adminBadgeText().length > 0) {
                              Text(this.adminBadgeText())
                                .fontSize(10)
                                .fontColor(Color.White)
                                .backgroundColor('#D32F2F')
                                .borderRadius(4)
                                .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                            }
                            if (this.profile.levelName.length > 0) {
                              Text(this.profile.levelName)
                                .fontSize(10)
                                .fontColor(this.safeLevelColor())
                                .backgroundColor(getTheme(this.isDark).accentBg)
                                .borderRadius(4)
                                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            }
                          }
                          .width('100%')

                          Text(
                            `UID ${this.profile.uid}${this.profile.gender === 1 ? ' · 男' : (this.profile.gender === 2 ? ' · 女' : '')}${this.profile.points > 0 ? ` · 积分 ${this.profile.points}` : ''}${this.profile.dateline.length > 0 ? ` · 注册于 ${formatTime(this.profile.dateline)}` : ''}`
                          )
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).textSecondary)
                            .onClick(() => {
                              if (this.profile !== null) {
                                copyTextToClipboard(this.getUIContext(), `${this.profile.uid}`, 'UID 已复制');
                              }
                            })

                          if (this.profile.verifyInfo.length > 0) {
                            Text(this.profile.verifyInfo)
                              .fontSize(12)
                              .fontColor(getTheme(this.isDark).accent)
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')

                      Divider().color(getTheme(this.isDark).divider).strokeWidth(1)

                      Row() {
                        this.renderStatCell('主题', 'threads', true, () => {
                          this.switchSubTab(0, true);
                        })
                        this.renderStatCell('回复', 'posts', true, () => {
                          this.switchSubTab(1, true);
                        })
                        this.renderStatCell('精华', 'digests', true, () => {
                          this.switchSubTab(2, true);
                        })
                      }
                      .width('100%')

                      Row() {
                        this.renderStatCell('关注 ›', 'followings', true, () => {
                          this.openRelationPage(0);
                        })
                        this.renderStatCell('粉丝 ›', 'followers', true, () => {
                          this.openRelationPage(1);
                        })
                        if (this.profile.hasMoney) {
                          this.renderStatCell('龙币 / 龙晶', 'wealth', false)
                        } else {
                          this.renderStatCell('龙晶', 'wealth', false)
                        }
                      }
                      .width('100%')

                      if (this.isSelf()) {
                        Row({ space: 8 }) {
                          Button('关注版块')
                            .fontSize(12)
                            .height(32)
                            .layoutWeight(1)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .fontColor(getTheme(this.isDark).textPrimary)
                            .onClick(() => {
                              this.openRelationPage(2);
                            })
                          Button('云端收藏夹')
                            .fontSize(12)
                            .height(32)
                            .layoutWeight(1)
                            .backgroundColor(getTheme(this.isDark).accentBg)
                            .fontColor(getTheme(this.isDark).accent)
                            .onClick(() => {
                              this.openMyFavoritesManager();
                            })
                          Button('设置')
                            .fontSize(12)
                            .height(32)
                            .layoutWeight(1)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .fontColor(getTheme(this.isDark).textPrimary)
                            .onClick(() => {
                              this.openSettings();
                            })
                        }
                        .width('100%')
                      } else {
                        Column({ space: 8 }) {
                          Row({ space: 8 }) {
                            Button(
                              this.followSubmitting
                                ? '处理中...'
                                : (this.profile.isFollow ? '已关注' : '+ 关注')
                            )
                              .fontSize(12)
                              .height(32)
                              .layoutWeight(1)
                              .backgroundColor(
                                this.profile.isFollow
                                  ? getTheme(this.isDark).surfaceMuted
                                  : getTheme(this.isDark).accentSolid
                              )
                              .fontColor(
                                this.profile.isFollow
                                  ? getTheme(this.isDark).textPrimary
                                  : Color.White
                              )
                              .enabled(!this.followSubmitting)
                              .onClick(() => {
                                this.toggleFollow();
                              })
                            Button('发私信')
                              .fontSize(12)
                              .height(32)
                              .layoutWeight(1)
                              .backgroundColor(getTheme(this.isDark).accentBg)
                              .fontColor(getTheme(this.isDark).accent)
                              .onClick(() => {
                                this.openMessageChat();
                              })
                            Button('TA的版块')
                              .fontSize(12)
                              .height(32)
                              .layoutWeight(1)
                              .backgroundColor(getTheme(this.isDark).surfaceMuted)
                              .fontColor(getTheme(this.isDark).textPrimary)
                              .onClick(() => {
                                this.openRelationPage(2);
                              })
                          }
                          .width('100%')

                          Row({ space: 8 }) {
                            Button(
                              this.blockSubmitting
                                ? '处理中...'
                                : (this.isUserBlocked() ? '取消拉黑' : '拉黑用户')
                            )
                              .fontSize(11)
                              .height(28)
                              .layoutWeight(1)
                              .backgroundColor(
                                this.isUserBlocked() ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).dangerBg
                              )
                              .fontColor(
                                this.isUserBlocked() ? getTheme(this.isDark).textSecondary : getTheme(this.isDark).dangerText
                              )
                              .enabled(!this.blockSubmitting)
                              .onClick(() => {
                                this.toggleBlockUser();
                              })
                            Button('举报用户')
                              .fontSize(11)
                              .height(28)
                              .layoutWeight(1)
                              .backgroundColor(getTheme(this.isDark).surfaceMuted)
                              .fontColor(getTheme(this.isDark).dangerText)
                              .onClick(() => {
                                if (!CookieStore.getInstance().hasCookie()) {
                                  showToast(this.getUIContext(), '请先登录后再举报');
                                  this.goLogin();
                                  return;
                                }
                                this.reportReason = '';
                                this.showReportModal = true;
                              })
                          }
                          .width('100%')
                        }
                        .width('100%')
                      }
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(getTheme(this.isDark).cardBg)
                    .borderRadius(12)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16 })

                  Column({ space: 10 }) {
                    Row({ space: 6 }) {
                      this.renderSubTabBtn(0)
                      this.renderSubTabBtn(1)
                      this.renderSubTabBtn(2)
                      this.renderSubTabBtn(3)
                      this.renderSubTabBtn(4)
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16 })

                    Tabs({ barPosition: BarPosition.Start, index: this.activeSubTab, controller: this.tabsController }) {
                      TabContent() {
                        Column() {
                          this.renderThreadsTab()
                        }
                        .width('100%')
                        .height('100%')
                      }

                      TabContent() {
                        Column() {
                          this.renderUserPostsTab(false)
                        }
                        .width('100%')
                        .height('100%')
                      }

                      TabContent() {
                        Column() {
                          this.renderUserPostsTab(true)
                        }
                        .width('100%')
                        .height('100%')
                      }

                      TabContent() {
                        Column() {
                          this.renderFavoritesTab()
                        }
                        .width('100%')
                        .height('100%')
                      }

                      TabContent() {
                        Column() {
                          this.renderBookListsTab()
                        }
                        .width('100%')
                        .height('100%')
                      }
                    }
                    .barHeight(0)
                    .scrollable(true)
                    .animationDuration(220)
                    .layoutWeight(1)
                    .onChange((index: number) => {
                      this.applySubTabChange(index);
                    })
                  }
                  .width('100%')
                  .height('100%')
                }
                .width('100%')
              }
              .width('100%')
              .height('100%')
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.None)
            }
            .layoutWeight(1)
            .onRefreshing(() => {
              this.loadProfile(true);
            })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.showReportModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text(`举报用户：${this.displayName()}`)
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)

                  Row({ space: 6 }) {
                    ForEach(USER_REPORT_PRESETS.slice(0, 2), (preset: string) => {
                      Button(preset)
                        .fontSize(11)
                        .height(28)
                        .layoutWeight(1)
                        .backgroundColor(
                          this.reportReason === preset ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                        )
                        .fontColor(this.reportReason === preset ? Color.White : getTheme(this.isDark).textPrimary)
                        .onClick(() => {
                          this.reportReason = preset;
                        })
                    }, (preset: string) => `ur1_${preset}_${this.reportReason}`)
                  }
                  .width('100%')

                  Row({ space: 6 }) {
                    ForEach(USER_REPORT_PRESETS.slice(2, 4), (preset: string) => {
                      Button(preset)
                        .fontSize(11)
                        .height(28)
                        .layoutWeight(1)
                        .backgroundColor(
                          this.reportReason === preset ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                        )
                        .fontColor(this.reportReason === preset ? Color.White : getTheme(this.isDark).textPrimary)
                        .onClick(() => {
                          this.reportReason = preset;
                        })
                    }, (preset: string) => `ur2_${preset}_${this.reportReason}`)
                  }
                  .width('100%')

                  TextInput({
                    placeholder: '填写举报原因（必填）',
                    text: this.reportReason
                  })
                    .height(40)
                    .fontSize(14)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .placeholderColor(getTheme(this.isDark).textMuted)
                    .backgroundColor(getTheme(this.isDark).inputBg)
                    .onChange((val: string) => {
                      this.reportReason = val;
                    })

                  Row({ space: 10 }) {
                    Button('取消')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .enabled(!this.reportSubmitting)
                      .onClick(() => {
                        if (!this.reportSubmitting) {
                          this.showReportModal = false;
                        }
                      })
                    Button(this.reportSubmitting ? '提交中...' : '提交举报')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .enabled(!this.reportSubmitting)
                      .onClick(() => {
                        this.submitReportUser();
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
            .constraintSize({ maxWidth: 420, maxHeight: '86%' })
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
            if (!this.reportSubmitting) {
              this.showReportModal = false;
            }
          })
        }

        if (this.activeLinkUrl.length > 0) {
          LinkActionDialog({
            url: this.activeLinkUrl,
            onClose: () => {
              this.activeLinkUrl = '';
            }
          })
        }

        if (this.showImageViewer) {
          ImageViewerOverlay({
            images: this.previewImages,
            initialIndex: this.previewIndex,
            onClose: () => {
              this.showImageViewer = false;
            }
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
      const params = ctx.pathInfo.param as UserProfileRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.targetUid = params.uid === undefined ? 0 : params.uid;
        this.fallbackName = params.name === undefined ? '' : params.name;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      this.syncMyUid().then(() => {
        if (this.disappeared) {
          return;
        }
        if (this.needLogin && CookieStore.getInstance().hasCookie()) {
          this.followStateDirty = false;
          this.loadProfile(false);
          return;
        }
        if (this.followStateDirty) {
          this.followStateDirty = false;
          this.loadProfile(true);
        } else if (this.isSelf()) {
          if (this.assetsDirty && this.profile !== null) {
            this.fillSelfMoneyIfMissing(() => !this.disappeared, true);
          }
          if (this.favoritesDirty && this.activeSubTab === 3) {
            AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, false);
            this.loadFavoriteGroups();
          }
        }
      });
    })
    .onBackPressed(() => {
      if (this.showImageViewer) {
        this.showImageViewer = false;
        return true;
      }
      if (this.activeLinkUrl.length > 0) {
        this.activeLinkUrl = '';
        return true;
      }
      if (this.showReportModal) {
        if (!this.reportSubmitting) {
          this.showReportModal = false;
        }
        return true;
      }
      return false;
    })
  }
}
