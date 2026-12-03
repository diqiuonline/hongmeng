import {
  ApiError,
  BookReviewDetailData,
  ErrorKind,
  PostItem,
  ThreadImageItem
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { ImageViewerOverlay } from '../components/ImageViewerOverlay';
import { LinkActionDialog } from '../components/LinkActionDialog';
import { PaginationBar } from '../components/PaginationBar';
import { PostCard } from '../components/PostCard';
import { StateView } from '../components/StateView';
import {
  KEY_BLOCKLIST_SEQ,
  KEY_BOOK_DATA_DIRTY,
  KEY_SESSION_EPOCH,
  KEY_THREAD_REFRESH_PID,
  KEY_THREAD_REFRESH_SEQ,
  KEY_THREAD_REFRESH_TID
} from '../utils/AppConfig';
import {
  AppNavigator,
  BookDetailRouteParams,
  BookReviewDetailRouteParams,
  ComposeRouteParams,
  Routes,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { extractImagesFromPosts, renderPostContent } from '../utils/ContentUtils';
import { formatTime } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { formatReviewStarScore, getHostContext, showToast } from '../utils/UiUtils';

const POSTS_PER_PAGE: number = 20;

/**
 * 书评详情页：展示关联书籍快捷入口、书评元信息与赞/踩交互，并复用 PostCard 分页渲染全部评论楼层。
 */
@Component
export struct BookReviewDetailPage {
  @State rid: number = 0;
  @State fallbackTitle: string = '';
  @State detail: BookReviewDetailData | null = null;
  @State page: number = 1;
  @State hasMore: boolean = false;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State highlightPid: string = '';
  @State liking: boolean = false;
  @State activeLinkUrl: string = '';

  @State showImageViewer: boolean = false;
  @State previewImages: ThreadImageItem[] = [];
  @State previewIndex: number = 0;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_BLOCKLIST_SEQ) blocklistSeq: number = 0;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_THREAD_REFRESH_SEQ) @Watch('onThreadRefreshChange') threadRefreshSeq: number = 0;
  @StorageProp(KEY_BOOK_DATA_DIRTY) @Watch('onBookDataDirtyChange') bookDataDirty: boolean = false;

  private listScroller: Scroller = new Scroller();
  private pendingPid: string = '';
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private requestSeq: number = 0;
  private selfDirtyBump: boolean = false;
  private handledRefreshSeq: number = 0;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  private getReplyThreadId(): number {
    return this.detail !== null && this.detail.review.tid > 0 ? this.detail.review.tid : this.rid;
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.loadPage(1, false, this.pendingPid);
  }

  onBookDataDirtyChange(): void {
    if (!this.bootstrapped || this.disappeared || !this.bookDataDirty) {
      return;
    }
    if (this.selfDirtyBump) {
      this.selfDirtyBump = false;
      return;
    }
    AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, false);
    this.loadPage(this.page, true);
  }

  onThreadRefreshChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.consumeThreadRefreshIfMatched();
  }

  private consumeThreadRefreshIfMatched(): boolean {
    if (this.threadRefreshSeq <= 0 || this.threadRefreshSeq === this.handledRefreshSeq) {
      return false;
    }
    const refreshTid = AppStorage.get<number>(KEY_THREAD_REFRESH_TID);
    const targetTid = this.getReplyThreadId();
    if (refreshTid === undefined || (refreshTid !== targetTid && refreshTid !== this.rid)) {
      return false;
    }
    this.handledRefreshSeq = this.threadRefreshSeq;
    const refreshPid = AppStorage.get<string>(KEY_THREAD_REFRESH_PID);
    const pid = refreshPid === undefined ? '' : refreshPid;
    if (pid.length > 0) {
      this.pendingPid = pid;
      this.highlightPid = pid;
    }
    this.loadPage(this.page, true, pid);
    return true;
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadPage(1, false, this.pendingPid);
  }

  private async loadPage(targetPage: number, fromPull: boolean, targetPid: string = ''): Promise<void> {
    if (this.rid <= 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的书评 ID。';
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
      const data = await LkongApi.getInstance().getBookReviewDetail(this.rid, safePage, targetPid, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      this.detail = data;
      const resolved = targetPid.length > 0 && data.resolvedPage > 0 ? data.resolvedPage : safePage;
      this.page = resolved;
      const totalExpected = data.review.replies > 0 ? data.review.replies + 1 : 0;
      const totalPages = totalExpected > 0 ? Math.max(1, Math.ceil(totalExpected / POSTS_PER_PAGE)) : 0;
      this.hasMore = totalPages > 0 ? resolved < totalPages : data.posts.length >= POSTS_PER_PAGE;
      this.pendingPid = '';
      if (targetPid.length > 0) {
        let hitIdx = -1;
        for (let i = 0; i < data.posts.length; i++) {
          if (data.posts[i].pid === targetPid) {
            hitIdx = i;
            break;
          }
        }
        if (hitIdx >= 0) {
          const scrollIdx = hitIdx + 1;
          setTimeout(() => {
            if (!this.disappeared) {
              this.listScroller.scrollToIndex(scrollIdx, false);
            }
          }, 50);
        }
      } else if (!fromPull) {
        this.listScroller.scrollToIndex(0, false);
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
        this.errorMessage = error instanceof ApiError ? error.message : '书评加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.requestSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private async toggleLike(isDislike: boolean): Promise<void> {
    if (this.detail === null || this.liking) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再操作');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    const cur = this.detail;
    const wasUp = cur.review.likedUp;
    this.liking = true;
    try {
      const res = isDislike
        ? await LkongApi.getInstance().dislikeBookReview(this.rid, cur.review.likedDown)
        : await LkongApi.getInstance().likeBookReview(this.rid, cur.review.likedUp);
      if (this.disappeared) {
        return;
      }
      const nextLikes = isDislike
        ? (res.likes >= 0 ? res.likes : (wasUp && !res.up ? Math.max(0, cur.review.likes - 1) : cur.review.likes))
        : (res.likes >= 0 ? res.likes : cur.review.likes);
      this.detail = {
        review: {
          rid: cur.review.rid,
          bid: cur.review.bid,
          tid: cur.review.tid,
          pid: cur.review.pid,
          authorId: cur.review.authorId,
          authorName: cur.review.authorName,
          authorAvatarUrl: cur.review.authorAvatarUrl,
          score: cur.review.score,
          contentHtml: cur.review.contentHtml,
          dateline: cur.review.dateline,
          lastPostTime: cur.review.lastPostTime,
          replies: cur.review.replies,
          likes: nextLikes,
          likedUp: res.up,
          likedDown: res.down,
          gems: cur.review.gems,
          bookTitle: cur.review.bookTitle,
          bookAuthor: cur.review.bookAuthor,
          bookCoverUrl: cur.review.bookCoverUrl
        },
        book: cur.book,
        firstPid: cur.firstPid,
        isLocked: cur.isLocked,
        views: cur.views,
        resolvedPage: cur.resolvedPage,
        posts: cur.posts
      };
      this.selfDirtyBump = true;
      AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, true);
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '操作失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.liking = false;
      }
    }
  }

  private displayTitle(): string {
    if (this.detail !== null && this.detail.book.title.length > 0) {
      return `《${this.detail.book.title}》书评`;
    }
    return this.fallbackTitle.length > 0 ? `《${this.fallbackTitle}》书评` : `书评 #${this.rid}`;
  }

  private openBookDetail(): void {
    if (this.detail === null || this.detail.book.bid <= 0) {
      return;
    }
    const params: BookDetailRouteParams = {
      bid: this.detail.book.bid,
      title: this.detail.book.title
    };
    AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
  }

  private openUserProfile(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = { uid: uid, name: name };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  private openReply(quotePid: string, quoteFloor: string, quoteAuthor: string, summary: string): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再回复');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    if (this.detail !== null && this.detail.isLocked) {
      showToast(this.getUIContext(), '该书评已锁定，暂不能回复');
      return;
    }
    const targetTid = this.detail !== null && this.detail.review.tid > 0 ? this.detail.review.tid : this.rid;
    const params: ComposeRouteParams = {
      mode: 'reply',
      tid: targetTid,
      threadTitle: this.displayTitle(),
      quotePid: quotePid,
      quoteFloor: quoteFloor,
      quoteAuthorName: quoteAuthor,
      quoteSummary: summary
    };
    AppNavigator.getInstance().push(Routes.COMPOSE, params);
  }

  private openImageViewer(pid: string, clickedUrl: string): void {
    const posts = this.detail !== null ? this.detail.posts : [];
    const allImages = extractImagesFromPosts(posts);
    let idx = 0;
    for (let i = 0; i < allImages.length; i++) {
      if (allImages[i].pid === pid && allImages[i].url === clickedUrl) {
        idx = i;
        break;
      }
    }
    if (allImages.length === 0) {
      allImages.push({ url: clickedUrl, pid: pid, floor: '书评', authorName: '' });
    }
    this.previewImages = allImages;
    this.previewIndex = idx;
    this.showImageViewer = true;
  }

  private jumpToQuotePid(quotePid: string): void {
    if (quotePid.length === 0 || this.detail === null) {
      return;
    }
    for (let i = 0; i < this.detail.posts.length; i++) {
      if (this.detail.posts[i].pid === quotePid) {
        this.highlightPid = quotePid;
        this.listScroller.scrollToIndex(i + 1, true);
        return;
      }
    }
    this.highlightPid = quotePid;
    this.loadPage(this.page, false, quotePid);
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
            Text(this.displayTitle())
              .fontSize(16)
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
                this.loadPage(this.page, false);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })

          if (this.loading) {
            Column() {
              LoadingProgress().width(40).height(40).color(getTheme(this.isDark).accent)
              Text('正在加载书评...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.needLogin) {
            Column() {
              StateView({
                title: '需要登录',
                message: '查看书评详情需要先登录龙空账号。',
                actionText: '去登录',
                onAction: () => {
                  AppNavigator.getInstance().push(Routes.LOGIN);
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.errorMessage.length > 0 || this.detail === null) {
            Column() {
              StateView({
                title: '加载失败',
                message: this.errorMessage.length > 0 ? this.errorMessage : '未获取到书评内容。',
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
              List({ space: 10, scroller: this.listScroller }) {
                ListItem() {
                  Column({ space: 8 }) {
                    if (this.detail.book.bid > 0 && this.detail.book.title.length > 0) {
                      Row({ space: 8 }) {
                        Column({ space: 2 }) {
                          Text(`《${this.detail.book.title}》`)
                            .fontSize(15)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(getTheme(this.isDark).accent)
                          if (this.detail.book.author.length > 0) {
                            Text(`作者：${this.detail.book.author}`)
                              .fontSize(12)
                              .fontColor(getTheme(this.isDark).textSecondary)
                          }
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)

                        Text('书籍详情 ›')
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).accent)
                      }
                      .width('100%')
                      .padding(10)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .borderRadius(8)
                      .onClick(() => {
                        this.openBookDetail();
                      })
                    }

                    Row({ space: 8 }) {
                      if (formatReviewStarScore(this.detail.review.score).length > 0) {
                        Text(formatReviewStarScore(this.detail.review.score))
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).bannerText)
                          .backgroundColor(getTheme(this.isDark).bannerBg)
                          .borderRadius(4)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      }
                      if (this.detail.review.gems > 0) {
                        Text(`龙粮 ${this.detail.review.gems}`)
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Color.White)
                          .backgroundColor('#F5600E')
                          .borderRadius(4)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      }
                      Button(`赞 ${this.detail.review.likes}`)
                        .fontSize(12)
                        .height(30)
                        .backgroundColor(
                          this.detail.review.likedUp ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).accentBg
                        )
                        .fontColor(this.detail.review.likedUp ? Color.White : getTheme(this.isDark).accent)
                        .enabled(!this.liking)
                        .onClick(() => {
                          this.toggleLike(false);
                        })
                      Button(this.detail.review.likedDown ? '已踩' : '踩')
                        .fontSize(12)
                        .height(30)
                        .backgroundColor(
                          this.detail.review.likedDown ? getTheme(this.isDark).dangerBg : getTheme(this.isDark).surfaceMuted
                        )
                        .fontColor(
                          this.detail.review.likedDown ? getTheme(this.isDark).dangerText : getTheme(this.isDark).textSecondary
                        )
                        .enabled(!this.liking)
                        .onClick(() => {
                          this.toggleLike(true);
                        })
                      Blank()
                      Text(`回复 ${this.detail.review.replies} · 浏览 ${this.detail.views}`)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textMuted)
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                }

                ForEach(this.detail.posts, (post: PostItem, index: number) => {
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
                      blockReason: BlocklistPrefs.getInstance().getPostBlockReason(
                        post.authorId,
                        renderPostContent(post.contentHtml)
                      ),
                      isHighlighted: this.highlightPid.length > 0 && post.pid === this.highlightPid,
                      canReply: this.detail !== null && !this.detail.isLocked,
                      canEdit: false,
                      canRate: false,
                      canFavorite: false,
                      onImageClick: (url: string) => {
                        this.openImageViewer(post.pid, url);
                      },
                      onLinkClick: (url: string) => {
                        this.activeLinkUrl = url;
                      },
                      onAuthorClick: (uid: number, name: string) => {
                        this.openUserProfile(uid, name);
                      },
                      onQuoteJump: (quotePid: string) => {
                        this.jumpToQuotePid(quotePid);
                      },
                      onReplyClick: (pid: string, floor: string, author: string, summary: string) => {
                        this.openReply(pid, floor, author, summary);
                      }
                    })
                  }
                }, (post: PostItem, index: number) =>
                  `${this.isDark ? 'd' : 'l'}_brp_${this.page}_${post.pid.length > 0 ? post.pid : `i${index}`}_${post.longjing}_${this.highlightPid === post.pid ? '1' : '0'}_${this.blocklistSeq}`
                )
              }
              .width('100%')
              .height('100%')
              .padding({ left: 16, right: 16 })
              .scrollBar(BarState.Auto)
            }
            .layoutWeight(1)
            .onRefreshing(() => {
              this.loadPage(this.page, true);
            })

            Row({ space: 10 }) {
              if (this.page > 1 || this.hasMore) {
                Row() {
                  PaginationBar({
                    page: this.page,
                    hasMore: this.hasMore,
                    loading: this.loading,
                    onPrev: () => {
                      this.loadPage(this.page - 1, false);
                    },
                    onNext: () => {
                      this.loadPage(this.page + 1, false);
                    }
                  })
                }
                .layoutWeight(1)
              }
              Button(this.detail.isLocked ? '已锁定' : '回复书评')
                .fontSize(12)
                .height(34)
                .backgroundColor(
                  this.detail.isLocked ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                )
                .fontColor(this.detail.isLocked ? getTheme(this.isDark).disabledBtnText : Color.White)
                .enabled(!this.detail.isLocked)
                .onClick(() => {
                  this.openReply('', '', '', '');
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ left: 12, right: 12, top: 8, bottom: 10 })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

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
      const params = ctx.pathInfo.param as BookReviewDetailRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.rid = params.rid === undefined ? 0 : params.rid;
        this.fallbackTitle = params.title === undefined ? '' : params.title;
        const pid = params.pid === undefined ? '' : params.pid;
        this.pendingPid = pid;
        this.highlightPid = pid;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.consumeThreadRefreshIfMatched()) {
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadPage(this.page, false, this.pendingPid);
      } else if (this.bookDataDirty) {
        this.onBookDataDirtyChange();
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
      return false;
    })
  }
}
