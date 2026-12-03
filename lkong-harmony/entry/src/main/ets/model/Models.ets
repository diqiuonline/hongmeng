/**
 * 领域模型与统一错误类型。
 */

export interface Forum {
  fid: number;
  name: string;
  avatarUrl: string;
  todayPostNum: number;
  info: string;
}

export interface ThreadTag {
  id: number;
  name: string;
}

export interface TopThreadItem {
  tid: number;
  fid: number;
  title: string;
  authorName: string;
  authorId: number;
}

export interface ForumDetailInfo {
  fid: number;
  name: string;
  avatarUrl: string;
  official: boolean;
  isFollow: boolean;
  info: string;
  followers: number;
  threads: number;
  todayPostNum: number;
}

export interface ThreadSummary {
  tid: number;
  title: string;
  authorName: string;
  authorId: number;
  replyCount: number;
  viewCount: number;
  lastPostTime: string;
  isDigest: boolean;
  isTop: boolean;
  highlight: number;
  isLocked: boolean;
  tags: ThreadTag[];
  forumName: string;
  fid: number;
}

export interface ThreadDetail {
  tid: number;
  title: string;
  authorName: string;
  authorId: number;
  authorAvatarUrl: string;
  postTime: string;
  replyCount: number;
  viewCount: number;
  forumName: string;
  fid: number;
  firstPid: string;
  isLocked: boolean;
  isDigest: boolean;
  highlight: number;
  tags: ThreadTag[];
  resolvedPage: number;
}

export interface PostQuote {
  pid: string;
  status: string;
  authorId: number;
  authorName: string;
  contentHtml: string;
}

export interface PostRateItem {
  id: string;
  pid: string;
  num: number;
  reason: string;
  dateline: string;
  userId: number;
  userName: string;
  userAvatarUrl: string;
}

export interface PostItem {
  pid: string;
  floor: string;
  authorName: string;
  authorId: number;
  authorAvatarUrl: string;
  postTime: string;
  contentHtml: string;
  isAuthor: boolean;
  quote: PostQuote | null;
  rates: PostRateItem[];
  longjing: number;
}

export interface PollOptionResult {
  index: number;
  label: string;
  votes: number;
}

export interface PollItem {
  pollId: string;
  uid: number;
  title: string;
  size: number;
  max: number;
  items: string[];
  results: number[];
  endTime: string;
  dateline: string;
  finished: boolean;
  status: string;
  votes: number;
  myPoll: number[];
  permission: boolean;
}

export interface UploadedImage {
  key: string;
  width: number;
  height: number;
}

export interface LocalDraft {
  title: string;
  content: string;
  images: UploadedImage[];
  mentions?: QuickUserItem[];
  updatedAt: number;
}

export interface NoticeCount {
  noticeCount: number;
  fansCount: number;
  rateCount: number;
  atmeCount: number;
  pmCount: number;
}

export interface NoticeReplyUser {
  uid: number;
  name: string;
  pid: string;
}

export interface NoticeItem {
  id: string;
  action: string;
  dateline: string;
  tid: number;
  pid: string;
  title: string;
  summary: string;
  fullContent: string;
  actorId: number;
  actorName: string;
  replyUsers: NoticeReplyUser[];
}

export interface NoticeListResult {
  items: NoticeItem[];
  hasMore: boolean;
  nextDate: string;
}

export interface AtMeItem {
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
  bookBid: number;
  bookTitle: string;
  bookAuthor: string;
  bookScore: number;
  quotePid: string;
  quoteAuthorName: string;
  quoteContentHtml: string;
}

export interface AtMeListResult {
  items: AtMeItem[];
  hasMore: boolean;
  nextDate: string;
}

export interface RateNoticeItem {
  rid: string;
  tid: number;
  pid: string;
  title: string;
  num: number;
  userId: number;
  userName: string;
  dateline: string;
}

export interface RateNoticeListResult {
  items: RateNoticeItem[];
  hasMore: boolean;
  nextDate: string;
}

export interface FanNoticeItem {
  uid: number;
  name: string;
  avatarUrl: string;
  isFollow: boolean;
  verifyInfo: string;
  verifyType: string;
}

export interface FanNoticeListResult {
  items: FanNoticeItem[];
  hasMore: boolean;
  nextDate: string;
}

export interface CurrentUser {
  uid: number;
  name: string;
  avatar: string;
}

