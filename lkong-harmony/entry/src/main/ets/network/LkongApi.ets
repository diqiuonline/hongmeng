import { common } from '@kit.AbilityKit';
import {
  AccountBindInfo,
  ApiError,
  AtMeListResult,
  BlacklistUserItem,
  BookCatalogResult,
  BookDetailData,
  BookListDetailData,
  BookListPageResult,
  BookReviewDetailData,
  BookReviewListResult,
  BookSummary,
  CurrentUser,
  EditablePostData,
  ErrorKind,
  FanNoticeListResult,
  FavoriteGroup,
  FavoriteGroupDetailData,
  FavoriteGroupOption,
  ForumPageData,
  HomeData,
  HotThread,
  LoginResult,
  NoticeCount,
  NoticeListResult,
  PmConversationListResult,
  PmMessageItem,
  PmMessageListResult,
  PollItem,
  PostItem,
  PostRateItem,
  PunchInfo,
  QuickUserItem,
  RateNoticeListResult,
  RelationForumItem,
  RelationUserItem,
  SearchForumItem,
  SearchThreadsResult,
  SearchUserItem,
  ThreadPageData,
  ThreadSummary,
  UploadedImage,
  UserAssets,
  UserPostItem,
  UserProfilePageData
} from '../model/Models';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore, extractEggSession, normalizeCookie } from '../store/CookieStore';
import { DraftPrefs } from '../store/DraftPrefs';
import { ForumOrderPrefs } from '../store/ForumOrderPrefs';
import { PunchPrefs } from '../store/PunchPrefs';
import { ReadingHistoryPrefs } from '../store/ReadingHistoryPrefs';
import {
  AppConfig,
  KEY_ASSETS_DIRTY,
  KEY_BOOK_DATA_DIRTY,
  KEY_FAVORITES_DIRTY,
  KEY_FORUM_REFRESH_FID,
  KEY_NOTICE_COUNT_DIRTY,
  KEY_PM_LIST_DIRTY,
  KEY_SESSION_EPOCH,
  KEY_THREAD_REFRESH_TID
} from '../utils/AppConfig';
import { GraphqlClient, GraphqlRequestOptions } from './GraphqlClient';
import { HttpClient } from './HttpClient';
import { asRecord, pickBoolean, pickNumber, pickObject, pickString } from './JsonUtils';
import {
  BASE_POST_QUERY,
  BOOK_DETAIL_QUERY,
  BOOK_REVIEWS_QUERY,
  CHANGE_GENDER_MUTATION,
  CHANGE_PASSWORD_MUTATION,
  CHANGE_USER_EMAIL_MUTATION,
  CHANGE_USER_PHONE_MUTATION,
  CREATE_FAVORITE_GROUP_MUTATION,
  DEL_FAVORITE_GROUP_MUTATION,
  DEL_MESSAGE_MUTATION,
  DEL_USER_MESSAGE_MUTATION,
  DELETE_BLACK_MUTATION,
  DISLIKE_BOOK_REVIEW_MUTATION,
  EDIT_FAVORITE_GROUP_MUTATION,
  EDIT_POST_MUTATION,
  FAVORITE_BOOK_LIST_MUTATION,
  FAVORITE_POST_MUTATION,
  FOLLOW_FORUM_MUTATION,
  FOLLOW_USER_MUTATION,
  GET_BLACKLIST_QUERY,
  GET_BOOK_LIST_DETAIL_QUERY,
  GET_BOOK_LISTS_QUERY,
  GET_ME_QUERY,
  GET_MY_FAVORITE_BOOK_LISTS_QUERY,
  GET_NOTICE_COUNT_QUERY,
  GET_USER_ASSETS_QUERY,
  GET_USER_BOOK_LISTS_QUERY,
  GET_USER_PUNCH_QUERY,
  LIKE_BOOK_REVIEW_MUTATION,
  LIST_BOOK_REVIEWS_QUERY,
  LIST_RECOMMEND_BOOK_REVIEWS_QUERY,
  LOGIN_MUTATION,
  LOGOUT_MUTATION,
  MY_ACCOUNT_INFO_QUERY,
  MY_FAVORITE_GROUP_LIST_QUERY,
  NEW_BOOK_REVIEW_MUTATION,
  NEW_THREAD_MUTATION,
  POLLS_QUERY,
  PUNCH_MUTATION,
  QUICK_SEARCH_USER_QUERY,
  RATE_BOOK_MUTATION,
  RATE_POST_MUTATION,
  REPLY_THREAD_MUTATION,
  REPORT_POST_MUTATION,
  REPORT_USER_MUTATION,
  SEARCH_BOOKS_QUERY,
  SEARCH_FORUMS_QUERY,
  SEARCH_THREADS_QUERY,
  SEARCH_USERS_QUERY,
  SEND_IMAGE_MESSAGE_MUTATION,
  SEND_MESSAGE_MUTATION,
  SEND_NEW_EMAIL_CODE_MUTATION,
  SEND_NEW_PHONE_CODE_MUTATION,
  SEND_VERIFY_CODE_QUERY,
  TWO_WAY_LOGIN_MUTATION,
  UNFAVORITE_BOOK_LIST_MUTATION,
  USER_BLOCK_MUTATION,
  VERIFY_CODE_MUTATION,
  VIEW_ATME_QUERY,
  VIEW_BOOK_CATALOG_QUERY,
  VIEW_BOOK_REVIEW_QUERY,
  VIEW_FANS_LIST_QUERY,
  VIEW_FANS_NOTICE_QUERY,
  VIEW_FAVORITE_GROUP_DETAIL_QUERY,
  VIEW_FOLLOW_FORUM_LIST_QUERY,
  VIEW_FOLLOW_LIST_QUERY,
  VIEW_FORUM_FULL_QUERY,
  VIEW_FORUM_HOT_THREADS_QUERY,
  VIEW_FORUM_PAGE_QUERY,
  VIEW_HOT_THREADS_QUERY,
  VIEW_LAST_USERS_MESSAGES_QUERY,
  VIEW_NOTICES_QUERY,
  VIEW_RATE_NOTICE_QUERY,
  VIEW_THREAD_QUERY,
  VIEW_USER_FAVORITE_GROUPS_QUERY,
  VIEW_USER_MESSAGES_QUERY,
  VIEW_USER_POSTS_PAGE_QUERY,
  VIEW_USER_PROFILE_PAGE_QUERY,
  VIEW_USER_THREADS_PAGE_QUERY,
  VOTE_POLL_MUTATION
} from './GraphqlQueries';
import {
  parseAccountBindInfo,
  parseAtMeList,
  parseBlacklistUsers,
  parseBookCatalog,
  parseBookDetail,
  parseBookListDetail,
  parseBookListsPage,
  parseBookReviewDetail,
  parseBookReviewList,
  parseCreatedFavoriteGroup,
  parseEditablePost,
  parseFansNoticeList,
  parseFavoriteGroupDetail,
  parseFavoriteGroupOptions,
  parseFavoriteGroups,
  parseForumFullGraphql,
  parseForumPageGraphql,
  parseHomeData,
  parseHotThreads,
  parseLoginResult,
  parseMutationOk,
  parseNewThreadTid,
  parseNoticeCount,
  parseNoticeList,
  parsePmConversationList,
  parsePmMessageList,
  parsePolls,
  parsePunchResult,
  parseQuickSearchUsers,
  parseRateNoticeList,
  parseRateResult,
  parseRelationForums,
  parseRelationUsers,
  parseReplyPost,
  parseSearchBooks,
  parseSearchForums,
  parseSearchThreads,
  parseSearchUsers,
  parseSinglePmMessage,
  parseThreadPageGraphql,
  parseTwoWayLoginResult,
  parseUserAssets,
  parseUserPosts,
  parseUserProfilePage,
  parseUserPunch,
  parseUserThreads,
  parseVerifyCodeKey,
  parseVotePollResult
} from './GraphqlParser';

