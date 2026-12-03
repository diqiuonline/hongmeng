import {
  AccountBindInfo,
  AtMeItem,
  AtMeListResult,
  BlacklistUserItem,
  BookCatalogResult,
  BookDetailData,
  BookListBookItem,
  BookListDetailData,
  BookListPageResult,
  BookListSummary,
  BookReviewDetailData,
  BookReviewItem,
  BookReviewListResult,
  BookSummary,
  CurrentUser,
  EditablePostData,
  FanNoticeItem,
  FanNoticeListResult,
  FavoriteEntry,
  FavoriteGroup,
  FavoriteGroupDetailData,
  FavoriteGroupOption,
  Forum,
  ForumDetailInfo,
  ForumPageData,
  HomeData,
  HotThread,
  LoginResult,
  NoticeCount,
  NoticeItem,
  NoticeListResult,
  NoticeReplyUser,
  PmConversationItem,
  PmConversationListResult,
  PmMessageItem,
  PmMessageListResult,
  PollItem,
  PostItem,
  PostQuote,
  PostRateItem,
  PunchInfo,
  QuickUserItem,
  RateNoticeItem,
  RateNoticeListResult,
  RelationForumItem,
  RelationUserItem,
  SearchForumItem,
  SearchThreadItem,
  SearchThreadsResult,
  SearchUserItem,
  ThreadDetail,
  ThreadPageData,
  ThreadSummary,
  ThreadTag,
  TopThreadItem,
  UserAssets,
  UserPostItem,
  UserProfile,
  UserProfilePageData
} from '../model/Models';
import {
  buildBookCoverUrl,
  buildForumAvatarUrl,
  buildUserAvatarUrl,
  stripHighlightTags
} from '../utils/AvatarUtils';
import { renderPostContent, renderPostSummary } from '../utils/ContentUtils';
import { formatModifyActionText } from '../utils/PostComposerUtils';
import { parseTimestampMs } from '../utils/TimeUtils';
import { asRecord, hasNumericField, pickArray, pickBoolean, pickNumber, pickObject, pickString } from './JsonUtils';

/**
 * 纯 GraphQL 响应解析。
 * 字段名与 GraphqlQueries.ets 中声明的查询保持一致。
 */

interface ParsedMixPost {
  pid: string;
  tid: number;
  title: string;
  forumName: string;
  fid: number;
  authorId: number;
  authorName: string;
  authorAvatarUrl: string;
  dateline: string;
  contentHtml: string;
  typeName: string;
  quotePid: string;
  quoteAuthorId: number;
  quoteAuthorName: string;
  quoteContentHtml: string;
  bookBid: number;
  bookTitle: string;
  bookAuthor: string;
  bookScore: number;
}

function parseThreadTags(rawTags: Object[]): ThreadTag[] {
  const tags: ThreadTag[] = [];
  for (const rawTag of rawTags) {
    if (rawTag === null || rawTag === undefined || typeof rawTag !== 'object') {
      continue;
    }
    const rec = asRecord(rawTag);
    const id = pickNumber(rec, ['id']);
    const name = pickString(rec, ['name']).trim();
    if (name.length > 0) {
      tags.push({ id: id, name: name });
    }
  }
  return tags;
}

function parseStringArray(raw: Object[]): string[] {
  const list: string[] = [];
  for (const item of raw) {
    if (typeof item === 'string') {
      const trimmed = item.trim();
      if (trimmed.length > 0) {
        list.push(trimmed);
      }
    }
  }
  return list;
}

function parseNumberArray(raw: Object[]): number[] {
  const list: number[] = [];
  for (const item of raw) {
    if (typeof item === 'number' && isFinite(item)) {
      list.push(item);
    } else if (typeof item === 'string') {
      const trimmed = item.trim();
      if (trimmed.length === 0) {
        continue;
      }
      const n = Number(trimmed);
      if (isFinite(n)) {
        list.push(n);
      }
    }
  }
  return list;
}

function parsePollOptionArray(raw: Object[]): string[] {
  const list: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    const item = raw[i];
    if (typeof item === 'string') {
      const trimmed = item.trim();
      list.push(trimmed.length > 0 ? trimmed : `选项 ${i + 1}`);
    } else if (typeof item === 'number' && isFinite(item)) {
      list.push(String(item));
    } else {
      list.push(`选项 ${i + 1}`);
    }
  }
  return list;
}

function parsePollResultsMap(rec: Record<string, Object>, optionCount: number): number[] {
  const list: number[] = [];
  for (let i = 0; i < optionCount; i++) {
    list.push(pickNumber(rec, [String(i)]));
  }
  return list;
}

function parseMixPostRecord(rawItem: Object, defaultTitle: string): ParsedMixPost | null {
  if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
    return null;
  }
  const record = asRecord(rawItem);
  const pid = pickString(record, ['pid']);
  const contentHtml = pickString(record, ['content']);
  const authorObj = pickObject(record, ['author']);
  const threadObj = pickObject(record, ['thread']);
  const quoteObj = pickObject(record, ['quote']);
  const quoteAuthor = pickObject(quoteObj, ['author']);
  const bookObj = pickObject(record, ['book']);
  const tid = pickNumber(threadObj, ['tid']);
  if (pid.length === 0 && tid <= 0 && contentHtml.length === 0) {
    return null;
  }

  const bookTitle = pickString(bookObj, ['title']);
  const bookAuthor = pickString(bookObj, ['author']);
  let title = pickString(threadObj, ['title']);
  if (title.length === 0 && bookTitle.length > 0) {
    title = `书评：《${bookTitle}》`;
  }
  if (title.length === 0 && tid > 0) {
    title = `帖子 #${tid}`;
  }
  if (title.length === 0) {
    title = defaultTitle;
  }

  let authorId = pickNumber(authorObj, ['uid']);
  if (authorId <= 0) {
    authorId = pickNumber(record, ['authorid']);
  }

  return {
    pid: pid,
    tid: tid,
    title: title,
    forumName: pickString(threadObj, ['forumName']),
    fid: pickNumber(threadObj, ['fid']),
    authorId: authorId,
    authorName: pickString(authorObj, ['name']),
    authorAvatarUrl: buildUserAvatarUrl(authorId, pickString(authorObj, ['avatar'])),
    dateline: pickString(record, ['dateline']),
    contentHtml: contentHtml,
    typeName: pickString(record, ['__typename']),
    quotePid: pickString(quoteObj, ['pid']),
    quoteAuthorId: pickNumber(quoteAuthor, ['uid']),
    quoteAuthorName: pickString(quoteAuthor, ['name']),
    quoteContentHtml: pickString(quoteObj, ['content']),
    bookBid: pickNumber(bookObj, ['bid']),
    bookTitle: bookTitle,
    bookAuthor: bookAuthor,
    bookScore: pickNumber(record, ['score'])
  };
}

export function parseLoginResult(data: Object): LoginResult {
  const root = asRecord(data);
  const login = pickObject(root, ['login']);
  return {
    uid: pickNumber(login, ['uid']),
    name: pickString(login, ['name']),
    twoWay: pickString(login, ['twoWay']),
    serverTime: pickString(login, ['serverTime'])
  };
}

export function parseTwoWayLoginResult(data: Object): LoginResult {
  const root = asRecord(data);
  const login = pickObject(root, ['twoWaylogin']);
  return {
    uid: pickNumber(login, ['uid']),
    name: pickString(login, ['name']),
    twoWay: '',
    serverTime: ''
  };
}