export interface QuickUserItem {
  uid: number;
  name: string;
  avatarUrl: string;
}

export interface RelationUserItem {
  uid: number;
  name: string;
  avatarUrl: string;
  isFollow: boolean;
  verifyInfo: string;
  verifyType: string;
}

export interface RelationForumItem {
  fid: number;
  name: string;
  avatarUrl: string;
  isFollow: boolean;
  official: boolean;
}

export interface BlacklistUserItem {
  uid: number;
  name: string;
  avatarUrl: string;
  dateline: string;
  remark: string;
}

export interface AccountBindInfo {
  uid: number;
  name: string;
  email: string;
  phone: string;
  gender: number;
  money: number;
  disableChangeAvatar: boolean;
  disableDeactivate: boolean;
}

export interface HomeData {
  me: CurrentUser;
  forums: Forum[];
}

export interface HotThread {
  tid: number;
  title: string;
  authorName: string;
  authorId: number;
}

export interface HighlightSegment {
  text: string;
  highlight: boolean;
}

export interface SearchThreadItem {
  tid: number;
  rawTitle: string;
  plainTitle: string;
  fid: number;
  forumName: string;
  authorId: number;
  authorName: string;
  dateline: string;
  replyCount: number;
  viewCount: number;
}

export interface SearchThreadsResult {
  threads: SearchThreadItem[];
  searchAfter: string;
  hasMore: boolean;
}

export interface SearchForumItem {
  fid: number;
  name: string;
  avatarUrl: string;
  followers: number;
  threads: number;
  isFollow: boolean;
}

export interface SearchUserItem {
  uid: number;
  name: string;
  avatarUrl: string;
  followers: number;
  isFollow: boolean;
  verifyInfo: string;
  verifyType: string;
}

export interface UserProfile {
  uid: number;
  name: string;
  avatarUrl: string;
  dateline: string;
  points: number;
  gender: number;
  status: number;
  adminLevel: number;
  isFollow: boolean;
  verifyInfo: string;
  verifyType: string;
  followings: number;
  followers: number;
  digests: number;
  posts: number;
  threads: number;
  hasMoney: boolean;
  money: number;
  gems: number;
  levelName: string;
  levelColor: string;
  levelNum: number;
}

export interface UserAssets {
  uid: number;
  hasMoney: boolean;
  money: number;
  gems: number;
}

export interface UserProfilePageData {
  profile: UserProfile;
  threads: ThreadSummary[];
  page: number;
}

