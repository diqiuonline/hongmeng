export class Routes {
  static readonly LOGIN: string = 'LoginPage';
  static readonly SETTINGS: string = 'SettingsPage';
  static readonly ACCOUNT_SECURITY: string = 'AccountSecurityPage';
  static readonly SEARCH: string = 'SearchPage';
  static readonly FAVORITES: string = 'FavoritesPage';
  static readonly FAVORITE_DETAIL: string = 'FavoriteDetailPage';
  static readonly FORUM: string = 'ForumPage';
  static readonly THREAD: string = 'ThreadPage';
  static readonly USER_PROFILE: string = 'UserProfilePage';
  static readonly USER_RELATION: string = 'UserRelationPage';
  static readonly COMPOSE: string = 'ComposePage';
  static readonly NOTIFICATIONS: string = 'NotificationsPage';
  static readonly MESSAGE_CHAT: string = 'MessageChatPage';
  static readonly BOOK_HUB: string = 'BookHubPage';
  static readonly BOOK_DETAIL: string = 'BookDetailPage';
  static readonly BOOK_LIST_DETAIL: string = 'BookListDetailPage';
  static readonly BOOK_REVIEW_DETAIL: string = 'BookReviewDetailPage';
}

export interface ForumRouteParams {
  fid: number;
  name: string;
}

export interface ThreadRouteParams {
  tid: number;
  title: string;
  pid?: string;
  page?: number;
}

export interface UserProfileRouteParams {
  uid?: number;
  name?: string;
}

export interface UserRelationRouteParams {
  uid: number;
  name?: string;
  initialTab?: number; // 0: 关注, 1: 粉丝, 2: 版块
}

export interface FavoriteDetailRouteParams {
  groupId: number;
  title?: string;
  isMine?: boolean;
}

export interface ComposeRouteParams {
  mode?: string;
  fid?: number;
  forumName?: string;
  tid?: number;
  threadTitle?: string;
  quotePid?: string;
  quoteFloor?: string;
  quoteAuthorName?: string;
  quoteSummary?: string;
  editPid?: string;
  isPrimaryPost?: boolean;
}

export interface MessageChatRouteParams {
  uid: number;
  name?: string;
  avatarUrl?: string;
}

export interface BookDetailRouteParams {
  bid: number;
  title?: string;
}

export interface BookListDetailRouteParams {
  listId: string;
  title?: string;
}

export interface BookReviewDetailRouteParams {
  rid: number;
  title?: string;
  pid?: string;
}

class EmptyRouteParam {
}

/**
 * 集中式 Navigation 路由栈管理器，替代已废弃的 @kit.ArkUI router 模块。
 * 内置防抖保护，避免快速连点导致同一页面重复压栈。
 */
export class AppNavigator {
  private static instance: AppNavigator = new AppNavigator();
  private stack: NavPathStack = new NavPathStack();
  private onReturnToRootCallback: () => void = () => {
  };
  private lastPushName: string = '';
  private lastPushAt: number = 0;

  private constructor() {
    this.stack.setInterception({
      didShow: (
        _from: NavDestinationContext | NavBar,
        to: NavDestinationContext | NavBar,
        _operation: NavigationOperation,
        _isAnimated: boolean
      ) => {
        if (to === 'navBar') {
          this.onReturnToRootCallback();
        }
      }
    });
  }

  static getInstance(): AppNavigator {
    return AppNavigator.instance;
  }

  getStack(): NavPathStack {
    return this.stack;
  }

  setOnReturnToRoot(callback: () => void): void {
    this.onReturnToRootCallback = callback;
  }

  push(name: string, param?: Object): void {
    const now = Date.now();
    const delta = now - this.lastPushAt;
    if (name === this.lastPushName && delta >= 0 && delta < 280) {
      return;
    }
    this.lastPushName = name;
    this.lastPushAt = now;
    this.stack.pushPathByName(name, param, true);
  }

  replace(name: string, param?: Object): void {
    const safeParam: Object = param === undefined ? new EmptyRouteParam() : param;
    this.stack.replacePathByName(name, safeParam, true);
  }

  pop(): void {
    this.stack.pop(true);
  }

  popToRoot(): void {
    this.stack.clear(true);
  }
}