export function parseGetMeForums(data: Object): Forum[] {
  const root = asRecord(data);
  const rawNavbars = pickArray(root, ['commonNavbars']);
  const forums: Forum[] = [];

  for (const rawNavbar of rawNavbars) {
    if (rawNavbar === null || rawNavbar === undefined || typeof rawNavbar !== 'object') {
      continue;
    }
    const record = asRecord(rawNavbar);
    if (pickString(record, ['type']) !== 'forum') {
      continue;
    }
    const fid = pickNumber(record, ['fid']);
    if (fid <= 0) {
      continue;
    }
    forums.push({
      fid: fid,
      name: pickString(record, ['name']),
      avatarUrl: '',
      todayPostNum: pickNumber(record, ['num']),
      info: ''
    });
  }
  return forums;
}

export function parseHomeData(data: Object): HomeData {
  const root = asRecord(data);
  const meRecord = pickObject(root, ['me']);
  const uid = pickNumber(meRecord, ['uid']);
  const rawAvatar = pickString(meRecord, ['avatar']);
  const me: CurrentUser = {
    uid: uid,
    name: pickString(meRecord, ['name']),
    avatar: buildUserAvatarUrl(uid, rawAvatar)
  };
  return {
    me: me,
    forums: parseGetMeForums(data)
  };
}

function parseThreadArray(rawThreads: Object[]): ThreadSummary[] {
  const threads: ThreadSummary[] = [];

  for (const rawThread of rawThreads) {
    if (rawThread === null || rawThread === undefined || typeof rawThread !== 'object') {
      continue;
    }
    const record = asRecord(rawThread);
    const tid = pickNumber(record, ['tid']);
    if (tid <= 0) {
      continue;
    }
    const author = pickObject(record, ['author']);
    const forum = pickObject(record, ['forum']);
    threads.push({
      tid: tid,
      title: pickString(record, ['title']),
      authorName: pickString(author, ['name']),
      authorId: pickNumber(author, ['uid']),
      replyCount: pickNumber(record, ['replies']),
      viewCount: pickNumber(record, ['views']),
      lastPostTime: pickString(record, ['lastpost', 'dateline']),
      isDigest: pickBoolean(record, ['digest']),
      isTop: false,
      highlight: pickNumber(record, ['highlight']),
      isLocked: pickBoolean(record, ['lock']),
      tags: parseThreadTags(pickArray(record, ['tags'])),
      forumName: pickString(forum, ['name']),
      fid: pickNumber(record, ['fid'])
    });
  }
  return threads;
}

export function parseForumPageGraphql(data: Object): ThreadSummary[] {
  const root = asRecord(data);
  const rawThreads = pickArray(root, ['threads']);
  return parseThreadArray(rawThreads);
}

export function parseForumFullGraphql(data: Object, fallbackFid: number, page: number): ForumPageData {
  const root = asRecord(data);
  const forumObj = pickObject(root, ['forum']);
  const countObj = pickObject(root, ['forumCount']);
  const rawTops = pickArray(root, ['topThreads']);
  const threads = parseThreadArray(pickArray(root, ['threads']));

  const parsedFid = pickNumber(forumObj, ['fid']);
  const fid = parsedFid > 0 ? parsedFid : fallbackFid;
  let forumName = pickString(forumObj, ['name']);
  if (forumName.length === 0) {
    for (const t of threads) {
      if (t.forumName.length > 0) {
        forumName = t.forumName;
        break;
      }
    }
  }

  let forumInfo: ForumDetailInfo | null = null;
  if (fid > 0 && forumName.length > 0) {
    forumInfo = {
      fid: fid,
      name: forumName,
      avatarUrl: buildForumAvatarUrl(fid, pickString(forumObj, ['avatar'])),
      official: pickBoolean(forumObj, ['official']),
      isFollow: pickBoolean(forumObj, ['isFollow']),
      info: pickString(countObj, ['info']),
      followers: pickNumber(countObj, ['followers']),
      threads: pickNumber(countObj, ['threads']),
      todayPostNum: pickNumber(countObj, ['todayPostNum'])
    };
  }

  const topThreads: TopThreadItem[] = [];
  const seenTop = new Set<number>();
  for (const rawTop of rawTops) {
    if (rawTop === null || rawTop === undefined || typeof rawTop !== 'object') {
      continue;
    }
    const rec = asRecord(rawTop);
    const tid = pickNumber(rec, ['tid']);
    if (tid <= 0 || seenTop.has(tid)) {
      continue;
    }
    seenTop.add(tid);
    topThreads.push({
      tid: tid,
      fid: pickNumber(rec, ['fid']),
      title: pickString(rec, ['title']),
      authorName: pickString(rec, ['author']),
      authorId: pickNumber(rec, ['authorid'])
    });
  }

  return {
    forumName: forumName,
    forumInfo: forumInfo,
    topThreads: topThreads,
    threads: threads,
    page: page
  };
}

function parsePostRateRecord(record: Record<string, Object>): PostRateItem | null {
  const num = pickNumber(record, ['num']);
  const userObj = pickObject(record, ['user']);
  const userId = pickNumber(userObj, ['uid']);
  const userName = pickString(userObj, ['name']);
  const id = pickString(record, ['id']);
  if (num === 0 && userId <= 0 && userName.length === 0) {
    return null;
  }
  return {
    id: id,
    pid: pickString(record, ['pid']),
    num: num,
    reason: pickString(record, ['reason']),
    dateline: pickString(record, ['dateline']),
    userId: userId,
    userName: userName,
    userAvatarUrl: buildUserAvatarUrl(userId, pickString(userObj, ['avatar']))
  };
}

function parsePostRates(rawRates: Object[]): PostRateItem[] {
  const rates: PostRateItem[] = [];
  for (const rawRate of rawRates) {
    if (rawRate === null || rawRate === undefined || typeof rawRate !== 'object') {
      continue;
    }
    const parsed = parsePostRateRecord(asRecord(rawRate));
    if (parsed !== null) {
      rates.push(parsed);
    }
  }
  rates.sort((a: PostRateItem, b: PostRateItem) => {
    const ta = parseTimestampMs(a.dateline);
    const tb = parseTimestampMs(b.dateline);
    if (ta > 0 && tb > 0) {
      return tb - ta;
    }
    return b.dateline.localeCompare(a.dateline);
  });
  return rates;
}

function parsePostItemRecord(record: Record<string, Object>, threadAuthorId: number): PostItem {
  const user = pickObject(record, ['user']);
  const postUserId = pickNumber(user, ['uid']);
  const quoteObj = pickObject(record, ['quote']);
  const quotePid = pickString(quoteObj, ['pid']);
  const quoteStatus = pickString(quoteObj, ['status']);
  const quoteContent = pickString(quoteObj, ['content']);
  const quoteAuthor = pickObject(quoteObj, ['author']);
  let quote: PostQuote | null = null;
  if (quotePid.length > 0 || quoteStatus.length > 0 || quoteContent.length > 0) {
    quote = {
      pid: quotePid,
      status: quoteStatus,
      authorId: pickNumber(quoteAuthor, ['uid']),
      authorName: pickString(quoteAuthor, ['name']),
      contentHtml: quoteContent
    };
  }

  return {
    pid: pickString(record, ['pid']),
    floor: pickString(record, ['lou']),
    authorName: pickString(user, ['name']),
    authorId: postUserId,
    authorAvatarUrl: buildUserAvatarUrl(postUserId, pickString(user, ['avatar'])),
    postTime: pickString(record, ['dateline']),
    contentHtml: pickString(record, ['content']),
    isAuthor: threadAuthorId > 0 && postUserId === threadAuthorId,
    quote: quote,
    rates: parsePostRates(pickArray(record, ['rate'])),
    longjing: pickNumber(record, ['longjing'])
  };
}

