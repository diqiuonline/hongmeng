import { ApiError, ErrorKind, FavoriteEntry, FavoriteGroup } from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { StateView } from '../components/StateView';
import { KEY_FAVORITES_DIRTY, KEY_SESSION_EPOCH } from '../utils/AppConfig';
import {
  AppNavigator,
  BookDetailRouteParams,
  FavoriteDetailRouteParams,
  ForumRouteParams,
  Routes,
  ThreadRouteParams,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { renderPostSummary } from '../utils/ContentUtils';
import { formatTime } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

const ITEMS_PER_PAGE: number = 20;

/**
 * 云端收藏夹分组明细页：分页浏览收藏条目，支持直达帖子/书籍/作者、本人分组内编辑与二次确认取消收藏。
 */
@Component
export struct FavoriteDetailPage {
  @State groupId: number = 0;
  @State fallbackTitle: string = '';
  @State isMineParam: boolean = false;
  @State myUid: number = 0;
  @State group: FavoriteGroup | null = null;
  @State items: FavoriteEntry[] = [];
  @State page: number = 1;
  @State totalPages: number = 1;
  @State hasMore: boolean = false;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State removingPid: string = '';
  @State removeTarget: FavoriteEntry | null = null;

  @State showEditModal: boolean = false;
  @State formTitle: string = '';
  @State formDesc: string = '';
  @State formPublic: boolean = true;
  @State savingGroup: boolean = false;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_FAVORITES_DIRTY) @Watch('onFavoritesDirtyChange') favoritesDirty: boolean = false;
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
    this.myUid = 0;
    this.loadDetail(1, false);
  }

  onFavoritesDirtyChange(): void {
    if (!this.bootstrapped || this.disappeared || !this.favoritesDirty) {
      return;
    }
    if (this.selfDirtyBump) {
      this.selfDirtyBump = false;
      return;
    }
    AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, false);
    this.loadDetail(this.page, false);
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    if (CookieStore.getInstance().hasCookie()) {
      const cached = LkongApi.getInstance().getCachedCurrentUser();
      if (cached !== null && cached.uid > 0) {
        this.myUid = cached.uid;
      } else {
        try {
          const me = await LkongApi.getInstance().ensureCurrentUser();
          if (!this.disappeared) {
            this.myUid = me.uid;
          }
        } catch (error) {
          // 忽略。
        }
      }
    }
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadDetail(this.page, false);
  }

  private recomputePagination(count: number, pageNum: number, itemCount: number): void {
    if (count > 0) {
      const pages = Math.max(1, Math.ceil(count / ITEMS_PER_PAGE));
      this.totalPages = Math.max(pages, pageNum);
      this.hasMore = pageNum < pages && itemCount > 0;
    } else {
      this.totalPages = Math.max(1, pageNum);
      this.hasMore = itemCount >= ITEMS_PER_PAGE;
    }
  }

  private async loadDetail(targetPage: number, fromPull: boolean): Promise<void> {
    if (this.groupId <= 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的收藏夹分组 ID。';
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
    try {
      const data = await LkongApi.getInstance().getFavoriteGroupDetail(
        this.groupId,
        safePage,
        () => !this.disappeared && this.requestSeq === seq
      );
      if (this.disappeared || this.requestSeq !== seq) {
        return;
      }
      this.page = safePage;
      this.group = data.group;
      this.items = data.items;
      this.recomputePagination(data.group.count, safePage, data.items.length);
      if (!fromPull) {
        try {
          this.listScroller.scrollToIndex(0, false);
        } catch (e) {
          // 忽略。
        }
      }
    } catch (error) {
      if (this.disappeared || this.requestSeq !== seq) {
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
        this.errorMessage = '加载收藏夹内容失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.requestSeq === seq) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private displayTitle(): string {
    if (this.group !== null && this.group.title.length > 0) {
      return this.group.title;
    }
    if (this.fallbackTitle.length > 0) {
      return this.fallbackTitle;
    }
    return '收藏夹';
  }

  private isOwnGroup(): boolean {
    if (this.isMineParam) {
      return true;
    }
    if (this.myUid > 0 && this.group !== null && this.group.uid === this.myUid) {
      return true;
    }
    const me = LkongApi.getInstance().getCachedCurrentUser();
    if (me !== null && me.uid > 0 && this.group !== null && this.group.uid === me.uid) {
      return true;
    }
    return false;
  }

  private openEditGroupModal(): void {
    if (this.group === null || this.group.id <= 0) {
      return;
    }
    this.formTitle = this.group.title;
    this.formDesc = this.group.description;
    this.formPublic = this.group.isPublic;
    this.showEditModal = true;
  }

  private async submitEditGroup(): Promise<void> {
    if (this.savingGroup || this.group === null) {
      return;
    }
    const title = this.formTitle.trim();
    if (title.length === 0) {
      showToast(this.getUIContext(), '请输入收藏夹名称');
      return;
    }
    this.savingGroup = true;
    try {
      const ok = await LkongApi.getInstance().editFavoriteGroup(
        this.groupId,
        title,
        this.formDesc.trim(),
        this.formPublic
      );
      if (this.disappeared) {
        return;
      }
      if (!ok) {
        showToast(this.getUIContext(), '修改未生效，请重试');
        return;
      }
      this.group = {
        id: this.group.id,
        title: title,
        count: this.group.count,
        uid: this.group.uid,
        isPublic: this.formPublic,
        description: this.formDesc.trim(),
        dateline: this.group.dateline
      };
      this.showEditModal = false;
      this.selfDirtyBump = true;
      AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, true);
      showToast(this.getUIContext(), '收藏夹已更新');
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.showEditModal = false;
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '保存失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.savingGroup = false;
      }
    }
  }

  private async confirmRemoveFavorite(): Promise<void> {
    if (this.removeTarget === null || this.removingPid.length > 0) {
      return;
    }
    const item = this.removeTarget;
    if (item.pid.length === 0) {
      this.removeTarget = null;
      return;
    }
    this.removingPid = item.pid;
    try {
      const ok = await LkongApi.getInstance().favoritePost(this.groupId, item.tid, item.pid, true);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const hadMoreBefore = this.hasMore;
        const remaining: FavoriteEntry[] = [];
        for (const entry of this.items) {
          if (entry.pid !== item.pid) {
            remaining.push(entry);
          }
        }
        this.items = remaining;
        this.removeTarget = null;
        let nextCount = 0;
        if (this.group !== null) {
          nextCount = Math.max(0, this.group.count - 1);
          this.group = {
            id: this.group.id,
            title: this.group.title,
            count: nextCount,
            uid: this.group.uid,
            isPublic: this.group.isPublic,
            description: this.group.description,
            dateline: this.group.dateline
          };
        }
        this.selfDirtyBump = true;
        AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, true);
        showToast(this.getUIContext(), '已取消收藏');
        if (remaining.length === 0 && this.page > 1) {
          this.loadDetail(this.page - 1, false);
        } else if (hadMoreBefore) {
          this.loadDetail(this.page, false);
        } else {
          this.recomputePagination(nextCount, this.page, remaining.length);
        }
      } else {
        showToast(this.getUIContext(), '取消收藏未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.removeTarget = null;
        showToast(this.getUIContext(), error.message);
        this.goLogin();
      } else {
        const message = error instanceof ApiError ? error.message : '取消收藏失败，请稍后重试。';
        showToast(this.getUIContext(), message);
      }
    } finally {
      if (!this.disappeared) {
        this.removingPid = '';
      }
    }
  }

  private goLogin(): void {
    AppNavigator.getInstance().push(Routes.LOGIN);
  }

  private openEntry(item: FavoriteEntry): void {
    if (item.tid > 0) {
      const params: ThreadRouteParams = {
        tid: item.tid,
        title: item.title,
        pid: item.pid
      };
      AppNavigator.getInstance().push(Routes.THREAD, params);
      return;
    }
    if (item.bookBid > 0) {
      const params: BookDetailRouteParams = {
        bid: item.bookBid,
        title: item.bookTitle.length > 0 ? item.bookTitle : item.title
      };
      AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
      return;
    }
    showToast(this.getUIContext(), '该条收藏对应的原帖已失效');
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

  private openForum(fid: number, name: string): void {
    if (fid <= 0) {
      return;
    }
    const params: ForumRouteParams = {
      fid: fid,
      name: name
    };
    AppNavigator.getInstance().push(Routes.FORUM, params);
  }

  private previousPage(): void {
    if (this.page > 1 && !this.loading) {
      this.loadDetail(this.page - 1, false);
    }
  }

  private nextPage(): void {
    if (this.hasMore && !this.loading) {
      this.loadDetail(this.page + 1, false);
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
            Text(this.displayTitle())
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.isOwnGroup() && this.group !== null && this.group.id > 0) {
              Button('编辑')
                .fontSize(12)
                .height(32)
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .fontColor(getTheme(this.isDark).textPrimary)
                .onClick(() => {
                  this.openEditGroupModal();
                })
            }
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
              LoadingProgress()
                .width(40)
                .height(40)
                .color(getTheme(this.isDark).accent)
              Text('正在加载收藏内容...')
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
                message: '查看云端收藏夹详情需要登录，请先登录账号。',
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
                  this.loadDetail(this.page, false);
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            Refresh({ refreshing: $$this.refreshing }) {
              List({ space: 10, scroller: this.listScroller }) {
                if (this.group !== null && this.group.id > 0) {
                  ListItem() {
                    Column({ space: 6 }) {
                      Row({ space: 8 }) {
                        Text(this.displayTitle())
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .layoutWeight(1)
                        Text(this.group.isPublic ? '公开' : '私密')
                          .fontSize(11)
                          .fontColor(
                            this.group.isPublic ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                          )
                          .backgroundColor(
                            this.group.isPublic ? getTheme(this.isDark).accentBg : getTheme(this.isDark).surfaceMuted
                          )
                          .borderRadius(4)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      }
                      .width('100%')

                      if (this.group.description.length > 0) {
                        Text(this.group.description)
                          .fontSize(13)
                          .fontColor(getTheme(this.isDark).textSecondary)
                      }

                      Text(`共 ${this.group.count} 条收藏`)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textMuted)
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(getTheme(this.isDark).cardBg)
                    .borderRadius(12)
                    .alignItems(HorizontalAlign.Start)
                  }
                }

                if (this.items.length === 0) {
                  ListItem() {
                    StateView({
                      title: '暂无收藏内容',
                      message: '这个云端收藏夹当前页没有内容。'
                    })
                  }
                }

                ForEach(this.items, (item: FavoriteEntry) => {
                  ListItem() {
                    Column({ space: 6 }) {
                      Text(item.title.length > 0 ? item.title : '（原帖标题已不可用）')
                        .width('100%')
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })

                      if (item.contentHtml.length > 0) {
                        Text(renderPostSummary(item.contentHtml, 120))
                          .width('100%')
                          .fontSize(13)
                          .lineHeight(19)
                          .fontColor(getTheme(this.isDark).textSecondary)
                          .maxLines(3)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }

                      Row({ space: 8 }) {
                        Text(item.authorName.length > 0 ? item.authorName : '匿名用户')
                          .fontSize(12)
                          .fontColor(
                            item.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                          )
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 110 })
                          .onClick(() => {
                            this.openUserProfile(item.authorId, item.authorName);
                          })

                        if (item.forumName.length > 0) {
                          Text(item.forumName)
                            .fontSize(11)
                            .fontColor(
                              item.fid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
                            )
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(4)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .onClick(() => {
                              if (item.fid > 0) {
                                this.openForum(item.fid, item.forumName);
                              }
                            })
                        }

                        Text(formatTime(item.dateline))
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).textMuted)

                        Blank()

                        if (this.isOwnGroup() && item.pid.length > 0) {
                          Button(this.removingPid === item.pid ? '移出中' : '取消收藏')
                            .fontSize(11)
                            .height(26)
                            .backgroundColor(getTheme(this.isDark).dangerBg)
                            .fontColor(getTheme(this.isDark).dangerText)
                            .enabled(this.removingPid.length === 0)
                            .onClick(() => {
                              this.removeTarget = item;
                            })
                        }
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(getTheme(this.isDark).cardBg)
                    .borderRadius(12)
                    .alignItems(HorizontalAlign.Start)
                    .onClick(() => {
                      this.openEntry(item);
                    })
                  }
                }, (item: FavoriteEntry) =>
                  `${this.isDark ? 'd' : 'l'}_${this.page}_${item.pid}_${item.tid}_${this.removingPid === item.pid ? '1' : '0'}`
                )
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

            Row({ space: 12 }) {
              Button('上一页')
                .fontSize(13)
                .height(34)
                .backgroundColor(
                  this.page > 1 ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).disabledBtnBg
                )
                .fontColor(this.page > 1 ? Color.White : getTheme(this.isDark).disabledBtnText)
                .enabled(this.page > 1)
                .onClick(() => {
                  this.previousPage();
                })
              Text(`第 ${this.page} / ${this.totalPages} 页`)
                .fontSize(13)
                .fontColor(getTheme(this.isDark).textSecondary)
              Button('下一页')
                .fontSize(13)
                .height(34)
                .backgroundColor(
                  this.hasMore ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).disabledBtnBg
                )
                .fontColor(this.hasMore ? Color.White : getTheme(this.isDark).disabledBtnText)
                .enabled(this.hasMore)
                .onClick(() => {
                  this.nextPage();
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding(12)
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.removeTarget !== null) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('取消收藏')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Text(`确认将「${this.removeTarget.title.length > 0 ? this.removeTarget.title : '该条记录'}」移出当前收藏夹吗？`)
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
                      .enabled(this.removingPid.length === 0)
                      .onClick(() => {
                        if (this.removingPid.length === 0) {
                          this.removeTarget = null;
                        }
                      })
                    Button(this.removingPid.length > 0 ? '移出中...' : '确认移出')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .enabled(this.removingPid.length === 0)
                      .onClick(() => {
                        this.confirmRemoveFavorite();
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
            .width('84%')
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
            if (this.removingPid.length === 0) {
              this.removeTarget = null;
            }
          })
        }

        if (this.showEditModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('编辑收藏夹')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)

                  TextInput({
                    placeholder: '收藏夹名称（必填）',
                    text: this.formTitle
                  })
                    .height(40)
                    .fontSize(14)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .placeholderColor(getTheme(this.isDark).textMuted)
                    .backgroundColor(getTheme(this.isDark).inputBg)
                    .onChange((val: string) => {
                      this.formTitle = val;
                    })

                  TextInput({
                    placeholder: '简介（选填）',
                    text: this.formDesc
                  })
                    .height(40)
                    .fontSize(14)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .placeholderColor(getTheme(this.isDark).textMuted)
                    .backgroundColor(getTheme(this.isDark).inputBg)
                    .onChange((val: string) => {
                      this.formDesc = val;
                    })

                  Row({ space: 8 }) {
                    Text('可见性：')
                      .fontSize(13)
                      .fontColor(getTheme(this.isDark).textSecondary)
                    Button('公开')
                      .fontSize(12)
                      .height(30)
                      .backgroundColor(
                        this.formPublic ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(this.formPublic ? Color.White : getTheme(this.isDark).textPrimary)
                      .onClick(() => {
                        this.formPublic = true;
                      })
                    Button('私密')
                      .fontSize(12)
                      .height(30)
                      .backgroundColor(
                        !this.formPublic ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(!this.formPublic ? Color.White : getTheme(this.isDark).textPrimary)
                      .onClick(() => {
                        this.formPublic = false;
                      })
                  }
                  .width('100%')

                  Row({ space: 10 }) {
                    Button('取消')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .enabled(!this.savingGroup)
                      .onClick(() => {
                        if (!this.savingGroup) {
                          this.showEditModal = false;
                        }
                      })
                    Button(this.savingGroup ? '保存中...' : '保存')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.savingGroup ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                      )
                      .fontColor(this.savingGroup ? getTheme(this.isDark).disabledBtnText : Color.White)
                      .enabled(!this.savingGroup)
                      .onClick(() => {
                        this.submitEditGroup();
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
            if (!this.savingGroup) {
              this.showEditModal = false;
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
      const params = ctx.pathInfo.param as FavoriteDetailRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.groupId = params.groupId === undefined ? 0 : params.groupId;
        this.fallbackTitle = params.title === undefined ? '' : params.title;
        this.isMineParam = params.isMine === undefined ? false : params.isMine;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.myUid <= 0 && CookieStore.getInstance().hasCookie()) {
        const cached = LkongApi.getInstance().getCachedCurrentUser();
        if (cached !== null && cached.uid > 0) {
          this.myUid = cached.uid;
        }
      }
      const dirty = AppStorage.get<boolean>(KEY_FAVORITES_DIRTY) === true;
      if (dirty) {
        AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, false);
        this.loadDetail(this.page, false);
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadDetail(this.page, false);
      }
    })
    .onBackPressed(() => {
      if (this.removeTarget !== null) {
        if (this.removingPid.length === 0) {
          this.removeTarget = null;
        }
        return true;
      }
      if (this.showEditModal) {
        if (!this.savingGroup) {
          this.showEditModal = false;
        }
        return true;
      }
      return false;
    })
  }
}