interface LoginVariables {
  email: string;
  password: string;
}

interface TwoWayLoginVariables {
  twoWay: string;
  code: string;
  serverTime: string;
}

interface ForumPageVariables {
  fid: number;
  page: number;
  action: string;
}

interface ForumIdVariables {
  fid: number;
}

interface FollowForumVariables {
  fid: number;
  follow: boolean;
}

interface ThreadQueryVariables {
  tid: number;
  page?: number;
  pid?: string;
  authorid?: number;
}

interface PollsVariables {
  ids: string[];
}

interface VotePollVariables {
  pollid: string;
  items: number[];
}

interface QuickUserVariables {
  name: string;
}

interface ReplyVariables {
  tid: number;
  content: string;
  pid?: string;
}

interface NewThreadVariables {
  fid: number;
  title: string;
  content: string;
}

interface RatePostVariables {
  tid: number;
  pid: string;
  num: number;
  reason: string;
}

interface ReportPostVariables {
  pid: string;
  tid: number;
  reason: string;
}

interface ReportUserVariables {
  uid: number;
  reason: string;
}

interface BlacklistPageVariables {
  page?: number;
}

interface UserBlockVariables {
  uid: number;
  block: boolean;
  remark: string;
}

interface DateCursorVariables {
  date?: string;
}

interface SearchThreadsVariables {
  text: string;
  sort: string;
  searchAfter?: string;
}

interface SearchKeywordVariables {
  text: string;
}

interface UserPageVariables {
  uid: number;
  page: number;
}

interface UserPostsPageVariables {
  uid: number;
  isDigest: boolean;
  page: number;
}

interface UserUidVariables {
  uid: number;
}

interface FavoriteGroupDetailVariables {
  groupid: number;
  page: number;
}

interface MyFavoriteGroupListVariables {
  tid: number;
  pid: string;
}

interface FavoritePostVariables {
  groupid: number;
  pid: string;
  tid: number;
  undo: boolean;
}

interface CreateFavoriteGroupVariables {
  title: string;
  description: string;
  isPublic: boolean;
}

interface EditFavoriteGroupVariables {
  groupid: number;
  title: string;
  description: string;
  isPublic: boolean;
}

interface DelFavoriteGroupVariables {
  groupid: number;
}

interface BasePostVariables {
  tid: number;
  pid: string;
}

interface EditPostVariables {
  tid: number;
  pid: string;
  content: string;
  title?: string;
}

interface FollowUserVariables {
  uid: number;
  follow: boolean;
}

interface PmConversationDeleteVariables {
  toUid: number;
}

interface PmMessagesVariables {
  uid: number;
  date?: string;
}

interface SendMessageVariables {
  uid: number;
  content: string;
}

interface SendImageMessageVariables {
  uid: number;
  imageKey: string;
}

interface DeleteMessageVariables {
  uid: number;
  id: string;
}

interface ChangeGenderVariables {
  gender: number;
}

interface VerifyTypeVariables {
  type: string;
}

interface VerifyCodeVariables {
  type: string;
  code: string;
}

interface ChangePasswordVariables {
  password: string;
  key: string;
}

interface SendNewEmailVariables {
  email: string;
  key: string;
}

interface ChangeEmailVariables {
  email: string;
  code: string;
  key: string;
}

interface SendNewPhoneVariables {
  phone: string;
  key: string;
}

interface ChangePhoneVariables {
  phone: string;
  code: string;
  key: string;
}

interface BookReviewCursorVariables {
  rid?: number;
}

interface BookCatalogFilter {
  category: string;
  status: string;
  wordRange: string;
}

interface BookCatalogVariables {
  pageSize: number;
  filter: BookCatalogFilter;
  sort: string;
  cursor?: string;
}

interface BookIdVariables {
  bid: number;
}

interface BookReviewsVariables {
  bid: number;
  page: number;
  action: string;
}

interface RateBookVariables {
  bid: number;
  score: number;
}

interface LikeBookReviewVariables {
  rid: number;
  undo: boolean;
}

interface NewBookReviewVariables {
  bid: number;
  content: string;
}

interface GetBookListsVariables {
  page: number;
  pageSize: number;
  sortOrder: string;
  category?: string;
}

interface GetBookListDetailVariables {
  listId: string;
  page: number;
  pageSize: number;
  sortOrder: string;
}

interface BookListIdVariables {
  listId: string;
}

interface PageSizeVariables {
  page: number;
  pageSize: number;
}

export interface BookReviewLikeState {
  likes: number;
  up: boolean;
  down: boolean;
}

/**
 * 龙空数据入口，全部通过官方 GraphQL 获取。
 */
export class LkongApi {
  private static instance: LkongApi = new LkongApi();
  private currentUser: CurrentUser | null = null;
  private authExpiring: boolean = false;

  private constructor() {
    GraphqlClient.getInstance().setOnAuthExpired(() => {
      this.handleAuthExpired();
    });
  }

  private handleAuthExpired(): void {
    this.currentUser = null;
    if (this.authExpiring || !CookieStore.getInstance().hasCookie()) {
      return;
    }
    this.authExpiring = true;
    this.logoutAndClearSession(undefined, false).catch(() => {
    }).finally(() => {
      this.authExpiring = false;
    });
  }

  private resetDirtyFlags(): void {
    AppStorage.setOrCreate(KEY_NOTICE_COUNT_DIRTY, false);
    AppStorage.setOrCreate(KEY_PM_LIST_DIRTY, false);
    AppStorage.setOrCreate(KEY_FORUM_REFRESH_FID, 0);
    AppStorage.setOrCreate(KEY_THREAD_REFRESH_TID, 0);
    AppStorage.setOrCreate(KEY_ASSETS_DIRTY, false);
    AppStorage.setOrCreate(KEY_FAVORITES_DIRTY, false);
    AppStorage.setOrCreate(KEY_BOOK_DATA_DIRTY, false);
  }

  static getInstance(): LkongApi {
    return LkongApi.instance;
  }

  getCachedCurrentUser(): CurrentUser | null {
    return this.currentUser;
  }

  clearCurrentUser(): void {
    this.currentUser = null;
  }

  private bumpSessionEpoch(): void {
    const prev = AppStorage.get<number>(KEY_SESSION_EPOCH);
    AppStorage.setOrCreate(KEY_SESSION_EPOCH, (prev === undefined ? 0 : prev) + 1);
  }