export function parseThreadPageGraphql(
  data: Object,
  fallbackTid: number,
  page: number,
  filterAuthorId: number = 0,
  targetPid: string = ''
): ThreadPageData {
  const root = asRecord(data);
  const threadRecord = pickObject(root, ['thread']);
  const author = pickObject(threadRecord, ['author']);
  const forum = pickObject(threadRecord, ['forum']);
  const threadAuthorId = pickNumber(author, ['uid']);
  const threadId = pickNumber(threadRecord, ['tid']);
  let firstPid = pickString(threadRecord, ['first']);
  const resolvedPage = pickNumber(threadRecord, ['page']);
  const effectivePage = resolvedPage > 0 ? resolvedPage : page;

  const rawPosts = pickArray(root, ['posts']);
  const posts: PostItem[] = [];
  for (const rawPost of rawPosts) {
    if (rawPost === null || rawPost === undefined || typeof rawPost !== 'object') {
      continue;
    }
    posts.push(parsePostItemRecord(asRecord(rawPost), threadAuthorId));
  }

  // 仅在真正加载第 1 页且未按 pid 跳页、未筛选作者时，才回退使用首条楼层作为 firstPid
  if (firstPid.length === 0 && effectivePage === 1 && filterAuthorId <= 0 && targetPid.length === 0 && posts.length > 0) {
    firstPid = posts[0].pid;
  }

  const thread: ThreadDetail = {
    tid: threadId > 0 ? threadId : fallbackTid,
    title: pickString(threadRecord, ['title']),
    authorName: pickString(author, ['name']),
    authorId: threadAuthorId,
    authorAvatarUrl: buildUserAvatarUrl(threadAuthorId, pickString(author, ['avatar'])),
    postTime: pickString(threadRecord, ['dateline', 'lastpost']),
    replyCount: pickNumber(threadRecord, ['replies']),
    viewCount: pickNumber(threadRecord, ['views']),
    forumName: pickString(forum, ['name']),
    fid: pickNumber(threadRecord, ['fid']),
    firstPid: firstPid,
    isLocked: pickBoolean(threadRecord, ['lock']),
    isDigest: pickNumber(threadRecord, ['digest']) > 0,
    highlight: pickNumber(threadRecord, ['highlight']),
    tags: parseThreadTags(pickArray(threadRecord, ['tags'])),
    resolvedPage: effectivePage
  };

  return {
    thread: thread,
    posts: posts,
    page: thread.resolvedPage
  };
}

function parsePollRecord(record: Record<string, Object>): PollItem | null {
  const pollId = pickString(record, ['pollid']);
  if (pollId.length === 0) {
    return null;
  }
  // items 和 results 在部分响应里可能是 JSON 字符串或数组/映射对象
  let items: string[] = [];
  const rawItems = record['items'];
  if (Array.isArray(rawItems)) {
    items = parsePollOptionArray(rawItems as Object[]);
  } else if (typeof rawItems === 'string') {
    try {
      const parsed = JSON.parse(rawItems) as Object;
      if (Array.isArray(parsed)) {
        items = parsePollOptionArray(parsed as Object[]);
      }
    } catch (e) {
      // 忽略异常。
    }
  }

  let results: number[] = [];
  const rawResults = record['results'];
  if (Array.isArray(rawResults)) {
    results = parseNumberArray(rawResults as Object[]);
  } else if (typeof rawResults === 'string') {
    try {
      const parsed = JSON.parse(rawResults) as Object;
      if (Array.isArray(parsed)) {
        results = parseNumberArray(parsed as Object[]);
      } else if (parsed !== null && parsed !== undefined && typeof parsed === 'object') {
        results = parsePollResultsMap(asRecord(parsed), items.length);
      }
    } catch (e) {
      // 忽略异常。
    }
  } else if (rawResults !== undefined && rawResults !== null && typeof rawResults === 'object') {
    results = parsePollResultsMap(asRecord(rawResults), items.length);
  }

  let myPoll: number[] = [];
  const rawMyPoll = record['myPoll'];
  if (Array.isArray(rawMyPoll)) {
    myPoll = parseNumberArray(rawMyPoll as Object[]);
  } else if (typeof rawMyPoll === 'string') {
    try {
      const parsed = JSON.parse(rawMyPoll) as Object;
      if (Array.isArray(parsed)) {
        myPoll = parseNumberArray(parsed as Object[]);
      }
    } catch (e) {
      // 忽略异常。
    }
  }

  const maxSelect = pickNumber(record, ['max']);
  return {
    pollId: pollId,
    uid: pickNumber(record, ['uid']),
    title: pickString(record, ['title']),
    size: pickNumber(record, ['size']),
    max: maxSelect > 0 ? maxSelect : 1,
    items: items,
    results: results,
    endTime: pickString(record, ['endtime']),
    dateline: pickString(record, ['dateline']),
    finished: pickBoolean(record, ['finished']),
    status: pickString(record, ['status']),
    votes: pickNumber(record, ['votes']),
    myPoll: myPoll,
    permission: pickBoolean(record, ['permission'])
  };
}

export function parsePolls(data: Object): PollItem[] {
  const root = asRecord(data);
  const rawList = pickArray(root, ['polls']);
  const polls: PollItem[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const parsed = parsePollRecord(asRecord(rawItem));
    if (parsed !== null) {
      polls.push(parsed);
    }
  }
  return polls;
}

export function parseVotePollResult(data: Object): PollItem | null {
  const root = asRecord(data);
  const box = pickObject(root, ['votePoll']);
  return parsePollRecord(box);
}

export function parseQuickSearchUsers(data: Object): QuickUserItem[] {
  const root = asRecord(data);
  const rawList = pickArray(root, ['quickSearchUser']);
  const items: QuickUserItem[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const rec = asRecord(rawItem);
    const uid = pickNumber(rec, ['uid']);
    const name = pickString(rec, ['name']);
    if (uid <= 0 || name.length === 0) {
      continue;
    }
    items.push({
      uid: uid,
      name: name,
      avatarUrl: buildUserAvatarUrl(uid, pickString(rec, ['avatar']))
    });
  }
  return items;
}

export function parseRelationUsers(data: Object, fieldName: string): RelationUserItem[] {
  const root = asRecord(data);
  const rawList = pickArray(root, [fieldName]);
  const items: RelationUserItem[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const rec = asRecord(rawItem);
    const uid = pickNumber(rec, ['uid']);
    if (uid <= 0) {
      continue;
    }
    const verify = pickObject(rec, ['verify']);
    items.push({
      uid: uid,
      name: pickString(rec, ['name']),
      avatarUrl: buildUserAvatarUrl(uid, pickString(rec, ['avatar'])),
      isFollow: pickBoolean(rec, ['isFollow']),
      verifyInfo: pickString(verify, ['info']),
      verifyType: pickString(verify, ['type'])
    });
  }
  return items;
}

