import {
  ApiError,
  BookListSummary,
  BookReviewItem,
  BookSummary,
  ErrorKind
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { PaginationBar } from '../components/PaginationBar';
import { StateView } from '../components/StateView';
import { KEY_BOOK_DATA_DIRTY, KEY_SESSION_EPOCH } from '../utils/AppConfig';
import {
  AppNavigator,
  BookDetailRouteParams,
  BookListDetailRouteParams,
  BookReviewDetailRouteParams,
  Routes,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { renderPostSummary } from '../utils/ContentUtils';
import { formatTime, formatWordCount } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { formatBookAvgScore, formatReviewStarScore, getHostContext, showToast } from '../utils/UiUtils';

interface FilterPill {
  value: string;
  label: string;
}

const BOOK_LIST_SORTS: FilterPill[] = [
  { value: 'DEFAULT', label: '综合' },
  { value: 'FAVORITE_DESC', label: '最多收藏' },
  { value: 'CREATED_DESC', label: '最新书单' }
];

const CATALOG_SORTS: FilterPill[] = [
  { value: 'HOT', label: '热门' },
  { value: 'NEWEST', label: '最新' }
];

const CATALOG_STATUSES: FilterPill[] = [
  { value: 'ALL', label: '全部状态' },
  { value: 'SERIAL', label: '连载' },
  { value: 'FINISHED', label: '完本' }
];

const CATALOG_WORDS: FilterPill[] = [
  { value: 'ALL', label: '字数不限' },
  { value: 'LT_300K', label: '30万内' },
  { value: 'RANGE_300K_500K', label: '30-50万' },
  { value: 'RANGE_500K_1000K', label: '50-100万' },
  { value: 'RANGE_1000K_2000K', label: '100-200万' },
  { value: 'GTE_2000K', label: '200万字以上' }
];

@Component
struct BookCoverThumb {
  @Prop @Watch('onUrlChange') coverUrl: string = '';
  @Prop title: string = '';
  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State failed: boolean = false;

  onUrlChange(): void {
    this.failed = false;
  }

  build() {
    if (this.coverUrl.length > 0 && !this.failed) {
      Image(this.coverUrl)
        .width(52)
        .height(70)
        .borderRadius(6)
        .objectFit(ImageFit.Cover)
        .onError(() => {
          this.failed = true;
        })
    } else {
      Column() {
        Text(safeAvatarInitial(this.title))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(getTheme(this.isDark).accent)
      }
      .width(52)
      .height(70)
      .borderRadius(6)
      .backgroundColor(getTheme(this.isDark).accentBg)
      .justifyContent(FlexAlign.Center)
    }
  }
}

/**
 * 龙空书评、书单与书库中心：3 Tab 左右滑动（书评广场 / 书单广场 / 龙空书库）。
 */
@Component
export struct BookHubPage {
  @State activeTab: number = 0;

  // Tab 0: 书评广场
  @State reviewMode: string = 'recommend'; // 'recommend' | 'latest'
  @State reviews: BookReviewItem[] = [];
  @State reviewsLoaded: boolean = false;
  @State reviewsLoading: boolean = false;
  @State reviewsRefreshing: boolean = false;
  @State reviewsLoadingMore: boolean = false;
  @State reviewsHasMore: boolean = false;
  @State reviewsError: string = '';
  @State reviewsNeedLogin: boolean = false;

  // Tab 1: 书单广场
  @State listMode: string = 'square'; // 'square' | 'mine'
  @State listSort: string = 'DEFAULT';
  @State bookLists: BookListSummary[] = [];
  @State listsPage: number = 1;
  @State listsHasMore: boolean = false;
  @State listsLoaded: boolean = false;
  @State listsLoading: boolean = false;
  @State listsRefreshing: boolean = false;
  @State listsError: string = '';
  @State listsNeedLogin: boolean = false;

  // Tab 2: 龙空书库
  @State categories: string[] = [];
  @State selectedCategory: string = '';
  @State selectedStatus: string = 'ALL';
  @State selectedWordRange: string = 'ALL';
  @State selectedCatalogSort: string = 'HOT';
  @State catalogBooks: BookSummary[] = [];
  @State catalogCursor: string = '';
  @State catalogHasMore: boolean = false;
  @State catalogLoaded: boolean = false;
  @State catalogLoading: boolean = false;
  @State catalogRefreshing: boolean = false;
  @State catalogLoadingMore: boolean = false;
  @State catalogError: string = '';
  @State catalogNeedLogin: boolean = false;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_BOOK_DATA_DIRTY) @Watch('onBookDataDirtyChange') bookDataDirty: boolean = false;

  private tabsController: TabsController = new TabsController();
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private reviewSeq: number = 0;
  private listSeq: number = 0;
  private catalogSeq: number = 0;

  aboutToAppear(): void {
    this.bootstrap();
  }

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.reviewsLoaded = false;
    this.listsLoaded = false;
    this.catalogLoaded = false;
    this.refreshCurrentTab();
  }

  onBookDataDirtyChange(): void {
    if (!this.bootstrapped || this.disappeared || !this.bookDataDirty) {
      return;
    }
    AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, false);
    this.reviewsLoaded = false;
    this.listsLoaded = false;
    this.catalogLoaded = false;
    this.refreshCurrentTab();
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadReviews(false, false);
  }

  private async loadReviews(loadMore: boolean, fromPull: boolean): Promise<void> {
    if (loadMore) {
      if (this.reviewsLoading || this.reviewsLoadingMore || !this.reviewsHasMore || this.reviews.length === 0) {
        return;
      }
      this.reviewsLoadingMore = true;
    } else {
      if (!fromPull) {
        this.reviewsLoading = true;
      }
      this.reviewsError = '';
      this.reviewsNeedLogin = false;
    }

    const seq = this.reviewSeq + 1;
    this.reviewSeq = seq;
    const cursorRid = loadMore && this.reviews.length > 0 ? this.reviews[this.reviews.length - 1].rid : 0;
    const shouldContinue = (): boolean => !this.disappeared && this.reviewSeq === seq;
    try {
      const res = this.reviewMode === 'recommend'
        ? await LkongApi.getInstance().getRecommendBookReviews(cursorRid, shouldContinue)
        : await LkongApi.getInstance().getLatestBookReviews(cursorRid, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      let addedCount = 0;
      if (loadMore) {
        const seen = new Set<number>();
        const merged: BookReviewItem[] = [];
        for (const item of this.reviews) {
          merged.push(item);
          seen.add(item.rid);
        }
        for (const item of res.items) {
          if (!seen.has(item.rid)) {
            seen.add(item.rid);
            merged.push(item);
            addedCount++;
          }
        }
        this.reviews = merged;
      } else {
        this.reviews = res.items;
        this.reviewsLoaded = true;
      }
      const nextTailRid = res.items.length > 0 ? res.items[res.items.length - 1].rid : 0;
      const cursorAdvanced = !loadMore || (addedCount > 0 && nextTailRid > 0 && nextTailRid !== cursorRid);
      this.reviewsHasMore = res.hasMore && res.items.length > 0 && cursorAdvanced;
    } catch (error) {
      if (!shouldContinue()) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.reviewsNeedLogin = true;
        this.reviewsError = error.message;
      } else if (loadMore) {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '加载更多书评失败');
      } else {
        this.reviewsError = error instanceof ApiError ? error.message : '书评加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.reviewSeq === seq) {
        this.reviewsLoading = false;
        this.reviewsRefreshing = false;
        this.reviewsLoadingMore = false;
      }
    }
  }

  private async loadBookLists(targetPage: number, fromPull: boolean): Promise<void> {
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.listSeq + 1;
    this.listSeq = seq;
    if (!fromPull) {
      this.listsLoading = true;
    }
    this.listsError = '';
    this.listsNeedLogin = false;

    const shouldContinue = (): boolean => !this.disappeared && this.listSeq === seq;
    try {
      const res = this.listMode === 'mine'
        ? await LkongApi.getInstance().getMyFavoriteBookLists(safePage, shouldContinue)
        : await LkongApi.getInstance().getBookLists(safePage, this.listSort, '', shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      this.listsPage = safePage;
      this.bookLists = res.items;
      this.listsHasMore = res.hasMore;
      this.listsLoaded = true;
    } catch (error) {
      if (!shouldContinue()) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.listsNeedLogin = true;
        this.listsError = error.message;
      } else {
        this.listsError = error instanceof ApiError ? error.message : '书单加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.listSeq === seq) {
        this.listsLoading = false;
        this.listsRefreshing = false;
      }
    }
  }

  private async loadCatalog(loadMore: boolean, fromPull: boolean): Promise<void> {
    if (loadMore) {
      if (this.catalogLoading || this.catalogLoadingMore || !this.catalogHasMore || this.catalogCursor.length === 0) {
        return;
      }
      this.catalogLoadingMore = true;
    } else {
      if (!fromPull) {
        this.catalogLoading = true;
      }
      this.catalogError = '';
      this.catalogNeedLogin = false;
    }

    const seq = this.catalogSeq + 1;
    this.catalogSeq = seq;
    const prevCursor = loadMore ? this.catalogCursor : '';
    const shouldContinue = (): boolean => !this.disappeared && this.catalogSeq === seq;
    try {
      const res = await LkongApi.getInstance().getBookCatalog(
        this.selectedCategory,
        this.selectedStatus,
        this.selectedWordRange,
        this.selectedCatalogSort,
        prevCursor,
        shouldContinue
      );
      if (!shouldContinue()) {
        return;
      }
      if (res.categories.length > 0 && this.categories.length === 0) {
        this.categories = res.categories;
      }
      if (loadMore) {
        const seen = new Set<number>();
        const merged: BookSummary[] = [];
        for (const b of this.catalogBooks) {
          merged.push(b);
          seen.add(b.bid);
        }
        for (const b of res.list) {
          if (!seen.has(b.bid)) {
            seen.add(b.bid);
            merged.push(b);
          }
        }
        this.catalogBooks = merged;
      } else {
        this.catalogBooks = res.list;
        this.catalogLoaded = true;
      }
      const cursorChanged = !loadMore || res.nextCursor !== prevCursor;
      this.catalogCursor = res.nextCursor;
      this.catalogHasMore = res.hasMore && res.nextCursor.length > 0 && cursorChanged;
    } catch (error) {
      if (!shouldContinue()) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.catalogNeedLogin = true;
        this.catalogError = error.message;
      } else if (loadMore) {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '加载更多书籍失败');
      } else {
        this.catalogError = error instanceof ApiError ? error.message : '书库加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.catalogSeq === seq) {
        this.catalogLoading = false;
        this.catalogRefreshing = false;
        this.catalogLoadingMore = false;
      }
    }
  }

  private applyTabChange(index: number): void {
    if (index < 0 || index > 2) {
      return;
    }
    this.activeTab = index;
    if (index === 0 && !this.reviewsLoaded && !this.reviewsLoading) {
      this.loadReviews(false, false);
    } else if (index === 1 && !this.listsLoaded && !this.listsLoading) {
      this.loadBookLists(1, false);
    } else if (index === 2 && !this.catalogLoaded && !this.catalogLoading) {
      this.loadCatalog(false, false);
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
    if (this.activeTab === 0) {
      this.loadReviews(false, false);
    } else if (this.activeTab === 1) {
      this.loadBookLists(this.listsPage, false);
    } else {
      this.loadCatalog(false, false);
    }
  }

  private openBookDetail(bid: number, title: string): void {
    if (bid <= 0) {
      return;
    }
    const params: BookDetailRouteParams = { bid: bid, title: title };
    AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
  }

  private openBookReviewDetail(rid: number, title: string): void {
    if (rid <= 0) {
      return;
    }
    const params: BookReviewDetailRouteParams = { rid: rid, title: title };
    AppNavigator.getInstance().push(Routes.BOOK_REVIEW_DETAIL, params);
  }

  private openBookListDetail(listId: string, title: string): void {
    if (listId.length === 0) {
      return;
    }
    const params: BookListDetailRouteParams = { listId: listId, title: title };
    AppNavigator.getInstance().push(Routes.BOOK_LIST_DETAIL, params);
  }

  private openUserProfile(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = { uid: uid, name: name };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  @Builder
  private renderTopTabBtn(index: number, label: string) {
    Button(label)
      .fontSize(13)
      .height(32)
      .layoutWeight(1)
      .backgroundColor(
        this.activeTab === index ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
      )
      .fontColor(this.activeTab === index ? Color.White : getTheme(this.isDark).textPrimary)
      .onClick(() => {
        this.switchTab(index);
      })
  }

  @Builder
  private renderReviewsTab() {
    Column() {
      Row({ space: 8 }) {
        Button('精选推荐')
          .fontSize(12)
          .height(28)
          .backgroundColor(
            this.reviewMode === 'recommend' ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
          )
          .fontColor(
            this.reviewMode === 'recommend' ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
          )
          .onClick(() => {
            if (this.reviewMode !== 'recommend') {
              this.reviewMode = 'recommend';
              this.loadReviews(false, false);
            }
          })
        Button('最新书评')
          .fontSize(12)
          .height(28)
          .backgroundColor(
            this.reviewMode === 'latest' ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
          )
          .fontColor(
            this.reviewMode === 'latest' ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
          )
          .onClick(() => {
            if (this.reviewMode !== 'latest') {
              this.reviewMode = 'latest';
              this.loadReviews(false, false);
            }
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

      if (this.reviewsLoading) {
        Column() {
          LoadingProgress().width(38).height(38).color(getTheme(this.isDark).accent)
          Text('正在加载书评...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.reviewsNeedLogin) {
        Column() {
          StateView({
            title: '需要登录',
            message: '查看龙空书评广场需要先登录账号。',
            actionText: '去登录',
            onAction: () => {
              AppNavigator.getInstance().push(Routes.LOGIN);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.reviewsError.length > 0) {
        Column() {
          StateView({
            title: '加载失败',
            message: this.reviewsError,
            actionText: '重试',
            onAction: () => {
              this.loadReviews(false, false);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.reviews.length === 0) {
        Column() {
          StateView({
            title: '暂无书评',
            message: '当前没有可显示的书评。'
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.reviewsRefreshing }) {
          List({ space: 10 }) {
            ForEach(this.reviews, (item: BookReviewItem) => {
              ListItem() {
                Column({ space: 8 }) {
                  if (item.bookTitle.length > 0) {
                    Row({ space: 6 }) {
                      Text(`《${item.bookTitle}》`)
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(getTheme(this.isDark).accent)
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (item.bookAuthor.length > 0) {
                        Text(item.bookAuthor)
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                          .maxLines(1)
                      }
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
                    }
                    .width('100%')
                    .onClick(() => {
                      if (item.bid > 0) {
                        this.openBookDetail(item.bid, item.bookTitle);
                      }
                    })
                  }

                  Text(renderPostSummary(item.contentHtml, 150))
                    .width('100%')
                    .fontSize(13)
                    .lineHeight(20)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .maxLines(4)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  Row({ space: 8 }) {
                    Text(item.authorName.length > 0 ? item.authorName : '匿名用户')
                      .fontSize(12)
                      .fontColor(
                        item.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                      )
                      .onClick(() => {
                        this.openUserProfile(item.authorId, item.authorName);
                      })
                    Text(`赞 ${item.likes}`)
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).textMuted)
                    Text(`评 ${item.replies}`)
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).textMuted)
                    Blank()
                    Text(formatTime(item.dateline))
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).textMuted)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .alignItems(HorizontalAlign.Start)
                .onClick(() => {
                  this.openBookReviewDetail(item.rid, item.bookTitle);
                })
              }
            }, (item: BookReviewItem) => `${this.isDark ? 'd' : 'l'}_br_${this.reviewMode}_${item.rid}`)

            ListItem() {
              Column() {
                if (this.reviewsHasMore) {
                  Button(this.reviewsLoadingMore ? '加载中...' : '加载更多书评')
                    .fontSize(13)
                    .height(36)
                    .width('100%')
                    .backgroundColor(getTheme(this.isDark).cardBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .enabled(!this.reviewsLoadingMore)
                    .onClick(() => {
                      this.loadReviews(true, false);
                    })
                } else {
                  Text('已经到底了')
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).textMuted)
                    .padding({ top: 8, bottom: 8 })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
            }
          }
          .width('100%')
          .height('100%')
          .padding({ left: 16, right: 16, bottom: 12 })
          .scrollBar(BarState.Auto)
          .onReachEnd(() => {
            this.loadReviews(true, false);
          })
        }
        .layoutWeight(1)
        .onRefreshing(() => {
          this.loadReviews(false, true);
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private renderBookListsTab() {
    Column() {
      Scroll() {
        Row({ space: 6 }) {
          ForEach(BOOK_LIST_SORTS, (opt: FilterPill) => {
            Button(opt.label)
              .fontSize(12)
              .height(28)
              .backgroundColor(
                this.listMode === 'square' && this.listSort === opt.value
                  ? getTheme(this.isDark).accentBg
                  : getTheme(this.isDark).surfaceMuted
              )
              .fontColor(
                this.listMode === 'square' && this.listSort === opt.value
                  ? getTheme(this.isDark).accent
                  : getTheme(this.isDark).textSecondary
              )
              .onClick(() => {
                this.listMode = 'square';
                this.listSort = opt.value;
                this.loadBookLists(1, false);
              })
          }, (opt: FilterPill) => `${this.isDark ? 'd' : 'l'}_bls_${this.listMode}_${this.listSort}_${opt.value}`)

          Button('我收藏的书单')
            .fontSize(12)
            .height(28)
            .backgroundColor(
              this.listMode === 'mine' ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
            )
            .fontColor(
              this.listMode === 'mine' ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
            )
            .onClick(() => {
              if (!CookieStore.getInstance().hasCookie()) {
                showToast(this.getUIContext(), '请先登录后查看收藏书单');
                AppNavigator.getInstance().push(Routes.LOGIN);
                return;
              }
              this.listMode = 'mine';
              this.loadBookLists(1, false);
            })
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ bottom: 8 })

      if (this.listsLoading) {
        Column() {
          LoadingProgress().width(38).height(38).color(getTheme(this.isDark).accent)
          Text('正在加载书单...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.listsNeedLogin) {
        Column() {
          StateView({
            title: '需要登录',
            message: '浏览书单广场需要先登录龙空账号。',
            actionText: '去登录',
            onAction: () => {
              AppNavigator.getInstance().push(Routes.LOGIN);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.listsError.length > 0) {
        Column() {
          StateView({
            title: '加载失败',
            message: this.listsError,
            actionText: '重试',
            onAction: () => {
              this.loadBookLists(this.listsPage, false);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.listsRefreshing }) {
          if (this.bookLists.length === 0) {
            Column() {
              StateView({
                title: this.listMode === 'mine' ? '暂无收藏书单' : '暂无书单',
                message: this.listsPage > 1 ? '当前页没有更多书单，可返回上一页。' : '去书单广场逛逛并收藏喜欢的书单吧。'
              })
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 10 }) {
              ForEach(this.bookLists, (bl: BookListSummary) => {
                ListItem() {
                  Row({ space: 12 }) {
                    BookCoverThumb({
                      coverUrl: bl.coverUrl.length > 0 ? bl.coverUrl : bl.authorAvatarUrl,
                      title: bl.title
                    })
                    Column({ space: 6 }) {
                      Row({ space: 6 }) {
                        Text(bl.title)
                          .fontSize(15)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .layoutWeight(1)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (bl.category.length > 0) {
                          Text(bl.category)
                            .fontSize(10)
                            .fontColor(getTheme(this.isDark).accent)
                            .backgroundColor(getTheme(this.isDark).accentBg)
                            .borderRadius(4)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        }
                      }
                      .width('100%')

                      if (bl.description.length > 0) {
                        Text(bl.description)
                          .width('100%')
                          .fontSize(13)
                          .lineHeight(19)
                          .fontColor(getTheme(this.isDark).textSecondary)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }

                      Row({ space: 8 }) {
                        if (bl.authorName.length > 0) {
                          Text(bl.authorName)
                            .fontSize(12)
                            .fontColor(bl.uid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
                            .onClick(() => {
                              this.openUserProfile(bl.uid, bl.authorName);
                            })
                        }
                        Text(`${bl.bookCount} 本`)
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                        Text(`收藏 ${bl.favoritedCount}`)
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                        Blank()
                        if (bl.lastActiveAt.length > 0) {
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
                    this.openBookListDetail(bl.listId, bl.title);
                  })
                }
              }, (bl: BookListSummary) => `${this.isDark ? 'd' : 'l'}_bl_${this.listsPage}_${bl.listId}_${bl.coverUrl}_${bl.favoritedCount}`)
            }
            .width('100%')
            .height('100%')
            .padding({ left: 16, right: 16 })
            .scrollBar(BarState.Auto)
          }
        }
        .layoutWeight(1)
        .onRefreshing(() => {
          this.loadBookLists(1, true);
        })

        if (this.bookLists.length > 0 || this.listsPage > 1) {
          PaginationBar({
            page: this.listsPage,
            hasMore: this.listsHasMore,
            loading: this.listsLoading,
            onPrev: () => {
              this.loadBookLists(this.listsPage - 1, false);
            },
            onNext: () => {
              this.loadBookLists(this.listsPage + 1, false);
            }
          })
        }
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private renderCatalogTab() {
    Column() {
      Column({ space: 6 }) {
        if (this.categories.length > 0) {
          Scroll() {
            Row({ space: 6 }) {
              Button('全部分类')
                .fontSize(11)
                .height(26)
                .backgroundColor(
                  this.selectedCategory.length === 0 ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                )
                .fontColor(this.selectedCategory.length === 0 ? Color.White : getTheme(this.isDark).textSecondary)
                .onClick(() => {
                  if (this.selectedCategory.length > 0) {
                    this.selectedCategory = '';
                    this.loadCatalog(false, false);
                  }
                })
              ForEach(this.categories, (cat: string) => {
                Button(cat)
                  .fontSize(11)
                  .height(26)
                  .backgroundColor(
                    this.selectedCategory === cat ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                  )
                  .fontColor(this.selectedCategory === cat ? Color.White : getTheme(this.isDark).textSecondary)
                  .onClick(() => {
                    if (this.selectedCategory !== cat) {
                      this.selectedCategory = cat;
                      this.loadCatalog(false, false);
                    }
                  })
              }, (cat: string) => `cat_${cat}_${this.selectedCategory}`)
            }
            .padding({ left: 16, right: 16 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }

        Scroll() {
          Row({ space: 6 }) {
            ForEach(CATALOG_SORTS, (opt: FilterPill) => {
              Button(opt.label)
                .fontSize(11)
                .height(26)
                .backgroundColor(
                  this.selectedCatalogSort === opt.value ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
                )
                .fontColor(
                  this.selectedCatalogSort === opt.value ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                )
                .onClick(() => {
                  if (this.selectedCatalogSort !== opt.value) {
                    this.selectedCatalogSort = opt.value;
                    this.loadCatalog(false, false);
                  }
                })
            }, (opt: FilterPill) => `cs_${opt.value}_${this.selectedCatalogSort}`)

            ForEach(CATALOG_STATUSES, (opt: FilterPill) => {
              Button(opt.label)
                .fontSize(11)
                .height(26)
                .backgroundColor(
                  this.selectedStatus === opt.value ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
                )
                .fontColor(
                  this.selectedStatus === opt.value ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                )
                .onClick(() => {
                  if (this.selectedStatus !== opt.value) {
                    this.selectedStatus = opt.value;
                    this.loadCatalog(false, false);
                  }
                })
            }, (opt: FilterPill) => `cst_${opt.value}_${this.selectedStatus}`)

            ForEach(CATALOG_WORDS, (opt: FilterPill) => {
              Button(opt.label)
                .fontSize(11)
                .height(26)
                .backgroundColor(
                  this.selectedWordRange === opt.value ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
                )
                .fontColor(
                  this.selectedWordRange === opt.value ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                )
                .onClick(() => {
                  if (this.selectedWordRange !== opt.value) {
                    this.selectedWordRange = opt.value;
                    this.loadCatalog(false, false);
                  }
                })
            }, (opt: FilterPill) => `cw_${opt.value}_${this.selectedWordRange}`)
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }
      .width('100%')
      .padding({ bottom: 8 })

      if (this.catalogLoading) {
        Column() {
          LoadingProgress().width(38).height(38).color(getTheme(this.isDark).accent)
          Text('正在加载书库...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.catalogNeedLogin) {
        Column() {
          StateView({
            title: '需要登录',
            message: '浏览龙空书库需要先登录账号。',
            actionText: '去登录',
            onAction: () => {
              AppNavigator.getInstance().push(Routes.LOGIN);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.catalogError.length > 0) {
        Column() {
          StateView({
            title: '加载失败',
            message: this.catalogError,
            actionText: '重试',
            onAction: () => {
              this.loadCatalog(false, false);
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.catalogBooks.length === 0) {
        Column() {
          StateView({
            title: '未找到书籍',
            message: '当前筛选条件下暂无匹配书籍，可调整筛选重试。'
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.catalogRefreshing }) {
          List({ space: 10 }) {
            ForEach(this.catalogBooks, (book: BookSummary) => {
              ListItem() {
                Row({ space: 12 }) {
                  BookCoverThumb({ coverUrl: book.coverUrl, title: book.title })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(book.title)
                        .fontSize(15)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (book.score > 0) {
                        Text(formatBookAvgScore(book.score))
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(getTheme(this.isDark).accent)
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .borderRadius(4)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      }
                    }
                    .width('100%')

                    Row({ space: 8 }) {
                      if (book.author.length > 0) {
                        Text(book.author)
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).textSecondary)
                      }
                      Text(book.finished ? '完本' : '连载')
                        .fontSize(11)
                        .fontColor(getTheme(this.isDark).textMuted)
                      if (book.wordCount > 0) {
                        Text(formatWordCount(book.wordCount))
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                      }
                      if (book.rateCount > 0) {
                        Text(`${book.rateCount}人评`)
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                      }
                    }

                    if (book.intro.length > 0) {
                      Text(book.intro)
                        .fontSize(12)
                        .lineHeight(17)
                        .fontColor(getTheme(this.isDark).textMuted)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(12)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .alignItems(VerticalAlign.Top)
                .onClick(() => {
                  this.openBookDetail(book.bid, book.title);
                })
              }
            }, (book: BookSummary) => `${this.isDark ? 'd' : 'l'}_cb_${book.bid}`)

            ListItem() {
              Column() {
                if (this.catalogHasMore) {
                  Button(this.catalogLoadingMore ? '加载中...' : '加载更多书籍')
                    .fontSize(13)
                    .height(36)
                    .width('100%')
                    .backgroundColor(getTheme(this.isDark).cardBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .enabled(!this.catalogLoadingMore)
                    .onClick(() => {
                      this.loadCatalog(true, false);
                    })
                } else {
                  Text('已经到底了')
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).textMuted)
                    .padding({ top: 8, bottom: 8 })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
            }
          }
          .width('100%')
          .height('100%')
          .padding({ left: 16, right: 16, bottom: 12 })
          .scrollBar(BarState.Auto)
          .onReachEnd(() => {
            this.loadCatalog(true, false);
          })
        }
        .layoutWeight(1)
        .onRefreshing(() => {
          this.loadCatalog(false, true);
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    NavDestination() {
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
          Text('书评与书单')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(getTheme(this.isDark).textPrimary)
            .layoutWeight(1)
          Button('搜书')
            .fontSize(12)
            .height(32)
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .fontColor(getTheme(this.isDark).textPrimary)
            .onClick(() => {
              AppNavigator.getInstance().push(Routes.SEARCH);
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
        .padding({ left: 16, right: 16, top: 12, bottom: 10 })

        Row({ space: 8 }) {
          this.renderTopTabBtn(0, '书评广场')
          this.renderTopTabBtn(1, '书单广场')
          this.renderTopTabBtn(2, '龙空书库')
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })

        Tabs({ barPosition: BarPosition.Start, index: this.activeTab, controller: this.tabsController }) {
          TabContent() {
            this.renderReviewsTab()
          }

          TabContent() {
            this.renderBookListsTab()
          }

          TabContent() {
            this.renderCatalogTab()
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
    }
    .hideTitleBar(true)
    .onShown(() => {
      if (!this.bootstrapped || !CookieStore.getInstance().hasCookie()) {
        return;
      }
      if (this.bookDataDirty) {
        this.onBookDataDirtyChange();
        return;
      }
      if (
        (this.activeTab === 0 && this.reviewsNeedLogin) ||
        (this.activeTab === 1 && this.listsNeedLogin) ||
        (this.activeTab === 2 && this.catalogNeedLogin)
      ) {
        this.refreshCurrentTab();
      }
    })
  }
}
