export class LkongLinkKind {
  static readonly NONE: string = 'none';
  static readonly THREAD: string = 'thread';
  static readonly FORUM: string = 'forum';
  static readonly USER: string = 'user';
  static readonly COLLECTION: string = 'collection';
  static readonly BOOK: string = 'book';
  static readonly BOOKLIST: string = 'booklist';
  static readonly BOOKREVIEW: string = 'bookreview';
}

export interface ParsedLkongLink {
  kind: string;
  id: number;
  strId: string;
  pid: string;
  page: number;
}

/**
 * 识别龙空站内链接（帖子、版块、用户主页、收藏夹、书籍、书单、书评），支持直达应用内对应页面。
 * 兼容 lkong.com / lkong.cn、www/m 子域以及旧版 Discuz 帖子 URL。
 */
export function parseLkongUrl(rawUrl: string): ParsedLkongLink {
  const empty: ParsedLkongLink = {
    kind: LkongLinkKind.NONE,
    id: 0,
    strId: '',
    pid: '',
    page: 1
  };
  const trimmed = rawUrl.trim();
  if (trimmed.length === 0) {
    return empty;
  }

  const hostMatch = /^https?:\/\/((?:www\.|m\.)?lkong\.(?:com|cn))(\/[^#\s]*)?(#.*)?$/i.exec(trimmed);
  if (hostMatch === null) {
    return empty;
  }
  const pathWithQuery = hostMatch[2] !== undefined ? hostMatch[2] : '';
  const hashPart = hostMatch[3] !== undefined ? hostMatch[3] : '';

  const qIndex = pathWithQuery.indexOf('?');
  const pathOnly = qIndex >= 0 ? pathWithQuery.slice(0, qIndex) : pathWithQuery;
  const queryPart = qIndex >= 0 ? pathWithQuery.slice(qIndex + 1) : '';

  // 新版帖子：/thread/{tid} 或 /thread/{tid}/{page}
  const threadMatch = /^\/thread\/(\d+)(?:\/(\d+))?(?:\/|$)/i.exec(pathOnly);
  if (threadMatch !== null) {
    const tid = Number(threadMatch[1]);
    const pageNum = threadMatch[2] !== undefined ? Number(threadMatch[2]) : extractPageParam(queryPart);
    if (!isNaN(tid) && tid > 0) {
      return {
        kind: LkongLinkKind.THREAD,
        id: tid,
        strId: '',
        pid: extractPidParam(queryPart, hashPart),
        page: !isNaN(pageNum) && pageNum > 0 ? pageNum : 1
      };
    }
  }

  // 旧版 Discuz 帖子：/thread-{tid}-{page}-1.html
  const legacyThreadMatch = /^\/thread-(\d+)-(\d+)-\d+\.html$/i.exec(pathOnly);
  if (legacyThreadMatch !== null) {
    const tid = Number(legacyThreadMatch[1]);
    const pageNum = Number(legacyThreadMatch[2]);
    if (!isNaN(tid) && tid > 0) {
      return {
        kind: LkongLinkKind.THREAD,
        id: tid,
        strId: '',
        pid: extractPidParam(queryPart, hashPart),
        page: !isNaN(pageNum) && pageNum > 0 ? pageNum : 1
      };
    }
  }

  // 旧版 Discuz forum.php?mod=viewthread&tid=12345
  if (/^\/forum\.php$/i.test(pathOnly)) {
    const tidParam = /(?:^|&)tid=(\d+)/i.exec(queryPart);
    if (tidParam !== null) {
      const tid = Number(tidParam[1]);
      if (!isNaN(tid) && tid > 0) {
        return {
          kind: LkongLinkKind.THREAD,
          id: tid,
          strId: '',
          pid: extractPidParam(queryPart, hashPart),
          page: extractPageParam(queryPart)
        };
      }
    }
  }

  const forumMatch = /^\/forum\/(\d+)(?:\/|$)/i.exec(pathOnly);
  if (forumMatch !== null) {
    const fid = Number(forumMatch[1]);
    if (!isNaN(fid) && fid > 0) {
      return {
        kind: LkongLinkKind.FORUM,
        id: fid,
        strId: '',
        pid: '',
        page: 1
      };
    }
  }

  // 旧版 Discuz 版块：/forum-{fid}-{page}.html
  const legacyForumMatch = /^\/forum-(\d+)-\d+\.html$/i.exec(pathOnly);
  if (legacyForumMatch !== null) {
    const fid = Number(legacyForumMatch[1]);
    if (!isNaN(fid) && fid > 0) {
      return {
        kind: LkongLinkKind.FORUM,
        id: fid,
        strId: '',
        pid: '',
        page: 1
      };
    }
  }

  const userMatch = /^\/user\/(\d+)(?:\/|$)/i.exec(pathOnly);
  if (userMatch !== null) {
    const uid = Number(userMatch[1]);
    if (!isNaN(uid) && uid > 0) {
      return {
        kind: LkongLinkKind.USER,
        id: uid,
        strId: '',
        pid: '',
        page: 1
      };
    }
  }

  // 旧版 Discuz 用户空间：/space-uid-{uid}.html
  const legacyUserMatch = /^\/space-uid-(\d+)\.html$/i.exec(pathOnly);
  if (legacyUserMatch !== null) {
    const uid = Number(legacyUserMatch[1]);
    if (!isNaN(uid) && uid > 0) {
      return {
        kind: LkongLinkKind.USER,
        id: uid,
        strId: '',
        pid: '',
        page: 1
      };
    }
  }

  const collectionMatch = /^\/(?:collection|favorite)\/(\d+)(?:\/|$)/i.exec(pathOnly);
  if (collectionMatch !== null) {
    const gid = Number(collectionMatch[1]);
    if (!isNaN(gid) && gid > 0) {
      return {
        kind: LkongLinkKind.COLLECTION,
        id: gid,
        strId: '',
        pid: '',
        page: 1
      };
    }
  }

  const bookMatch = /^\/book\/(\d+)(?:\/|$)/i.exec(pathOnly);
  if (bookMatch !== null) {
    const bid = Number(bookMatch[1]);
    if (!isNaN(bid) && bid > 0) {
      return {
        kind: LkongLinkKind.BOOK,
        id: bid,
        strId: '',
        pid: '',
        page: 1
      };
    }
  }

  const bookListMatch = /^\/booklist\/([A-Za-z0-9_-]+)(?:\/|$)/i.exec(pathOnly);
  if (bookListMatch !== null) {
    const listSlug = bookListMatch[1].toLowerCase();
    if (listSlug !== 'favorites' && listSlug !== 'create' && listSlug !== 'edit' && listSlug !== 'new') {
      return {
        kind: LkongLinkKind.BOOKLIST,
        id: 0,
        strId: bookListMatch[1],
        pid: '',
        page: 1
      };
    }
  }

  const bookReviewMatch = /^\/bookreview\/(\d+)(?:\/(\d+))?(?:\/|$)/i.exec(pathOnly);
  if (bookReviewMatch !== null) {
    const rid = Number(bookReviewMatch[1]);
    const pageNum = bookReviewMatch[2] !== undefined ? Number(bookReviewMatch[2]) : extractPageParam(queryPart);
    if (!isNaN(rid) && rid > 0) {
      return {
        kind: LkongLinkKind.BOOKREVIEW,
        id: rid,
        strId: '',
        pid: extractPidParam(queryPart, hashPart),
        page: !isNaN(pageNum) && pageNum > 0 ? pageNum : 1
      };
    }
  }

  return empty;
}

function extractPageParam(queryPart: string): number {
  const match = /(?:^|&)page=(\d+)/i.exec(queryPart);
  if (match !== null) {
    const num = Number(match[1]);
    if (!isNaN(num) && num > 0) {
      return num;
    }
  }
  return 1;
}

function extractPidParam(queryPart: string, hashPart: string): string {
  const queryMatch = /(?:^|&)pid=([^&#]+)/i.exec(queryPart);
  if (queryMatch !== null && queryMatch[1].length > 0) {
    try {
      return decodeURIComponent(queryMatch[1]);
    } catch (error) {
      return queryMatch[1];
    }
  }
  const hashMatch = /(?:^|[#?&])pid=([^&#]+)/i.exec(hashPart);
  if (hashMatch !== null && hashMatch[1].length > 0) {
    try {
      return decodeURIComponent(hashMatch[1]);
    } catch (error) {
      return hashMatch[1];
    }
  }
  return '';
}