export function parseRelationForums(data: Object): RelationForumItem[] {
  const root = asRecord(data);
  const rawList = pickArray(root, ['followForumList']);
  const items: RelationForumItem[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const rec = asRecord(rawItem);
    const fid = pickNumber(rec, ['fid']);
    if (fid <= 0) {
      continue;
    }
    items.push({
      fid: fid,
      name: pickString(rec, ['name']),
      avatarUrl: buildForumAvatarUrl(fid, pickString(rec, ['avatar'])),
      isFollow: pickBoolean(rec, ['isFollow']),
      official: pickBoolean(rec, ['official'])
    });
  }
  return items;
}

export function parseBlacklistUsers(data: Object): BlacklistUserItem[] {
  const root = asRecord(data);
  const rawList = pickArray(root, ['getUserBlackList']);
  const items: BlacklistUserItem[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const rec = asRecord(rawItem);
    const uid = pickNumber(rec, ['uid']);
    if (uid <= 0) {
      continue;
    }
    items.push({
      uid: uid,
      name: pickString(rec, ['name']),
      avatarUrl: buildUserAvatarUrl(uid, pickString(rec, ['avatar'])),
      dateline: pickString(rec, ['dateline']),
      remark: pickString(rec, ['remark'])
    });
  }
  return items;
}

export function parseAccountBindInfo(data: Object): AccountBindInfo {
  const root = asRecord(data);
  const box = pickObject(root, ['myPhone']);
  return {
    uid: pickNumber(box, ['uid']),
    name: pickString(box, ['name']),
    email: pickString(box, ['email']),
    phone: pickString(box, ['phone']),
    gender: pickNumber(box, ['gender']),
    money: pickNumber(box, ['money']),
    disableChangeAvatar: pickBoolean(box, ['disableChangeAvatar']),
    disableDeactivate: pickBoolean(box, ['disableDeactivate'])
  };
}

export function parseVerifyCodeKey(data: Object): string {
  const root = asRecord(data);
  const box = pickObject(root, ['verifyVerficationCode']);
  return pickString(box, ['key']);
}

function parsePunchRecord(record: Record<string, Object>): PunchInfo {
  return {
    uid: pickNumber(record, ['uid']),
    isPunch: pickBoolean(record, ['isPunch']),
    punchDay: pickNumber(record, ['punchday']),
    punchAllDay: pickNumber(record, ['punchallday']),
    punchHighestDay: pickNumber(record, ['punchhighestday'])
  };
}

export function parseUserPunch(data: Object): PunchInfo {
  const root = asRecord(data);
  return parsePunchRecord(pickObject(root, ['userPunch']));
}

export function parsePunchResult(data: Object): PunchInfo {
  const root = asRecord(data);
  return parsePunchRecord(pickObject(root, ['punch']));
}

export function parseHotThreads(data: Object): HotThread[] {
  const root = asRecord(data);
  const rawHots = pickArray(root, ['hots']);
  const hots: HotThread[] = [];

  for (const rawHot of rawHots) {
    if (rawHot === null || rawHot === undefined || typeof rawHot !== 'object') {
      continue;
    }
    const record = asRecord(rawHot);
    const tid = pickNumber(record, ['tid']);
    if (tid <= 0) {
      continue;
    }
    hots.push({
      tid: tid,
      title: pickString(record, ['title']),
      authorName: pickString(record, ['author']),
      authorId: pickNumber(record, ['authorid'])
    });
  }
  return hots;
}

export function parseSearchThreads(data: Object): SearchThreadsResult {
  const root = asRecord(data);
  const box = pickObject(root, ['searchThreads']);
  const rawThreads = pickArray(box, ['threads']);
  const items: SearchThreadItem[] = [];

  for (const rawThread of rawThreads) {
    if (rawThread === null || rawThread === undefined || typeof rawThread !== 'object') {
      continue;
    }
    const record = asRecord(rawThread);
    const tid = pickNumber(record, ['tid']);
    if (tid <= 0) {
      continue;
    }
    const forum = pickObject(record, ['forum']);
    const author = pickObject(record, ['author']);
    const rawTitle = pickString(record, ['title']);
    items.push({
      tid: tid,
      rawTitle: rawTitle,
      plainTitle: stripHighlightTags(rawTitle),
      fid: pickNumber(forum, ['fid']),
      forumName: pickString(forum, ['name']),
      authorId: pickNumber(author, ['uid']),
      authorName: pickString(author, ['name']),
      dateline: pickString(record, ['dateline']),
      replyCount: pickNumber(record, ['replies']),
      viewCount: pickNumber(record, ['views'])
    });
  }

  return {
    threads: items,
    searchAfter: pickString(box, ['searchAfter']),
    hasMore: pickBoolean(box, ['hasMore'])
  };
}

export function parseSearchForums(data: Object): SearchForumItem[] {
  const root = asRecord(data);
  const rawForums = pickArray(root, ['searchForums']);
  const items: SearchForumItem[] = [];

  for (const rawForum of rawForums) {
    if (rawForum === null || rawForum === undefined || typeof rawForum !== 'object') {
      continue;
    }
    const record = asRecord(rawForum);
    const fid = pickNumber(record, ['fid']);
    if (fid <= 0) {
      continue;
    }
    items.push({
      fid: fid,
      name: pickString(record, ['name']),
      avatarUrl: buildForumAvatarUrl(fid, pickString(record, ['avatar'])),
      followers: pickNumber(record, ['followers']),
      threads: pickNumber(record, ['threads']),
      isFollow: pickBoolean(record, ['isFollow'])
    });
  }
  return items;
}

export function parseSearchUsers(data: Object): SearchUserItem[] {
  const root = asRecord(data);
  const rawUsers = pickArray(root, ['searchUsers']);
  const items: SearchUserItem[] = [];

  for (const rawUser of rawUsers) {
    if (rawUser === null || rawUser === undefined || typeof rawUser !== 'object') {
      continue;
    }
    const record = asRecord(rawUser);
    const uid = pickNumber(record, ['uid']);
    if (uid <= 0) {
      continue;
    }
    const verify = pickObject(record, ['verify']);
    items.push({
      uid: uid,
      name: pickString(record, ['name']),
      avatarUrl: buildUserAvatarUrl(uid, pickString(record, ['avatar'])),
      followers: pickNumber(record, ['followers']),
      isFollow: pickBoolean(record, ['isFollow']),
      verifyInfo: pickString(verify, ['info']),
      verifyType: pickString(verify, ['type'])
    });
  }
  return items;
}