export interface UserPostItem {
  pid: string;
  tid: number;
  title: string;
  forumName: string;
  fid: number;
  authorId: number;
  authorName: string;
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

export interface FavoriteGroup {
  id: number;
  title: string;
  count: number;
  uid: number;
  isPublic: boolean;
  description: string;
  dateline: string;
}

export interface FavoriteGroupOption {
  id: number;
  title: string;
  isPublic: boolean;
  hasFavorited: boolean;
}

export interface FavoriteEntry {
  pid: string;
  tid: number;
  title: string;
  forumName: string;
  fid: number;
  authorId: number;
  authorName: string;
  dateline: string;
  contentHtml: string;
  typeName: string;
  bookBid: number;
  bookTitle: string;
  bookAuthor: string;
  bookScore: number;
  quotePid: string;
  quoteAuthorName: string;
  quoteContentHtml: string;
}

export interface FavoriteGroupDetailData {
  group: FavoriteGroup;
  items: FavoriteEntry[];
  page: number;
}

export interface ForumPageData {
  forumName: string;
  forumInfo: ForumDetailInfo | null;
  topThreads: TopThreadItem[];
  threads: ThreadSummary[];
  page: number;
}

export interface ThreadPageData {
  thread: ThreadDetail;
  posts: PostItem[];
  page: number;
}

export interface LoginResult {
  uid: number;
  name: string;
  twoWay: string;
  serverTime: string;
}

export interface ThreadImageItem {
  url: string;
  pid: string;
  floor: string;
  authorName: string;
}

export interface EditablePostData {
  tid: number;
  pid: string;
  title: string;
  firstPid: string;
  content: string;
  authorId: number;
  isLocked: boolean;
}

export interface PmConversationItem {
  uid: number;
  name: string;
  avatarUrl: string;
  lastTime: string;
  newCount: number;
  content: string;
}

export interface PmConversationListResult {
  items: PmConversationItem[];
  hasMore: boolean;
  nextDate: string;
}

export interface PmMessageItem {
  id: string;
  uid: number;
  content: string;
  dateline: string;
}

export interface PmMessageListResult {
  items: PmMessageItem[];
  hasMore: boolean;
  nextDate: string;
}

export interface PunchInfo {
  uid: number;
  isPunch: boolean;
  punchDay: number;
  punchAllDay: number;
  punchHighestDay: number;
}

// 书库 / 书评 / 书单模型
export interface BookSummary {
  bid: number;
  title: string;
  author: string;
  coverUrl: string;
  wordCount: number;
  finished: boolean;
  tags: string[];
  intro: string;
  score: number;
  rateCount: number;
}

export interface BookCatalogResult {
  list: BookSummary[];
  categories: string[];
  nextCursor: string;
  hasMore: boolean;
}

export interface BookReviewItem {
  rid: number;
  bid: number;
  tid: number;
  pid: string;
  authorId: number;
  authorName: string;
  authorAvatarUrl: string;
  score: number;
  contentHtml: string;
  dateline: string;
  lastPostTime: string;
  replies: number;
  likes: number;
  likedUp: boolean;
  likedDown: boolean;
  gems: number;
  bookTitle: string;
  bookAuthor: string;
  bookCoverUrl: string;
}

export interface BookReviewListResult {
  items: BookReviewItem[];
  hasMore: boolean;
}

export interface BookDetailData {
  book: BookSummary;
  myRate: number;
  banned: boolean;
  link: string;
  ratePercents: number[];
}

export interface BookReviewDetailData {
  review: BookReviewItem;
  book: BookSummary;
  firstPid: string;
  isLocked: boolean;
  views: number;
  resolvedPage: number;
  posts: PostItem[];
}

export interface BookListSummary {
  listId: string;
  uid: number;
  title: string;
  description: string;
  category: string;
  bookCount: number;
  viewCount: number;
  favoritedCount: number;
  createdAt: string;
  lastActiveAt: string;
  authorName: string;
  authorAvatarUrl: string;
  coverUrl: string;
  isFavorited: boolean;
}

export interface BookListPageResult {
  items: BookListSummary[];
  hasMore: boolean;
  total: number;
}

export interface BookListBookItem {
  listId: string;
  bid: number;
  addedAt: string;
  myRate: number;
  book: BookSummary;
  commentCount: number;
  addListCount: number;
  recentReviewContent: string;
  recentReviewRid: number;
  recentReviewScore: number;
}

export interface BookListDetailData {
  bookList: BookListSummary;
  books: BookListBookItem[];
  hasMore: boolean;
  total: number;
  page: number;
}

export class InlineKind {
  static readonly TEXT: string = 'text';
  static readonly EMOTION: string = 'emotion';
}

export interface PostInline {
  kind: string;
  text: string;
  url: string;
  href: string;
  bold: boolean;
  italic: boolean;
  underline: boolean;
  strike: boolean;
  code: boolean;
}

export class BlockKind {
  static readonly PARAGRAPH: string = 'paragraph';
  static readonly HEADING: string = 'heading';
  static readonly QUOTE: string = 'quote';
  static readonly CODE_BLOCK: string = 'code_block';
  static readonly IMAGE: string = 'image';
  static readonly DIVIDER: string = 'divider';
  static readonly POLL: string = 'poll';
  static readonly VIDEO: string = 'video';
}

export interface PostBlock {
  kind: string;
  inlines: PostInline[];
  imageUrl: string;
  imageAlt: string;
  imageWidth: number;
  imageHeight: number;
  pollId: string;
  videoUrl: string;
}

/**
 * 统一错误分类，页面根据 kind 决定展示“去登录”“重试”还是“站点结构变化”。
 */
export class ErrorKind {
  static readonly NETWORK: string = 'NETWORK';
  static readonly AUTH: string = 'AUTH';
  static readonly HTTP: string = 'HTTP';
  static readonly PARSE: string = 'PARSE';
  static readonly CANCELLED: string = 'CANCELLED';
  static readonly UNKNOWN: string = 'UNKNOWN';
}

export class ApiError extends Error {
  kind: string;
  statusCode: number;

  constructor(kind: string, message: string, statusCode: number = 0) {
    super(message);
    this.name = 'ApiError';
    this.kind = kind;
    this.statusCode = statusCode;
  }
}
