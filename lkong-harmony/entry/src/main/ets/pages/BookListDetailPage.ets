import {
  ApiError,
  BookListBookItem,
  BookListSummary,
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
import { formatWordCount } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { formatBookAvgScore, getHostContext, showToast } from '../utils/UiUtils';

interface BookListSortPill {
  value: string;
  label: string;
}

const BOOK_LIST_DETAIL_SORTS: BookListSortPill[] = [
  { value: 'ADDED_DESC', label: '默认收录' },
  { value: 'RATING_DESC', label: '按评分排序' }
];

/**
 * 书单详情页：展示书单简介、作者、收藏状态与一键收藏/取消收藏，分页浏览收录书籍与单主点评。
 */
@Component
export struct BookListDetailPage {
  @State listId: string = '';
  @State fallbackTitle: string = '';
  @State bookList: BookListSummary | null = null;
  @State books: BookListBookItem[] = [];
  @State sort: string = 'ADDED_DESC';
  @State page: number = 1;
  @State hasMore: boolean = false;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State togglingFav: boolean = false;
  @State coverFailed: boolean = false;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_BOOK_DATA_DIRTY) @Watch('onBookDataDirtyChange') bookDataDirty: boolean = false;

  private listScroller: Scroller = new Scroller();
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private requestSeq: number = 0;
  private selfDirtyBump: boolean = false;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.loadDetail(1, false);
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
    this.loadDetail(this.page, true);
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadDetail(1, false);
  }

  private async loadDetail(targetPage: number, fromPull: boolean): Promise<void> {
    if (this.listId.length === 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的书单 ID。';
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
      const data = await LkongApi.getInstance().getBookListDetail(this.listId, safePage, this.sort, shouldContinue);
      if (!shouldContinue()) {
        return;
      }
      this.page = safePage;
      this.bookList = data.bookList;
      this.coverFailed = false;
      this.books = data.books;
      this.hasMore = data.hasMore;
      if (!fromPull) {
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
        this.errorMessage = error instanceof ApiError ? error.message : '书单详情加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.requestSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private async toggleFavorite(): Promise<void> {
    if (this.bookList === null || this.togglingFav) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再收藏书单');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    const cur = this.bookList;
    const nextFav = !cur.isFavorited;
    this.togglingFav = true;
    try {
      const ok = await LkongApi.getInstance().toggleFavoriteBookList(this.listId, nextFav);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.bookList = {
          listId: cur.listId,
          uid: cur.uid,
          title: cur.title,
          description: cur.description,
          category: cur.category,
          bookCount: cur.bookCount,
          viewCount: cur.viewCount,
          favoritedCount: Math.max(0, cur.favoritedCount + (nextFav ? 1 : -1)),
          createdAt: cur.createdAt,
          lastActiveAt: cur.lastActiveAt,
          authorName: cur.authorName,
          authorAvatarUrl: cur.authorAvatarUrl,
          coverUrl: cur.coverUrl,
          isFavorited: nextFav
        };
        this.selfDirtyBump = true;
        AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, true);
        showToast(this.getUIContext(), nextFav ? '已收藏书单' : '已取消收藏书单');
      } else {
        showToast(this.getUIContext(), '操作未生效，请重试');
      }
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
        this.togglingFav = false;
      }
    }
  }

  private displayTitle(): string {
    if (this.bookList !== null && this.bookList.title.length > 0) {
      return this.bookList.title;
    }
    return this.fallbackTitle.length > 0 ? this.fallbackTitle : '书单详情';
  }

  private openBookDetail(bid: number, title: string): void {
    if (bid <= 0) {
      return;
    }
    const params: BookDetailRouteParams = { bid: bid, title: title };
    AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
  }

  private openReviewDetail(rid: number, title: string): void {
    if (rid <= 0) {
      return;
    }
    const params: BookReviewDetailRouteParams = { rid: rid, title: title };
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
          Button('刷新')
            .fontSize(12)
            .height(32)
            .backgroundColor(getTheme(this.isDark).accentBg)
            .fontColor(getTheme(this.isDark).accent)
            .onClick(() => {
              this.loadDetail(this.page, false);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })

        if (this.loading) {
          Column() {
            LoadingProgress().width(40).height(40).color(getTheme(this.isDark).accent)
            Text('正在加载书单...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.needLogin) {
          Column() {
            StateView({
              title: '需要登录',
              message: '查看书单详情需要先登录龙空账号。',
              actionText: '去登录',
              onAction: () => {
                AppNavigator.getInstance().push(Routes.LOGIN);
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
                this.loadDetail(this.page, false);
              }
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Refresh({ refreshing: $$this.refreshing }) {
            List({ space: 10, scroller: this.listScroller }) {
              if (this.bookList !== null) {
                ListItem() {
                  Column({ space: 10 }) {
                    Row({ space: 12 }) {
                      if (this.bookList.coverUrl.length > 0 && !this.coverFailed) {
                        Image(this.bookList.coverUrl)
                          .width(56)
                          .height(74)
                          .borderRadius(6)
                          .objectFit(ImageFit.Cover)
                          .onError(() => {
                            this.coverFailed = true;
                          })
                      } else {
                        Column() {
                          Text(safeAvatarInitial(this.displayTitle()))
                            .fontSize(20)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(getTheme(this.isDark).accent)
                        }
                        .width(56)
                        .height(74)
                        .borderRadius(6)
                        .backgroundColor(getTheme(this.isDark).accentBg)
                        .justifyContent(FlexAlign.Center)
                      }

                      Column({ space: 6 }) {
                        Row({ space: 8 }) {
                          Text(this.displayTitle())
                            .fontSize(17)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(getTheme(this.isDark).textPrimary)
                            .layoutWeight(1)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Button(
                            this.togglingFav
                              ? '处理中'
                              : (this.bookList.isFavorited ? '已收藏' : '+ 收藏')
                          )
                            .fontSize(12)
                            .height(30)
                            .backgroundColor(
                              this.bookList.isFavorited ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).accentSolid
                            )
                            .fontColor(this.bookList.isFavorited ? getTheme(this.isDark).textPrimary : Color.White)
                            .enabled(!this.togglingFav)
                            .onClick(() => {
                              this.toggleFavorite();
                            })
                        }
                        .width('100%')

                        Row({ space: 10 }) {
                          if (this.bookList.authorName.length > 0) {
                            Text(`单主：${this.bookList.authorName}`)
                              .fontSize(12)
                              .fontColor(this.bookList.uid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
                              .onClick(() => {
                                if (this.bookList !== null) {
                                  this.openUserProfile(this.bookList.uid, this.bookList.authorName);
                                }
                              })
                          }
                          Text(`${this.bookList.bookCount} 本`)
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).textMuted)
                          Text(`收藏 ${this.bookList.favoritedCount}`)
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).textMuted)
                        }
                        .width('100%')
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)

                    if (this.bookList.description.length > 0) {
                      Text(this.bookList.description)
                        .fontSize(13)
                        .lineHeight(19)
                        .fontColor(getTheme(this.isDark).textSecondary)
                    }

                    Row({ space: 8 }) {
                      Text('排序：')
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textMuted)
                      ForEach(BOOK_LIST_DETAIL_SORTS, (pill: BookListSortPill) => {
                        Button(pill.label)
                          .fontSize(11)
                          .height(26)
                          .padding({ left: 10, right: 10 })
                          .backgroundColor(
                            this.sort === pill.value ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                          )
                          .fontColor(this.sort === pill.value ? Color.White : getTheme(this.isDark).textSecondary)
                          .onClick(() => {
                            if (this.sort !== pill.value) {
                              this.sort = pill.value;
                              this.loadDetail(1, false);
                            }
                          })
                      }, (pill: BookListSortPill) => `${this.isDark ? 'd' : 'l'}_bls_${pill.value}_${this.sort}`)
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                }
              }

              if (this.books.length === 0) {
                ListItem() {
                  StateView({
                    title: '书单暂无书籍',
                    message: this.page > 1 ? '当前页没有更多书籍。' : '单主还没有添加书籍。'
                  })
                }
              }

              ForEach(this.books, (entry: BookListBookItem) => {
                ListItem() {
                  Column({ space: 8 }) {
                    Row({ space: 10 }) {
                      Column() {
                        Text(safeAvatarInitial(entry.book.title))
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(getTheme(this.isDark).accent)
                      }
                      .width(44)
                      .height(58)
                      .borderRadius(6)
                      .backgroundColor(getTheme(this.isDark).accentBg)
                      .justifyContent(FlexAlign.Center)

                      Column({ space: 4 }) {
                        Row({ space: 6 }) {
                          Text(entry.book.title)
                            .fontSize(15)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(getTheme(this.isDark).textPrimary)
                            .layoutWeight(1)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          if (entry.book.score > 0) {
                            Text(formatBookAvgScore(entry.book.score))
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
                          if (entry.book.author.length > 0) {
                            Text(entry.book.author)
                              .fontSize(12)
                              .fontColor(getTheme(this.isDark).textSecondary)
                          }
                          Text(entry.book.finished ? '完本' : '连载')
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).textMuted)
                          if (entry.book.wordCount > 0) {
                            Text(formatWordCount(entry.book.wordCount))
                              .fontSize(11)
                              .fontColor(getTheme(this.isDark).textMuted)
                          }
                        }

                        if (entry.myRate > 0) {
                          Text(`单主评分：${entry.myRate} ★`)
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).bannerText)
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)

                    if (entry.recentReviewContent.length > 0) {
                      Column({ space: 4 }) {
                        Text(renderPostSummary(entry.recentReviewContent, 140))
                          .width('100%')
                          .fontSize(12)
                          .lineHeight(18)
                          .fontColor(getTheme(this.isDark).textSecondary)
                          .maxLines(3)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (entry.recentReviewRid > 0) {
                          Text('查看完整书评 ›')
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).accent)
                        }
                      }
                      .width('100%')
                      .padding(10)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .borderRadius(8)
                      .alignItems(HorizontalAlign.Start)
                      .onClick(() => {
                        if (entry.recentReviewRid > 0) {
                          this.openReviewDetail(entry.recentReviewRid, entry.book.title);
                        }
                      })
                    }
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    this.openBookDetail(entry.bid, entry.book.title);
                  })
                }
              }, (entry: BookListBookItem) => `${this.isDark ? 'd' : 'l'}_blb_${this.sort}_${this.page}_${entry.bid}`)
            }
            .width('100%')
            .height('100%')
            .padding({ left: 16, right: 16 })
            .scrollBar(BarState.Auto)
          }
          .layoutWeight(1)
          .onRefreshing(() => {
            this.loadDetail(this.page, true);
          })

          if (this.books.length > 0 || this.page > 1) {
            PaginationBar({
              page: this.page,
              hasMore: this.hasMore,
              loading: this.loading,
              onPrev: () => {
                this.loadDetail(this.page - 1, false);
              },
              onNext: () => {
                this.loadDetail(this.page + 1, false);
              }
            })
          }
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(getTheme(this.isDark).pageBg)
    }
    .hideTitleBar(true)
    .onReady((ctx: NavDestinationContext) => {
      if (this.readyHandled) {
        return;
      }
      this.readyHandled = true;
      const params = ctx.pathInfo.param as BookListDetailRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.listId = params.listId === undefined ? '' : params.listId;
        this.fallbackTitle = params.title === undefined ? '' : params.title;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadDetail(this.page, false);
      } else if (this.bookDataDirty) {
        this.onBookDataDirtyChange();
      }
    })
  }
}