export function parseUserProfilePage(data: Object, fallbackUid: number, page: number): UserProfilePageData {
  const root = asRecord(data);
  const userObj = pickObject(root, ['user']);
  const countObj = pickObject(root, ['userCount']);
  const verifyObj = pickObject(userObj, ['verify']);
  const levelObj = pickObject(countObj, ['level']);
  const parsedUid = pickNumber(userObj, ['uid']);
  const uid = parsedUid > 0 ? parsedUid : fallbackUid;
  const hasMoney = hasNumericField(countObj, 'money');

  const profile: UserProfile = {
    uid: uid,
    name: pickString(userObj, ['name']),
    avatarUrl: buildUserAvatarUrl(uid, pickString(userObj, ['avatar'])),
    dateline: pickString(userObj, ['dateline']),
    points: pickNumber(userObj, ['points']),
    gender: pickNumber(userObj, ['gender']),
    status: pickNumber(userObj, ['status']),
    adminLevel: pickNumber(userObj, ['adminLevel']),
    isFollow: pickBoolean(userObj, ['isFollow']),
    verifyInfo: pickString(verifyObj, ['info', 'vertyInfo']),
    verifyType: pickString(verifyObj, ['type']),
    followings: pickNumber(countObj, ['followings']),
    followers: pickNumber(countObj, ['followers']),
    digests: pickNumber(countObj, ['digests']),
    posts: pickNumber(countObj, ['posts']),
    threads: pickNumber(countObj, ['threads']),
    hasMoney: hasMoney,
    money: hasMoney ? pickNumber(countObj, ['money']) : 0,
    gems: pickNumber(countObj, ['gems']),
    levelName: pickString(levelObj, ['name']),
    levelColor: pickString(levelObj, ['color']),
    levelNum: pickNumber(levelObj, ['num'])
  };

  if (profile.verifyInfo.length === 0) {
    profile.verifyInfo = pickString(countObj, ['vertyInfo']);
  }

  return {
    profile: profile,
    threads: parseThreadArray(pickArray(root, ['content'])),
    page: page
  };
}

export function parseUserAssets(data: Object): UserAssets {
  const root = asRecord(data);
  const countObj = pickObject(root, ['userCount']);
  const hasMoney = hasNumericField(countObj, 'money');
  return {
    uid: pickNumber(countObj, ['uid']),
    hasMoney: hasMoney,
    money: hasMoney ? pickNumber(countObj, ['money']) : 0,
    gems: pickNumber(countObj, ['gems'])
  };
}

export function parseUserThreads(data: Object): ThreadSummary[] {
  const root = asRecord(data);
  return parseThreadArray(pickArray(root, ['content']));
}

export function parseUserPosts(data: Object): UserPostItem[] {
  const root = asRecord(data);
  const rawItems = pickArray(root, ['content']);
  const items: UserPostItem[] = [];

  for (const rawItem of rawItems) {
    const parsed = parseMixPostRecord(rawItem, '用户帖子');
    if (parsed === null) {
      continue;
    }
    items.push({
      pid: parsed.pid,
      tid: parsed.tid,
      title: parsed.title,
      forumName: parsed.forumName,
      fid: parsed.fid,
      authorId: parsed.authorId,
      authorName: parsed.authorName,
      dateline: parsed.dateline,
      contentHtml: parsed.contentHtml,
      typeName: parsed.typeName,
      quotePid: parsed.quotePid,
      quoteAuthorId: parsed.quoteAuthorId,
      quoteAuthorName: parsed.quoteAuthorName,
      quoteContentHtml: parsed.quoteContentHtml,
      bookBid: parsed.bookBid,
      bookTitle: parsed.bookTitle,
      bookAuthor: parsed.bookAuthor,
      bookScore: parsed.bookScore
    });
  }
  return items;
}

function parseFavoriteGroupRecord(record: Record<string, Object>): FavoriteGroup {
  return {
    id: pickNumber(record, ['id']),
    title: pickString(record, ['title']),
    count: pickNumber(record, ['count']),
    uid: pickNumber(record, ['uid']),
    isPublic: pickBoolean(record, ['isPublic']),
    description: pickString(record, ['description']),
    dateline: pickString(record, ['dateline'])
  };
}

export function parseFavoriteGroups(data: Object): FavoriteGroup[] {
  const root = asRecord(data);
  const rawGroups = pickArray(root, ['content', 'collections', 'userFavoriteGroupList']);
  const groups: FavoriteGroup[] = [];

  for (const rawGroup of rawGroups) {
    if (rawGroup === null || rawGroup === undefined || typeof rawGroup !== 'object') {
      continue;
    }
    const group = parseFavoriteGroupRecord(asRecord(rawGroup));
    if (group.id > 0) {
      groups.push(group);
    }
  }
  return groups;
}

export function parseFavoriteGroupDetail(data: Object, page: number): FavoriteGroupDetailData {
  const root = asRecord(data);
  const collectionObj = pickObject(root, ['collection']);
  const group = parseFavoriteGroupRecord(collectionObj);

  const rawComments = pickArray(root, ['comments', 'userFavoriteList']);
  const items: FavoriteEntry[] = [];

  for (const rawItem of rawComments) {
    const parsed = parseMixPostRecord(rawItem, '已收藏内容');
    if (parsed === null) {
      continue;
    }
    items.push({
      pid: parsed.pid,
      tid: parsed.tid,
      title: parsed.title,
      forumName: parsed.forumName,
      fid: parsed.fid,
      authorId: parsed.authorId,
      authorName: parsed.authorName,
      dateline: parsed.dateline,
      contentHtml: parsed.contentHtml,
      typeName: parsed.typeName,
      bookBid: parsed.bookBid,
      bookTitle: parsed.bookTitle,
      bookAuthor: parsed.bookAuthor,
      bookScore: parsed.bookScore,
      quotePid: parsed.quotePid,
      quoteAuthorName: parsed.quoteAuthorName,
      quoteContentHtml: parsed.quoteContentHtml
    });
  }

  return {
    group: group,
    items: items,
    page: page
  };
}

export function parseFavoriteGroupOptions(data: Object): FavoriteGroupOption[] {
  const root = asRecord(data);
  const rawList = pickArray(root, ['myFavoriteGroupList']);
  const options: FavoriteGroupOption[] = [];

  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const record = asRecord(rawItem);
    const id = pickNumber(record, ['id']);
    if (id <= 0) {
      continue;
    }
    options.push({
      id: id,
      title: pickString(record, ['title']),
      isPublic: pickBoolean(record, ['isPublic']),
      hasFavorited: pickBoolean(record, ['hasFavorited'])
    });
  }
  return options;
}

export function parseCreatedFavoriteGroup(data: Object): FavoriteGroupOption {
  const root = asRecord(data);
  const created = pickObject(root, ['createFavoriteGroup']);
  return {
    id: pickNumber(created, ['id']),
    title: pickString(created, ['title']),
    isPublic: pickBoolean(created, ['isPublic']),
    hasFavorited: false
  };
}

export function parseMutationOk(data: Object, fieldName: string): boolean {
  const root = asRecord(data);
  const raw = root[fieldName];
  if (typeof raw === 'boolean') {
    return raw;
  }
  const box = pickObject(root, [fieldName]);
  return pickBoolean(box, ['ok']);
}

export function parseReplyPost(data: Object, threadAuthorId: number = 0): PostItem {
  const root = asRecord(data);
  const replyObj = pickObject(root, ['replyThread']);
  return parsePostItemRecord(replyObj, threadAuthorId);
}

export function parseNewThreadTid(data: Object): number {
  const root = asRecord(data);
  const box = pickObject(root, ['postThread']);
  return pickNumber(box, ['tid']);
}

export function parseRateResult(data: Object): PostRateItem | null {
  const root = asRecord(data);
  const box = pickObject(root, ['rate']);
  return parsePostRateRecord(box);
}

