import { LengthMetrics } from '@kit.ArkUI';
import {
  ApiError,
  BookDetailData,
  BookReviewItem,
  ErrorKind
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { LinkActionDialog } from '../components/LinkActionDialog';
import { PaginationBar } from '../components/PaginationBar';
import { StateView } from '../components/StateView';
import { KEY_BOOK_DATA_DIRTY, KEY_SESSION_EPOCH } from '../utils/AppConfig';
import {
  AppNavigator,
  BookDetailRouteParams,
  BookReviewDetailRouteParams,
  Routes,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { renderPostSummary } from '../utils/ContentUtils';
import { buildPostContentJson } from '../utils/PostComposerUtils';
import { formatTime, formatWordCount } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { formatBookAvgScore, formatReviewStarScore, getHostContext, showToast } from '../utils/UiUtils';

const STAR_OPTIONS: number[] = [1, 2, 3, 4, 5];
const RATE_STAR_INDICES: number[] = [4, 3, 2, 1, 0];

/**
 * 书籍详情页：展示书籍封面、评分与简介，支持 1-5 星原生评分、发表新书评、赞/踩书评及查看书评楼层。
 */
@Component
export struct BookDetailPage {
  @State bid: number = 0;
  @State fallbackTitle: string = '';
  @State detail: BookDetailData | null = null;
  @State coverFailed: boolean = false;
  @State introExpanded: boolean = false;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State ratingSubmitting: boolean = false;

  @State reviewAction: string = 'new'; // 'new' | 'hot'
  @State reviews: BookReviewItem[] = [];
  @State reviewsPage: number = 1;
  @State reviewsHasMore: boolean = false;
  @State reviewsLoading: boolean = false;
  @State reviewsError: string = '';
  @State likingRid: number = 0;

  @State showWriteModal: boolean = false;
  @State reviewDraft: string = '';
  @State submittingReview: boolean = false;
  @State activeLinkUrl: string = '';

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_BOOK_DATA_DIRTY) @Watch('onBookDataDirtyChange') bookDataDirty: boolean = false;

  private listScroller: Scroller = new Scroller();
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private detailSeq: number = 0;
  private reviewSeq: number = 0;
  private selfDirtyBump: boolean = false;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.loadAll(false);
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
    this.loadAll(true);
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadAll(false);
  }

  private async loadAll(fromPull: boolean): Promise<void> {
    if (this.bid <= 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的书籍 ID。';
      return;
    }
    const seq = this.detailSeq + 1;
    this.detailSeq = seq;
    if (!fromPull) {
      this.loading = true;
    }
    this.errorMessage = '';
    this.needLogin = false;
    const shouldContinue = (): boolean => !this.disappeared && this.detailSeq === seq;
    try {
      const data = await LkongApi.getInstance().getBookDetail(this.bid, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      this.detail = data;
      this.coverFailed = false;
      this.loadReviews(1);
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
        this.errorMessage = error instanceof ApiError ? error.message : '书籍详情加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.detailSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private async loadReviews(targetPage: number): Promise<void> {
    if (this.bid <= 0) {
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.reviewSeq + 1;
    this.reviewSeq = seq;
    this.reviewsLoading = true;
    this.reviewsError = '';
    const shouldContinue = (): boolean => !this.disappeared && this.reviewSeq === seq;
    try {
      const res = await LkongApi.getInstance().getBookReviews(this.bid, safePage, this.reviewAction, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      this.reviewsPage = safePage;
      this.reviews = res.items;
      this.reviewsHasMore = res.hasMore;
    } catch (error) {
      if (!shouldContinue()) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      this.reviewsError = error instanceof ApiError ? error.message : '书评列表加载失败。';
    } finally {
      if (!this.disappeared && this.reviewSeq === seq) {
        this.reviewsLoading = false;
      }
    }
  }

  private async submitStarRate(star: number): Promise<void> {
    if (this.detail === null || this.ratingSubmitting || star < 1 || star > 5) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再评分');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    this.ratingSubmitting = true;
    try {
      const ok = await LkongApi.getInstance().rateBook(this.bid, star);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.detail = {
          book: this.detail.book,
          myRate: star,
          banned: this.detail.banned,
          link: this.detail.link,
          ratePercents: this.detail.ratePercents
        };
        this.selfDirtyBump = true;
        AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, true);
        showToast(this.getUIContext(), `已评分 ${star} 星`);
        this.loadAll(true);
      } else {
        showToast(this.getUIContext(), '评分未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '评分失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.ratingSubmitting = false;
      }
    }
  }

  private async toggleReviewLike(item: BookReviewItem, isDislike: boolean): Promise<void> {
    if (item.rid <= 0 || this.likingRid !== 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再评价书评');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    this.likingRid = item.rid;
    try {
      const res = isDislike
        ? await LkongApi.getInstance().dislikeBookReview(item.rid, item.likedDown)
        : await LkongApi.getInstance().likeBookReview(item.rid, item.likedUp);
      if (this.disappeared) {
        return;
      }
      const next: BookReviewItem[] = [];
      for (const r of this.reviews) {
        if (r.rid === item.rid) {
          const wasUp = r.likedUp;
          const nextLikes = isDislike
            ? (res.likes >= 0 ? res.likes : (wasUp && !res.up ? Math.max(0, r.likes - 1) : r.likes))
            : (res.likes >= 0 ? res.likes : r.likes);
          next.push({
            rid: r.rid,
            bid: r.bid,
            tid: r.tid,
            pid: r.pid,
            authorId: r.authorId,
            authorName: r.authorName,
            authorAvatarUrl: r.authorAvatarUrl,
            score: r.score,
            contentHtml: r.contentHtml,
            dateline: r.dateline,
            lastPostTime: r.lastPostTime,
            replies: r.replies,
            likes: nextLikes,
            likedUp: res.up,
            likedDown: res.down,
            gems: r.gems,
            bookTitle: r.bookTitle,
            bookAuthor: r.bookAuthor,
            bookCoverUrl: r.bookCoverUrl
          });
        } else {
          next.push(r);
        }
      }
      this.reviews = next;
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
        this.likingRid = 0;
      }
    }
  }

  private async submitNewReview(): Promise<void> {
    if (this.submittingReview) {
      return;
    }
    const text = this.reviewDraft.trim();
    if (text.length === 0) {
      showToast(this.getUIContext(), '请输入书评内容');
      return;
    }
    this.submittingReview = true;
    try {
      const contentJson = buildPostContentJson(text, []);
      const rid = await LkongApi.getInstance().createBookReview(this.bid, contentJson);
      if (this.disappeared) {
        return;
      }
      this.reviewDraft = '';
      this.showWriteModal = false;
      this.selfDirtyBump = true;
      AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, true);
      showToast(this.getUIContext(), '书评发表成功');
      this.loadReviews(1);
      if (rid > 0) {
        this.openBookReviewDetail(rid);
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.showWriteModal = false;
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '书评发表失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.submittingReview = false;
      }
    }
  }

  private displayTitle(): string {
    if (this.detail !== null && this.detail.book.title.length > 0) {
      return this.detail.book.title;
    }
    return this.fallbackTitle.length > 0 ? this.fallbackTitle : `书籍 #${this.bid}`;
  }

  private openBookReviewDetail(rid: number): void {
    const params: BookReviewDetailRouteParams = {
      rid: rid,
      title: this.displayTitle()
    };
    AppNavigator.getInstance().push(Routes.BOOK_REVIEW_DETAIL, params);
  }

  private openUserProfile(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = { uid: uid, name: name };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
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
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('写书评')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentSolid)
              .fontColor(Color.White)
              .onClick(() => {
                if (!CookieStore.getInstance().hasCookie()) {
                  showToast(this.getUIContext(), '请先登录后再发表书评');
                  AppNavigator.getInstance().push(Routes.LOGIN);
                  return;
                }
                this.showWriteModal = true;
              })
            Button('刷新')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                this.loadAll(false);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })

          if (this.loading) {
            Column() {
              LoadingProgress().width(40).height(40).color(getTheme(this.isDark).accent)
              Text('正在加载书籍详情...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.needLogin) {
            Column() {
              StateView({
                title: '需要登录',
                message: '查看书籍详情与书评需要先登录龙空账号。',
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
                message: this.errorMessage.length > 0 ? this.errorMessage : '未获取到书籍信息。',
                actionText: '重试',
                onAction: () => {
                  this.loadAll(false);
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            Refresh({ refreshing: $$this.refreshing }) {
              List({ space: 10, scroller: this.listScroller }) {
                ListItem() {
                  Column({ space: 10 }) {
                    Row({ space: 12 }) {
                      if (this.detail.book.coverUrl.length > 0 && !this.coverFailed) {
                        Image(this.detail.book.coverUrl)
                          .width(72)
                          .height(96)
                          .borderRadius(8)
                          .objectFit(ImageFit.Cover)
                          .onError(() => {
                            this.coverFailed = true;
                          })
                      } else {
                        Column() {
                          Text(safeAvatarInitial(this.displayTitle()))
                            .fontSize(26)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(getTheme(this.isDark).accent)
                        }
                        .width(72)
                        .height(96)
                        .borderRadius(8)
                        .backgroundColor(getTheme(this.isDark).accentBg)
                        .justifyContent(FlexAlign.Center)
                      }

                      Column({ space: 5 }) {
                        Text(this.displayTitle())
                          .fontSize(17)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(getTheme(this.isDark).textPrimary)
                        if (this.detail.book.author.length > 0) {
                          Text(`作者：${this.detail.book.author}`)
                            .fontSize(13)
                            .fontColor(getTheme(this.isDark).textSecondary)
                        }
                        Row({ space: 8 }) {
                          Text(formatBookAvgScore(this.detail.book.score))
                            .fontSize(13)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(getTheme(this.isDark).accent)
                          if (this.detail.book.rateCount > 0) {
                            Text(`${this.detail.book.rateCount} 人评分`)
                              .fontSize(12)
                              .fontColor(getTheme(this.isDark).textMuted)
                          }
                        }
                        Row({ space: 8 }) {
                          Text(this.detail.book.finished ? '已完本' : '连载中')
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).textSecondary)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(4)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          if (this.detail.book.wordCount > 0) {
                            Text(formatWordCount(this.detail.book.wordCount))
                              .fontSize(11)
                              .fontColor(getTheme(this.isDark).textMuted)
                          }
                          if (this.detail.link.length > 0) {
                            Text('原站链接 ›')
                              .fontSize(11)
                              .fontColor(getTheme(this.isDark).accent)
                              .onClick(() => {
                                if (this.detail !== null) {
                                  this.activeLinkUrl = this.detail.link;
                                }
                              })
                          }
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)

                    if (this.detail.book.tags.length > 0) {
                      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                        ForEach(this.detail.book.tags.slice(0, 8), (tag: string) => {
                          Text(tag)
                            .fontSize(10)
                            .fontColor(getTheme(this.isDark).accent)
                            .backgroundColor(getTheme(this.isDark).accentBg)
                            .borderRadius(4)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        }, (tag: string) => `bt_${tag}`)
                      }
                      .width('100%')
                    }

                    if (this.detail.book.intro.length > 0) {
                      Column({ space: 4 }) {
                        Text(this.detail.book.intro)
                          .width('100%')
                          .fontSize(13)
                          .lineHeight(20)
                          .fontColor(getTheme(this.isDark).textSecondary)
                          .maxLines(this.introExpanded ? 40 : 3)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (this.detail.book.intro.length > 80) {
                          Text(this.introExpanded ? '收起简介' : '展开简介')
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).accent)
                            .onClick(() => {
                              this.introExpanded = !this.introExpanded;
                            })
                        }
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                    }

                    if (this.detail.banned) {
                      Row() {
                        Text('该书籍当前处于锁定或封禁状态，部分互动操作可能受限')
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).dangerText)
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .borderRadius(8)
                    }

                    Divider().color(getTheme(this.isDark).divider).strokeWidth(1)

                    Row({ space: 6 }) {
                      Text('我的评分：')
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textSecondary)
                      ForEach(STAR_OPTIONS, (star: number) => {
                        Button(`${star}★`)
                          .fontSize(11)
                          .height(28)
                          .padding({ left: 8, right: 8 })
                          .backgroundColor(
                            this.detail !== null && this.detail.myRate >= star
                              ? getTheme(this.isDark).accentSolid
                              : getTheme(this.isDark).surfaceMuted
                          )
                          .fontColor(
                            this.detail !== null && this.detail.myRate >= star
                              ? Color.White
                              : getTheme(this.isDark).textSecondary
                          )
                          .enabled(!this.ratingSubmitting)
                          .onClick(() => {
                            this.submitStarRate(star);
                          })
                      }, (star: number) =>
                        `${this.isDark ? 'd' : 'l'}_st_${star}_${this.detail !== null ? this.detail.myRate : 0}`
                      )
                    }
                    .width('100%')

                    if (this.detail.ratePercents.length >= 5) {
                      Column({ space: 5 }) {
                        ForEach(RATE_STAR_INDICES, (starIdx: number) => {
                          Row({ space: 8 }) {
                            Text(`${starIdx + 1}星`)
                              .fontSize(11)
                              .fontColor(getTheme(this.isDark).textSecondary)
                              .width(26)
                            Row() {
                              Row()
                                .height(6)
                                .width(
                                  `${Math.max(0, Math.min(100, this.detail !== null && starIdx < this.detail.ratePercents.length ? this.detail.ratePercents[starIdx] : 0))}%`
                                )
                                .backgroundColor(getTheme(this.isDark).accentSolid)
                                .borderRadius(3)
                            }
                            .layoutWeight(1)
                            .height(6)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(3)
                            Text(
                              `${this.detail !== null && starIdx < this.detail.ratePercents.length ? this.detail.ratePercents[starIdx] : 0}%`
                            )
                              .fontSize(11)
                              .fontColor(getTheme(this.isDark).textMuted)
                              .width(34)
                              .textAlign(TextAlign.End)
                          }
                          .width('100%')
                        }, (starIdx: number) =>
                          `${this.isDark ? 'd' : 'l'}_rp_${starIdx}_${this.detail !== null && starIdx < this.detail.ratePercents.length ? this.detail.ratePercents[starIdx] : 0}`
                        )
                      }
                      .width('100%')
                      .padding({ top: 4 })
                    }
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                }

                ListItem() {
                  Row({ space: 8 }) {
                    Text('全部书评')
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Blank()
                    Button('最新')
                      .fontSize(11)
                      .height(26)
                      .backgroundColor(
                        this.reviewAction === 'new' ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(this.reviewAction === 'new' ? Color.White : getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        if (this.reviewAction !== 'new') {
                          this.reviewAction = 'new';
                          this.loadReviews(1);
                        }
                      })
                    Button('热门')
                      .fontSize(11)
                      .height(26)
                      .backgroundColor(
                        this.reviewAction === 'hot' ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(this.reviewAction === 'hot' ? Color.White : getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        if (this.reviewAction !== 'hot') {
                          this.reviewAction = 'hot';
                          this.loadReviews(1);
                        }
                      })
                  }
                  .width('100%')
                  .padding({ top: 4 })
                }

                if (this.reviewsLoading) {
                  ListItem() {
                    Row({ space: 8 }) {
                      LoadingProgress().width(24).height(24).color(getTheme(this.isDark).accent)
                      Text('正在加载书评...').fontSize(12).fontColor(getTheme(this.isDark).textSecondary)
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                    .padding({ top: 18, bottom: 18 })
                  }
                } else if (this.reviewsError.length > 0) {
                  ListItem() {
                    StateView({
                      title: '书评加载失败',
                      message: this.reviewsError,
                      actionText: '重试',
                      onAction: () => {
                        this.loadReviews(this.reviewsPage);
                      }
                    })
                  }
                } else if (this.reviews.length === 0) {
                  ListItem() {
                    StateView({
                      title: '暂无书评',
                      message: '点击右上角「写书评」发表第一条书评吧。'
                    })
                  }
                } else {
                  ForEach(this.reviews, (item: BookReviewItem) => {
                    ListItem() {
                      Column({ space: 8 }) {
                        Row({ space: 8 }) {
                          Text(item.authorName.length > 0 ? item.authorName : '匿名用户')
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(item.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textPrimary)
                            .onClick(() => {
                              this.openUserProfile(item.authorId, item.authorName);
                            })
                          if (formatReviewStarScore(item.score).length > 0) {
                            Text(formatReviewStarScore(item.score))
                              .fontSize(10)
                              .fontColor(getTheme(this.isDark).bannerText)
                              .backgroundColor(getTheme(this.isDark).bannerBg)
                              .borderRadius(4)
                              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          }
                          if (item.gems > 0) {
                            Text(`龙粮 ${item.gems}`)
                              .fontSize(10)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(Color.White)
                              .backgroundColor('#F5600E')
                              .borderRadius(4)
                              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          }
                          Blank()
                          Text(formatTime(item.dateline))
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).textMuted)
                        }
                        .width('100%')

                        Text(renderPostSummary(item.contentHtml, 180))
                          .width('100%')
                          .fontSize(13)
                          .lineHeight(20)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .maxLines(5)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })

                        Row({ space: 8 }) {
                          Button(`赞 ${item.likes}`)
                            .fontSize(11)
                            .height(26)
                            .backgroundColor(
                              item.likedUp ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                            )
                            .fontColor(item.likedUp ? Color.White : getTheme(this.isDark).textSecondary)
                            .enabled(this.likingRid === 0)
                            .onClick(() => {
                              this.toggleReviewLike(item, false);
                            })
                          Button(item.likedDown ? '已踩' : '踩')
                            .fontSize(11)
                            .height(26)
                            .backgroundColor(
                              item.likedDown ? getTheme(this.isDark).dangerBg : getTheme(this.isDark).surfaceMuted
                            )
                            .fontColor(
                              item.likedDown ? getTheme(this.isDark).dangerText : getTheme(this.isDark).textSecondary
                            )
                            .enabled(this.likingRid === 0)
                            .onClick(() => {
                              this.toggleReviewLike(item, true);
                            })
                          Blank()
                          Text(`回复 ${item.replies} ›`)
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).accent)
                        }
                        .width('100%')
                      }
                      .width('100%')
                      .padding(14)
                      .backgroundColor(getTheme(this.isDark).cardBg)
                      .borderRadius(12)
                      .alignItems(HorizontalAlign.Start)
                      .onClick(() => {
                        this.openBookReviewDetail(item.rid);
                      })
                    }
                  }, (item: BookReviewItem) =>
                    `${this.isDark ? 'd' : 'l'}_bdr_${this.reviewsPage}_${item.rid}_${item.likes}_${item.likedUp ? '1' : '0'}_${item.likedDown ? '1' : '0'}_${item.gems}`
                  )
                }
              }
              .width('100%')
              .height('100%')
              .padding({ left: 16, right: 16 })
              .scrollBar(BarState.Auto)
            }
            .layoutWeight(1)
            .onRefreshing(() => {
              this.loadAll(true);
            })

            if (this.reviews.length > 0 || this.reviewsPage > 1) {
              PaginationBar({
                page: this.reviewsPage,
                hasMore: this.reviewsHasMore,
                loading: this.reviewsLoading,
                onPrev: () => {
                  this.listScroller.scrollToIndex(1, false);
                  this.loadReviews(this.reviewsPage - 1);
                },
                onNext: () => {
                  this.listScroller.scrollToIndex(1, false);
                  this.loadReviews(this.reviewsPage + 1);
                }
              })
            }
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.showWriteModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text(`为《${this.displayTitle()}》写书评`)
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)

                  TextArea({
                    placeholder: '分享你的阅读体验、亮点与槽点…',
                    text: this.reviewDraft
                  })
                    .width('100%')
                    .height(140)
                    .fontSize(14)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .placeholderColor(getTheme(this.isDark).textMuted)
                    .backgroundColor(getTheme(this.isDark).inputBg)
                    .onChange((val: string) => {
                      this.reviewDraft = val;
                    })

                  Row({ space: 10 }) {
                    Button('取消')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .enabled(!this.submittingReview)
                      .onClick(() => {
                        if (!this.submittingReview) {
                          this.showWriteModal = false;
                        }
                      })
                    Button(this.submittingReview ? '发表中...' : '发表书评')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.submittingReview ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                      )
                      .fontColor(this.submittingReview ? getTheme(this.isDark).disabledBtnText : Color.White)
                      .enabled(!this.submittingReview)
                      .onClick(() => {
                        this.submitNewReview();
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
            if (!this.submittingReview) {
              this.showWriteModal = false;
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
      const params = ctx.pathInfo.param as BookDetailRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.bid = params.bid === undefined ? 0 : params.bid;
        this.fallbackTitle = params.title === undefined ? '' : params.title;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadAll(false);
      } else if (this.bookDataDirty) {
        this.onBookDataDirtyChange();
      }
    })
    .onBackPressed(() => {
      if (this.activeLinkUrl.length > 0) {
        this.activeLinkUrl = '';
        return true;
      }
      if (this.showWriteModal) {
        if (!this.submittingReview) {
          this.showWriteModal = false;
        }
        return true;
      }
      return false;
    })
  }
}
