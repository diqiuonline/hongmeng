import {
  ApiError,
  ErrorKind,
  RelationForumItem,
  RelationUserItem
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { PaginationBar } from '../components/PaginationBar';
import { StateView } from '../components/StateView';
import { KEY_SESSION_EPOCH, KEY_USER_FOLLOW_SEQ } from '../utils/AppConfig';
import {
  AppNavigator,
  ForumRouteParams,
  Routes,
  UserProfileRouteParams,
  UserRelationRouteParams
} from '../utils/AppRouter';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

const PAGE_SIZE_HINT: number = 20;

@Component
struct RelationAvatar {
  @Prop @Watch('onUrlChange') avatarUrl: string = '';
  @Prop labelName: string = '';
  @Prop isCircle: boolean = true;
  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State failed: boolean = false;

  onUrlChange(): void {
    this.failed = false;
  }

  build() {
    if (this.avatarUrl.length > 0 && !this.failed) {
      Image(this.avatarUrl)
        .width(42)
        .height(42)
        .borderRadius(this.isCircle ? 21 : 10)
        .objectFit(ImageFit.Cover)
        .onError(() => {
          this.failed = true;
        })
    } else {
      Text(safeAvatarInitial(this.labelName))
        .width(42)
        .height(42)
        .borderRadius(this.isCircle ? 21 : 10)
        .backgroundColor(getTheme(this.isDark).accentBg)
        .fontColor(getTheme(this.isDark).accent)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
    }
  }
}

/**
 * 用户社交关系页：展示指定用户的关注列表、粉丝列表与关注版块列表，支持分页与行内关注/取关。
 */
@Component
export struct UserRelationPage {
  @State uid: number = 0;
  @State userName: string = '';
  @State activeTab: number = 0;

  @State followUsers: RelationUserItem[] = [];
  @State followPage: number = 1;
  @State followHasMore: boolean = false;
  @State followLoaded: boolean = false;
  @State followLoading: boolean = false;
  @State followRefreshing: boolean = false;
  @State followError: string = '';
  @State followNeedLogin: boolean = false;

  @State fansUsers: RelationUserItem[] = [];
  @State fansPage: number = 1;
  @State fansHasMore: boolean = false;
  @State fansLoaded: boolean = false;
  @State fansLoading: boolean = false;
  @State fansRefreshing: boolean = false;
  @State fansError: string = '';
  @State fansNeedLogin: boolean = false;

  @State forums: RelationForumItem[] = [];
  @State forumsPage: number = 1;
  @State forumsHasMore: boolean = false;
  @State forumsLoaded: boolean = false;
  @State forumsLoading: boolean = false;
  @State forumsRefreshing: boolean = false;
  @State forumsError: string = '';
  @State forumsNeedLogin: boolean = false;

  @State busyUserUid: number = 0;
  @State busyForumFid: number = 0;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_USER_FOLLOW_SEQ) @Watch('onUserFollowSeqChange') userFollowSeq: number = 0;

  private tabsController: TabsController = new TabsController();
  private followScroller: Scroller = new Scroller();
  private fansScroller: Scroller = new Scroller();
  private forumsScroller: Scroller = new Scroller();
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private followSeq: number = 0;
  private fansSeq: number = 0;
  private forumsSeq: number = 0;
  private selfFollowBump: boolean = false;

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.followLoaded = false;
    this.fansLoaded = false;
    this.forumsLoaded = false;
    this.loadTab(this.activeTab, 1, false);
  }

  onUserFollowSeqChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    if (this.selfFollowBump) {
      this.selfFollowBump = false;
      return;
    }
    if (this.activeTab === 0 && this.followLoaded) {
      this.loadFollowUsers(this.followPage, true);
    } else if (this.activeTab === 1 && this.fansLoaded) {
      this.loadFansUsers(this.fansPage, true);
    }
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    this.loadTab(this.activeTab, 1, false);
  }

  private loadTab(tabIndex: number, targetPage: number, fromPull: boolean): void {
    if (tabIndex === 0) {
      this.loadFollowUsers(targetPage, fromPull);
    } else if (tabIndex === 1) {
      this.loadFansUsers(targetPage, fromPull);
    } else {
      this.loadFollowForums(targetPage, fromPull);
    }
  }

  private async loadFollowUsers(targetPage: number, fromPull: boolean): Promise<void> {
    if (this.uid <= 0) {
      this.followError = '无效的用户 ID。';
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.followSeq + 1;
    this.followSeq = seq;
    if (!fromPull) {
      this.followLoading = true;
    }
    this.followError = '';
    this.followNeedLogin = false;
    try {
      const list = await LkongApi.getInstance().getUserFollowList(
        this.uid,
        safePage,
        () => !this.disappeared && this.followSeq === seq
      );
      if (this.disappeared || this.followSeq !== seq) {
        return;
      }
      this.followPage = safePage;
      this.followUsers = list;
      this.followHasMore = list.length >= PAGE_SIZE_HINT;
      this.followLoaded = true;
      if (!fromPull) {
        try {
          this.followScroller.scrollToIndex(0, false);
        } catch (e) {
          // 忽略。
        }
      }
    } catch (error) {
      if (this.disappeared || this.followSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.followNeedLogin = true;
        this.followError = error.message;
      } else {
        this.followError = error instanceof ApiError ? error.message : '关注列表加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.followSeq === seq) {
        this.followLoading = false;
        this.followRefreshing = false;
      }
    }
  }

  private async loadFansUsers(targetPage: number, fromPull: boolean): Promise<void> {
    if (this.uid <= 0) {
      this.fansError = '无效的用户 ID。';
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.fansSeq + 1;
    this.fansSeq = seq;
    if (!fromPull) {
      this.fansLoading = true;
    }
    this.fansError = '';
    this.fansNeedLogin = false;
    try {
      const list = await LkongApi.getInstance().getUserFansList(
        this.uid,
        safePage,
        () => !this.disappeared && this.fansSeq === seq
      );
      if (this.disappeared || this.fansSeq !== seq) {
        return;
      }
      this.fansPage = safePage;
      this.fansUsers = list;
      this.fansHasMore = list.length >= PAGE_SIZE_HINT;
      this.fansLoaded = true;
      if (!fromPull) {
        try {
          this.fansScroller.scrollToIndex(0, false);
        } catch (e) {
          // 忽略。
        }
      }
    } catch (error) {
      if (this.disappeared || this.fansSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.fansNeedLogin = true;
        this.fansError = error.message;
      } else {
        this.fansError = error instanceof ApiError ? error.message : '粉丝列表加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.fansSeq === seq) {
        this.fansLoading = false;
        this.fansRefreshing = false;
      }
    }
  }

  private async loadFollowForums(targetPage: number, fromPull: boolean): Promise<void> {
    if (this.uid <= 0) {
      this.forumsError = '无效的用户 ID。';
      return;
    }
    const safePage = targetPage < 1 ? 1 : targetPage;
    const seq = this.forumsSeq + 1;
    this.forumsSeq = seq;
    if (!fromPull) {
      this.forumsLoading = true;
    }
    this.forumsError = '';
    this.forumsNeedLogin = false;
    try {
      const list = await LkongApi.getInstance().getUserFollowForumList(
        this.uid,
        safePage,
        () => !this.disappeared && this.forumsSeq === seq
      );
      if (this.disappeared || this.forumsSeq !== seq) {
        return;
      }
      this.forumsPage = safePage;
      this.forums = list;
      this.forumsHasMore = list.length >= PAGE_SIZE_HINT;
      this.forumsLoaded = true;
      if (!fromPull) {
        try {
          this.forumsScroller.scrollToIndex(0, false);
        } catch (e) {
          // 忽略。
        }
      }
    } catch (error) {
      if (this.disappeared || this.forumsSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.forumsNeedLogin = true;
        this.forumsError = error.message;
      } else {
        this.forumsError = error instanceof ApiError ? error.message : '关注版块加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared && this.forumsSeq === seq) {
        this.forumsLoading = false;
        this.forumsRefreshing = false;
      }
    }
  }

  private async toggleUserFollow(user: RelationUserItem, isFansTab: boolean): Promise<void> {
    if (user.uid <= 0 || this.busyUserUid !== 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再操作');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    const nextFollow = !user.isFollow;
    this.busyUserUid = user.uid;
    try {
      const ok = await LkongApi.getInstance().followUser(user.uid, nextFollow);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const updateList = (src: RelationUserItem[]): RelationUserItem[] => {
          const out: RelationUserItem[] = [];
          for (const item of src) {
            if (item.uid === user.uid) {
              out.push({
                uid: item.uid,
                name: item.name,
                avatarUrl: item.avatarUrl,
                isFollow: nextFollow,
                verifyInfo: item.verifyInfo,
                verifyType: item.verifyType
              });
            } else {
              out.push(item);
            }
          }
          return out;
        };
        if (isFansTab) {
          this.fansUsers = updateList(this.fansUsers);
          this.followUsers = updateList(this.followUsers);
        } else {
          this.followUsers = updateList(this.followUsers);
          this.fansUsers = updateList(this.fansUsers);
        }
        this.selfFollowBump = true;
        const prevSeq = AppStorage.get<number>(KEY_USER_FOLLOW_SEQ);
        AppStorage.setOrCreate(KEY_USER_FOLLOW_SEQ, (prevSeq === undefined ? 0 : prevSeq) + 1);
        showToast(this.getUIContext(), nextFollow ? `已关注 ${user.name}` : `已取消关注 ${user.name}`);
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
        this.busyUserUid = 0;
      }
    }
  }

  private async toggleForumFollow(forum: RelationForumItem): Promise<void> {
    if (forum.fid <= 0 || this.busyForumFid !== 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再操作');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    const nextFollow = !forum.isFollow;
    this.busyForumFid = forum.fid;
    try {
      const ok = await LkongApi.getInstance().followForum(forum.fid, nextFollow);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const out: RelationForumItem[] = [];
        for (const item of this.forums) {
          if (item.fid === forum.fid) {
            out.push({
              fid: item.fid,
              name: item.name,
              avatarUrl: item.avatarUrl,
              isFollow: nextFollow,
              official: item.official
            });
          } else {
            out.push(item);
          }
        }
        this.forums = out;
        showToast(this.getUIContext(), nextFollow ? `已关注「${forum.name}」` : `已取消关注「${forum.name}」`);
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
        this.busyForumFid = 0;
      }
    }
  }

  private applyTabChange(index: number): void {
    if (index < 0 || index > 2) {
      return;
    }
    this.activeTab = index;
    if (index === 0 && !this.followLoaded && !this.followLoading) {
      this.loadFollowUsers(this.followPage, false);
    } else if (index === 1 && !this.fansLoaded && !this.fansLoading) {
      this.loadFansUsers(this.fansPage, false);
    } else if (index === 2 && !this.forumsLoaded && !this.forumsLoading) {
      this.loadFollowForums(this.forumsPage, false);
    }
  }

  private switchTab(index: number): void {
    if (this.activeTab === index) {
      return;
    }
    this.tabsController.changeIndex(index);
    this.applyTabChange(index);
  }

  private openUserProfile(uid: number, name: string): void {
    if (uid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = { uid: uid, name: name };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  private openForum(fid: number, name: string): void {
    if (fid <= 0) {
      return;
    }
    const params: ForumRouteParams = { fid: fid, name: name };
    AppNavigator.getInstance().push(Routes.FORUM, params);
  }

  private isCurrentSelf(uid: number): boolean {
    const me = LkongApi.getInstance().getCachedCurrentUser();
    return me !== null && me.uid > 0 && me.uid === uid;
  }

  @Builder
  private renderTabBtn(index: number, label: string) {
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
  private renderUserListTab(isFansTab: boolean) {
    if (isFansTab ? this.fansLoading : this.followLoading) {
      Column() {
        LoadingProgress().width(36).height(36).color(getTheme(this.isDark).accent)
        Text('正在加载...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (isFansTab ? this.fansNeedLogin : this.followNeedLogin) {
      Column() {
        StateView({
          title: '需要登录',
          message: '查看用户关注与粉丝关系需要先登录龙空账号。',
          actionText: '去登录',
          onAction: () => {
            AppNavigator.getInstance().push(Routes.LOGIN);
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if ((isFansTab ? this.fansError : this.followError).length > 0) {
      Column() {
        StateView({
          title: '加载失败',
          message: isFansTab ? this.fansError : this.followError,
          actionText: '重试',
          onAction: () => {
            this.loadTab(isFansTab ? 1 : 0, isFansTab ? this.fansPage : this.followPage, false);
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        if ((isFansTab ? this.fansUsers : this.followUsers).length === 0) {
          Column() {
            StateView({
              title: isFansTab ? '暂无粉丝' : '暂无关注',
              message: (isFansTab ? this.fansPage : this.followPage) > 1
                ? '当前页没有更多记录，可返回上一页。'
                : '当前列表为空。'
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10, scroller: isFansTab ? this.fansScroller : this.followScroller }) {
            ForEach(isFansTab ? this.fansUsers : this.followUsers, (item: RelationUserItem) => {
              ListItem() {
                Row({ space: 10 }) {
                  RelationAvatar({
                    avatarUrl: item.avatarUrl,
                    labelName: item.name,
                    isCircle: true
                  })
                  Column({ space: 3 }) {
                    Text(item.name.length > 0 ? item.name : `用户 #${item.uid}`)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(getTheme(this.isDark).textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(item.verifyInfo.length > 0 ? item.verifyInfo : `UID ${item.uid}`)
                      .fontSize(12)
                      .fontColor(
                        item.verifyInfo.length > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textMuted
                      )
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (!this.isCurrentSelf(item.uid)) {
                    Button(
                      this.busyUserUid === item.uid
                        ? '处理中'
                        : (item.isFollow ? '已关注' : '+ 关注')
                    )
                      .fontSize(11)
                      .height(28)
                      .backgroundColor(
                        item.isFollow ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).accentSolid
                      )
                      .fontColor(item.isFollow ? getTheme(this.isDark).textPrimary : Color.White)
                      .enabled(this.busyUserUid === 0)
                      .onClick(() => {
                        this.toggleUserFollow(item, isFansTab);
                      })
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .onClick(() => {
                  this.openUserProfile(item.uid, item.name);
                })
              }
            }, (item: RelationUserItem) =>
              `${this.isDark ? 'd' : 'l'}_${isFansTab ? 'fn' : 'fl'}_${isFansTab ? this.fansPage : this.followPage}_${item.uid}_${item.isFollow ? '1' : '0'}_${this.busyUserUid === item.uid ? '1' : '0'}`
            )
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Auto)
        }

        if ((isFansTab ? this.fansUsers : this.followUsers).length > 0 || (isFansTab ? this.fansPage : this.followPage) > 1) {
          PaginationBar({
            page: isFansTab ? this.fansPage : this.followPage,
            hasMore: isFansTab ? this.fansHasMore : this.followHasMore,
            loading: isFansTab ? this.fansLoading : this.followLoading,
            onPrev: () => {
              const cur = isFansTab ? this.fansPage : this.followPage;
              this.loadTab(isFansTab ? 1 : 0, cur - 1, false);
            },
            onNext: () => {
              const cur = isFansTab ? this.fansPage : this.followPage;
              this.loadTab(isFansTab ? 1 : 0, cur + 1, false);
            }
          })
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  @Builder
  private renderForumsTab() {
    if (this.forumsLoading) {
      Column() {
        LoadingProgress().width(36).height(36).color(getTheme(this.isDark).accent)
        Text('正在加载关注版块...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.forumsNeedLogin) {
      Column() {
        StateView({
          title: '需要登录',
          message: '查看关注的版块需要先登录龙空账号。',
          actionText: '去登录',
          onAction: () => {
            AppNavigator.getInstance().push(Routes.LOGIN);
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.forumsError.length > 0) {
      Column() {
        StateView({
          title: '加载失败',
          message: this.forumsError,
          actionText: '重试',
          onAction: () => {
            this.loadFollowForums(this.forumsPage, false);
          }
        })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        if (this.forums.length === 0) {
          Column() {
            StateView({
              title: '暂无关注版块',
              message: this.forumsPage > 1 ? '当前页没有更多版块，可返回上一页。' : '还没有关注任何版块。'
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10, scroller: this.forumsScroller }) {
            ForEach(this.forums, (forum: RelationForumItem) => {
              ListItem() {
                Row({ space: 10 }) {
                  RelationAvatar({
                    avatarUrl: forum.avatarUrl,
                    labelName: forum.name,
                    isCircle: false
                  })
                  Column({ space: 3 }) {
                    Row({ space: 6 }) {
                      Text(forum.name)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (forum.official) {
                        Text('官方')
                          .fontSize(10)
                          .fontColor(getTheme(this.isDark).accent)
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .borderRadius(4)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      }
                    }
                    Text(`版块 #${forum.fid}`)
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textMuted)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Button(
                    this.busyForumFid === forum.fid
                      ? '处理中'
                      : (forum.isFollow ? '已关注' : '+ 关注')
                  )
                    .fontSize(11)
                    .height(28)
                    .backgroundColor(
                      forum.isFollow ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).accentSolid
                    )
                    .fontColor(forum.isFollow ? getTheme(this.isDark).textPrimary : Color.White)
                    .enabled(this.busyForumFid === 0)
                    .onClick(() => {
                      this.toggleForumFollow(forum);
                    })
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .onClick(() => {
                  this.openForum(forum.fid, forum.name);
                })
              }
            }, (forum: RelationForumItem) =>
              `${this.isDark ? 'd' : 'l'}_rf_${this.forumsPage}_${forum.fid}_${forum.isFollow ? '1' : '0'}_${this.busyForumFid === forum.fid ? '1' : '0'}`
            )
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Auto)
        }

        if (this.forums.length > 0 || this.forumsPage > 1) {
          PaginationBar({
            page: this.forumsPage,
            hasMore: this.forumsHasMore,
            loading: this.forumsLoading,
            onPrev: () => {
              this.loadFollowForums(this.forumsPage - 1, false);
            },
            onNext: () => {
              this.loadFollowForums(this.forumsPage + 1, false);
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
          Text(this.userName.length > 0 ? `${this.userName} 的关系` : '关注与粉丝')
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
              const p = this.activeTab === 0 ? this.followPage : (this.activeTab === 1 ? this.fansPage : this.forumsPage);
              this.loadTab(this.activeTab, p, false);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 10 })

        Row({ space: 8 }) {
          this.renderTabBtn(0, '关注')
          this.renderTabBtn(1, '粉丝')
          this.renderTabBtn(2, '关注版块')
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })

        Tabs({ barPosition: BarPosition.Start, index: this.activeTab, controller: this.tabsController }) {
          TabContent() {
            Refresh({ refreshing: $$this.followRefreshing }) {
              Column() {
                this.renderUserListTab(false)
              }
              .width('100%')
              .height('100%')
            }
            .onRefreshing(() => {
              this.loadFollowUsers(1, true);
            })
          }

          TabContent() {
            Refresh({ refreshing: $$this.fansRefreshing }) {
              Column() {
                this.renderUserListTab(true)
              }
              .width('100%')
              .height('100%')
            }
            .onRefreshing(() => {
              this.loadFansUsers(1, true);
            })
          }

          TabContent() {
            Refresh({ refreshing: $$this.forumsRefreshing }) {
              Column() {
                this.renderForumsTab()
              }
              .width('100%')
              .height('100%')
            }
            .onRefreshing(() => {
              this.loadFollowForums(1, true);
            })
          }
        }
        .barHeight(0)
        .scrollable(true)
        .animationDuration(200)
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
    .onReady((ctx: NavDestinationContext) => {
      if (this.readyHandled) {
        return;
      }
      this.readyHandled = true;
      const params = ctx.pathInfo.param as UserRelationRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.uid = params.uid === undefined ? 0 : params.uid;
        this.userName = params.name === undefined ? '' : params.name;
        const initTab = params.initialTab === undefined ? 0 : params.initialTab;
        if (initTab >= 0 && initTab <= 2) {
          this.activeTab = initTab;
        }
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped || !CookieStore.getInstance().hasCookie()) {
        return;
      }
      const needLogin = this.activeTab === 0
        ? this.followNeedLogin
        : (this.activeTab === 1 ? this.fansNeedLogin : this.forumsNeedLogin);
      if (needLogin) {
        this.loadTab(this.activeTab, 1, false);
      }
    })
  }
}