export function parseNoticeCount(data: Object): NoticeCount {
  const root = asRecord(data);
  const box = pickObject(root, ['noticeCount']);
  return {
    noticeCount: pickNumber(box, ['noticeCount']),
    fansCount: pickNumber(box, ['fansCount']),
    rateCount: pickNumber(box, ['rateCount']),
    atmeCount: pickNumber(box, ['atmeCount']),
    pmCount: pickNumber(box, ['pmCount'])
  };
}

function parseJsonObjectSafe(raw: string): Record<string, Object> {
  if (raw.length === 0) {
    return {};
  }
  try {
    const parsed = JSON.parse(raw) as Object;
    return asRecord(parsed);
  } catch (error) {
    return {};
  }
}

export function parseNoticeList(data: Object): NoticeListResult {
  const root = asRecord(data);
  const box = pickObject(root, ['notice']);
  const rawList = pickArray(box, ['data', 'notices']);
  const items: NoticeItem[] = [];

  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const record = asRecord(rawItem);
    const id = pickString(record, ['id']);
    const action = pickString(record, ['action']);
    const dateline = pickString(record, ['dateline']);
    const contentRaw = pickString(record, ['content']);
    const contentObj = parseJsonObjectSafe(contentRaw);

    let tid = pickNumber(contentObj, ['tid']);
    if (tid <= 0 && (action === 'replyThread' || action === 'modifyThread' || action === 'modifyPost')) {
      tid = pickNumber(record, ['fromid']);
    }
    let pid = '';
    let title = pickString(contentObj, ['title']);
    let summary = '';
    let fullContent = '';
    let actorId = pickNumber(record, ['authorid']);
    let actorName = pickString(record, ['author']);
    const replyUsers: NoticeReplyUser[] = [];

    if (action === 'replyThread') {
      const rawUsers = pickArray(contentObj, ['user']);
      const names: string[] = [];
      for (const rawUser of rawUsers) {
        if (rawUser === null || rawUser === undefined || typeof rawUser !== 'object') {
          continue;
        }
        const userRec = asRecord(rawUser);
        const uid = pickNumber(userRec, ['uid']);
        const name = pickString(userRec, ['name']);
        const replyPid = pickString(userRec, ['pid']);
        replyUsers.push({
          uid: uid,
          name: name,
          pid: replyPid
        });
        if (name.length > 0) {
          names.push(name);
        }
        if (pid.length === 0 && replyPid.length > 0) {
          pid = replyPid;
        }
        if (actorId <= 0 && uid > 0) {
          actorId = uid;
          actorName = name;
        }
      }
      if (names.length === 1) {
        summary = `${names[0]} 回复了你的帖子`;
      } else if (names.length > 1) {
        summary = `${names.join('、')} 等 ${names.length} 人回复了你的帖子`;
      } else {
        summary = '有人回复了你的帖子';
      }
      fullContent = summary;
    } else if (action === 'modifyThread' || action === 'modifyPost') {
      const opKey = pickString(contentObj, ['key']);
      const argsObj = pickObject(contentObj, ['args']);
      if (action === 'modifyPost') {
        pid = pickString(argsObj, ['pid']);
      }
      const actionText = formatModifyActionText(opKey, argsObj);
      const reason = pickString(argsObj, ['reason']);
      const baseSummary = action === 'modifyThread' ? `你的主题被${actionText}了` : `你的帖子被${actionText}了`;
      summary = reason.length > 0 ? `${baseSummary}（原因：${reason}）` : baseSummary;
      fullContent = reason.length > 0 ? `${baseSummary}\n原因：${reason}` : baseSummary;
    } else if (action === 'note') {
      const noteValue = contentObj['note'];
      if (typeof noteValue === 'string') {
        fullContent = renderPostContent(noteValue);
        summary = renderPostSummary(noteValue, 160);
      } else if (noteValue !== undefined && noteValue !== null) {
        const serialized = JSON.stringify(noteValue);
        fullContent = renderPostContent(serialized);
        summary = renderPostSummary(serialized, 160);
      }
      if (summary.length === 0) {
        fullContent = contentRaw.length > 0 ? renderPostContent(contentRaw) : '系统通知';
        summary = contentRaw.length > 0 ? renderPostSummary(contentRaw, 160) : '系统通知';
      }
    } else {
      const extractedText = pickString(contentObj, ['note', 'reason', 'msg', 'message', 'content', 'title']);
      const fallbackRaw = extractedText.length > 0 ? extractedText : contentRaw;
      const rendered = fallbackRaw.length > 0 ? renderPostContent(fallbackRaw) : '';
      summary = title.length > 0 ? title : (rendered.length > 0 ? renderPostSummary(fallbackRaw, 160) : '收到一条新通知');
      fullContent = rendered.length > 0 ? rendered : summary;
    }

    items.push({
      id: id.length > 0 ? id : `${action}_${dateline}_${items.length}`,
      action: action,
      dateline: dateline,
      tid: tid,
      pid: pid,
      title: title,
      summary: summary,
      fullContent: fullContent,
      actorId: actorId,
      actorName: actorName,
      replyUsers: replyUsers
    });
  }

  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    nextDate: pickString(box, ['nextDate'])
  };
}

export function parseAtMeList(data: Object): AtMeListResult {
  const root = asRecord(data);
  const box = pickObject(root, ['atme']);
  const rawList = pickArray(box, ['data', 'posts']);
  const items: AtMeItem[] = [];

  for (const rawItem of rawList) {
    const parsed = parseMixPostRecord(rawItem, '提及我的帖子');
    if (parsed === null) {
      continue;
    }
    items.push({
      pid: parsed.pid,
      tid: parsed.tid,
      title: parsed.title,
      forumName: parsed.forumName,
      fid: parsed.fid,
      authorId: parsed.authorId,
      authorName: parsed.authorName,
      authorAvatarUrl: parsed.authorAvatarUrl,
      dateline: parsed.dateline,
      contentHtml: parsed.contentHtml,
      typeName: parsed.typeName,
      bookBid: parsed.bookBid,
      bookTitle: parsed.bookTitle,
      bookAuthor: parsed.bookAuthor,
      bookScore: parsed.bookScore,
      quotePid: parsed.quotePid,
      quoteAuthorName: parsed.quoteAuthorName,
      quoteContentHtml: parsed.quoteContentHtml
    });
  }

  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    nextDate: pickString(box, ['nextDate'])
  };
}

export function parseRateNoticeList(data: Object): RateNoticeListResult {
  const root = asRecord(data);
  const box = pickObject(root, ['rateNotice']);
  const rawList = pickArray(box, ['data', 'rates']);
  const items: RateNoticeItem[] = [];

  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const record = asRecord(rawItem);
    const userObj = pickObject(record, ['user']);
    // 仅从 user.uid 读取评分人 UID，绝不误退到外层被评分人 record.uid
    const raterUid = pickNumber(userObj, ['uid']);
    items.push({
      rid: pickString(record, ['rid']),
      tid: pickNumber(record, ['tid']),
      pid: pickString(record, ['pid']),
      title: pickString(record, ['title']),
      num: pickNumber(record, ['num']),
      userId: raterUid,
      userName: pickString(userObj, ['name']),
      dateline: pickString(record, ['dateline'])
    });
  }

  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    nextDate: pickString(box, ['nextDate'])
  };
}