  /**
   * 账号切换或退出登录时统一清理本地状态与脏标记，通知导航栈中所有页面刷新。
   */
  async logoutAndClearSession(context?: common.Context, callServerLogout: boolean = true): Promise<void> {
    if (callServerLogout && CookieStore.getInstance().hasCookie()) {
      try {
        const emptyVars: Record<string, Object> = {};
        await GraphqlClient.getInstance().request('Logout', emptyVars, LOGOUT_MUTATION, true);
      } catch (error) {
        // 服务端登出失败不阻塞本地会话清除。
      }
    }
    if (context !== undefined) {
      await CookieStore.getInstance().ensureInit(context);
      await PunchPrefs.getInstance().ensureInit(context);
      await DraftPrefs.getInstance().ensureInit(context);
      await ForumOrderPrefs.getInstance().ensureInit(context);
      await BlocklistPrefs.getInstance().ensureInit(context);
      await ReadingHistoryPrefs.getInstance().ensureInit(context);
    }
    await CookieStore.getInstance().clearCookie();
    this.currentUser = null;
    await PunchPrefs.getInstance().clearRuntimeState();
    await DraftPrefs.getInstance().clearAll();
    await ForumOrderPrefs.getInstance().clearSearchHistory();
    await BlocklistPrefs.getInstance().clearCloudCache();
    await ReadingHistoryPrefs.getInstance().clearAll();
    this.resetDirtyFlags();
    this.bumpSessionEpoch();
  }

  private async afterLoginSuccess(cookie: string, uid: number, name: string): Promise<void> {
    const prevUid = this.currentUser !== null ? this.currentUser.uid : 0;
    await CookieStore.getInstance().setCookie(cookie);
    if (uid > 0) {
      this.currentUser = {
        uid: uid,
        name: name,
        avatar: ''
      };
    } else {
      this.currentUser = null;
    }
    if (prevUid !== uid) {
      await PunchPrefs.getInstance().clearRuntimeState();
      await BlocklistPrefs.getInstance().clearCloudCache();
      if (prevUid > 0) {
        await ReadingHistoryPrefs.getInstance().clearAll();
      }
    }
    this.resetDirtyFlags();
    this.bumpSessionEpoch();
  }

  async login(email: string, password: string): Promise<LoginResult> {
    const loginVariables: LoginVariables = {
      email: email,
      password: password
    };
    const opts: GraphqlRequestOptions = { skipAuthCookie: true };
    const result = await GraphqlClient.getInstance().request(
      'Login',
      loginVariables,
      LOGIN_MUTATION,
      false,
      opts
    );

    const login = parseLoginResult(result.data);
    if (login.twoWay.length > 0) {
      return login;
    }

    const cookie = extractEggSession(result.cookies);
    if (cookie.length === 0) {
      throw new ApiError(ErrorKind.AUTH, '登录成功但未获取到会话 Cookie，请稍后重试。');
    }

    await this.afterLoginSuccess(cookie, login.uid, login.name);
    return login;
  }

  async twoWayLogin(twoWay: string, code: string, serverTime: string): Promise<LoginResult> {
    const variables: TwoWayLoginVariables = {
      twoWay: twoWay,
      code: code,
      serverTime: serverTime
    };
    const opts: GraphqlRequestOptions = { skipAuthCookie: true };
    const result = await GraphqlClient.getInstance().request(
      'TwoWayLogin',
      variables,
      TWO_WAY_LOGIN_MUTATION,
      false,
      opts
    );

    const login = parseTwoWayLoginResult(result.data);
    const cookie = extractEggSession(result.cookies);
    if (cookie.length === 0) {
      throw new ApiError(ErrorKind.AUTH, '二次验证成功但未获取到会话 Cookie，请稍后重试。');
    }

    await this.afterLoginSuccess(cookie, login.uid, login.name);
    return login;
  }

  /**
   * 通过外部粘贴的 Cookie 验证并导入登录态：先提取 EGG_SESS 并在不覆盖原有会话的情况下探测，
   * 仅验证有效后再原子切换会话，避免失败销毁原有登录态。
   */
  async importCookieAndVerify(rawCookie: string): Promise<CurrentUser> {
    const normalized = normalizeCookie(rawCookie);
    const eggCookie = extractEggSession(normalized);
    if (eggCookie.length === 0) {
      throw new ApiError(ErrorKind.AUTH, '未在输入内容中找到有效的 EGG_SESS 会话令牌。');
    }
    try {
      const home = await this.getHomeData(undefined, eggCookie);
      if (home.me.uid <= 0) {
        throw new ApiError(ErrorKind.AUTH, '该 Cookie 无效或已过期，请检查后重试。');
      }
      await this.afterLoginSuccess(eggCookie, home.me.uid, home.me.name);
      this.currentUser = home.me;
      return home.me;
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      throw new ApiError(ErrorKind.AUTH, 'Cookie 验证失败，请检查格式与网络。');
    }
  }

