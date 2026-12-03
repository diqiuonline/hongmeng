import {
  ApiError,
  ErrorKind,
  FavoriteGroupOption,
  PollItem,
  PostItem,
  PostRateItem,
  ThreadImageItem,
  ThreadTag
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { ReadingHistoryPrefs } from '../store/ReadingHistoryPrefs';
import { BasicDataSource } from '../components/BasicDataSource';
import { ImageViewerOverlay } from '../components/ImageViewerOverlay';
import { LinkActionDialog } from '../components/LinkActionDialog';
import { PostCard } from '../components/PostCard';
import { StateView } from '../components/StateView';
import {
  KEY_ASSETS_DIRTY,
  KEY_BLOCKLIST_SEQ,
  KEY_FAVORITES_DIRTY,
  KEY_SESSION_EPOCH,
  KEY_THREAD_REFRESH_LOU,
  KEY_THREAD_REFRESH_PID,
  KEY_THREAD_REFRESH_SEQ,
  KEY_THREAD_REFRESH_TID
} from '../utils/AppConfig';
import {
  AppNavigator,
  ComposeRouteParams,
  ForumRouteParams,
  Routes,
  ThreadRouteParams,
  UserProfileRouteParams
} from '../utils/AppRouter';
import {
  extractImagesFromPosts,
  extractPollIdsFromPosts,
  renderPostContent
} from '../utils/ContentUtils';
import { formatTime } from '../utils/TimeUtils';
import {
  FontSizePreset,
  fontSizeLabel,
  getTheme,
  KEY_FONT_SIZE,
  KEY_IS_DARK
} from '../utils/Theme';
import { copyTextToClipboard, getHostContext, showToast } from '../utils/UiUtils';

const POSTS_PER_PAGE: number = 20;
const RATE_PRESETS: number[] = [1, 5, 10, 50, 100];
const REPORT_PRESETS: string[] = ['人身攻击/引战', '广告灌水', '违规敏感内容', '剧透/恶意刷屏'];
const FONT_PRESETS: number[] = [
  FontSizePreset.SMALL,
  FontSizePreset.STANDARD,
  FontSizePreset.LARGE,
  FontSizePreset.XLARGE
];

interface PostActionTarget {
  pid: string;
  floor: string;
  authorId: number;
  authorName: string;
  contentHtml: string;
}

/**
 * 帖子详情页：LazyForEach 高性能楼层渲染，支持投票卡片与官方投票提交、只看楼主/任意坛友、
 * 倒序看帖、跳页与跳楼层号、点引用直达原楼、阅读进度自动续读、复制正文/链接、
 * 官方举报楼层、拉黑折叠作者、多图看图保存、楼层编辑与云端收藏。
 */
@Component
export struct ThreadPage {
  @State tid: number = 0;
  @State fallbackTitle: string = '';
  @State apiTitle: string = '';
  @State authorName: string = '';
  @State authorId: number = 0;
  @State postTime: string = '';
  @State replyCount: number = 0;
  @State viewCount: number = 0;
  @State forumName: string = '';
  @State fid: number = 0;
  @State firstPid: string = '';
  @State isLocked: boolean = false;
  @State isDigest: boolean = false;
  @State isHighlight: boolean = false;
  @State tags: ThreadTag[] = [];
  @State highlightPid: string = '';
  @State page: number = 1;
  @State postsCount: number = 0;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State hasMore: boolean = true;
  @State totalPages: number = 1;
  @State filterAuthorId: number = 0;
  @State filterAuthorName: string = '';
  @State reverseOrder: boolean = false;
  @State showFontBar: boolean = false;
  @State showJumpModal: boolean = false;
  @State jumpMode: string = 'page';
  @State jumpInput: string = '';
  @State activeLinkUrl: string = '';
  @State currentUserId: number = 0;
  @State showScrollTop: boolean = false;
  @State resumeProgressPage: number = 0;
  @State justRatedPid: string = '';

  @State polls: PollItem[] = [];
  @State pollsRevision: number = 0;
  @State votingPollId: string = '';

  @State moreTarget: PostActionTarget | null = null;
  @State showReportModal: boolean = false;
  @State reportTargetPid: string = '';
  @State reportTargetFloor: string = '';
  @State reportReason: string = '';
  @State reportSubmitting: boolean = false;

  @State showImageViewer: boolean = false;
  @State previewImages: ThreadImageItem[] = [];
  @State previewIndex: number = 0;

  @State showRateModal: boolean = false;
  @State rateTargetPid: string = '';
  @State rateTargetFloor: string = '';
  @State rateTargetAuthor: string = '';
  @State rateNumInput: string = '10';
  @State rateReasonInput: string = '';
  @State rateSubmitting: boolean = false;

  @State showFavoriteModal: boolean = false;
  @State favTargetPid: string = '';
  @State favTargetLabel: string = '';
  @State favGroups: FavoriteGroupOption[] = [];
  @State favLoading: boolean = false;
  @State favError: string = '';
  @State favSubmittingId: number = 0;
  @State showCreateGroupForm: boolean = false;
  @State newGroupTitle: string = '';
  @State newGroupDesc: string = '';
  @State newGroupPublic: boolean = true;
  @State creatingGroup: boolean = false;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_FONT_SIZE) bodyFontSize: number = FontSizePreset.STANDARD;
  @StorageProp(KEY_BLOCKLIST_SEQ) @Watch('onBlocklistChange') blocklistSeq: number = 0;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;

  private rawPosts: PostItem[] = [];
  private displayPosts: PostItem[] = [];
  private postsDataSource: BasicDataSource<PostItem> = new BasicDataSource<PostItem>();
  private listScroller: Scroller = new Scroller();
  private pendingScrollPid: string = '';
  private pendingScrollFloor: number = 0;
  private initialPageParam: number = 1;
  private hasExplicitTargetParam: boolean = false;
  private lastRefreshSeq: number = 0;
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private requestSeq: number = 0;
  private loadContentSeq: number = 0;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onBlocklistChange(): void {
    this.postsDataSource.notifyDataReload();
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped) {
      return;
    }
    this.syncCurrentUserId();
    if (this.needLogin && CookieStore.getInstance().hasCookie()) {
      this.loadPage(this.page, false, this.pendingScrollPid);
    }
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    await BlocklistPrefs.getInstance().ensureInit(ctx);
    await ReadingHistoryPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    await this.syncCurrentUserId();
    if (this.disappeared) {
      return;
    }
    if (!this.hasExplicitTargetParam && this.tid > 0) {
      const saved = ReadingHistoryPrefs.getInstance().getProgress(this.tid);
      if (saved !== null && saved.page > 1) {
        this.resumeProgressPage = saved.page;
      }
    }
    this.bootstrapped = true;
    await this.loadPage(this.initialPageParam, false, this.pendingScrollPid);
  }

  private async syncCurrentUserId(): Promise<void> {
    const cached = LkongApi.getInstance().getCachedCurrentUser();
    if (cached !== null && cached.uid > 0) {
      this.currentUserId = cached.uid;
      return;
    }
    if (CookieStore.getInstance().hasCookie()) {
      try {
        const me = await LkongApi.getInstance().ensureCurrentUser();
        if (!this.disappeared) {
          this.currentUserId = me.uid;
        }
      } catch (error) {
        // 忽略。
      }
    } else {
      this.currentUserId = 0;
    }
  }

  private syncDisplayPosts(source: PostItem[]): void {
    this.rawPosts = source;
    const ordered: PostItem[] = [];
    if (this.reverseOrder) {
      for (let i = source.length - 1; i >= 0; i--) {
        ordered.push(source[i]);
      }
    } else {
      for (const p of source) {
        ordered.push(p);
      }
    }
    this.displayPosts = ordered;
    this.postsCount = ordered.length;
    this.postsDataSource.setData(ordered);
  }

  private async loadPage(targetPage: number, fromRefresh: boolean = false, targetPid: string = ''): Promise<void> {
    if (this.tid <= 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的主题 ID。';
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.requestSeq + 1;
    this.requestSeq = seq;
    if (!fromRefresh) {
      this.loading = true;
    }
    this.errorMessage = '';
    this.needLogin = false;

    const shouldContinue = (): boolean => !this.disappeared && this.requestSeq === seq;
    try {
      const data = await LkongApi.getInstance().getThreadDetail(
        this.tid,
        safePage,
        this.filterAuthorId,
        targetPid,
        shouldContinue
      );
      if (!shouldContinue()) {
        return;
      }

      const resolvedPage = targetPid.length > 0 && data.thread.resolvedPage > 0
        ? data.thread.resolvedPage
        : safePage;
      const pageChanged = resolvedPage !== this.page;

      this.page = resolvedPage;
      this.apiTitle = data.thread.title;
      this.authorName = data.thread.authorName;
      if (data.thread.authorId > 0) {
        this.authorId = data.thread.authorId;
      }
      this.postTime = data.thread.postTime;
      this.replyCount = data.thread.replyCount;
      this.viewCount = data.thread.viewCount;
      this.forumName = data.thread.forumName;
      if (data.thread.fid > 0) {
        this.fid = data.thread.fid;
      }
      this.isLocked = data.thread.isLocked;
      this.isDigest = data.thread.isDigest;
      this.isHighlight = data.thread.highlight > 0;
      this.tags = data.thread.tags;
      if (data.thread.firstPid.length > 0) {
        this.firstPid = data.thread.firstPid;
      }

      if (this.filterAuthorId > 0) {
        this.hasMore = data.posts.length >= POSTS_PER_PAGE;
        this.totalPages = this.hasMore ? resolvedPage + 1 : resolvedPage;
      } else {
        const estimatedTotalPages = Math.max(1, Math.ceil((data.thread.replyCount + 1) / POSTS_PER_PAGE));
        this.totalPages = Math.max(estimatedTotalPages, resolvedPage);
        if (data.thread.replyCount > 0) {
          this.hasMore = resolvedPage < estimatedTotalPages;
        } else {
          this.hasMore = data.posts.length >= POSTS_PER_PAGE;
        }
      }

      this.loadContentSeq = this.loadContentSeq + 1;
      this.polls = [];
      this.syncDisplayPosts(data.posts);

      if (pageChanged) {
        this.showScrollTop = false;
      }
      if (resolvedPage === this.resumeProgressPage) {
        this.resumeProgressPage = 0;
      }

      if (this.filterAuthorId === 0 && !this.reverseOrder && resolvedPage >= 1) {
        const firstPostPid = data.posts.length > 0 ? data.posts[0].pid : '';
        ReadingHistoryPrefs.getInstance().record(this.tid, resolvedPage, firstPostPid, this.displayTitle()).catch(() => {
        });
      }

      if (targetPid.length > 0) {
        if (this.scrollToTargetPid(targetPid)) {
          this.pendingScrollPid = '';
        }
      } else if (this.pendingScrollFloor > 0) {
        const targetFloor = this.pendingScrollFloor;
        this.pendingScrollFloor = 0;
        this.scrollToTargetFloor(targetFloor);
      } else if (pageChanged) {
        setTimeout(() => {
          if (!this.disappeared) {
            try {
              this.listScroller.scrollToIndex(0, false);
            } catch (e) {
              // 忽略。
            }
          }
        }, 40);
      }

      const pollIds = extractPollIdsFromPosts(data.posts);
      if (pollIds.length > 0) {
        this.fetchPollsForPage(pollIds, seq);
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
        this.errorMessage = '帖子加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.requestSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private async fetchPollsForPage(pollIds: string[], seqSnapshot: number): Promise<void> {
    try {
      const loaded = await LkongApi.getInstance().getPolls(
        pollIds,
        () => !this.disappeared && this.requestSeq === seqSnapshot
      );
      if (this.disappeared || this.requestSeq !== seqSnapshot) {
        return;
      }
      this.polls = loaded;
      this.pollsRevision = this.pollsRevision + 1;
      this.postsDataSource.notifyDataReload();
    } catch (error) {
      // 投票卡片拉取失败不阻塞正文阅读。
    }
  }

  private async submitPollVote(pollId: string, selectedIndices: number[]): Promise<void> {
    if (this.votingPollId.length > 0 || pollId.length === 0 || selectedIndices.length === 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再参与投票');
      this.goLogin();
      return;
    }
    this.votingPollId = pollId;
    this.postsDataSource.notifyDataReload();
    try {
      const updated = await LkongApi.getInstance().votePoll(pollId, selectedIndices);
      if (this.disappeared) {
        return;
      }
      const nextPolls: PollItem[] = [];
      let replaced = false;
      for (const p of this.polls) {
        if (p.pollId === pollId) {
          nextPolls.push(updated);
          replaced = true;
        } else {
          nextPolls.push(p);
        }
      }
      if (!replaced) {
        nextPolls.push(updated);
      }
      this.polls = nextPolls;
      this.pollsRevision = this.pollsRevision + 1;
      this.postsDataSource.notifyDataReload();
      showToast(this.getUIContext(), '投票成功');
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '投票失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.votingPollId = '';
        this.postsDataSource.notifyDataReload();
      }
    }
  }

  private headerItemCount(): number {
    return this.resumeProgressPage > 1 ? 2 : 1;
  }

  private scrollToTargetPid(targetPid: string): boolean {
    let foundIndex = -1;
    for (let i = 0; i < this.displayPosts.length; i++) {
      if (this.displayPosts[i].pid === targetPid) {
        foundIndex = i;
        break;
      }
    }
    if (foundIndex < 0) {
      return false;
    }
    const listItemIndex = foundIndex + this.headerItemCount();
    setTimeout(() => {
      if (this.disappeared) {
        return;
      }
      try {
        this.listScroller.scrollToIndex(listItemIndex, true, ScrollAlign.CENTER);
      } catch (error) {
        // 忽略。
      }
    }, 80);
    return true;
  }

  private scrollToTargetFloor(targetFloor: number): void {
    const floorStr = `${targetFloor}`;
    let foundIndex = -1;
    for (let i = 0; i < this.displayPosts.length; i++) {
      if (this.displayPosts[i].floor === floorStr) {
        foundIndex = i;
        this.highlightPid = this.displayPosts[i].pid;
        break;
      }
    }
    if (foundIndex < 0) {
      return;
    }
    this.postsDataSource.notifyDataReload();
    const listItemIndex = foundIndex + this.headerItemCount();
    setTimeout(() => {
      if (this.disappeared) {
        return;
      }
      try {
        this.listScroller.scrollToIndex(listItemIndex, true, ScrollAlign.CENTER);
      } catch (error) {
        // 忽略。
      }
    }, 80);
  }

  private handleQuoteJump(quotePid: string): void {
    if (quotePid.length === 0) {
      return;
    }
    this.highlightPid = quotePid;
    this.postsDataSource.notifyDataReload();
    if (this.scrollToTargetPid(quotePid)) {
      return;
    }
    this.filterAuthorId = 0;
    this.filterAuthorName = '';
    this.reverseOrder = false;
    this.pendingScrollPid = quotePid;
    this.loadPage(1, false, quotePid);
  }

  private displayTitle(): string {
    if (this.apiTitle.length > 0) {
      return this.apiTitle;
    }
    return this.fallbackTitle;
  }

  private goLogin(): void {
    AppNavigator.getInstance().push(Routes.LOGIN);
  }

  private openUserProfile(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = { uid: uid, name: name };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  private openForum(): void {
    if (this.fid <= 0) {
      return;
    }
    const params: ForumRouteParams = {
      fid: this.fid,
      name: this.forumName.length > 0 ? this.forumName : `版块 #${this.fid}`
    };
    AppNavigator.getInstance().push(Routes.FORUM, params);
  }

  private openPostImageViewer(postPid: string, clickedUrl: string): void {
    const allImages = extractImagesFromPosts(this.displayPosts);
    let idx = -1;
    for (let i = 0; i < allImages.length; i++) {
      if (allImages[i].pid === postPid && allImages[i].url === clickedUrl) {
        idx = i;
        break;
      }
    }
    if (idx < 0) {
      for (let i = 0; i < allImages.length; i++) {
        if (allImages[i].url === clickedUrl) {
          idx = i;
          break;
        }
      }
    }
    if (allImages.length === 0) {
      allImages.push({
        url: clickedUrl,
        pid: postPid,
        floor: '',
        authorName: ''
      });
      idx = 0;
    }
    this.previewImages = allImages;
    this.previewIndex = idx >= 0 ? idx : 0;
    this.showImageViewer = true;
  }

  private toggleOnlyThreadAuthor(): void {
    if (this.loading || this.authorId <= 0) {
      return;
    }
    if (this.filterAuthorId === this.authorId) {
      this.filterAuthorId = 0;
      this.filterAuthorName = '';
    } else {
      this.filterAuthorId = this.authorId;
      this.filterAuthorName = this.authorName.length > 0 ? this.authorName : '楼主';
      this.reverseOrder = false;
    }
    this.loadPage(1, false);
  }

  private filterBySpecificUser(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    this.filterAuthorId = uid;
    this.filterAuthorName = name.length > 0 ? name : `用户 #${uid}`;
    this.reverseOrder = false;
    this.loadPage(1, false);
  }

  private clearAuthorFilter(): void {
    if (this.filterAuthorId === 0) {
      return;
    }
    this.filterAuthorId = 0;
    this.filterAuthorName = '';
    this.loadPage(1, false);
  }

  private toggleReverseOrder(): void {
    if (this.loading) {
      return;
    }
    const nextReverse = !this.reverseOrder;
    const hadAuthorFilter = this.filterAuthorId > 0;
    this.reverseOrder = nextReverse;
    if (nextReverse) {
      this.filterAuthorId = 0;
      this.filterAuthorName = '';
      if (hadAuthorFilter || (this.totalPages > 1 && this.page !== this.totalPages)) {
        this.loadPage(Math.max(1, this.totalPages), false);
        return;
      }
    }
    this.syncDisplayPosts(this.rawPosts);
    try {
      this.listScroller.scrollToIndex(0, false);
    } catch (e) {
      // 忽略。
    }
  }

  private canGoLeftNav(): boolean {
    if (this.loading) {
      return false;
    }
    return this.reverseOrder ? this.page < this.totalPages : this.page > 1;
  }

  private canGoRightNav(): boolean {
    if (this.loading) {
      return false;
    }
    return this.reverseOrder ? this.page > 1 : this.hasMore;
  }

  private goLeftNav(): void {
    if (!this.canGoLeftNav()) {
      return;
    }
    const target = this.reverseOrder ? this.page + 1 : this.page - 1;
    this.loadPage(target, false);
  }

  private goRightNav(): void {
    if (!this.canGoRightNav()) {
      return;
    }
    const target = this.reverseOrder ? this.page - 1 : this.page + 1;
    this.loadPage(target, false);
  }

  private jumpToPage(target: number): void {
    this.showJumpModal = false;
    if (target < 1 || (this.filterAuthorId === 0 && target > this.totalPages)) {
      return;
    }
    if (target !== this.page) {
      this.loadPage(target, false);
    }
  }

  private submitJumpInput(): void {
    const trimmed = this.jumpInput.trim();
    const parsed = Number(trimmed);
    if (!/^\d+$/.test(trimmed) || isNaN(parsed) || parsed < 1) {
      showToast(this.getUIContext(), this.jumpMode === 'floor' ? '请输入大于 0 的楼层号' : '请输入大于 0 的页码');
      return;
    }
    if (this.jumpMode === 'floor') {
      const targetPage = Math.max(1, Math.ceil(parsed / POSTS_PER_PAGE));
      const hadAuthorFilter = this.filterAuthorId > 0;
      if (!hadAuthorFilter && targetPage > this.totalPages) {
        showToast(this.getUIContext(), `目标楼层超出总页数（约 ${this.totalPages * POSTS_PER_PAGE} 楼内）`);
        return;
      }
      this.showJumpModal = false;
      this.filterAuthorId = 0;
      this.filterAuthorName = '';
      if (!hadAuthorFilter && targetPage === this.page) {
        this.scrollToTargetFloor(parsed);
      } else {
        this.pendingScrollFloor = parsed;
        this.loadPage(targetPage, false);
      }
      return;
    }
    if (this.filterAuthorId === 0 && parsed > this.totalPages) {
      showToast(this.getUIContext(), `请输入 1 到 ${this.totalPages} 之间的页码`);
      return;
    }
    this.jumpToPage(parsed);
  }

  private openComposeReply(
    quotePid: string,
    quoteFloor: string,
    quoteAuthorName: string,
    quoteSummary: string
  ): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再回复');
      this.goLogin();
      return;
    }
    if (this.isLocked) {
      showToast(this.getUIContext(), '该主题已锁定，暂不能回复');
      return;
    }
    const params: ComposeRouteParams = {
      mode: 'reply',
      tid: this.tid,
      threadTitle: this.displayTitle(),
      quotePid: quotePid,
      quoteFloor: quoteFloor,
      quoteAuthorName: quoteAuthorName,
      quoteSummary: quoteSummary
    };
    AppNavigator.getInstance().push(Routes.COMPOSE, params);
  }

  private openComposeEdit(pid: string, floor: string): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再编辑');
      this.goLogin();
      return;
    }
    if (this.isLocked) {
      showToast(this.getUIContext(), '该主题已锁定，暂不能编辑');
      return;
    }
    const isPrimary = (this.firstPid.length > 0 && pid === this.firstPid) || floor === '1';
    const params: ComposeRouteParams = {
      mode: 'edit',
      fid: this.fid,
      forumName: this.forumName,
      tid: this.tid,
      threadTitle: this.displayTitle(),
      editPid: pid,
      isPrimaryPost: isPrimary
    };
    AppNavigator.getInstance().push(Routes.COMPOSE, params);
  }

  private openRateModal(pid: string, floor: string, authorName: string): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再评分');
      this.goLogin();
      return;
    }
    if (this.isLocked) {
      showToast(this.getUIContext(), '该主题已锁定，暂不能评分');
      return;
    }
    if (pid.length === 0) {
      showToast(this.getUIContext(), '当前楼层不支持评分');
      return;
    }
    this.rateTargetPid = pid;
    this.rateTargetFloor = floor;
    this.rateTargetAuthor = authorName;
    this.rateNumInput = '10';
    this.rateReasonInput = '';
    this.rateSubmitting = false;
    this.showRateModal = true;
  }

  private async submitRate(): Promise<void> {
    if (this.rateSubmitting) {
      return;
    }
    const trimmedNum = this.rateNumInput.trim();
    const num = Number(trimmedNum);
    if (!/^\d+$/.test(trimmedNum) || isNaN(num) || num < 1 || num > 10000000) {
      showToast(this.getUIContext(), '请输入 1 到 10000000 的整数龙币');
      return;
    }
    this.rateSubmitting = true;
    try {
      const rateItem = await LkongApi.getInstance().ratePost(
        this.tid,
        this.rateTargetPid,
        num,
        this.rateReasonInput.trim()
      );
      if (this.disappeared) {
        return;
      }
      const nextPosts: PostItem[] = [];
      for (const post of this.rawPosts) {
        if (post.pid === this.rateTargetPid) {
          const nextRates: PostRateItem[] = [rateItem];
          for (const existing of post.rates) {
            nextRates.push(existing);
          }
          nextPosts.push({
            pid: post.pid,
            floor: post.floor,
            authorName: post.authorName,
            authorId: post.authorId,
            authorAvatarUrl: post.authorAvatarUrl,
            postTime: post.postTime,
            contentHtml: post.contentHtml,
            isAuthor: post.isAuthor,
            quote: post.quote,
            rates: nextRates,
            longjing: post.longjing
          });
        } else {
          nextPosts.push(post);
        }
      }
      this.justRatedPid = this.rateTargetPid;
      this.syncDisplayPosts(nextPosts);
      this.showRateModal = false;
      AppStorage.setOrCreate(KEY_ASSETS_DIRTY, true);
      showToast(this.getUIContext(), `评分成功（+${num} 龙币）`);
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        const message = error instanceof ApiError ? error.message : '评分失败，请稍后重试。';
        showToast(this.getUIContext(), message);
      }
    } finally {
      if (!this.disappeared) {
        this.rateSubmitting = false;
      }
    }
  }

  private openReportModal(pid: string, floor: string): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再举报');
      this.goLogin();
      return;
    }
    this.reportTargetPid = pid;
    this.reportTargetFloor = floor;
    this.reportReason = '';
    this.reportSubmitting = false;
    this.showReportModal = true;
  }

  private async submitReport(): Promise<void> {
    if (this.reportSubmitting) {
      return;
    }
    const reason = this.reportReason.trim();
    if (reason.length === 0) {
      showToast(this.getUIContext(), '请选择或填写举报原因');
      return;
    }
    this.reportSubmitting = true;
    try {
      const ok = await LkongApi.getInstance().reportPost(this.tid, this.reportTargetPid, reason);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.showReportModal = false;
        showToast(this.getUIContext(), '举报已提交，感谢反馈');
      } else {
        showToast(this.getUIContext(), '举报提交未生效，请稍后重试');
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
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '举报失败，请稍后重试');
      }
    } finally {
      if (!this.disappeared) {
        this.reportSubmitting = false;
      }
    }
  }

  private async toggleBlockAuthor(uid: number, name: string): Promise<void> {
    if (uid <= 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再管理黑名单');
      this.goLogin();
      return;
    }
    const alreadyBlocked = BlocklistPrefs.getInstance().isUserBlocked(uid);
    try {
      const ok = alreadyBlocked
        ? await LkongApi.getInstance().deleteBlacklistUser(uid)
        : await LkongApi.getInstance().blockUser(uid, true, '', name, '');
      if (this.disappeared) {
        return;
      }
      if (ok) {
        showToast(this.getUIContext(), alreadyBlocked ? `已将 ${name} 移出黑名单` : `已拉黑 ${name}，其发言将自动隐藏`);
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
    }
  }

  private openFavoriteModal(rawPid: string, label: string): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再收藏');
      this.goLogin();
      return;
    }
    let pid = rawPid;
    if (pid.length === 0 && this.page === 1 && this.rawPosts.length > 0) {
      pid = this.rawPosts[0].pid;
    }
    if (pid.length === 0) {
      showToast(this.getUIContext(), '请先回到第 1 页或刷新后再收藏');
      return;
    }
    this.favTargetPid = pid;
    this.favTargetLabel = label;
    this.favGroups = [];
    this.favError = '';
    this.favSubmittingId = 0;
    this.showCreateGroupForm = false;
    this.newGroupTitle = '';
    this.newGroupDesc = '';
    this.newGroupPublic = true;
    this.showFavoriteModal = true;
    this.loadFavoriteGroups();
  }

  private async loadFavoriteGroups(): Promise<void> {
    this.favLoading = true;
    this.favError = '';
    try {
      const list = await LkongApi.getInstance().getMyFavoriteGroupList(this.tid, this.favTargetPid);
      if (this.disappeared) {
        return;
      }
      this.favGroups = list;
      if (list.length === 0) {
        this.showCreateGroupForm = true;
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError) {
        this.favError = error.message;
      } else {
        this.favError = '加载云端收藏夹失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared) {
        this.favLoading = false;
      }
    }
  }

  private async toggleGroupFavorite(option: FavoriteGroupOption): Promise<void> {
    if (this.favSubmittingId !== 0 || this.creatingGroup) {
      return;
    }
    const targetUndo = option.hasFavorited;
    this.favSubmittingId = option.id;
    try {
      const ok = await LkongApi.getInstance().favoritePost(
        option.id,
        this.tid,
        this.favTargetPid,
        targetUndo
      );
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const nextList: FavoriteGroupOption[] = [];
        for (const item of this.favGroups) {
          if (item.id === option.id) {
            nextList.push({
              id: item.id,
              title: item.title,
              isPublic: item.isPublic,
              hasFavorited: !targetUndo
            });
          } else {
            nextList.push(item);
          }
        }
        this.favGroups = nextList;
        AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, true);
        showToast(
          this.getUIContext(),
          targetUndo ? `已从「${option.title}」移出` : `已收藏到「${option.title}」`
        );
      } else {
        showToast(this.getUIContext(), '操作未生效，请稍后重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      const message = error instanceof ApiError ? error.message : '操作失败，请稍后重试。';
      showToast(this.getUIContext(), message);
    } finally {
      if (!this.disappeared) {
        this.favSubmittingId = 0;
      }
    }
  }

  private async submitCreateGroup(): Promise<void> {
    const title = this.newGroupTitle.trim();
    if (title.length === 0) {
      showToast(this.getUIContext(), '请输入收藏夹名称');
      return;
    }
    if (this.creatingGroup || this.favSubmittingId !== 0) {
      return;
    }
    this.creatingGroup = true;
    try {
      const created = await LkongApi.getInstance().createFavoriteGroup(
        title,
        this.newGroupDesc.trim(),
        this.newGroupPublic
      );
      if (this.disappeared) {
        return;
      }
      if (created.id <= 0) {
        showToast(this.getUIContext(), '创建收藏夹失败');
        return;
      }
      let favorited = false;
      try {
        favorited = await LkongApi.getInstance().favoritePost(
          created.id,
          this.tid,
          this.favTargetPid,
          false
        );
      } catch (favErr) {
        favorited = false;
      }
      if (this.disappeared) {
        return;
      }
      const nextList: FavoriteGroupOption[] = [];
      for (const item of this.favGroups) {
        nextList.push(item);
      }
      nextList.push({
        id: created.id,
        title: created.title.length > 0 ? created.title : title,
        isPublic: created.isPublic,
        hasFavorited: favorited
      });
      this.favGroups = nextList;
      this.newGroupTitle = '';
      this.newGroupDesc = '';
      this.showCreateGroupForm = false;
      AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, true);
      showToast(
        this.getUIContext(),
        favorited ? `已新建「${title}」并完成收藏` : `已新建「${title}」，点击即可收藏`
      );
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      const message = error instanceof ApiError ? error.message : '新建收藏夹失败，请稍后重试。';
      showToast(this.getUIContext(), message);
    } finally {
      if (!this.disappeared) {
        this.creatingGroup = false;
      }
    }
  }

  private blockReasonForPost(post: PostItem): string {
    if (this.currentUserId > 0 && post.authorId === this.currentUserId) {
      return '';
    }
    const plain = renderPostContent(post.contentHtml);
    return BlocklistPrefs.getInstance().getPostBlockReason(post.authorId, plain);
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
            Text(this.displayTitle().length > 0 ? this.displayTitle() : '帖子')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('字号')
              .fontSize(12)
              .height(32)
              .backgroundColor(this.showFontBar ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).accentBg)
              .fontColor(this.showFontBar ? Color.White : getTheme(this.isDark).accent)
              .onClick(() => {
                this.showFontBar = !this.showFontBar;
              })
            Button('刷新')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                this.loadPage(this.page, false);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })

          if (this.showFontBar) {
            Column() {
              Row({ space: 8 }) {
                Text('正文字号')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Blank()
                ForEach(FONT_PRESETS, (preset: number) => {
                  Button(`${fontSizeLabel(preset)}`)
                    .fontSize(12)
                    .height(28)
                    .backgroundColor(
                      this.bodyFontSize === preset
                        ? getTheme(this.isDark).accentSolid
                        : getTheme(this.isDark).surfaceMuted
                    )
                    .fontColor(
                      this.bodyFontSize === preset
                        ? Color.White
                        : getTheme(this.isDark).textPrimary
                    )
                    .onClick(() => {
                      DisplayPrefs.getInstance().setFontSize(preset);
                    })
                }, (preset: number) => `${this.isDark ? 'd' : 'l'}_${this.bodyFontSize}_${preset}`)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(10)
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 8 })
          }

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
                message: '查看帖子需要登录，请先登录账号。',
                actionText: '去登录',
                onAction: () => {
                  this.goLogin();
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
            Stack({ alignContent: Alignment.BottomEnd }) {
              Refresh({ refreshing: $$this.refreshing }) {
                List({ space: 10, scroller: this.listScroller }) {
                  ListItem() {
                    Column({ space: 8 }) {
                      Row({ space: 6 }) {
                        if (this.isDigest) {
                          Text('精华')
                            .fontSize(10)
                            .fontColor(Color.White)
                            .backgroundColor('#E65100')
                            .borderRadius(4)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        }
                        if (this.isHighlight) {
                          Text('高亮')
                            .fontSize(10)
                            .fontColor(getTheme(this.isDark).accent)
                            .backgroundColor(getTheme(this.isDark).accentBg)
                            .borderRadius(4)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        }
                        if (this.isLocked) {
                          Text('已锁定')
                            .fontSize(10)
                            .fontColor(getTheme(this.isDark).dangerText)
                            .backgroundColor(getTheme(this.isDark).dangerBg)
                            .borderRadius(4)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        }
                        Text(this.displayTitle())
                          .fontSize(17)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .layoutWeight(1)
                          .copyOption(CopyOptions.LocalDevice)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)

                      if (this.tags.length > 0) {
                        Flex({ wrap: FlexWrap.Wrap }) {
                          ForEach(this.tags, (tag: ThreadTag, tagIdx: number) => {
                            Text(`#${tag.name}`)
                              .fontSize(10)
                              .fontColor(getTheme(this.isDark).accent)
                              .backgroundColor(getTheme(this.isDark).accentBg)
                              .borderRadius(4)
                              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                              .margin({ right: 6, bottom: 4 })
                          }, (tag: ThreadTag, tagIdx: number) => `th_tag_${tagIdx}_${tag.id}_${tag.name}`)
                        }
                        .width('100%')
                      }

                      Row({ space: 8 }) {
                        Text(this.authorName.length > 0 ? this.authorName : '匿名用户')
                          .fontSize(12)
                          .fontColor(
                            this.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                          )
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 140 })
                          .onClick(() => {
                            this.openUserProfile(this.authorId, this.authorName);
                          })
                        Text(`回 ${this.replyCount} · 阅 ${this.viewCount}`)
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).textMuted)
                        Blank()
                        Text(formatTime(this.postTime))
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).textMuted)
                      }
                      .width('100%')

                      Row({ space: 6 }) {
                        if (this.forumName.length > 0) {
                          Text(this.forumName)
                            .fontSize(11)
                            .fontColor(this.fid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(4)
                            .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ maxWidth: 96 })
                            .onClick(() => {
                              this.openForum();
                            })
                        }
                        Blank()
                        Button('复制链接')
                          .fontSize(11)
                          .height(26)
                          .padding({ left: 8, right: 8 })
                          .backgroundColor(getTheme(this.isDark).surfaceMuted)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .onClick(() => {
                            copyTextToClipboard(
                              this.getUIContext(),
                              `https://www.lkong.com/thread/${this.tid}`,
                              '帖子链接已复制'
                            );
                          })
                        Button(this.reverseOrder ? '正序' : '倒序')
                          .fontSize(11)
                          .height(26)
                          .padding({ left: 8, right: 8 })
                          .backgroundColor(
                            this.reverseOrder ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).accentBg
                          )
                          .fontColor(this.reverseOrder ? Color.White : getTheme(this.isDark).accent)
                          .onClick(() => {
                            this.toggleReverseOrder();
                          })
                        Button('收藏')
                          .fontSize(11)
                          .height(26)
                          .padding({ left: 8, right: 8 })
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .fontColor(getTheme(this.isDark).accent)
                          .onClick(() => {
                            this.openFavoriteModal(this.firstPid, '主题主楼');
                          })
                        if (this.authorId > 0) {
                          Button(this.filterAuthorId === this.authorId ? '看全部' : '只看作者')
                            .fontSize(11)
                            .height(26)
                            .padding({ left: 8, right: 8 })
                            .backgroundColor(
                              this.filterAuthorId === this.authorId
                                ? getTheme(this.isDark).accentSolid
                                : getTheme(this.isDark).accentBg
                            )
                            .fontColor(this.filterAuthorId === this.authorId ? Color.White : getTheme(this.isDark).accent)
                            .onClick(() => {
                              this.toggleOnlyThreadAuthor();
                            })
                        }
                      }
                      .width('100%')

                      if (this.filterAuthorId > 0 && this.filterAuthorId !== this.authorId) {
                        Row({ space: 8 }) {
                          Text(`当前仅看 @${this.filterAuthorName} 的发言`)
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).accent)
                            .layoutWeight(1)
                          Text('恢复全部')
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).dangerText)
                            .onClick(() => {
                              this.clearAuthorFilter();
                            })
                        }
                        .width('100%')
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .backgroundColor(getTheme(this.isDark).accentBg)
                        .borderRadius(6)
                      }
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(getTheme(this.isDark).cardBg)
                    .borderRadius(12)
                    .alignItems(HorizontalAlign.Start)
                  }

                  if (this.resumeProgressPage > 1) {
                    ListItem() {
                      Row({ space: 8 }) {
                        Text(`上次读到第 ${this.resumeProgressPage} 页`)
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).bannerText)
                          .layoutWeight(1)
                        Button('继续阅读')
                          .fontSize(11)
                          .height(26)
                          .backgroundColor(getTheme(this.isDark).bannerBtnBg)
                          .fontColor(getTheme(this.isDark).bannerText)
                          .onClick(() => {
                            const target = this.resumeProgressPage;
                            this.resumeProgressPage = 0;
                            this.loadPage(target, false);
                          })
                        Text('×')
                          .fontSize(14)
                          .fontColor(getTheme(this.isDark).bannerText)
                          .padding({ left: 4, right: 4 })
                          .onClick(() => {
                            this.resumeProgressPage = 0;
                          })
                      }
                      .width('100%')
                      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                      .backgroundColor(getTheme(this.isDark).bannerBg)
                      .borderRadius(8)
                    }
                  }

                  if (this.postsCount === 0) {
                    ListItem() {
                      StateView({
                        title: '暂无楼层',
                        message: this.filterAuthorId > 0
                          ? '该用户当前页没有可显示的发言。'
                          : '当前页没有可显示的楼层内容。'
                      })
                    }
                  }

                  LazyForEach(this.postsDataSource, (post: PostItem) => {
                    ListItem() {
                      PostCard({
                        pid: post.pid,
                        floor: post.floor,
                        authorName: post.authorName,
                        authorId: post.authorId,
                        authorAvatarUrl: post.authorAvatarUrl,
                        postTime: formatTime(post.postTime),
                        contentHtml: post.contentHtml,
                        isAuthor: post.isAuthor,
                        quotePid: post.quote !== null ? post.quote.pid : '',
                        quoteStatus: post.quote !== null ? post.quote.status : '',
                        quoteAuthorId: post.quote !== null ? post.quote.authorId : 0,
                        quoteAuthorName: post.quote !== null ? post.quote.authorName : '',
                        quoteContentHtml: post.quote !== null ? post.quote.contentHtml : '',
                        rates: post.rates,
                        longjing: post.longjing,
                        initialRatesExpanded: this.justRatedPid.length > 0 && this.justRatedPid === post.pid,
                        polls: this.polls,
                        votingPollId: this.votingPollId,
                        blockReason: this.blockReasonForPost(post),
                        isHighlighted: this.highlightPid.length > 0 && post.pid === this.highlightPid,
                        canReply: !this.isLocked,
                        canEdit: !this.isLocked && this.currentUserId > 0 && post.authorId === this.currentUserId,
                        canRate: !this.isLocked && (this.currentUserId <= 0 || post.authorId !== this.currentUserId),
                        canFavorite: true,
                        canMore: true,
                        onImageClick: (url: string) => {
                          this.openPostImageViewer(post.pid, url);
                        },
                        onLinkClick: (url: string) => {
                          this.activeLinkUrl = url;
                        },
                        onAuthorClick: (uid: number, name: string) => {
                          this.openUserProfile(uid, name);
                        },
                        onFavoriteClick: (pid: string, floor: string) => {
                          const label = floor.length > 0 ? `第 ${floor} 楼` : '该楼层';
                          this.openFavoriteModal(pid, label);
                        },
                        onReplyClick: (pid: string, floor: string, authorName: string, summary: string) => {
                          this.openComposeReply(pid, floor, authorName, summary);
                        },
                        onEditClick: (pid: string, floor: string) => {
                          this.openComposeEdit(pid, floor);
                        },
                        onRateClick: (pid: string, floor: string, authorName: string) => {
                          this.openRateModal(pid, floor, authorName);
                        },
                        onQuoteJump: (quotePid: string) => {
                          this.handleQuoteJump(quotePid);
                        },
                        onVotePoll: (pollId: string, selectedIndices: number[]) => {
                          this.submitPollVote(pollId, selectedIndices);
                        },
                        onMoreClick: (
                          pid: string,
                          floor: string,
                          authorId: number,
                          authorName: string,
                          contentHtml: string
                        ) => {
                          this.moreTarget = {
                            pid: pid,
                            floor: floor,
                            authorId: authorId,
                            authorName: authorName,
                            contentHtml: contentHtml
                          };
                        }
                      })
                    }
                  }, (post: PostItem) =>
                    `${this.loadContentSeq}_${this.page}_${this.reverseOrder ? 'r' : 'f'}_${post.pid}_${post.authorAvatarUrl}_${post.rates.length}_${post.longjing}_${post.contentHtml.indexOf('[poll') >= 0 ? `${this.pollsRevision}_${this.votingPollId}` : '0'}_${this.blocklistSeq}_${this.currentUserId}_${post.pid === this.highlightPid ? '1' : '0'}_${this.justRatedPid === post.pid ? 'jr' : ''}`
                  )
                }
                .width('100%')
                .height('100%')
                .padding({ left: 16, right: 16 })
                .cachedCount(4)
                .scrollBar(BarState.Auto)
                .onScrollIndex((start: number) => {
                  this.showScrollTop = start >= 2;
                })
              }
              .width('100%')
              .height('100%')
              .onRefreshing(() => {
                this.loadPage(this.page, true);
              })

              if (this.showScrollTop) {
                Button('顶部')
                  .fontSize(11)
                  .height(32)
                  .backgroundColor(getTheme(this.isDark).accentSolid)
                  .fontColor(Color.White)
                  .borderRadius(16)
                  .margin({ right: 20, bottom: 14 })
                  .onClick(() => {
                    this.listScroller.scrollToIndex(0, true);
                  })
              }
            }
            .layoutWeight(1)

            Row({ space: 8 }) {
              Button(this.reverseOrder ? '更新楼' : '上一页')
                .fontSize(12)
                .height(34)
                .backgroundColor(
                  this.canGoLeftNav() ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).disabledBtnBg
                )
                .fontColor(this.canGoLeftNav() ? Color.White : getTheme(this.isDark).disabledBtnText)
                .enabled(this.canGoLeftNav())
                .onClick(() => {
                  this.goLeftNav();
                })
              Button(
                this.filterAuthorId > 0
                  ? `筛选·${this.page}页 ▾`
                  : `${this.reverseOrder ? '倒序·' : ''}${this.page} / ${this.totalPages} 页 ▾`
              )
                .fontSize(12)
                .height(34)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .fontColor(getTheme(this.isDark).textPrimary)
                .onClick(() => {
                  this.jumpInput = '';
                  this.jumpMode = 'page';
                  this.showJumpModal = true;
                })
              Button(this.reverseOrder ? '更早楼' : '下一页')
                .fontSize(12)
                .height(34)
                .backgroundColor(
                  this.canGoRightNav() ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).disabledBtnBg
                )
                .fontColor(this.canGoRightNav() ? Color.White : getTheme(this.isDark).disabledBtnText)
                .enabled(this.canGoRightNav())
                .onClick(() => {
                  this.goRightNav();
                })
              Button(this.isLocked ? '已锁' : '回复')
                .fontSize(12)
                .height(34)
                .backgroundColor(
                  this.isLocked ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                )
                .fontColor(this.isLocked ? getTheme(this.isDark).disabledBtnText : Color.White)
                .enabled(!this.isLocked)
                .onClick(() => {
                  this.openComposeReply('', '', '', '');
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.moreTarget !== null) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 10 }) {
                  Text(
                    `${this.moreTarget.floor.length > 0 ? `第 ${this.moreTarget.floor} 楼` : '楼层操作'} · ${this.moreTarget.authorName.length > 0 ? this.moreTarget.authorName : '匿名用户'}`
                  )
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(getTheme(this.isDark).textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              Button('复制楼层正文')
                .fontSize(13)
                .height(38)
                .width('100%')
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .fontColor(getTheme(this.isDark).textPrimary)
                .onClick(() => {
                  const target = this.moreTarget;
                  this.moreTarget = null;
                  if (target !== null) {
                    const plain = renderPostContent(target.contentHtml).trim();
                    copyTextToClipboard(this.getUIContext(), plain, '楼层正文已复制');
                  }
                })

              Button('复制楼层直达链接')
                .fontSize(13)
                .height(38)
                .width('100%')
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .fontColor(getTheme(this.isDark).textPrimary)
                .onClick(() => {
                  const target = this.moreTarget;
                  this.moreTarget = null;
                  if (target !== null) {
                    const link = target.pid.length > 0
                      ? `https://www.lkong.com/thread/${this.tid}?pid=${target.pid}`
                      : `https://www.lkong.com/thread/${this.tid}`;
                    copyTextToClipboard(this.getUIContext(), link, '楼层链接已复制');
                  }
                })

              if (this.moreTarget.authorId > 0) {
                Button(
                  this.filterAuthorId === this.moreTarget.authorId
                    ? '取消只看此人'
                    : `只看 ${this.moreTarget.authorName} 的发言`
                )
                  .fontSize(13)
                  .height(38)
                  .width('100%')
                  .backgroundColor(getTheme(this.isDark).accentBg)
                  .fontColor(getTheme(this.isDark).accent)
                  .onClick(() => {
                    const target = this.moreTarget;
                    this.moreTarget = null;
                    if (target !== null) {
                      if (this.filterAuthorId === target.authorId) {
                        this.clearAuthorFilter();
                      } else {
                        this.filterBySpecificUser(target.authorId, target.authorName);
                      }
                    }
                  })
              }

              if (this.moreTarget.authorId > 0 && this.moreTarget.authorId !== this.currentUserId) {
                Button(
                  BlocklistPrefs.getInstance().isUserBlocked(this.moreTarget.authorId)
                    ? `取消拉黑 ${this.moreTarget.authorName}`
                    : `拉黑作者 ${this.moreTarget.authorName}`
                )
                  .fontSize(13)
                  .height(38)
                  .width('100%')
                  .backgroundColor(getTheme(this.isDark).dangerBg)
                  .fontColor(getTheme(this.isDark).dangerText)
                  .onClick(() => {
                    const target = this.moreTarget;
                    this.moreTarget = null;
                    if (target !== null) {
                      this.toggleBlockAuthor(target.authorId, target.authorName);
                    }
                  })
              }

              Button('官方举报该楼层')
                .fontSize(13)
                .height(38)
                .width('100%')
                .backgroundColor(getTheme(this.isDark).dangerBg)
                .fontColor(getTheme(this.isDark).dangerText)
                .onClick(() => {
                  const target = this.moreTarget;
                  this.moreTarget = null;
                  if (target !== null) {
                    this.openReportModal(target.pid, target.floor);
                  }
                })

              Button('取消')
                .fontSize(13)
                .height(34)
                .width('100%')
                .backgroundColor(Color.Transparent)
                .fontColor(getTheme(this.isDark).textMuted)
                .onClick(() => {
                  this.moreTarget = null;
                })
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
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.moreTarget = null;
          })
        }

        if (this.showReportModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text(`举报${this.reportTargetFloor.length > 0 ? `第 ${this.reportTargetFloor} 楼` : '楼层'}`)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(getTheme(this.isDark).textPrimary)

              Row({ space: 6 }) {
                ForEach(REPORT_PRESETS.slice(0, 2), (preset: string) => {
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
                }, (preset: string) => `rp1_${preset}_${this.reportReason}`)
              }
              .width('100%')

              Row({ space: 6 }) {
                ForEach(REPORT_PRESETS.slice(2, 4), (preset: string) => {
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
                }, (preset: string) => `rp2_${preset}_${this.reportReason}`)
              }
              .width('100%')

              TextInput({
                placeholder: '填写具体举报原因（必填）',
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
                    this.submitReport();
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

        if (this.showRateModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('楼层评分')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(getTheme(this.isDark).textPrimary)
              Text(
                `对象：${this.rateTargetFloor.length > 0 ? `${this.rateTargetFloor} 楼 ` : ''}${this.rateTargetAuthor.length > 0 ? `@${this.rateTargetAuthor}` : ''}`
              )
                .fontSize(12)
                .fontColor(getTheme(this.isDark).textSecondary)

              Row({ space: 6 }) {
                ForEach(RATE_PRESETS, (preset: number) => {
                  Button(`+${preset}`)
                    .fontSize(12)
                    .height(30)
                    .layoutWeight(1)
                    .backgroundColor(
                      this.rateNumInput === `${preset}`
                        ? getTheme(this.isDark).accentSolid
                        : getTheme(this.isDark).surfaceMuted
                    )
                    .fontColor(
                      this.rateNumInput === `${preset}`
                        ? Color.White
                        : getTheme(this.isDark).textPrimary
                    )
                    .onClick(() => {
                      this.rateNumInput = `${preset}`;
                    })
                }, (preset: number) => `${this.isDark ? 'd' : 'l'}_rp_${this.rateNumInput}_${preset}`)
              }
              .width('100%')

              TextInput({
                placeholder: '龙币数量（1 - 10000000）',
                text: this.rateNumInput
              })
                .type(InputType.Number)
                .height(40)
                .fontSize(14)
                .fontColor(getTheme(this.isDark).textPrimary)
                .placeholderColor(getTheme(this.isDark).textMuted)
                .backgroundColor(getTheme(this.isDark).inputBg)
                .onChange((val: string) => {
                  this.rateNumInput = val;
                })

              TextInput({
                placeholder: '操作理由（选填）',
                text: this.rateReasonInput
              })
                .height(40)
                .fontSize(14)
                .fontColor(getTheme(this.isDark).textPrimary)
                .placeholderColor(getTheme(this.isDark).textMuted)
                .backgroundColor(getTheme(this.isDark).inputBg)
                .onChange((val: string) => {
                  this.rateReasonInput = val;
                })

              Row({ space: 10 }) {
                Button('取消')
                  .fontSize(13)
                  .height(36)
                  .layoutWeight(1)
                  .backgroundColor(getTheme(this.isDark).surfaceMuted)
                  .fontColor(getTheme(this.isDark).textSecondary)
                  .enabled(!this.rateSubmitting)
                  .onClick(() => {
                    if (!this.rateSubmitting) {
                      this.showRateModal = false;
                    }
                  })
                Button(this.rateSubmitting ? '提交中...' : '确定评分')
                  .fontSize(13)
                  .height(36)
                  .layoutWeight(1)
                  .backgroundColor(
                    this.rateSubmitting ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                  )
                  .fontColor(this.rateSubmitting ? getTheme(this.isDark).disabledBtnText : Color.White)
                  .enabled(!this.rateSubmitting)
                  .onClick(() => {
                    this.submitRate();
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
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            if (!this.rateSubmitting) {
              this.showRateModal = false;
            }
          })
        }

        if (this.showFavoriteModal) {
          Column() {
            Scroll() {
              Column({ space: 12 }) {
                Row() {
                  Column({ space: 2 }) {
                    Text('收藏到云端分组')
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Text(`目标：${this.favTargetLabel}`)
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Button('刷新')
                    .fontSize(12)
                    .height(28)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .onClick(() => {
                      this.loadFavoriteGroups();
                    })
                }
                .width('100%')

                if (this.favLoading) {
                  Row({ space: 8 }) {
                    LoadingProgress()
                      .width(24)
                      .height(24)
                      .color(getTheme(this.isDark).accent)
                    Text('正在获取云端收藏夹...')
                      .fontSize(13)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .width('100%')
                  .padding({ top: 12, bottom: 12 })
                  .justifyContent(FlexAlign.Center)
                } else if (this.favError.length > 0) {
                  Column({ space: 8 }) {
                    Text(this.favError)
                      .fontSize(13)
                      .fontColor(getTheme(this.isDark).dangerText)
                    Button('重试')
                      .fontSize(12)
                      .height(30)
                      .backgroundColor(getTheme(this.isDark).accentBg)
                      .fontColor(getTheme(this.isDark).accent)
                      .onClick(() => {
                        this.loadFavoriteGroups();
                      })
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                  .alignItems(HorizontalAlign.Center)
                } else {
                  if (this.favGroups.length === 0) {
                    Text('你还没有云端收藏夹，请先在下方新建。')
                      .fontSize(13)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .padding({ top: 6, bottom: 6 })
                  } else {
                    Scroll() {
                      Column({ space: 8 }) {
                        ForEach(this.favGroups, (group: FavoriteGroupOption) => {
                          Row({ space: 8 }) {
                            Column({ space: 2 }) {
                              Text(group.title)
                                .fontSize(14)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(getTheme(this.isDark).textPrimary)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                              Text(group.isPublic ? '公开' : '私密')
                                .fontSize(11)
                                .fontColor(getTheme(this.isDark).textMuted)
                            }
                            .layoutWeight(1)
                            .alignItems(HorizontalAlign.Start)

                            Button(
                              this.favSubmittingId === group.id
                                ? '处理中'
                                : (group.hasFavorited ? '已收藏' : '收藏')
                            )
                              .fontSize(12)
                              .height(30)
                              .backgroundColor(
                                group.hasFavorited
                                  ? getTheme(this.isDark).accentSolid
                                  : getTheme(this.isDark).accentBg
                              )
                              .fontColor(
                                group.hasFavorited
                                  ? Color.White
                                  : getTheme(this.isDark).accent
                              )
                              .enabled(this.favSubmittingId === 0 && !this.creatingGroup)
                              .onClick(() => {
                                this.toggleGroupFavorite(group);
                              })
                          }
                          .width('100%')
                          .padding(10)
                          .backgroundColor(getTheme(this.isDark).surfaceMuted)
                          .borderRadius(8)
                        }, (group: FavoriteGroupOption) =>
                          `${this.isDark ? 'd' : 'l'}_${group.id}_${group.hasFavorited ? '1' : '0'}_${this.favSubmittingId}`
                        )
                      }
                      .width('100%')
                    }
                    .constraintSize({ maxHeight: 200 })
                  }

                  Button(this.showCreateGroupForm ? '收起新建表单' : '+ 新建云端收藏夹')
                    .fontSize(12)
                    .height(32)
                    .width('100%')
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).accent)
                    .onClick(() => {
                      this.showCreateGroupForm = !this.showCreateGroupForm;
                    })

                  if (this.showCreateGroupForm) {
                    Column({ space: 8 }) {
                      TextInput({
                        placeholder: '收藏夹名称（必填）',
                        text: this.newGroupTitle
                      })
                        .height(38)
                        .fontSize(13)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .onChange((val: string) => {
                          this.newGroupTitle = val;
                        })
                      TextInput({
                        placeholder: '简介（选填）',
                        text: this.newGroupDesc
                      })
                        .height(38)
                        .fontSize(13)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .onChange((val: string) => {
                          this.newGroupDesc = val;
                        })
                      Row({ space: 8 }) {
                        Text('可见性：')
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).textSecondary)
                        Button('公开')
                          .fontSize(12)
                          .height(28)
                          .backgroundColor(
                            this.newGroupPublic
                              ? getTheme(this.isDark).accentSolid
                              : getTheme(this.isDark).surfaceMuted
                          )
                          .fontColor(this.newGroupPublic ? Color.White : getTheme(this.isDark).textPrimary)
                          .onClick(() => {
                            this.newGroupPublic = true;
                          })
                        Button('私密')
                          .fontSize(12)
                          .height(28)
                          .backgroundColor(
                            !this.newGroupPublic
                              ? getTheme(this.isDark).accentSolid
                              : getTheme(this.isDark).surfaceMuted
                          )
                          .fontColor(!this.newGroupPublic ? Color.White : getTheme(this.isDark).textPrimary)
                          .onClick(() => {
                            this.newGroupPublic = false;
                          })
                        Blank()
                        Button(this.creatingGroup ? '创建中...' : '创建并收藏')
                          .fontSize(12)
                          .height(30)
                          .backgroundColor(
                            this.creatingGroup
                              ? getTheme(this.isDark).disabledBtnBg
                              : getTheme(this.isDark).accentSolid
                          )
                          .fontColor(this.creatingGroup ? getTheme(this.isDark).disabledBtnText : Color.White)
                          .enabled(!this.creatingGroup)
                          .onClick(() => {
                            this.submitCreateGroup();
                          })
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding(10)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .borderRadius(8)
                  }
                }

                Button('关闭')
                  .fontSize(13)
                  .height(34)
                  .width('100%')
                  .backgroundColor(getTheme(this.isDark).surfaceMuted)
                  .fontColor(getTheme(this.isDark).textSecondary)
                  .onClick(() => {
                    this.showFavoriteModal = false;
                  })
              }
              .width('100%')
              .padding(16)
              .alignItems(HorizontalAlign.Start)
            }
            .width('88%')
            .constraintSize({ maxWidth: 440, maxHeight: '84%' })
            .backgroundColor(getTheme(this.isDark).cardBg)
            .borderRadius(14)
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.showFavoriteModal = false;
          })
        }

        if (this.showJumpModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('快速跳转')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(getTheme(this.isDark).textPrimary)
              Text(
                this.filterAuthorId > 0
                  ? `当前仅看 @${this.filterAuthorName} 第 ${this.page} 页`
                  : `当前第 ${this.page} 页，共 ${this.totalPages} 页（共 ${this.replyCount + 1} 楼）`
              )
                .fontSize(12)
                .fontColor(getTheme(this.isDark).textSecondary)

              Row({ space: 8 }) {
                Button('按页码')
                  .fontSize(12)
                  .height(30)
                  .layoutWeight(1)
                  .backgroundColor(
                    this.jumpMode === 'page' ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                  )
                  .fontColor(this.jumpMode === 'page' ? Color.White : getTheme(this.isDark).textPrimary)
                  .onClick(() => {
                    this.jumpMode = 'page';
                    this.jumpInput = '';
                  })
                Button('按楼层号')
                  .fontSize(12)
                  .height(30)
                  .layoutWeight(1)
                  .backgroundColor(
                    this.jumpMode === 'floor' ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                  )
                  .fontColor(this.jumpMode === 'floor' ? Color.White : getTheme(this.isDark).textPrimary)
                  .onClick(() => {
                    this.jumpMode = 'floor';
                    this.jumpInput = '';
                  })
              }
              .width('100%')

              Row({ space: 8 }) {
                Button('首页')
                  .fontSize(13)
                  .height(34)
                  .layoutWeight(1)
                  .backgroundColor(getTheme(this.isDark).accentBg)
                  .fontColor(getTheme(this.isDark).accent)
                  .onClick(() => {
                    this.jumpToPage(1);
                  })
                if (this.filterAuthorId === 0 && this.totalPages > 1) {
                  Button(`末页 (${this.totalPages})`)
                    .fontSize(13)
                    .height(34)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).accentBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .onClick(() => {
                      this.jumpToPage(this.totalPages);
                    })
                }
              }
              .width('100%')

              Row({ space: 8 }) {
                TextInput({
                  placeholder: this.jumpMode === 'floor'
                    ? '输入楼层号（如 50）'
                    : (this.filterAuthorId > 0 ? '输入目标页码' : `1 - ${this.totalPages}`),
                  text: this.jumpInput
                })
                  .type(InputType.Number)
                  .height(38)
                  .fontSize(14)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .placeholderColor(getTheme(this.isDark).textMuted)
                  .backgroundColor(getTheme(this.isDark).inputBg)
                  .layoutWeight(1)
                  .onChange((value: string) => {
                    this.jumpInput = value;
                  })
                  .onSubmit(() => {
                    this.submitJumpInput();
                  })
                Button('跳转')
                  .fontSize(13)
                  .height(38)
                  .backgroundColor(getTheme(this.isDark).accentSolid)
                  .fontColor(Color.White)
                  .onClick(() => {
                    this.submitJumpInput();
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
      const params = ctx.pathInfo.param as ThreadRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.tid = params.tid === undefined ? 0 : params.tid;
        this.fallbackTitle = params.title === undefined ? '' : params.title;
        const paramPid = params.pid === undefined ? '' : params.pid;
        const paramPage = params.page === undefined ? 1 : params.page;
        this.pendingScrollPid = paramPid;
        this.highlightPid = paramPid;
        this.initialPageParam = paramPage > 0 ? paramPage : 1;
        this.hasExplicitTargetParam = paramPid.length > 0 || paramPage > 1;
      }
      const existingSeq = AppStorage.get<number>(KEY_THREAD_REFRESH_SEQ);
      this.lastRefreshSeq = existingSeq === undefined ? 0 : existingSeq;
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      this.syncCurrentUserId();
      const seq = AppStorage.get<number>(KEY_THREAD_REFRESH_SEQ);
      const refreshTid = AppStorage.get<number>(KEY_THREAD_REFRESH_TID);
      if (seq !== undefined && seq > this.lastRefreshSeq && refreshTid === this.tid && this.tid > 0) {
        this.lastRefreshSeq = seq;
        this.filterAuthorId = 0;
        this.filterAuthorName = '';
        this.reverseOrder = false;
        const refreshPid = AppStorage.get<string>(KEY_THREAD_REFRESH_PID);
        const refreshLou = AppStorage.get<number>(KEY_THREAD_REFRESH_LOU);
        if (refreshPid !== undefined && refreshPid.length > 0) {
          this.pendingScrollPid = refreshPid;
          this.highlightPid = refreshPid;
          this.loadPage(this.page, false, refreshPid);
        } else if (refreshLou !== undefined && refreshLou > 0) {
          const targetPage = Math.max(1, Math.ceil(refreshLou / POSTS_PER_PAGE));
          this.pendingScrollFloor = refreshLou;
          this.loadPage(targetPage, false);
        } else {
          this.loadPage(this.page, false);
        }
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadPage(this.page, false, this.pendingScrollPid);
      }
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
      if (this.moreTarget !== null) {
        this.moreTarget = null;
        return true;
      }
      if (this.showRateModal) {
        if (!this.rateSubmitting) {
          this.showRateModal = false;
        }
        return true;
      }
      if (this.showFavoriteModal) {
        this.showFavoriteModal = false;
        return true;
      }
      if (this.showJumpModal) {
        this.showJumpModal = false;
        return true;
      }
      if (this.showFontBar) {
        this.showFontBar = false;
        return true;
      }
      return false;
    })
  }
}