export function parseFansNoticeList(data: Object): FanNoticeListResult {
  const root = asRecord(data);
  const box = pickObject(root, ['fansNotice']);
  const rawList = pickArray(box, ['data', 'users']);
  const items: FanNoticeItem[] = [];

  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const record = asRecord(rawItem);
    const uid = pickNumber(record, ['uid']);
    if (uid <= 0) {
      continue;
    }
    const verify = pickObject(record, ['verify']);
    items.push({
      uid: uid,
      name: pickString(record, ['name']),
      avatarUrl: buildUserAvatarUrl(uid, pickString(record, ['avatar'])),
      isFollow: pickBoolean(record, ['isFollow']),
      verifyInfo: pickString(verify, ['info']),
      verifyType: pickString(verify, ['type'])
    });
  }

  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    nextDate: pickString(box, ['nextDate'])
  };
}

export function parseEditablePost(
  data: Object,
  fallbackTid: number,
  fallbackPid: string
): EditablePostData {
  const root = asRecord(data);
  const threadObj = pickObject(root, ['thread']);
  const postObj = pickObject(root, ['post']);
  const pid = pickString(postObj, ['pid']);
  return {
    tid: fallbackTid,
    pid: pid.length > 0 ? pid : fallbackPid,
    title: pickString(threadObj, ['title']),
    firstPid: pickString(threadObj, ['first']),
    content: pickString(postObj, ['content']),
    authorId: pickNumber(postObj, ['authorid']),
    isLocked: pickBoolean(postObj, ['lock'])
  };
}

export function parsePmConversationList(data: Object): PmConversationListResult {
  const root = asRecord(data);
  const box = pickObject(root, ['lastUsersMessages']);
  const rawList = pickArray(box, ['data', 'messages']);
  const items: PmConversationItem[] = [];

  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const record = asRecord(rawItem);
    const userObj = pickObject(record, ['user']);
    const uid = pickNumber(userObj, ['uid']);
    if (uid <= 0) {
      continue;
    }
    items.push({
      uid: uid,
      name: pickString(userObj, ['name']),
      avatarUrl: buildUserAvatarUrl(uid, pickString(userObj, ['avatar'])),
      lastTime: pickString(record, ['lastTime']),
      newCount: pickNumber(record, ['newCount']),
      content: pickString(record, ['content'])
    });
  }

  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    nextDate: pickString(box, ['nextDate'])
  };
}

function parsePmMessageRecord(record: Record<string, Object>): PmMessageItem {
  return {
    id: pickString(record, ['id']),
    uid: pickNumber(record, ['uid']),
    content: pickString(record, ['content']),
    dateline: pickString(record, ['dateline'])
  };
}

export function parsePmMessageList(data: Object): PmMessageListResult {
  const root = asRecord(data);
  const box = pickObject(root, ['userMessages']);
  const rawList = pickArray(box, ['data', 'messages']);
  const items: PmMessageItem[] = [];

  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const parsed = parsePmMessageRecord(asRecord(rawItem));
    if (parsed.id.length > 0 || parsed.content.length > 0) {
      items.push(parsed);
    }
  }

  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    nextDate: pickString(box, ['nextDate'])
  };
}

export function parseSinglePmMessage(data: Object, fieldName: string): PmMessageItem | null {
  const root = asRecord(data);
  const record = pickObject(root, [fieldName]);
  const item = parsePmMessageRecord(record);
  if (item.id.length === 0 && item.content.length === 0) {
    return null;
  }
  return item;
}

// ========== 书库 / 书评 / 书单解析 ==========

function parseBookSummaryRecord(record: Record<string, Object>, countObj?: Record<string, Object>): BookSummary {
  const bid = pickNumber(record, ['bid']);
  const rawScore = countObj !== undefined ? pickNumber(countObj, ['score']) : pickNumber(record, ['score']);
  const rateCount = countObj !== undefined ? pickNumber(countObj, ['rateCount']) : pickNumber(record, ['rateCount']);
  return {
    bid: bid,
    title: pickString(record, ['title']),
    author: pickString(record, ['author']),
    coverUrl: buildBookCoverUrl(pickString(record, ['cover'])),
    wordCount: pickNumber(record, ['wordCount']),
    finished: pickBoolean(record, ['finished']),
    tags: parseStringArray(pickArray(record, ['tags'])),
    intro: pickString(record, ['intro']),
    score: rawScore,
    rateCount: rateCount
  };
}

export function parseSearchBooks(data: Object): BookSummary[] {
  const root = asRecord(data);
  const rawList = pickArray(root, ['searchBooks']);
  const books: BookSummary[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const book = parseBookSummaryRecord(asRecord(rawItem));
    if (book.bid > 0) {
      books.push(book);
    }
  }
  return books;
}

export function parseBookCatalog(data: Object): BookCatalogResult {
  const root = asRecord(data);
  const box = pickObject(root, ['bookList']);
  const rawList = pickArray(box, ['list']);
  const list: BookSummary[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const book = parseBookSummaryRecord(asRecord(rawItem));
    if (book.bid > 0) {
      list.push(book);
    }
  }
  return {
    list: list,
    categories: parseStringArray(pickArray(box, ['categories'])),
    nextCursor: pickString(box, ['nextCursor']),
    hasMore: pickBoolean(box, ['hasMore'])
  };
}

function parseBookReviewRecord(record: Record<string, Object>): BookReviewItem | null {
  const rid = pickNumber(record, ['rid']);
  if (rid <= 0) {
    return null;
  }
  const authorObj = pickObject(record, ['author']);
  const contentObj = pickObject(record, ['content']);
  const likedObj = pickObject(record, ['liked']);
  const bookObj = pickObject(record, ['book']);
  const authorId = pickNumber(authorObj, ['uid']);
  const tid = pickNumber(record, ['tid']);
  const bid = pickNumber(record, ['bid']);
  const bookBid = bid > 0 ? bid : pickNumber(bookObj, ['bid']);
  return {
    rid: rid,
    bid: bookBid,
    tid: tid > 0 ? tid : rid,
    pid: pickString(contentObj, ['pid']) || pickString(record, ['first']),
    authorId: authorId,
    authorName: pickString(authorObj, ['name']),
    authorAvatarUrl: buildUserAvatarUrl(authorId, pickString(authorObj, ['avatar'])),
    score: pickNumber(record, ['score']),
    contentHtml: pickString(contentObj, ['content']),
    dateline: pickString(record, ['dateline']),
    lastPostTime: pickString(record, ['lastpost', 'dateline']),
    replies: pickNumber(record, ['replies']),
    likes: pickNumber(record, ['likes']),
    likedUp: pickBoolean(likedObj, ['up']),
    likedDown: pickBoolean(likedObj, ['down']),
    gems: pickNumber(record, ['gems']),
    bookTitle: pickString(bookObj, ['title']),
    bookAuthor: pickString(bookObj, ['author']),
    bookCoverUrl: buildBookCoverUrl(pickString(bookObj, ['cover']))
  };
}

export function parseBookReviewList(data: Object, fieldName: string): BookReviewListResult {
  const root = asRecord(data);
  const box = pickObject(root, [fieldName]);
  const rawList = pickArray(box, ['data']);
  const items: BookReviewItem[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const parsed = parseBookReviewRecord(asRecord(rawItem));
    if (parsed !== null) {
      items.push(parsed);
    }
  }
  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore'])
  };
}