  /**
   * GetMe 在未登录时也能返回 commonNavbars；登录后同时返回当前用户信息 me。
   * 对比请求前后的 KEY_SESSION_EPOCH，既允许滑动续期写入新 EGG_SESS，又能防止并发换号/登出误写 currentUser。
   */
  async getHomeData(shouldContinue?: () => boolean, overrideCookie?: string): Promise<HomeData> {
    const rawBefore = AppStorage.get<number>(KEY_SESSION_EPOCH);
    const epochBefore = rawBefore === undefined ? 0 : rawBefore;
    const emptyVariables: Record<string, Object> = {};
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue, overrideCookie: overrideCookie };
    const result = await GraphqlClient.getInstance().request(
      'GetMe',
      emptyVariables,
      GET_ME_QUERY,
      false,
      opts
    );
    const home = parseHomeData(result.data);
    if (overrideCookie === undefined || overrideCookie.length === 0) {
      const rawAfter = AppStorage.get<number>(KEY_SESSION_EPOCH);
      const epochAfter = rawAfter === undefined ? 0 : rawAfter;
      if (epochBefore === epochAfter) {
        if (home.me.uid > 0 && CookieStore.getInstance().hasCookie()) {
          this.currentUser = home.me;
        } else {
          this.currentUser = null;
        }
      }
    }
    return home;
  }

  async ensureCurrentUser(): Promise<CurrentUser> {
    if (!CookieStore.getInstance().hasCookie()) {
      throw new ApiError(ErrorKind.AUTH, '请先登录。');
    }
    if (this.currentUser !== null && this.currentUser.uid > 0) {
      return this.currentUser;
    }
    const home = await this.getHomeData();
    if (home.me.uid <= 0) {
      throw new ApiError(ErrorKind.AUTH, '登录态已失效，请重新登录。');
    }
    return home.me;
  }

  async getUserPunch(shouldContinue?: () => boolean): Promise<PunchInfo> {
    const emptyVariables: Record<string, Object> = {};
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetUserPunch',
      emptyVariables,
      GET_USER_PUNCH_QUERY,
      true,
      opts
    );
    return parseUserPunch(result.data);
  }

  async getMyAssets(uid: number = 0, shouldContinue?: () => boolean): Promise<UserAssets> {
    const variables: UserUidVariables = { uid: uid > 0 ? uid : 0 };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetUserAssets',
      variables,
      GET_USER_ASSETS_QUERY,
      true,
      opts
    );
    return parseUserAssets(result.data);
  }

  async punch(): Promise<PunchInfo> {
    const emptyVariables: Record<string, Object> = {};
    const result = await GraphqlClient.getInstance().request(
      'Punch',
      emptyVariables,
      PUNCH_MUTATION,
      true
    );
    return parsePunchResult(result.data);
  }

  async getHotThreads(shouldContinue?: () => boolean): Promise<HotThread[]> {
    const emptyVariables: Record<string, Object> = {};
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewHotThreads',
      emptyVariables,
      VIEW_HOT_THREADS_QUERY,
      true,
      opts
    );
    return parseHotThreads(result.data);
  }

  async getForumHotThreads(fid: number, shouldContinue?: () => boolean): Promise<HotThread[]> {
    const variables: ForumIdVariables = { fid: fid };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewForumHotThreads',
      variables,
      VIEW_FORUM_HOT_THREADS_QUERY,
      true,
      opts
    );
    return parseHotThreads(result.data);
  }

  /**
   * 完整版块首屏查询：返回版块信息（含关注态、粉丝/帖子统计）、真实置顶帖与帖子列表。
   */
  async getForumFullPage(
    fid: number,
    page: number,
    action: string = '',
    shouldContinue?: () => boolean
  ): Promise<ForumPageData> {
    const safePage = page < 1 ? 1 : page;
    const variables: ForumPageVariables = {
      fid: fid,
      page: safePage,
      action: action
    };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewForum',
      variables,
      VIEW_FORUM_FULL_QUERY,
      true,
      opts
    );
    return parseForumFullGraphql(result.data, fid, safePage);
  }

  async getForumThreads(
    fid: number,
    page: number,
    action: string = '',
    shouldContinue?: () => boolean
  ): Promise<ForumPageData> {
    const safePage = page < 1 ? 1 : page;
    const forumVariables: ForumPageVariables = {
      fid: fid,
      page: safePage,
      action: action
    };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewForumPage',
      forumVariables,
      VIEW_FORUM_PAGE_QUERY,
      true,
      opts
    );
    const threads = parseForumPageGraphql(result.data);
    let forumName = '';
    for (const item of threads) {
      if (item.forumName.length > 0) {
        forumName = item.forumName;
        break;
      }
    }
    return {
      forumName: forumName,
      forumInfo: null,
      topThreads: [],
      threads: threads,
      page: safePage
    };
  }

  async followForum(fid: number, follow: boolean): Promise<boolean> {
    const variables: FollowForumVariables = {
      fid: fid,
      follow: follow
    };
    const result = await GraphqlClient.getInstance().request(
      'FollowForum',
      variables,
      FOLLOW_FORUM_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'followForum');
  }

  async getThreadDetail(
    tid: number,
    page: number,
    authorId: number = 0,
    targetPid: string = '',
    shouldContinue?: () => boolean
  ): Promise<ThreadPageData> {
    const safePage = page < 1 ? 1 : page;
    const threadVariables: ThreadQueryVariables = { tid: tid };
    if (targetPid.length > 0) {
      threadVariables.pid = targetPid;
    } else {
      threadVariables.page = safePage;
    }
    if (authorId > 0) {
      threadVariables.authorid = authorId;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewThread',
      threadVariables,
      VIEW_THREAD_QUERY,
      true,
      opts
    );
    return parseThreadPageGraphql(result.data, tid, safePage, authorId, targetPid);
  }

  async getPolls(ids: string[], shouldContinue?: () => boolean): Promise<PollItem[]> {
    if (ids.length === 0) {
      return [];
    }
    const variables: PollsVariables = { ids: ids };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetPolls',
      variables,
      POLLS_QUERY,
      true,
      opts
    );
    return parsePolls(result.data);
  }

  async votePoll(pollId: string, selectedIndices: number[]): Promise<PollItem> {
    const variables: VotePollVariables = {
      pollid: pollId,
      items: selectedIndices
    };
    const result = await GraphqlClient.getInstance().request(
      'VotePoll',
      variables,
      VOTE_POLL_MUTATION,
      true
    );
    const parsed = parseVotePollResult(result.data);
    if (parsed === null) {
      throw new ApiError(ErrorKind.PARSE, '投票结果解析失败，请刷新查看。');
    }
    return parsed;
  }

  async quickSearchUsers(name: string, shouldContinue?: () => boolean): Promise<QuickUserItem[]> {
    const trimmed = name.trim();
    if (trimmed.length === 0) {
      return [];
    }
    const variables: QuickUserVariables = { name: trimmed };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'QuickSearchUser',
      variables,
      QUICK_SEARCH_USER_QUERY,
      true,
      opts
    );
    return parseQuickSearchUsers(result.data);
  }

  async searchThreads(
    text: string,
    sort: string,
    searchAfter: string = '',
    shouldContinue?: () => boolean
  ): Promise<SearchThreadsResult> {
    const variables: SearchThreadsVariables = { text: text, sort: sort };
    if (searchAfter.length > 0) {
      variables.searchAfter = searchAfter;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'SearchThreads',
      variables,
      SEARCH_THREADS_QUERY,
      true,
      opts
    );
    return parseSearchThreads(result.data);
  }

  async searchForums(text: string, shouldContinue?: () => boolean): Promise<SearchForumItem[]> {
    const variables: SearchKeywordVariables = { text: text };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'SearchForums',
      variables,
      SEARCH_FORUMS_QUERY,
      true,
      opts
    );
    return parseSearchForums(result.data);
  }

  async searchUsers(text: string, shouldContinue?: () => boolean): Promise<SearchUserItem[]> {
    const variables: SearchKeywordVariables = { text: text };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'SearchUsers',
      variables,
      SEARCH_USERS_QUERY,
      true,
      opts
    );
    return parseSearchUsers(result.data);
  }

  async searchBooks(text: string, shouldContinue?: () => boolean): Promise<BookSummary[]> {
    const variables: SearchKeywordVariables = { text: text };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'SearchBooks',
      variables,
      SEARCH_BOOKS_QUERY,
      true,
      opts
    );
    return parseSearchBooks(result.data);
  }

  async getUserProfilePage(uid: number, page: number = 1, shouldContinue?: () => boolean): Promise<UserProfilePageData> {
    const safePage = page < 1 ? 1 : page;
    let targetUid = uid;
    if (targetUid <= 0) {
      const me = await this.ensureCurrentUser();
      targetUid = me.uid;
    }
    const variables: UserPageVariables = { uid: targetUid, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewUserProfilePage',
      variables,
      VIEW_USER_PROFILE_PAGE_QUERY,
      true,
      opts
    );
    return parseUserProfilePage(result.data, targetUid, safePage);
  }

  async getUserThreads(uid: number, page: number, shouldContinue?: () => boolean): Promise<ThreadSummary[]> {
    const safePage = page < 1 ? 1 : page;
    let targetUid = uid;
    if (targetUid <= 0) {
      const me = await this.ensureCurrentUser();
      targetUid = me.uid;
    }
    const variables: UserPageVariables = { uid: targetUid, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewUserThreadsPage',
      variables,
      VIEW_USER_THREADS_PAGE_QUERY,
      true,
      opts
    );
    return parseUserThreads(result.data);
  }

  async getUserPosts(
    uid: number,
    page: number,
    isDigest: boolean = false,
    shouldContinue?: () => boolean
  ): Promise<UserPostItem[]> {
    const safePage = page < 1 ? 1 : page;
    let targetUid = uid;
    if (targetUid <= 0) {
      const me = await this.ensureCurrentUser();
      targetUid = me.uid;
    }
    const variables: UserPostsPageVariables = { uid: targetUid, isDigest: isDigest, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewUserContentsPage',
      variables,
      VIEW_USER_POSTS_PAGE_QUERY,
      true,
      opts
    );
    return parseUserPosts(result.data);
  }

  async getUserFansList(uid: number, page: number, shouldContinue?: () => boolean): Promise<RelationUserItem[]> {
    const safePage = page < 1 ? 1 : page;
    const variables: UserPageVariables = { uid: uid, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewFansList',
      variables,
      VIEW_FANS_LIST_QUERY,
      true,
      opts
    );
    return parseRelationUsers(result.data, 'fansList');
  }

  async getUserFollowList(uid: number, page: number, shouldContinue?: () => boolean): Promise<RelationUserItem[]> {
    const safePage = page < 1 ? 1 : page;
    const variables: UserPageVariables = { uid: uid, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewFollowList',
      variables,
      VIEW_FOLLOW_LIST_QUERY,
      true,
      opts
    );
    return parseRelationUsers(result.data, 'followList');
  }

  async getUserFollowForumList(uid: number, page: number, shouldContinue?: () => boolean): Promise<RelationForumItem[]> {
    const safePage = page < 1 ? 1 : page;
    const variables: UserPageVariables = { uid: uid, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewFollowForumList',
      variables,
      VIEW_FOLLOW_FORUM_LIST_QUERY,
      true,
      opts
    );
    return parseRelationForums(result.data);
  }

  async getUserFavoriteGroups(uid: number, shouldContinue?: () => boolean): Promise<FavoriteGroup[]> {
    let targetUid = uid;
    if (targetUid <= 0) {
      const me = await this.ensureCurrentUser();
      targetUid = me.uid;
    }
    const variables: UserUidVariables = { uid: targetUid };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewUserFavoriteGroups',
      variables,
      VIEW_USER_FAVORITE_GROUPS_QUERY,
      true,
      opts
    );
    return parseFavoriteGroups(result.data);
  }

  async getFavoriteGroupDetail(
    groupId: number,
    page: number,
    shouldContinue?: () => boolean
  ): Promise<FavoriteGroupDetailData> {
    const safePage = page < 1 ? 1 : page;
    const variables: FavoriteGroupDetailVariables = { groupid: groupId, page: safePage };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewFavoriteGroup',
      variables,
      VIEW_FAVORITE_GROUP_DETAIL_QUERY,
      true,
      opts
    );
    return parseFavoriteGroupDetail(result.data, safePage);
  }

  async getMyFavoriteGroupList(tid: number, pid: string): Promise<FavoriteGroupOption[]> {
    const variables: MyFavoriteGroupListVariables = { tid: tid, pid: pid };
    const result = await GraphqlClient.getInstance().request(
      'MyFavoriteGroupList',
      variables,
      MY_FAVORITE_GROUP_LIST_QUERY,
      true
    );
    return parseFavoriteGroupOptions(result.data);
  }

  async favoritePost(groupId: number, tid: number, pid: string, undo: boolean): Promise<boolean> {
    const variables: FavoritePostVariables = {
      groupid: groupId,
      pid: pid,
      tid: tid,
      undo: undo
    };
    const result = await GraphqlClient.getInstance().request(
      'FavoritePost',
      variables,
      FAVORITE_POST_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'favoritePost');
  }

  async createFavoriteGroup(title: string, description: string, isPublic: boolean): Promise<FavoriteGroupOption> {
    const variables: CreateFavoriteGroupVariables = {
      title: title,
      description: description,
      isPublic: isPublic
    };
    const result = await GraphqlClient.getInstance().request(
      'CreateFavoriteGroup',
      variables,
      CREATE_FAVORITE_GROUP_MUTATION,
      true
    );
    return parseCreatedFavoriteGroup(result.data);
  }

  async editFavoriteGroup(
    groupId: number,
    title: string,
    description: string,
    isPublic: boolean
  ): Promise<boolean> {
    const variables: EditFavoriteGroupVariables = {
      groupid: groupId,
      title: title,
      description: description,
      isPublic: isPublic
    };
    const result = await GraphqlClient.getInstance().request(
      'EditFavoriteGroup',
      variables,
      EDIT_FAVORITE_GROUP_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'editFavoriteGroup');
  }

  async deleteFavoriteGroup(groupId: number): Promise<boolean> {
    const variables: DelFavoriteGroupVariables = { groupid: groupId };
    const result = await GraphqlClient.getInstance().request(
      'DelFavoriteGroup',
      variables,
      DEL_FAVORITE_GROUP_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'delFavoriteGroup');
  }

  async replyThread(
    tid: number,
    contentJson: string,
    quotePid: string = '',
    threadAuthorId: number = 0
  ): Promise<PostItem> {
    const variables: ReplyVariables = { tid: tid, content: contentJson };
    if (quotePid.length > 0) {
      variables.pid = quotePid;
    }
    const result = await GraphqlClient.getInstance().request(
      'Reply',
      variables,
      REPLY_THREAD_MUTATION,
      true
    );
    const post = parseReplyPost(result.data, threadAuthorId);
    if (post.pid.length === 0) {
      throw new ApiError(ErrorKind.PARSE, '回帖结果解析失败，请刷新帖子确认是否已发送。');
    }
    return post;
  }

  async createThread(fid: number, title: string, contentJson: string): Promise<number> {
    const variables: NewThreadVariables = {
      fid: fid,
      title: title,
      content: contentJson
    };
    const result = await GraphqlClient.getInstance().request(
      'NewThread',
      variables,
      NEW_THREAD_MUTATION,
      true
    );
    const tid = parseNewThreadTid(result.data);
    if (tid <= 0) {
      throw new ApiError(ErrorKind.PARSE, '发帖结果未返回有效主题 ID，请返回版块刷新查看。');
    }
    return tid;
  }

  async ratePost(tid: number, pid: string, num: number, reason: string): Promise<PostRateItem> {
    const variables: RatePostVariables = {
      tid: tid,
      pid: pid,
      num: num,
      reason: reason
    };
    const result = await GraphqlClient.getInstance().request(
      'Rate',
      variables,
      RATE_POST_MUTATION,
      true
    );
    const parsed = parseRateResult(result.data);
    if (parsed === null) {
      throw new ApiError(ErrorKind.PARSE, '评分结果解析失败，请刷新楼层确认。');
    }
    return parsed;
  }

  async reportPost(tid: number, pid: string, reason: string): Promise<boolean> {
    const variables: ReportPostVariables = { tid: tid, pid: pid, reason: reason };
    const result = await GraphqlClient.getInstance().request(
      'CreateReportPost',
      variables,
      REPORT_POST_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'createReportPost');
  }

  async reportUser(uid: number, reason: string): Promise<boolean> {
    const variables: ReportUserVariables = { uid: uid, reason: reason };
    const result = await GraphqlClient.getInstance().request(
      'CreateReportUser',
      variables,
      REPORT_USER_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'createReportUser');
  }

  async getUserBlacklist(page: number = 1): Promise<BlacklistUserItem[]> {
    const safePage = page < 1 ? 1 : page;
    const rawBefore = AppStorage.get<number>(KEY_SESSION_EPOCH);
    const epochBefore = rawBefore === undefined ? 0 : rawBefore;
    const variables: BlacklistPageVariables = { page: safePage };
    const result = await GraphqlClient.getInstance().request(
      'GetBlackList',
      variables,
      GET_BLACKLIST_QUERY,
      true
    );
    const list = parseBlacklistUsers(result.data);
    const rawAfter = AppStorage.get<number>(KEY_SESSION_EPOCH);
    const epochAfter = rawAfter === undefined ? 0 : rawAfter;
    if (epochBefore === epochAfter && CookieStore.getInstance().hasCookie()) {
      if (safePage === 1) {
        BlocklistPrefs.getInstance().replaceCloudBlockedUsers(list).catch(() => {
        });
      } else if (list.length > 0) {
        BlocklistPrefs.getInstance().mergeCloudBlockedUsers(list).catch(() => {
        });
      }
    }
    return list;
  }

  async blockUser(uid: number, block: boolean, remark: string = '', userName: string = '', avatarUrl: string = ''): Promise<boolean> {
    const variables: UserBlockVariables = { uid: uid, block: block, remark: remark };
    const result = await GraphqlClient.getInstance().request(
      'UserBlock',
      variables,
      USER_BLOCK_MUTATION,
      true
    );
    const ok = parseMutationOk(result.data, 'userBlock');
    if (ok) {
      await BlocklistPrefs.getInstance().setUserBlockedLocal({
        uid: uid,
        name: userName.length > 0 ? userName : `用户 #${uid}`,
        avatarUrl: avatarUrl,
        dateline: String(Date.now()),
        remark: remark
      }, block);
    }
    return ok;
  }

  async deleteBlacklistUser(uid: number): Promise<boolean> {
    const variables: UserUidVariables = { uid: uid };
    const result = await GraphqlClient.getInstance().request(
      'DeleteBlack',
      variables,
      DELETE_BLACK_MUTATION,
      true
    );
    const ok = parseMutationOk(result.data, 'deleteBlack');
    if (ok) {
      await BlocklistPrefs.getInstance().setUserBlockedLocal({
        uid: uid,
        name: '',
        avatarUrl: '',
        dateline: '',
        remark: ''
      }, false);
    }
    return ok;
  }

  async uploadImageBytes(
    data: ArrayBuffer,
    fileName: string,
    contentType: string,
    shouldContinue?: () => boolean
  ): Promise<UploadedImage> {
    const response = await HttpClient.getInstance().uploadImage(
      AppConfig.UPLOAD_URL,
      data,
      fileName,
      contentType,
      shouldContinue
    );
    let parsed: Record<string, Object> = {};
    try {
      parsed = asRecord(JSON.parse(response.body) as Object);
    } catch (error) {
      if (response.statusCode === 401) {
        this.handleAuthExpired();
        throw new ApiError(ErrorKind.AUTH, '登录态已失效，请重新登录后再上传图片。', response.statusCode);
      }
      if (response.statusCode !== 200) {
        throw new ApiError(ErrorKind.HTTP, `图片上传失败（HTTP ${response.statusCode}）`, response.statusCode);
      }
      throw new ApiError(ErrorKind.PARSE, '图片上传返回数据无法解析。');
    }

    const errMsg = pickString(parsed, ['error']);
    if (errMsg.length > 0) {
      const normalized = errMsg.toLowerCase();
      if (
        normalized.includes('not login') ||
        normalized.includes('unauthorized') ||
        errMsg.includes('未登录') ||
        errMsg.includes('请先登录') ||
        errMsg.includes('登录')
      ) {
        this.handleAuthExpired();
        throw new ApiError(ErrorKind.AUTH, '登录态已失效，请重新登录后再上传图片。', response.statusCode);
      }
      throw new ApiError(ErrorKind.HTTP, errMsg, response.statusCode);
    }

    const key = pickString(parsed, ['key']);
    if (key.length === 0) {
      throw new ApiError(ErrorKind.PARSE, '图床未返回有效图片 key。');
    }
    return {
      key: key,
      width: pickNumber(parsed, ['width']),
      height: pickNumber(parsed, ['height'])
    };
  }

  async getNoticeCount(shouldContinue?: () => boolean): Promise<NoticeCount> {
    const emptyVariables: Record<string, Object> = {};
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetNoticeCount',
      emptyVariables,
      GET_NOTICE_COUNT_QUERY,
      true,
      opts
    );
    return parseNoticeCount(result.data);
  }

  private buildDateVariables(date: string): DateCursorVariables {
    const vars: DateCursorVariables = {};
    if (date.length > 0) {
      vars.date = date;
    }
    return vars;
  }

  async getNotices(date: string = '', shouldContinue?: () => boolean): Promise<NoticeListResult> {
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewNotices',
      this.buildDateVariables(date),
      VIEW_NOTICES_QUERY,
      true,
      opts
    );
    return parseNoticeList(result.data);
  }

  async getAtMe(date: string = '', shouldContinue?: () => boolean): Promise<AtMeListResult> {
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewAtMe',
      this.buildDateVariables(date),
      VIEW_ATME_QUERY,
      true,
      opts
    );
    return parseAtMeList(result.data);
  }

  async getRateNotices(date: string = '', shouldContinue?: () => boolean): Promise<RateNoticeListResult> {
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewRateNotice',
      this.buildDateVariables(date),
      VIEW_RATE_NOTICE_QUERY,
      true,
      opts
    );
    return parseRateNoticeList(result.data);
  }

  async getFansNotices(date: string = '', shouldContinue?: () => boolean): Promise<FanNoticeListResult> {
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewFansNotice',
      this.buildDateVariables(date),
      VIEW_FANS_NOTICE_QUERY,
      true,
      opts
    );
    return parseFansNoticeList(result.data);
  }

  async getPostForEdit(tid: number, pid: string): Promise<EditablePostData> {
    const variables: BasePostVariables = { tid: tid, pid: pid };
    const result = await GraphqlClient.getInstance().request(
      'BasePost',
      variables,
      BASE_POST_QUERY,
      true
    );
    return parseEditablePost(result.data, tid, pid);
  }

  async editPost(tid: number, pid: string, contentJson: string, title?: string): Promise<boolean> {
    const variables: EditPostVariables = {
      tid: tid,
      pid: pid,
      content: contentJson
    };
    if (title !== undefined && title.length > 0) {
      variables.title = title;
    }
    const result = await GraphqlClient.getInstance().request(
      'EditPost',
      variables,
      EDIT_POST_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'editPost');
  }

  async followUser(uid: number, follow: boolean): Promise<boolean> {
    const variables: FollowUserVariables = { uid: uid, follow: follow };
    const result = await GraphqlClient.getInstance().request(
      'FollowUser',
      variables,
      FOLLOW_USER_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'followUser');
  }

  async getPmConversations(date: string = '', shouldContinue?: () => boolean): Promise<PmConversationListResult> {
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewLastUsersMessages',
      this.buildDateVariables(date),
      VIEW_LAST_USERS_MESSAGES_QUERY,
      true,
      opts
    );
    return parsePmConversationList(result.data);
  }

  async deletePmConversation(toUid: number): Promise<boolean> {
    const variables: PmConversationDeleteVariables = { toUid: toUid };
    const result = await GraphqlClient.getInstance().request(
      'DelUserMessage',
      variables,
      DEL_USER_MESSAGE_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'delUserMessage');
  }

  async getPmMessages(uid: number, date: string = '', shouldContinue?: () => boolean): Promise<PmMessageListResult> {
    const variables: PmMessagesVariables = date.length > 0 ? { uid: uid, date: date } : { uid: uid };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewUserMessages',
      variables,
      VIEW_USER_MESSAGES_QUERY,
      true,
      opts
    );
    return parsePmMessageList(result.data);
  }

  async sendPmText(uid: number, content: string): Promise<PmMessageItem> {
    const variables: SendMessageVariables = { uid: uid, content: content };
    const result = await GraphqlClient.getInstance().request(
      'SendMessage',
      variables,
      SEND_MESSAGE_MUTATION,
      true
    );
    const parsed = parseSinglePmMessage(result.data, 'sendMessage');
    if (parsed === null) {
      throw new ApiError(ErrorKind.PARSE, '私信发送结果解析失败，请刷新查看。');
    }
    return parsed;
  }

  async sendPmImage(uid: number, imageKey: string): Promise<PmMessageItem> {
    const variables: SendImageMessageVariables = { uid: uid, imageKey: imageKey };
    const result = await GraphqlClient.getInstance().request(
      'SendImageMessage',
      variables,
      SEND_IMAGE_MESSAGE_MUTATION,
      true
    );
    const parsed = parseSinglePmMessage(result.data, 'sendImageMessage');
    if (parsed === null) {
      throw new ApiError(ErrorKind.PARSE, '图片私信发送结果解析失败，请刷新查看。');
    }
    return parsed;
  }

  async deletePmMessage(uid: number, messageId: string): Promise<boolean> {
    const variables: DeleteMessageVariables = { uid: uid, id: messageId };
    const result = await GraphqlClient.getInstance().request(
      'DelMessage',
      variables,
      DEL_MESSAGE_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'delMessage');
  }

  // ========== 账号安全与资料设置 ==========

  async getMyAccountBindInfo(): Promise<AccountBindInfo> {
    const emptyVars: Record<string, Object> = {};
    const result = await GraphqlClient.getInstance().request(
      'MyPhone',
      emptyVars,
      MY_ACCOUNT_INFO_QUERY,
      true
    );
    return parseAccountBindInfo(result.data);
  }

  async changeGender(gender: number): Promise<boolean> {
    const variables: ChangeGenderVariables = { gender: gender };
    const result = await GraphqlClient.getInstance().request(
      'ChangeGender',
      variables,
      CHANGE_GENDER_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'changeGender');
  }

  async sendIdentityVerifyCode(type: string): Promise<boolean> {
    const variables: VerifyTypeVariables = { type: type };
    const result = await GraphqlClient.getInstance().request(
      'SendVerifyCode',
      variables,
      SEND_VERIFY_CODE_QUERY,
      true
    );
    return parseMutationOk(result.data, 'verficationCode');
  }

  async verifyIdentityCode(type: string, code: string): Promise<string> {
    const variables: VerifyCodeVariables = { type: type, code: code };
    const result = await GraphqlClient.getInstance().request(
      'VerifyCode',
      variables,
      VERIFY_CODE_MUTATION,
      true
    );
    const key = parseVerifyCodeKey(result.data);
    if (key.length === 0) {
      throw new ApiError(ErrorKind.HTTP, '身份验证未通过，请检查验证码。');
    }
    return key;
  }

  async changePassword(password: string, key: string): Promise<boolean> {
    const variables: ChangePasswordVariables = { password: password, key: key };
    const result = await GraphqlClient.getInstance().request(
      'ChangePassword',
      variables,
      CHANGE_PASSWORD_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'changePsaaword');
  }

  async sendNewEmailCode(email: string, key: string): Promise<boolean> {
    const variables: SendNewEmailVariables = { email: email, key: key };
    const result = await GraphqlClient.getInstance().request(
      'SendNewEmailCode',
      variables,
      SEND_NEW_EMAIL_CODE_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'sendNewEmailCode');
  }

  async changeUserEmail(email: string, code: string, key: string): Promise<boolean> {
    const variables: ChangeEmailVariables = { email: email, code: code, key: key };
    const result = await GraphqlClient.getInstance().request(
      'ChangeUserEmail',
      variables,
      CHANGE_USER_EMAIL_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'changeUserEmail');
  }

  async sendNewPhoneCode(phone: string, key: string): Promise<boolean> {
    const variables: SendNewPhoneVariables = { phone: phone, key: key };
    const result = await GraphqlClient.getInstance().request(
      'SendNewPhoneCode',
      variables,
      SEND_NEW_PHONE_CODE_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'sendNewPhoneCode');
  }

  async changeUserPhone(phone: string, code: string, key: string): Promise<boolean> {
    const variables: ChangePhoneVariables = { phone: phone, code: code, key: key };
    const result = await GraphqlClient.getInstance().request(
      'ChangeUserPhone',
      variables,
      CHANGE_USER_PHONE_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'changeUserPhone');
  }

  // ========== 书评 / 书单 / 书库模块 ==========

  async getRecommendBookReviews(cursorRid: number = 0, shouldContinue?: () => boolean): Promise<BookReviewListResult> {
    const variables: BookReviewCursorVariables = {};
    if (cursorRid > 0) {
      variables.rid = cursorRid;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ListRecommendBookReviews',
      variables,
      LIST_RECOMMEND_BOOK_REVIEWS_QUERY,
      true,
      opts
    );
    return parseBookReviewList(result.data, 'listRecommendBookReviews');
  }

  async getLatestBookReviews(cursorRid: number = 0, shouldContinue?: () => boolean): Promise<BookReviewListResult> {
    const variables: BookReviewCursorVariables = {};
    if (cursorRid > 0) {
      variables.rid = cursorRid;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ListBookReviews',
      variables,
      LIST_BOOK_REVIEWS_QUERY,
      true,
      opts
    );
    return parseBookReviewList(result.data, 'listBookReviews');
  }

  async getBookCatalog(
    category: string,
    status: string,
    wordRange: string,
    sort: string,
    cursor: string = '',
    shouldContinue?: () => boolean
  ): Promise<BookCatalogResult> {
    const filter: BookCatalogFilter = {
      category: category,
      status: status,
      wordRange: wordRange
    };
    const variables: BookCatalogVariables = {
      pageSize: 20,
      filter: filter,
      sort: sort
    };
    if (cursor.length > 0) {
      variables.cursor = cursor;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewBookList',
      variables,
      VIEW_BOOK_CATALOG_QUERY,
      true,
      opts
    );
    return parseBookCatalog(result.data);
  }

  async getBookDetail(bid: number, shouldContinue?: () => boolean): Promise<BookDetailData> {
    const variables: BookIdVariables = { bid: bid };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'BookDetail',
      variables,
      BOOK_DETAIL_QUERY,
      true,
      opts
    );
    return parseBookDetail(result.data);
  }

  async getBookReviews(
    bid: number,
    page: number,
    action: string = 'new',
    shouldContinue?: () => boolean
  ): Promise<BookReviewListResult> {
    const safePage = page < 1 ? 1 : page;
    const variables: BookReviewsVariables = { bid: bid, page: safePage, action: action };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'BookReviews',
      variables,
      BOOK_REVIEWS_QUERY,
      true,
      opts
    );
    return parseBookReviewList(result.data, 'bookReviews');
  }

  async rateBook(bid: number, score: number): Promise<boolean> {
    const variables: RateBookVariables = { bid: bid, score: score };
    const result = await GraphqlClient.getInstance().request(
      'RateBook',
      variables,
      RATE_BOOK_MUTATION,
      true
    );
    return parseMutationOk(result.data, 'rateBook');
  }

  async likeBookReview(rid: number, undo: boolean): Promise<BookReviewLikeState> {
    const variables: LikeBookReviewVariables = { rid: rid, undo: undo };
    const result = await GraphqlClient.getInstance().request(
      'LikeBookReview',
      variables,
      LIKE_BOOK_REVIEW_MUTATION,
      true
    );
    const box = pickObject(asRecord(result.data), ['likeBookReview']);
    return {
      likes: pickNumber(box, ['likes']),
      up: pickBoolean(box, ['up']),
      down: pickBoolean(box, ['down'])
    };
  }

  async dislikeBookReview(rid: number, undo: boolean): Promise<BookReviewLikeState> {
    const variables: LikeBookReviewVariables = { rid: rid, undo: undo };
    const result = await GraphqlClient.getInstance().request(
      'DislikeBookReview',
      variables,
      DISLIKE_BOOK_REVIEW_MUTATION,
      true
    );
    const box = pickObject(asRecord(result.data), ['dislikeBookReview']);
    return {
      likes: -1,
      up: pickBoolean(box, ['up']),
      down: pickBoolean(box, ['down'])
    };
  }

  async createBookReview(bid: number, contentJson: string): Promise<number> {
    const variables: NewBookReviewVariables = { bid: bid, content: contentJson };
    const result = await GraphqlClient.getInstance().request(
      'NewBookReview',
      variables,
      NEW_BOOK_REVIEW_MUTATION,
      true
    );
    const box = pickObject(asRecord(result.data), ['newBookReview']);
    const rid = pickNumber(box, ['rid']);
    if (rid <= 0) {
      throw new ApiError(ErrorKind.PARSE, '发表书评未返回有效 ID，请刷新查看。');
    }
    return rid;
  }

  async getBookReviewDetail(
    rid: number,
    page: number = 1,
    targetPid: string = '',
    shouldContinue?: () => boolean
  ): Promise<BookReviewDetailData> {
    const safePage = page < 1 ? 1 : page;
    const variables: ThreadQueryVariables = { tid: rid };
    if (targetPid.length > 0) {
      variables.pid = targetPid;
    } else {
      variables.page = safePage;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewBookReview',
      variables,
      VIEW_BOOK_REVIEW_QUERY,
      true,
      opts
    );
    return parseBookReviewDetail(result.data, rid, safePage);
  }

  async getBookLists(
    page: number,
    sortOrder: string = 'DEFAULT',
    category: string = '',
    shouldContinue?: () => boolean
  ): Promise<BookListPageResult> {
    const safePage = page < 1 ? 1 : page;
    const variables: GetBookListsVariables = {
      page: safePage,
      pageSize: 20,
      sortOrder: sortOrder
    };
    if (category.length > 0) {
      variables.category = category;
    }
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetBookLists',
      variables,
      GET_BOOK_LISTS_QUERY,
      true,
      opts
    );
    return parseBookListsPage(result.data, 'getBookLists');
  }

  async getBookListDetail(
    listId: string,
    page: number = 1,
    sortOrder: string = 'ADDED_DESC',
    shouldContinue?: () => boolean
  ): Promise<BookListDetailData> {
    const safePage = page < 1 ? 1 : page;
    const variables: GetBookListDetailVariables = {
      listId: listId,
      page: safePage,
      pageSize: 20,
      sortOrder: sortOrder
    };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetBookListWithBooks',
      variables,
      GET_BOOK_LIST_DETAIL_QUERY,
      true,
      opts
    );
    return parseBookListDetail(result.data, safePage);
  }

  async toggleFavoriteBookList(listId: string, favorite: boolean): Promise<boolean> {
    const variables: BookListIdVariables = { listId: listId };
    if (favorite) {
      const result = await GraphqlClient.getInstance().request(
        'FavoriteBookList',
        variables,
        FAVORITE_BOOK_LIST_MUTATION,
        true
      );
      return parseMutationOk(result.data, 'favoriteBookList');
    } else {
      const result = await GraphqlClient.getInstance().request(
        'UnfavoriteBookList',
        variables,
        UNFAVORITE_BOOK_LIST_MUTATION,
        true
      );
      return parseMutationOk(result.data, 'unfavoriteBookList');
    }
  }

  async getMyFavoriteBookLists(page: number = 1, shouldContinue?: () => boolean): Promise<BookListPageResult> {
    const variables: PageSizeVariables = { page: page < 1 ? 1 : page, pageSize: 50 };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'GetMyFavoriteBookLists',
      variables,
      GET_MY_FAVORITE_BOOK_LISTS_QUERY,
      true,
      opts
    );
    return parseBookListsPage(result.data, 'getMyFavoriteBookLists');
  }

  async getUserBookLists(uid: number, page: number = 1, shouldContinue?: () => boolean): Promise<BookListPageResult> {
    const variables: UserPageVariables = { uid: uid, page: page < 1 ? 1 : page };
    const opts: GraphqlRequestOptions = { shouldContinue: shouldContinue };
    const result = await GraphqlClient.getInstance().request(
      'ViewUserBookListsPage',
      variables,
      GET_USER_BOOK_LISTS_QUERY,
      true,
      opts
    );
    return parseBookListsPage(result.data, 'content');
  }
}
