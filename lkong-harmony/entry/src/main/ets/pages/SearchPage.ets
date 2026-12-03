import { LengthMetrics } from '@kit.ArkUI';
import { inputMethod } from '@kit.IMEKit';
import {
  ApiError,
  BookSummary,
  ErrorKind,
  HighlightSegment,
  SearchForumItem,
  SearchThreadItem,
  SearchUserItem
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { ForumOrderPrefs } from '../store/ForumOrderPrefs';
import { StateView } from '../components/StateView';
import { KEY_BLOCKLIST_SEQ, KEY_SESSION_EPOCH, KEY_USER_FOLLOW_SEQ } from '../utils/AppConfig';
import {
  AppNavigator,
  BookDetailRouteParams,
  ForumRouteParams,
  Routes,
  ThreadRouteParams,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { safeAvatarInitial, splitHighlightText } from '../utils/AvatarUtils';
import { formatTime, formatWordCount } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { formatBookAvgScore, getHostContext, showToast } from '../utils/UiUtils';

class SearchTabType {
  static readonly THREAD: string = 'thread';
  static readonly FORUM: string = 'forum';
  static readonly USER: string = 'user';
  static readonly BOOK: string = 'book';
}

interface SortOption {
  value: string;
  label: string;
}

const SORT_OPTIONS: SortOption[] = [
  { value: '', label: '相关度' },
  { value: 'hot', label: '热度' },
  { value: 'time', label: '最新' }
];

@Component
struct SearchAvatar {
  @Prop @Watch('onAvatarChange') avatarUrl: string = '';
  @Prop labelName: string = '';
  @Prop isCircle: boolean = false;
  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State failed: boolean = false;

  onAvatarChange(): void {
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
 * 综合搜索页：支持搜索帖子（含排序、游标自动分页与屏蔽过滤）、版块（直达关注）、用户（直达关注）与书籍，
 * 并支持搜索历史单条删除与一键清空。
 */
@Component
export struct SearchPage {
  @State keyword: string = '';
  @State submittedKeyword: string = '';
  @State searchType: string = SearchTabType.THREAD;
  @State sort: string = '';
  @State loading: boolean = false;
  @State loadingMore: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State hasSearched: boolean = false;
  @State threadResults: SearchThreadItem[] = [];
  @State searchAfter: string = '';
  @State hasMore: boolean = false;
  @State forumResults: SearchForumItem[] = [];
  @State userResults: SearchUserItem[] = [];
  @State bookResults: BookSummary[] = [];
  @State history: string[] = [];
  @State togglingForumFid: number = 0;
  @State togglingUserUid: number = 0;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_BLOCKLIST_SEQ) @Watch('onBlocklistChange') blocklistSeq: number = 0;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;
  @StorageProp(KEY_USER_FOLLOW_SEQ) @Watch('onUserFollowSeqChange') userFollowSeq: number = 0;

  private rawThreadResults: SearchThreadItem[] = [];
  private threadScroller: Scroller = new Scroller();
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private requestSeq: number = 0;
  private selfFollowBump: boolean = false;
  private userFollowDirty: boolean = false;

  aboutToAppear(): void {
    this.bootstrap();
  }

  aboutToDisappear(): void {
    this.disappeared = true;
  }

  onBlocklistChange(): void {
    if (this.rawThreadResults.length > 0) {
      this.threadResults = this.filterThreads(this.rawThreadResults);
    }
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.requestSeq = this.requestSeq + 1;
    if (this.hasSearched && this.submittedKeyword.length > 0) {
      this.executeSearch(this.submittedKeyword, false);
    }
  }

  onUserFollowSeqChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    if (this.selfFollowBump) {
      this.selfFollowBump = false;
      return;
    }
    if (this.hasSearched && this.submittedKeyword.length > 0) {
      this.userFollowDirty = true;
    }
  }

  private hideKeyboard(): void {
    try {
      if (canIUse('SystemCapability.MiscServices.InputMethodFramework')) {
        inputMethod.getController().stopInputSession().catch(() => {
        });
      }
    } catch (error) {
      // 忽略收起键盘异常。
    }
  }

  private isSelfUid(uid: number): boolean {
    const me = LkongApi.getInstance().getCachedCurrentUser();
    return me !== null && me.uid > 0 && me.uid === uid;
  }

  private filterThreads(items: SearchThreadItem[]): SearchThreadItem[] {
    const prefs = BlocklistPrefs.getInstance();
    const visible: SearchThreadItem[] = [];
    for (const item of items) {
      if (!prefs.isThreadBlocked(item.authorId, item.plainTitle)) {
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
    this.history = ForumOrderPrefs.getInstance().getSearchHistory();
    this.bootstrapped = true;
  }

  private switchSearchType(nextType: string): void {
    if (this.searchType === nextType) {
      return;
    }
    this.searchType = nextType;
    if (this.submittedKeyword.length > 0) {
      this.executeSearch(this.submittedKeyword, false);
    }
  }

  private switchSort(nextSort: string): void {
    if (this.sort === nextSort) {
      return;
    }
    this.sort = nextSort;
    if (this.searchType === SearchTabType.THREAD && this.submittedKeyword.length > 0) {
      this.executeSearch(this.submittedKeyword, false);
    }
  }

  private submitKeyword(): void {
    const trimmed = this.keyword.trim();
    if (trimmed.length === 0) {
      showToast(this.getUIContext(), '请输入搜索关键词');
      return;
    }
    this.hideKeyboard();
    this.executeSearch(trimmed, true);
  }

  private clearKeywordInput(): void {
    this.requestSeq = this.requestSeq + 1;
    this.keyword = '';
    this.submittedKeyword = '';
    this.hasSearched = false;
    this.loading = false;
    this.loadingMore = false;
    this.errorMessage = '';
    this.needLogin = false;
  }

  private async executeSearch(rawKeyword: string, recordHistory: boolean): Promise<void> {
    const text = rawKeyword.trim();
    if (text.length === 0) {
      return;
    }
    const seq = this.requestSeq + 1;
    this.requestSeq = seq;
    const activeType = this.searchType;
    const activeSort = this.sort;

    this.keyword = text;
    this.submittedKeyword = text;
    this.hasSearched = true;
    this.loading = true;
    this.loadingMore = false;
    this.errorMessage = '';
    this.needLogin = false;

    const shouldContinue = (): boolean => !this.disappeared && this.requestSeq === seq;

    try {
      if (activeType === SearchTabType.THREAD) {
        const res = await LkongApi.getInstance().searchThreads(text, activeSort, '', shouldContinue);
        if (!shouldContinue()) {
          return;
        }
        this.rawThreadResults = res.threads;
        this.threadResults = this.filterThreads(res.threads);
        this.searchAfter = res.searchAfter;
        this.hasMore = res.hasMore && res.searchAfter.length > 0;
      } else if (activeType === SearchTabType.FORUM) {
        const forums = await LkongApi.getInstance().searchForums(text, shouldContinue);
        if (!shouldContinue()) {
          return;
        }
        this.forumResults = forums;
      } else if (activeType === SearchTabType.USER) {
        const users = await LkongApi.getInstance().searchUsers(text, shouldContinue);
        if (!shouldContinue()) {
          return;
        }
        this.userResults = users;
      } else {
        const books = await LkongApi.getInstance().searchBooks(text, shouldContinue);
        if (!shouldContinue()) {
          return;
        }
        this.bookResults = books;
      }

      if (recordHistory) {
        await ForumOrderPrefs.getInstance().addSearchHistory(text);
        if (!this.disappeared) {
          this.history = ForumOrderPrefs.getInstance().getSearchHistory();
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
      } else if (error instanceof ApiError) {
        this.errorMessage = error.message;
      } else {
        this.errorMessage = '搜索失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.requestSeq === seq) {
        this.loading = false;
      }
    }
  }

  private async loadMoreThreads(): Promise<void> {
    if (
      this.searchType !== SearchTabType.THREAD ||
      this.loading ||
      this.loadingMore ||
      !this.hasMore ||
      this.searchAfter.length === 0
    ) {
      return;
    }
    const seqSnapshot = this.requestSeq;
    const prevCursor = this.searchAfter;
    this.loadingMore = true;
    const shouldContinue = (): boolean => !this.disappeared && this.requestSeq === seqSnapshot;
    try {
      const res = await LkongApi.getInstance().searchThreads(
        this.submittedKeyword,
        this.sort,
        prevCursor,
        shouldContinue
      );
      if (!shouldContinue()) {
        return;
      }
      const seen = new Set<number>();
      const merged: SearchThreadItem[] = [];
      for (const item of this.rawThreadResults) {
        merged.push(item);
        seen.add(item.tid);
      }
      for (const item of res.threads) {
        if (!seen.has(item.tid)) {
          merged.push(item);
          seen.add(item.tid);
        }
      }
      this.rawThreadResults = merged;
      this.threadResults = this.filterThreads(merged);
      const cursorUnchanged = res.searchAfter === prevCursor;
      this.searchAfter = res.searchAfter;
      this.hasMore = res.hasMore && res.searchAfter.length > 0 && !cursorUnchanged;
    } catch (error) {
      if (!shouldContinue()) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      const message = error instanceof ApiError ? error.message : '加载更多失败，请稍后重试。';
      showToast(this.getUIContext(), message);
    } finally {
      if (!this.disappeared && this.requestSeq === seqSnapshot) {
        this.loadingMore = false;
      }
    }
  }

  private async toggleForumFollow(forum: SearchForumItem): Promise<void> {
    if (forum.fid <= 0 || this.togglingForumFid !== 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再关注版块');
      this.goLogin();
      return;
    }
    const nextFollow = !forum.isFollow;
    this.togglingForumFid = forum.fid;
    try {
      const ok = await LkongApi.getInstance().followForum(forum.fid, nextFollow);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const nextList: SearchForumItem[] = [];
        for (const item of this.forumResults) {
          if (item.fid === forum.fid) {
            nextList.push({
              fid: item.fid,
              name: item.name,
              avatarUrl: item.avatarUrl,
              followers: Math.max(0, item.followers + (nextFollow ? 1 : -1)),
              threads: item.threads,
              isFollow: nextFollow
            });
          } else {
            nextList.push(item);
          }
        }
        this.forumResults = nextList;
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
        this.goLogin();
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '操作失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.togglingForumFid = 0;
      }
    }
  }

  private async toggleUserFollow(user: SearchUserItem): Promise<void> {
    if (user.uid <= 0 || this.togglingUserUid !== 0) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再关注用户');
      this.goLogin();
      return;
    }
    const nextFollow = !user.isFollow;
    this.togglingUserUid = user.uid;
    try {
      const ok = await LkongApi.getInstance().followUser(user.uid, nextFollow);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        const nextList: SearchUserItem[] = [];
        for (const item of this.userResults) {
          if (item.uid === user.uid) {
            nextList.push({
              uid: item.uid,
              name: item.name,
              avatarUrl: item.avatarUrl,
              followers: Math.max(0, item.followers + (nextFollow ? 1 : -1)),
              isFollow: nextFollow,
              verifyInfo: item.verifyInfo,
              verifyType: item.verifyType
            });
          } else {
            nextList.push(item);
          }
        }
        this.userResults = nextList;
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
        this.goLogin();
      } else {
        showToast(this.getUIContext(), error instanceof ApiError ? error.message : '操作失败，请重试');
      }
    } finally {
      if (!this.disappeared) {
        this.togglingUserUid = 0;
      }
    }
  }

  private async removeHistoryItem(item: string): Promise<void> {
    await ForumOrderPrefs.getInstance().removeSearchHistoryItem(item);
    if (!this.disappeared) {
      this.history = ForumOrderPrefs.getInstance().getSearchHistory();
    }
  }

  private async clearHistory(): Promise<void> {
    await ForumOrderPrefs.getInstance().clearSearchHistory();
    if (!this.disappeared) {
      this.history = [];
    }
  }

  private goLogin(): void {
    AppNavigator.getInstance().push(Routes.LOGIN);
  }

  private openThread(tid: number, title: string): void {
    const params: ThreadRouteParams = {
      tid: tid,
      title: title
    };
    AppNavigator.getInstance().push(Routes.THREAD, params);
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

  private openBookDetail(book: BookSummary): void {
    if (book.bid <= 0) {
      return;
    }
    const params: BookDetailRouteParams = {
      bid: book.bid,
      title: book.title
    };
    AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
  }

  private isResultEmpty(): boolean {
    if (this.searchType === SearchTabType.THREAD) {
      return this.threadResults.length === 0 && !this.hasMore;
    }
    if (this.searchType === SearchTabType.FORUM) {
      return this.forumResults.length === 0;
    }
    if (this.searchType === SearchTabType.USER) {
      return this.userResults.length === 0;
    }
    return this.bookResults.length === 0;
  }

  @Builder
  private renderTypeButton(typeKey: string, label: string) {
    Button(label)
      .fontSize(13)
      .height(32)
      .layoutWeight(1)
      .backgroundColor(
        this.searchType === typeKey
          ? getTheme(this.isDark).accentSolid
          : getTheme(this.isDark).surfaceMuted
      )
      .fontColor(
        this.searchType === typeKey
          ? Color.White
          : getTheme(this.isDark).textPrimary
      )
      .onClick(() => {
        this.switchSearchType(typeKey);
      })
  }

  build() {
    NavDestination() {
      Column() {
        Row({ space: 8 }) {
          Button('返回')
            .fontSize(12)
            .height(34)
            .backgroundColor(getTheme(this.isDark).accentBg)
            .fontColor(getTheme(this.isDark).accent)
            .onClick(() => {
              AppNavigator.getInstance().pop();
            })

          Stack({ alignContent: Alignment.End }) {
            TextInput({
              placeholder: '搜索帖子、版块、用户或书籍',
              text: this.keyword
            })
              .height(36)
              .padding({ left: 10, right: this.keyword.length > 0 ? 30 : 10 })
              .fontSize(14)
              .fontColor(getTheme(this.isDark).textPrimary)
              .placeholderColor(getTheme(this.isDark).textMuted)
              .backgroundColor(getTheme(this.isDark).inputBg)
              .enterKeyType(EnterKeyType.Search)
              .width('100%')
              .onChange((value: string) => {
                this.keyword = value;
                if (value.trim().length === 0) {
                  this.clearKeywordInput();
                }
              })
              .onSubmit(() => {
                this.submitKeyword();
              })

            if (this.keyword.length > 0) {
              Text('×')
                .width(26)
                .height(26)
                .fontSize(15)
                .textAlign(TextAlign.Center)
                .fontColor(getTheme(this.isDark).textMuted)
                .margin({ right: 4 })
                .onClick(() => {
                  this.clearKeywordInput();
                })
            }
          }
          .layoutWeight(1)

          Button('搜索')
            .fontSize(12)
            .height(34)
            .backgroundColor(getTheme(this.isDark).accentSolid)
            .fontColor(Color.White)
            .onClick(() => {
              this.submitKeyword();
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 8 })

        Row({ space: 6 }) {
          this.renderTypeButton(SearchTabType.THREAD, '帖子')
          this.renderTypeButton(SearchTabType.FORUM, '版块')
          this.renderTypeButton(SearchTabType.USER, '用户')
          this.renderTypeButton(SearchTabType.BOOK, '书籍')
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 8 })

        if (this.searchType === SearchTabType.THREAD) {
          Row({ space: 8 }) {
            Text('排序：')
              .fontSize(12)
              .fontColor(getTheme(this.isDark).textSecondary)
            ForEach(SORT_OPTIONS, (opt: SortOption) => {
              Button(opt.label)
                .fontSize(12)
                .height(28)
                .backgroundColor(
                  this.sort === opt.value
                    ? getTheme(this.isDark).accentBg
                    : getTheme(this.isDark).surfaceMuted
                )
                .fontColor(
                  this.sort === opt.value
                    ? getTheme(this.isDark).accent
                    : getTheme(this.isDark).textSecondary
                )
                .onClick(() => {
                  this.switchSort(opt.value);
                })
            }, (opt: SortOption) => `${this.isDark ? 'd' : 'l'}_${this.sort}_${opt.value}`)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })
        }

        if (!this.hasSearched) {
          Scroll() {
            Column({ space: 12 }) {
              Column({ space: 10 }) {
                Row() {
                  Text('最近搜索')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Blank()
                  if (this.history.length > 0) {
                    Text('清空')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).accent)
                      .onClick(() => {
                        this.clearHistory();
                      })
                  }
                }
                .width('100%')

                if (this.history.length === 0) {
                  Text('输入关键词开始检索龙空帖子、版块、坛友或网文书籍。')
                    .fontSize(13)
                    .fontColor(getTheme(this.isDark).textMuted)
                } else {
                  Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
                    ForEach(this.history, (item: string) => {
                      Row({ space: 4 }) {
                        Text(item)
                          .fontSize(12)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 160 })
                          .onClick(() => {
                            this.executeSearch(item, true);
                          })
                        Text('×')
                          .fontSize(13)
                          .fontColor(getTheme(this.isDark).textMuted)
                          .padding({ left: 4, right: 2 })
                          .onClick(() => {
                            this.removeHistoryItem(item);
                          })
                      }
                      .height(30)
                      .padding({ left: 10, right: 8 })
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .borderRadius(15)
                      .alignItems(VerticalAlign.Center)
                    }, (item: string) => `${this.isDark ? 'd' : 'l'}_hist_${item}`)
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
            .padding({ left: 16, right: 16, top: 4, bottom: 16 })
          }
          .layoutWeight(1)
        } else if (this.loading) {
          Column() {
            LoadingProgress()
              .width(40)
              .height(40)
              .color(getTheme(this.isDark).accent)
            Text('正在搜索...')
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
              message: '龙空搜索功能需要登录后使用，请先登录账号。',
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
              title: '搜索失败',
              message: this.errorMessage,
              actionText: '重试',
              onAction: () => {
                this.executeSearch(this.submittedKeyword, false);
              }
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.isResultEmpty()) {
          Column() {
            StateView({
              title: '未找到相关内容',
              message: `没有找到与「${this.submittedKeyword}」匹配的记录，换个关键词试试。`
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.searchType === SearchTabType.THREAD) {
          if (this.threadResults.length === 0 && this.hasMore) {
            Column() {
              StateView({
                title: '本页结果已屏蔽隐藏',
                message: '当前批次匹配内容已按屏蔽规则隐藏，可继续加载后续结果。',
                actionText: this.loadingMore ? '加载中...' : '加载更多',
                onAction: () => {
                  this.loadMoreThreads();
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 10, scroller: this.threadScroller }) {
              ForEach(this.threadResults, (item: SearchThreadItem) => {
                ListItem() {
                  Column({ space: 6 }) {
                    Text() {
                      ForEach(splitHighlightText(item.rawTitle), (seg: HighlightSegment, sIdx: number) => {
                        Span(seg.text)
                          .fontSize(15)
                          .fontWeight(seg.highlight ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(
                            seg.highlight
                              ? getTheme(this.isDark).highlightText
                              : getTheme(this.isDark).textPrimary
                          )
                      }, (seg: HighlightSegment, sIdx: number) =>
                        `${this.isDark ? 'd' : 'l'}_${this.submittedKeyword}_${item.tid}_${sIdx}_${seg.highlight ? 'h' : 'n'}_${seg.text}`
                      )
                    }
                    .width('100%')
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                    Row({ space: 8 }) {
                      if (item.authorName.length > 0) {
                        Text(item.authorName)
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
                      }
                      if (item.forumName.length > 0) {
                        Text(item.forumName)
                          .fontSize(11)
                          .fontColor(item.fid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
                          .backgroundColor(getTheme(this.isDark).surfaceMuted)
                          .borderRadius(4)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 96 })
                          .onClick(() => {
                            if (item.fid > 0) {
                              this.openForum(item.fid, item.forumName);
                            }
                          })
                      }
                      Text(`回 ${item.replyCount}`)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textMuted)
                      Text(`阅 ${item.viewCount}`)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textMuted)
                      Blank()
                      Text(formatTime(item.dateline))
                        .fontSize(12)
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
                    this.openThread(item.tid, item.plainTitle);
                  })
                }
              }, (item: SearchThreadItem) => `${this.isDark ? 'd' : 'l'}_st_${this.submittedKeyword}_${item.tid}_${item.rawTitle}`)

              ListItem() {
                Column() {
                  if (this.hasMore) {
                    Button(this.loadingMore ? '正在加载更多...' : '加载更多')
                      .fontSize(13)
                      .height(36)
                      .width('100%')
                      .backgroundColor(getTheme(this.isDark).accentBg)
                      .fontColor(getTheme(this.isDark).accent)
                      .enabled(!this.loadingMore)
                      .onClick(() => {
                        this.loadMoreThreads();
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
            .layoutWeight(1)
            .padding({ left: 16, right: 16, bottom: 16 })
            .scrollBar(BarState.Auto)
            .onReachEnd(() => {
              this.loadMoreThreads();
            })
          }
        } else if (this.searchType === SearchTabType.FORUM) {
          List({ space: 10 }) {
            ForEach(this.forumResults, (forum: SearchForumItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  SearchAvatar({
                    avatarUrl: forum.avatarUrl,
                    labelName: forum.name,
                    isCircle: false
                  })
                  Column({ space: 4 }) {
                    Text(forum.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(getTheme(this.isDark).textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`关注 ${forum.followers} · 主题 ${forum.threads}`)
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Button(
                    this.togglingForumFid === forum.fid
                      ? '处理中'
                      : (forum.isFollow ? '已关注' : '+ 关注')
                  )
                    .fontSize(11)
                    .height(28)
                    .backgroundColor(
                      forum.isFollow ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).accentSolid
                    )
                    .fontColor(forum.isFollow ? getTheme(this.isDark).textPrimary : Color.White)
                    .enabled(this.togglingForumFid === 0)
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
            }, (forum: SearchForumItem) =>
              `${this.isDark ? 'd' : 'l'}_sf_${forum.fid}_${forum.isFollow ? '1' : '0'}_${this.togglingForumFid === forum.fid ? '1' : '0'}`
            )
          }
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
          .scrollBar(BarState.Auto)
        } else if (this.searchType === SearchTabType.USER) {
          List({ space: 10 }) {
            ForEach(this.userResults, (user: SearchUserItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  SearchAvatar({
                    avatarUrl: user.avatarUrl,
                    labelName: user.name,
                    isCircle: true
                  })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(user.name)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (user.verifyInfo.length > 0) {
                        Text(user.verifyInfo)
                          .fontSize(10)
                          .fontColor(getTheme(this.isDark).accent)
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .borderRadius(4)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .maxLines(1)
                      }
                    }
                    Text(`UID ${user.uid} · 粉丝 ${user.followers}`)
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (!this.isSelfUid(user.uid)) {
                    Button(
                      this.togglingUserUid === user.uid
                        ? '处理中'
                        : (user.isFollow ? '已关注' : '+ 关注')
                    )
                      .fontSize(11)
                      .height(28)
                      .backgroundColor(
                        user.isFollow ? getTheme(this.isDark).surfaceMuted : getTheme(this.isDark).accentSolid
                      )
                      .fontColor(user.isFollow ? getTheme(this.isDark).textPrimary : Color.White)
                      .enabled(this.togglingUserUid === 0)
                      .onClick(() => {
                        this.toggleUserFollow(user);
                      })
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .onClick(() => {
                  this.openUserProfile(user.uid, user.name);
                })
              }
            }, (user: SearchUserItem) =>
              `${this.isDark ? 'd' : 'l'}_su_${user.uid}_${user.isFollow ? '1' : '0'}_${this.togglingUserUid === user.uid ? '1' : '0'}`
            )
          }
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
          .scrollBar(BarState.Auto)
        } else {
          List({ space: 10 }) {
            ForEach(this.bookResults, (book: BookSummary) => {
              ListItem() {
                Row({ space: 12 }) {
                  SearchAvatar({
                    avatarUrl: book.coverUrl,
                    labelName: book.title,
                    isCircle: false
                  })

                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(book.title)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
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
                      Text(book.finished ? '已完本' : '连载中')
                        .fontSize(11)
                        .fontColor(getTheme(this.isDark).textMuted)
                      if (book.wordCount > 0) {
                        Text(formatWordCount(book.wordCount))
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).textMuted)
                      }
                    }

                    if (book.tags.length > 0) {
                      Flex({ wrap: FlexWrap.Wrap }) {
                        ForEach(book.tags.slice(0, 4), (tag: string, tIdx: number) => {
                          Text(tag)
                            .fontSize(10)
                            .fontColor(getTheme(this.isDark).textSecondary)
                            .backgroundColor(getTheme(this.isDark).surfaceMuted)
                            .borderRadius(4)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .margin({ right: 5, bottom: 3 })
                        }, (tag: string, tIdx: number) => `sb_tag_${book.bid}_${tIdx}_${tag}`)
                      }
                      .width('100%')
                    }

                    if (book.intro.length > 0) {
                      Text(book.intro)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textMuted)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .onClick(() => {
                  this.openBookDetail(book);
                })
              }
            }, (book: BookSummary) => `${this.isDark ? 'd' : 'l'}_sb_${book.bid}_${book.score}`)
          }
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(getTheme(this.isDark).pageBg)
    }
    .hideTitleBar(true)
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie() && this.submittedKeyword.length > 0) {
        this.executeSearch(this.submittedKeyword, false);
        return;
      }
      if (this.userFollowDirty) {
        this.userFollowDirty = false;
        if (this.hasSearched && this.submittedKeyword.length > 0 && CookieStore.getInstance().hasCookie()) {
          this.executeSearch(this.submittedKeyword, false);
        }
      }
    })
  }
}