export function parseBookDetail(data: Object): BookDetailData {
  const root = asRecord(data);
  const infoObj = pickObject(root, ['bookInfo']);
  const countObj = pickObject(root, ['bookCount']);
  const cfgObj = pickObject(root, ['bookConfig']);
  const book = parseBookSummaryRecord(infoObj, countObj);

  let ratePercents: number[] = [];
  const rawPercents = root['bookRatePercent'];
  if (Array.isArray(rawPercents)) {
    ratePercents = parseNumberArray(rawPercents as Object[]);
  }
  return {
    book: book,
    myRate: pickNumber(root, ['myBookRate']),
    banned: pickBoolean(cfgObj, ['banned']),
    link: pickString(cfgObj, ['link']),
    ratePercents: ratePercents
  };
}

export function parseBookReviewDetail(data: Object, fallbackRid: number, page: number): BookReviewDetailData {
  const root = asRecord(data);
  const reviewObj = pickObject(root, ['thread']);
  const bookObj = pickObject(reviewObj, ['book']);
  const parsedReview = parseBookReviewRecord(reviewObj);
  const authorObj = pickObject(reviewObj, ['author']);
  const reviewAuthorId = pickNumber(authorObj, ['uid']);

  const review: BookReviewItem = parsedReview !== null ? parsedReview : {
    rid: fallbackRid,
    bid: pickNumber(bookObj, ['bid']),
    tid: fallbackRid,
    pid: pickString(reviewObj, ['first']),
    authorId: reviewAuthorId,
    authorName: pickString(authorObj, ['name']),
    authorAvatarUrl: '',
    score: pickNumber(reviewObj, ['score']),
    contentHtml: '',
    dateline: pickString(reviewObj, ['dateline']),
    lastPostTime: pickString(reviewObj, ['lastpost']),
    replies: pickNumber(reviewObj, ['replies']),
    likes: pickNumber(reviewObj, ['likes']),
    likedUp: false,
    likedDown: false,
    gems: pickNumber(reviewObj, ['gems']),
    bookTitle: pickString(bookObj, ['title']),
    bookAuthor: pickString(bookObj, ['author']),
    bookCoverUrl: buildBookCoverUrl(pickString(bookObj, ['cover']))
  };

  const posts: PostItem[] = [];
  const rawPosts = pickArray(root, ['posts']);
  for (const rawPost of rawPosts) {
    if (rawPost === null || rawPost === undefined || typeof rawPost !== 'object') {
      continue;
    }
    posts.push(parsePostItemRecord(asRecord(rawPost), review.authorId));
  }

  const resolvedPage = pickNumber(reviewObj, ['page']);
  return {
    review: review,
    book: parseBookSummaryRecord(bookObj),
    firstPid: pickString(reviewObj, ['first']),
    isLocked: pickBoolean(reviewObj, ['lock']),
    views: pickNumber(reviewObj, ['views']),
    resolvedPage: resolvedPage > 0 ? resolvedPage : page,
    posts: posts
  };
}

function parseBookListSummaryRecord(record: Record<string, Object>): BookListSummary | null {
  const listId = pickString(record, ['listId']);
  if (listId.length === 0) {
    return null;
  }
  const authorObj = pickObject(record, ['author']);
  let uid = pickNumber(authorObj, ['uid']);
  if (uid <= 0) {
    uid = pickNumber(record, ['uid']);
  }
  const authorAvatar = pickString(authorObj, ['avatar']);
  const coverRaw = pickString(record, ['avatar']);
  return {
    listId: listId,
    uid: uid,
    title: pickString(record, ['title']),
    description: pickString(record, ['description']),
    category: pickString(record, ['category']),
    bookCount: pickNumber(record, ['bookCount']),
    viewCount: pickNumber(record, ['viewCount']),
    favoritedCount: pickNumber(record, ['favoritedCount']),
    createdAt: pickString(record, ['createdAt']),
    lastActiveAt: pickString(record, ['lastActiveAt', 'createdAt']),
    authorName: pickString(authorObj, ['name']),
    authorAvatarUrl: buildUserAvatarUrl(uid, authorAvatar),
    coverUrl: buildBookCoverUrl(coverRaw),
    isFavorited: pickBoolean(record, ['isFavorited'])
  };
}

export function parseBookListsPage(data: Object, fieldName: string): BookListPageResult {
  const root = asRecord(data);
  const box = pickObject(root, [fieldName]);
  const rawList = pickArray(box, ['data']);
  const items: BookListSummary[] = [];
  for (const rawItem of rawList) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const rec = asRecord(rawItem);
    // 兼容 getMyFavoriteBookLists 的 { listId, bookList: { ... } } 嵌套结构，bookList 为空说明原书单已删
    const hasNestedKey = Object.keys(rec).indexOf('bookList') >= 0;
    const nested = pickObject(rec, ['bookList']);
    if (hasNestedKey && pickString(nested, ['listId']).length === 0) {
      continue;
    }
    const target = pickString(nested, ['listId']).length > 0 ? nested : rec;
    const parsed = parseBookListSummaryRecord(target);
    if (parsed !== null) {
      items.push(parsed);
    }
  }
  return {
    items: items,
    hasMore: pickBoolean(box, ['hasMore']),
    total: pickNumber(box, ['total'])
  };
}

export function parseBookListDetail(data: Object, page: number): BookListDetailData {
  const root = asRecord(data);
  const listObj = pickObject(root, ['getBookList']);
  const booksBox = pickObject(root, ['getBookListBooks']);
  const parsedList = parseBookListSummaryRecord(listObj);
  const bookList: BookListSummary = parsedList !== null ? parsedList : {
    listId: '',
    uid: 0,
    title: '书单',
    description: '',
    category: '',
    bookCount: 0,
    viewCount: 0,
    favoritedCount: 0,
    createdAt: '',
    lastActiveAt: '',
    authorName: '',
    authorAvatarUrl: '',
    coverUrl: '',
    isFavorited: false
  };

  const books: BookListBookItem[] = [];
  for (const rawItem of pickArray(booksBox, ['data'])) {
    if (rawItem === null || rawItem === undefined || typeof rawItem !== 'object') {
      continue;
    }
    const rec = asRecord(rawItem);
    const bookObj = pickObject(rec, ['book']);
    const countObj = pickObject(rec, ['bookCount']);
    const recentObj = pickObject(rec, ['recentReview']);
    const recentContentObj = pickObject(recentObj, ['content']);
    const bid = pickNumber(rec, ['bid']);
    const book = parseBookSummaryRecord(bookObj, countObj);
    if (book.bid <= 0 && bid <= 0) {
      continue;
    }
    books.push({
      listId: pickString(rec, ['listId']),
      bid: bid > 0 ? bid : book.bid,
      addedAt: pickString(rec, ['addedAt']),
      myRate: pickNumber(rec, ['myRate']),
      book: book,
      commentCount: pickNumber(countObj, ['commentCount']),
      addListCount: pickNumber(countObj, ['addListCount']),
      recentReviewContent: pickString(recentContentObj, ['content']),
      recentReviewRid: pickNumber(recentObj, ['rid']),
      recentReviewScore: pickNumber(recentObj, ['score'])
    });
  }

  return {
    bookList: bookList,
    books: books,
    hasMore: pickBoolean(booksBox, ['hasMore']),
    total: pickNumber(booksBox, ['total']),
    page: page
  };
}
