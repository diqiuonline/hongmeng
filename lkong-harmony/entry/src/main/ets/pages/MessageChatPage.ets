import { LengthMetrics } from '@kit.ArkUI';
import { inputMethod } from '@kit.IMEKit';
import {
  ApiError,
  BlockKind,
  ErrorKind,
  InlineKind,
  PmMessageItem,
  PostBlock,
  PostInline,
  ThreadImageItem
} from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { BasicDataSource } from '../components/BasicDataSource';
import { EmotionPicker } from '../components/EmotionPicker';
import { ImageViewerOverlay } from '../components/ImageViewerOverlay';
import { LinkActionDialog } from '../components/LinkActionDialog';
import { PostImage } from '../components/PostImage';
import { StateView } from '../components/StateView';
import { KEY_NOTICE_COUNT_DIRTY, KEY_PM_LIST_DIRTY, KEY_SESSION_EPOCH } from '../utils/AppConfig';
import { AppNavigator, MessageChatRouteParams, Routes, UserProfileRouteParams } from '../utils/AppRouter';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { parsePmMessageBlocks } from '../utils/ContentUtils';
import { pickImageUris, prepareAndUploadImage } from '../utils/ImageUploadUtils';
import {
  buildPostContentJson,
  formatEmotionToken,
  insertTextAt,
  removeTokenOrCharAt
} from '../utils/PostComposerUtils';
import { formatTime, parseTimestampMs } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

const POLL_INTERVAL_MS: number = 15000;

/**
 * 站内私信聊天页：支持游标加载历史消息、收发多行文本/表情/图片私信、
 * 15 秒前台自动轮询、删除单条消息以及图片全屏查看与站内链接跳转。
 */
@Component
export struct MessageChatPage {
  @State targetUid: number = 0;
  @State targetName: string = '';
  @State targetAvatarUrl: string = '';
  @State targetAvatarFailed: boolean = false;
  @State myUid: number = 0;
  @State messagesCount: number = 0;
  @State hasMore: boolean = false;
  @State nextDate: string = '';
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State loadingOlder: boolean = false;
  @State sending: boolean = false;
  @State uploadingImage: boolean = false;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State draftText: string = '';
  @State showEmotionPicker: boolean = false;
  @State deleteTarget: PmMessageItem | null = null;
  @State deleting: boolean = false;
  @State activeLinkUrl: string = '';

  @State showImageViewer: boolean = false;
  @State viewerImages: ThreadImageItem[] = [];
  @State viewerIndex: number = 0;

  @StorageProp(KEY_IS_DARK) @Watch('onThemeChange') isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;

  private isNearBottom: boolean = true;

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.myUid = 0;
    this.draftText = '';
    this.selectionStart = 0;
    this.selectionEnd = 0;
    this.isNearBottom = true;
    this.loadLatest(true, false);
  }

  onThemeChange(): void {
    this.messageDataSource.notifyDataReload();
  }

  private messages: PmMessageItem[] = [];
  private messageDataSource: BasicDataSource<PmMessageItem> = new BasicDataSource<PmMessageItem>();
  private blockCache: Map<string, PostBlock[]> = new Map<string, PostBlock[]>();
  private scroller: Scroller = new Scroller();
  private inputController: TextAreaController = new TextAreaController();
  private selectionStart: number = 0;
  private selectionEnd: number = 0;
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private pageVisible: boolean = false;
  private loadGen: number = 0;
  private pollTimerId: number = -1;
  private pollingInFlight: boolean = false;

  aboutToDisappear(): void {
    this.disappeared = true;
    this.pageVisible = false;
    this.stopPolling();
  }

  private hideKeyboard(): void {
    try {
      if (!canIUse('SystemCapability.MiscServices.InputMethodFramework')) {
        return;
      }
      inputMethod.getController().stopInputSession().catch(() => {
        // 忽略软键盘收起异常。
      });
    } catch (error) {
      // 忽略软键盘收起异常。
    }
  }

  private startPolling(): void {
    this.stopPolling();
    if (this.disappeared || !this.pageVisible) {
      return;
    }
    this.pollTimerId = setInterval(() => {
      this.pollLatestSilently();
    }, POLL_INTERVAL_MS);
  }

  private stopPolling(): void {
    if (this.pollTimerId >= 0) {
      clearInterval(this.pollTimerId);
      this.pollTimerId = -1;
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
    await this.loadLatest(true, false);
    if (!this.disappeared && this.pageVisible) {
      this.startPolling();
    }
  }

  private async resolveMyUid(): Promise<number> {
    const cached = LkongApi.getInstance().getCachedCurrentUser();
    if (cached !== null && cached.uid > 0) {
      return cached.uid;
    }
    try {
      const me = await LkongApi.getInstance().ensureCurrentUser();
      return me.uid;
    } catch (error) {
      return 0;
    }
  }

  private msgDedupKey(msg: PmMessageItem): string {
    if (msg.id.length > 0) {
      return `id:${msg.id}`;
    }
    return `anon:${msg.uid}_${msg.dateline}_${msg.content}`;
  }

  private cacheKeyFor(msg: PmMessageItem): string {
    return `${this.msgDedupKey(msg)}_${msg.content.length}`;
  }

  private getParsedBlocks(msg: PmMessageItem): PostBlock[] {
    const key = this.cacheKeyFor(msg);
    const cached = this.blockCache.get(key);
    if (cached !== undefined) {
      return cached;
    }
    const parsed = parsePmMessageBlocks(msg.content);
    this.blockCache.set(key, parsed);
    return parsed;
  }

  private syncMessageList(nextList: PmMessageItem[]): void {
    const nextKeys = new Set<string>();
    for (const msg of nextList) {
      const key = this.cacheKeyFor(msg);
      nextKeys.add(key);
      if (!this.blockCache.has(key)) {
        this.blockCache.set(key, parsePmMessageBlocks(msg.content));
      }
    }
    // 清理已被移除消息的旧缓存
    const staleKeys: string[] = [];
    this.blockCache.forEach((_val: PostBlock[], key: string) => {
      if (!nextKeys.has(key)) {
        staleKeys.push(key);
      }
    });
    for (const key of staleKeys) {
      this.blockCache.delete(key);
    }
    this.messages = nextList;
    this.messagesCount = nextList.length;
    this.messageDataSource.setData(nextList);
  }

  private sortAscending(items: PmMessageItem[]): PmMessageItem[] {
    const copy: PmMessageItem[] = [];
    for (const item of items) {
      copy.push(item);
    }
    copy.sort((a: PmMessageItem, b: PmMessageItem) => {
      const ta = parseTimestampMs(a.dateline);
      const tb = parseTimestampMs(b.dateline);
      if (ta > 0 && tb > 0 && ta !== tb) {
        return ta - tb;
      }
      const cmp = a.dateline.localeCompare(b.dateline);
      if (cmp !== 0) {
        return cmp;
      }
      return a.id.localeCompare(b.id);
    });
    return copy;
  }

  private async loadLatest(scrollToBottom: boolean, fromPull: boolean): Promise<void> {
    if (this.targetUid <= 0) {
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '无效的对话用户 ID。';
      return;
    }
    const gen = this.loadGen + 1;
    this.loadGen = gen;
    if (!fromPull) {
      this.loading = true;
    }
    this.loadingOlder = false;
    this.errorMessage = '';
    this.needLogin = false;
    const prevMessages = fromPull ? this.messages : [];
    const prevHasMore = this.hasMore;
    const prevNextDate = this.nextDate;
    try {
      if (this.myUid <= 0) {
        this.myUid = await this.resolveMyUid();
      }
      const res = await LkongApi.getInstance().getPmMessages(
        this.targetUid,
        '',
        () => !this.disappeared && this.loadGen === gen
      );
      if (this.disappeared || this.loadGen !== gen) {
        return;
      }
      if (fromPull && prevMessages.length > 0) {
        const seen = new Set<string>();
        const merged: PmMessageItem[] = [];
        for (const item of prevMessages) {
          const k = this.msgDedupKey(item);
          if (!seen.has(k)) {
            seen.add(k);
            merged.push(item);
          }
        }
        for (const item of res.items) {
          const k = this.msgDedupKey(item);
          if (!seen.has(k)) {
            seen.add(k);
            merged.push(item);
          }
        }
        this.syncMessageList(this.sortAscending(merged));
        if (prevNextDate.length === 0) {
          this.hasMore = res.hasMore && res.nextDate.length > 0;
          this.nextDate = res.nextDate;
        } else {
          this.hasMore = prevHasMore;
          this.nextDate = prevNextDate;
        }
      } else {
        const sorted = this.sortAscending(res.items);
        this.syncMessageList(sorted);
        this.hasMore = res.hasMore && res.nextDate.length > 0;
        this.nextDate = res.nextDate;
      }
      AppStorage.setOrCreate(KEY_NOTICE_COUNT_DIRTY, true);
      AppStorage.setOrCreate(KEY_PM_LIST_DIRTY, true);
      if (scrollToBottom && this.messages.length > 0) {
        this.scrollToLatest();
      }
    } catch (error) {
      if (this.disappeared || this.loadGen !== gen) {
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
        this.errorMessage = '私信记录加载失败，请稍后重试。';
      }
    } finally {
      if (!this.disappeared && this.loadGen === gen) {
        this.loading = false;
        this.refreshing = false;
      }
    }
  }

  private async pollLatestSilently(): Promise<void> {
    if (
      this.disappeared ||
      !this.pageVisible ||
      this.pollingInFlight ||
      this.loading ||
      this.refreshing ||
      this.deleting ||
      this.loadingOlder ||
      this.sending ||
      this.uploadingImage ||
      this.needLogin ||
      this.errorMessage.length > 0 ||
      this.targetUid <= 0 ||
      !CookieStore.getInstance().hasCookie()
    ) {
      return;
    }
    const genSnapshot = this.loadGen;
    this.pollingInFlight = true;
    try {
      const res = await LkongApi.getInstance().getPmMessages(
        this.targetUid,
        '',
        () => !this.disappeared && this.pageVisible && this.loadGen === genSnapshot
      );
      if (this.disappeared || this.loadGen !== genSnapshot) {
        return;
      }
      const existingKeys = new Set<string>();
      for (const m of this.messages) {
        existingKeys.add(this.msgDedupKey(m));
      }
      let addedNew = 0;
      const merged: PmMessageItem[] = [];
      for (const m of this.messages) {
        merged.push(m);
      }
      for (const incoming of res.items) {
        const k = this.msgDedupKey(incoming);
        if (existingKeys.has(k)) {
          continue;
        }
        existingKeys.add(k);
        merged.push(incoming);
        addedNew = addedNew + 1;
      }
      if (addedNew > 0) {
        this.syncMessageList(this.sortAscending(merged));
        AppStorage.setOrCreate(KEY_NOTICE_COUNT_DIRTY, true);
        AppStorage.setOrCreate(KEY_PM_LIST_DIRTY, true);
        if (this.isNearBottom) {
          this.scrollToLatest();
        }
      }
    } catch (error) {
      // 静默轮询失败不打断聊天。
    } finally {
      this.pollingInFlight = false;
    }
  }

  private async loadOlder(): Promise<void> {
    if (this.loading || this.loadingOlder || !this.hasMore || this.nextDate.length === 0) {
      return;
    }
    const genSnapshot = this.loadGen;
    const prevFirstKey = this.messages.length > 0 ? this.msgDedupKey(this.messages[0]) : '';
    const prevCount = this.messages.length;
    const prevNextDate = this.nextDate;
    this.loadingOlder = true;
    try {
      const res = await LkongApi.getInstance().getPmMessages(
        this.targetUid,
        prevNextDate,
        () => !this.disappeared && this.loadGen === genSnapshot
      );
      if (this.disappeared || this.loadGen !== genSnapshot) {
        return;
      }
      const seen = new Set<string>();
      const combined: PmMessageItem[] = [];
      for (const item of res.items) {
        const k = this.msgDedupKey(item);
        if (seen.has(k)) {
          continue;
        }
        seen.add(k);
        combined.push(item);
      }
      for (const item of this.messages) {
        const k = this.msgDedupKey(item);
        if (seen.has(k)) {
          continue;
        }
        seen.add(k);
        combined.push(item);
      }
      const sorted = this.sortAscending(combined);
      const nextHasMore = res.hasMore && res.nextDate.length > 0 && res.nextDate !== prevNextDate;
      this.hasMore = nextHasMore;
      this.nextDate = res.nextDate;
      this.syncMessageList(sorted);

      const addedCount = sorted.length - prevCount;
      if (addedCount > 0) {
        let anchorIdx = addedCount;
        if (prevFirstKey.length > 0) {
          for (let i = 0; i < sorted.length; i++) {
            if (this.msgDedupKey(sorted[i]) === prevFirstKey) {
              anchorIdx = i;
              break;
            }
          }
        }
        const listIdx = (nextHasMore ? 1 : 0) + anchorIdx;
        setTimeout(() => {
          if (this.disappeared) {
            return;
          }
          try {
            this.scroller.scrollToIndex(listIdx, false, ScrollAlign.START);
          } catch (error) {
            // 忽略锚点滚动异常。
          }
        }, 40);
      }
    } catch (error) {
      if (this.disappeared || this.loadGen !== genSnapshot) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      const msg = error instanceof ApiError ? error.message : '加载更早消息失败。';
      showToast(this.getUIContext(), msg);
    } finally {
      if (!this.disappeared && this.loadGen === genSnapshot) {
        this.loadingOlder = false;
      }
    }
  }

  private scrollToLatest(): void {
    if (this.messages.length === 0) {
      return;
    }
    const targetIdx = (this.hasMore ? 1 : 0) + this.messages.length - 1;
    setTimeout(() => {
      if (this.disappeared) {
        return;
      }
      try {
        this.scroller.scrollToIndex(targetIdx, false, ScrollAlign.END);
      } catch (error) {
        // 忽略列表未挂载时的滚动异常。
      }
    }, 60);
  }

  private composerEnabled(): boolean {
    return !this.loading && !this.needLogin && this.errorMessage.length === 0 && this.targetUid > 0;
  }

  private syncCaretLater(caret: number): void {
    setTimeout(() => {
      if (this.disappeared) {
        return;
      }
      try {
        this.inputController.caretPosition(caret);
      } catch (error) {
        // 忽略。
      }
    }, 16);
  }

  private insertEmotionAtCaret(emotionId: number): void {
    const token = formatEmotionToken(emotionId);
    const rawStart = Math.max(0, Math.min(this.draftText.length, this.selectionStart));
    const rawEnd = Math.max(rawStart, Math.min(this.draftText.length, this.selectionEnd));
    let base = this.draftText;
    if (rawEnd > rawStart) {
      base = base.slice(0, rawStart) + base.slice(rawEnd);
    }
    const res = insertTextAt(base, rawStart, token);
    this.draftText = res.text;
    this.selectionStart = res.caret;
    this.selectionEnd = res.caret;
    this.syncCaretLater(res.caret);
  }

  private backspaceDraftAtCaret(): void {
    const rawStart = Math.max(0, Math.min(this.draftText.length, this.selectionStart));
    const rawEnd = Math.max(rawStart, Math.min(this.draftText.length, this.selectionEnd));
    if (rawEnd > rawStart) {
      this.draftText = this.draftText.slice(0, rawStart) + this.draftText.slice(rawEnd);
      this.selectionStart = rawStart;
      this.selectionEnd = rawStart;
      this.syncCaretLater(rawStart);
      return;
    }
    if (rawStart <= 0) {
      return;
    }
    const res = removeTokenOrCharAt(this.draftText, rawStart);
    this.draftText = res.text;
    this.selectionStart = res.caret;
    this.selectionEnd = res.caret;
    this.syncCaretLater(res.caret);
  }

  private async sendText(): Promise<void> {
    if (!this.composerEnabled() || this.sending || this.uploadingImage) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再发送私信');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    const trimmed = this.draftText.trim();
    if (trimmed.length === 0) {
      showToast(this.getUIContext(), '请输入私信内容');
      return;
    }
    this.sending = true;
    try {
      if (this.myUid <= 0) {
        this.myUid = await this.resolveMyUid();
      }
      const created = await LkongApi.getInstance().sendPmText(this.targetUid, buildPostContentJson(trimmed, []));
      if (this.disappeared) {
        return;
      }
      this.draftText = '';
      this.selectionStart = 0;
      this.selectionEnd = 0;
      this.appendMessage(created);
      AppStorage.setOrCreate(KEY_PM_LIST_DIRTY, true);
      AppStorage.setOrCreate(KEY_NOTICE_COUNT_DIRTY, true);
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        const msg = error instanceof ApiError ? error.message : '发送失败，请稍后重试。';
        showToast(this.getUIContext(), msg);
      }
    } finally {
      if (!this.disappeared) {
        this.sending = false;
      }
    }
  }

  private async sendImage(): Promise<void> {
    if (!this.composerEnabled() || this.sending || this.uploadingImage) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再发送图片私信');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    this.uploadingImage = true;
    try {
      const uris = await pickImageUris(1);
      if (this.disappeared || uris.length === 0) {
        return;
      }
      if (this.myUid <= 0) {
        this.myUid = await this.resolveMyUid();
      }
      const uploaded = await prepareAndUploadImage(uris[0], () => !this.disappeared);
      if (this.disappeared) {
        return;
      }
      const created = await LkongApi.getInstance().sendPmImage(this.targetUid, uploaded.key);
      if (this.disappeared) {
        return;
      }
      this.appendMessage(created);
      AppStorage.setOrCreate(KEY_PM_LIST_DIRTY, true);
      AppStorage.setOrCreate(KEY_NOTICE_COUNT_DIRTY, true);
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        const msg = error instanceof ApiError ? error.message : '图片发送失败，请稍后重试。';
        showToast(this.getUIContext(), msg);
      }
    } finally {
      if (!this.disappeared) {
        this.uploadingImage = false;
      }
    }
  }

  private appendMessage(created: PmMessageItem): void {
    const nextList: PmMessageItem[] = [];
    for (const item of this.messages) {
      if (created.id.length > 0 && item.id === created.id) {
        continue;
      }
      nextList.push(item);
    }
    nextList.push({
      id: created.id,
      uid: created.uid > 0 ? created.uid : this.myUid,
      content: created.content,
      dateline: created.dateline
    });
    this.syncMessageList(this.sortAscending(nextList));
    this.scrollToLatest();
  }

  private async confirmDeleteMessage(): Promise<void> {
    if (this.deleteTarget === null || this.deleting) {
      return;
    }
    const target = this.deleteTarget;
    if (target.id.length === 0) {
      this.deleteTarget = null;
      return;
    }
    this.deleting = true;
    try {
      const ok = await LkongApi.getInstance().deletePmMessage(this.targetUid, target.id);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.loadGen = this.loadGen + 1;
        const remaining: PmMessageItem[] = [];
        for (const item of this.messages) {
          if (item.id !== target.id) {
            remaining.push(item);
          }
        }
        this.syncMessageList(remaining);
        this.deleteTarget = null;
        AppStorage.setOrCreate(KEY_PM_LIST_DIRTY, true);
        showToast(this.getUIContext(), '消息已删除');
      } else {
        showToast(this.getUIContext(), '删除未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.deleteTarget = null;
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        const msg = error instanceof ApiError ? error.message : '删除失败，请稍后重试。';
        showToast(this.getUIContext(), msg);
      }
    } finally {
      if (!this.disappeared) {
        this.deleting = false;
      }
    }
  }

  private openUserProfile(): void {
    if (this.targetUid <= 0) {
      return;
    }
    const params: UserProfileRouteParams = {
      uid: this.targetUid,
      name: this.targetName
    };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
  }

  private openImageViewer(clickedMsgId: string, clickedBlockIdx: number, clickedUrl: string): void {
    const allImages: ThreadImageItem[] = [];
    let matchedIndex = -1;
    let urlFallbackIndex = -1;
    for (const msg of this.messages) {
      const blocks = this.getParsedBlocks(msg);
      const senderLabel = this.isSelfMessage(msg) ? '我' : (this.targetName.length > 0 ? this.targetName : '对方');
      for (let bIdx = 0; bIdx < blocks.length; bIdx++) {
        const blk = blocks[bIdx];
        if (blk.kind === BlockKind.IMAGE && blk.imageUrl.length > 0) {
          if (matchedIndex < 0 && msg.id === clickedMsgId && bIdx === clickedBlockIdx) {
            matchedIndex = allImages.length;
          }
          if (urlFallbackIndex < 0 && blk.imageUrl === clickedUrl) {
            urlFallbackIndex = allImages.length;
          }
          allImages.push({
            url: blk.imageUrl,
            pid: msg.id,
            floor: '私信',
            authorName: senderLabel
          });
        }
      }
    }
    if (allImages.length === 0) {
      allImages.push({
        url: clickedUrl,
        pid: '',
        floor: '私信',
        authorName: this.targetName
      });
      matchedIndex = 0;
    }
    const finalIdx = matchedIndex >= 0 ? matchedIndex : (urlFallbackIndex >= 0 ? urlFallbackIndex : 0);
    this.viewerImages = allImages;
    this.viewerIndex = finalIdx;
    this.showImageViewer = true;
  }

  private isSelfMessage(msg: PmMessageItem): boolean {
    if (this.myUid > 0) {
      return msg.uid === this.myUid;
    }
    return msg.uid !== this.targetUid;
  }

  @Builder
  private renderMessageContent(msg: PmMessageItem, isSelf: boolean) {
    Column({ space: 6 }) {
      ForEach(this.getParsedBlocks(msg), (blk: PostBlock, bIdx: number) => {
        if (blk.kind === BlockKind.IMAGE && blk.imageUrl.length > 0) {
          Column() {
            PostImage({
              url: blk.imageUrl,
              altText: blk.imageAlt,
              initialWidth: blk.imageWidth,
              initialHeight: blk.imageHeight,
              onPreview: (url: string) => {
                this.openImageViewer(msg.id, bIdx, url);
              }
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: 210 })
          .alignItems(HorizontalAlign.Start)
        } else {
          Text() {
            ForEach(blk.inlines, (inline: PostInline, iIdx: number) => {
              if (inline.kind === InlineKind.EMOTION && inline.url.length > 0) {
                ImageSpan(inline.url)
                  .width(24)
                  .height(24)
                  .objectFit(ImageFit.Contain)
                  .verticalAlign(ImageSpanAlignment.CENTER)
                  .margin({ left: 2, right: 2 })
              } else if (inline.href.length > 0) {
                Span(inline.text)
                  .fontSize(14)
                  .fontColor(isSelf ? '#FFE7B5' : getTheme(this.isDark).accent)
                  .decoration({
                    type: TextDecorationType.Underline,
                    color: isSelf ? '#FFE7B5' : getTheme(this.isDark).accent
                  })
                  .onClick(() => {
                    this.activeLinkUrl = inline.href;
                  })
              } else {
                Span(inline.text)
                  .fontSize(14)
                  .fontColor(isSelf ? Color.White : getTheme(this.isDark).textPrimary)
              }
            }, (inline: PostInline, iIdx: number) =>
              `${this.isDark ? 'd' : 'l'}_${isSelf ? 's' : 'o'}_${iIdx}_${inline.kind}_${inline.text.length}`
            )
          }
          .minLineHeight(LengthMetrics.vp(20))
          .copyOption(CopyOptions.LocalDevice)
        }
      }, (blk: PostBlock, bIdx: number) =>
        `${this.isDark ? 'd' : 'l'}_${isSelf ? 's' : 'o'}_${bIdx}_${blk.kind}_${blk.imageUrl}`
      )
    }
    .alignItems(HorizontalAlign.Start)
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
            Text(this.targetName.length > 0 ? this.targetName : `用户 #${this.targetUid}`)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .onClick(() => {
                this.openUserProfile();
              })
            Button('主页')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).surfaceMuted)
              .fontColor(getTheme(this.isDark).textPrimary)
              .onClick(() => {
                this.openUserProfile();
              })
            Button('刷新')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .fontColor(getTheme(this.isDark).accent)
              .onClick(() => {
                this.loadLatest(true, false);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 10 })

          if (this.loading) {
            Column() {
              LoadingProgress()
                .width(40)
                .height(40)
                .color(getTheme(this.isDark).accent)
              Text('正在加载私信...')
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
                message: '查看和发送站内私信需要先登录龙空账号。',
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
                  this.loadLatest(true, false);
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            Refresh({ refreshing: $$this.refreshing }) {
              List({ space: 12, scroller: this.scroller }) {
                if (this.hasMore) {
                  ListItem() {
                    Row() {
                      Button(this.loadingOlder ? '加载中...' : '加载更早消息')
                        .fontSize(12)
                        .height(30)
                        .backgroundColor(getTheme(this.isDark).cardBg)
                        .fontColor(getTheme(this.isDark).accent)
                        .enabled(!this.loadingOlder)
                        .onClick(() => {
                          this.loadOlder();
                        })
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                  }
                }

                if (this.messagesCount === 0) {
                  ListItem() {
                    StateView({
                      title: '暂无私信记录',
                      message: '在下方输入文字、表情或发送图片，开始与对方对话。'
                    })
                  }
                }

                LazyForEach(this.messageDataSource, (msg: PmMessageItem) => {
                  ListItem() {
                    Column({ space: 4 }) {
                      Row({ space: 8 }) {
                        if (!this.isSelfMessage(msg)) {
                          if (this.targetAvatarUrl.length > 0 && !this.targetAvatarFailed) {
                            Image(this.targetAvatarUrl)
                              .width(34)
                              .height(34)
                              .borderRadius(17)
                              .objectFit(ImageFit.Cover)
                              .onError(() => {
                                this.targetAvatarFailed = true;
                              })
                              .onClick(() => {
                                this.openUserProfile();
                              })
                          } else {
                            Text(safeAvatarInitial(this.targetName))
                              .width(34)
                              .height(34)
                              .borderRadius(17)
                              .backgroundColor(getTheme(this.isDark).accentBg)
                              .fontColor(getTheme(this.isDark).accent)
                              .fontSize(14)
                              .fontWeight(FontWeight.Medium)
                              .textAlign(TextAlign.Center)
                              .onClick(() => {
                                this.openUserProfile();
                              })
                          }
                        } else {
                          Blank()
                        }

                        Column({ space: 4 }) {
                          Column() {
                            this.renderMessageContent(msg, this.isSelfMessage(msg))
                          }
                          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                          .backgroundColor(
                            this.isSelfMessage(msg)
                              ? getTheme(this.isDark).accentSolid
                              : getTheme(this.isDark).cardBg
                          )
                          .borderRadius(12)
                          .constraintSize({ maxWidth: '74%' })

                          Row({ space: 8 }) {
                            if (msg.dateline.length > 0) {
                              Text(formatTime(msg.dateline))
                                .fontSize(10)
                                .fontColor(getTheme(this.isDark).textMuted)
                            }
                            if (msg.id.length > 0) {
                              Text('删除')
                                .fontSize(10)
                                .fontColor(getTheme(this.isDark).dangerText)
                                .onClick(() => {
                                  this.deleteTarget = msg;
                                })
                            }
                          }
                        }
                        .alignItems(this.isSelfMessage(msg) ? HorizontalAlign.End : HorizontalAlign.Start)

                        if (!this.isSelfMessage(msg)) {
                          Blank()
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)
                    }
                    .width('100%')
                  }
                }, (msg: PmMessageItem) =>
                  `${this.isDark ? 'd' : 'l'}_pm_${this.msgDedupKey(msg)}`
                )
              }
              .width('100%')
              .height('100%')
              .padding({ left: 14, right: 14, top: 6, bottom: 12 })
              .scrollBar(BarState.Auto)
              .onScrollIndex((_start: number, end: number) => {
                const total = (this.hasMore ? 1 : 0) + this.messagesCount;
                this.isNearBottom = total === 0 || end >= total - 2;
              })
            }
            .layoutWeight(1)
            .onRefreshing(() => {
              this.loadLatest(false, true);
            })
          }

          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Button(this.showEmotionPicker ? '键盘' : '表情')
                .fontSize(12)
                .height(36)
                .padding({ left: 10, right: 10 })
                .backgroundColor(
                  this.showEmotionPicker ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).accentBg
                )
                .fontColor(this.showEmotionPicker ? Color.White : getTheme(this.isDark).accent)
                .enabled(this.composerEnabled() && !this.sending && !this.uploadingImage)
                .onClick(() => {
                  if (!this.showEmotionPicker) {
                    this.hideKeyboard();
                  }
                  this.showEmotionPicker = !this.showEmotionPicker;
                })

              Button(this.uploadingImage ? '传图' : '图片')
                .fontSize(12)
                .height(36)
                .padding({ left: 10, right: 10 })
                .backgroundColor(getTheme(this.isDark).accentBg)
                .fontColor(getTheme(this.isDark).accent)
                .enabled(this.composerEnabled() && !this.uploadingImage && !this.sending)
                .onClick(() => {
                  this.sendImage();
                })

              TextArea({
                placeholder: this.composerEnabled() ? '输入私信内容...' : '加载完成后可输入',
                text: this.draftText,
                controller: this.inputController
              })
                .constraintSize({ minHeight: 36, maxHeight: 92 })
                .fontSize(14)
                .fontColor(getTheme(this.isDark).textPrimary)
                .placeholderColor(getTheme(this.isDark).textMuted)
                .backgroundColor(getTheme(this.isDark).inputBg)
                .borderRadius(8)
                .layoutWeight(1)
                .enabled(this.composerEnabled())
                .onFocus(() => {
                  this.showEmotionPicker = false;
                })
                .onTextSelectionChange((start: number, end: number) => {
                  this.selectionStart = start;
                  this.selectionEnd = end;
                })
                .onChange((val: string) => {
                  this.draftText = val;
                })

              Button(this.sending ? '发送中' : '发送')
                .fontSize(12)
                .height(36)
                .padding({ left: 12, right: 12 })
                .backgroundColor(
                  (!this.composerEnabled() || this.sending || this.uploadingImage)
                    ? getTheme(this.isDark).disabledBtnBg
                    : getTheme(this.isDark).accentSolid
                )
                .fontColor(
                  (!this.composerEnabled() || this.sending || this.uploadingImage)
                    ? getTheme(this.isDark).disabledBtnText
                    : Color.White
                )
                .enabled(this.composerEnabled() && !this.sending && !this.uploadingImage)
                .onClick(() => {
                  this.sendText();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Bottom)

            if (this.showEmotionPicker) {
              EmotionPicker({
                onSelect: (id: number) => {
                  this.insertEmotionAtCaret(id);
                },
                onBackspace: () => {
                  this.backspaceDraftAtCaret();
                }
              })
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 12 })
          .backgroundColor(getTheme(this.isDark).tabBarBg)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.deleteTarget !== null) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('删除私信')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Text('确认删除这条私信记录吗？')
                    .fontSize(13)
                    .fontColor(getTheme(this.isDark).textSecondary)
                  Row({ space: 10 }) {
                    Button('取消')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .enabled(!this.deleting)
                      .onClick(() => {
                        if (!this.deleting) {
                          this.deleteTarget = null;
                        }
                      })
                    Button(this.deleting ? '删除中...' : '确认删除')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .enabled(!this.deleting)
                      .onClick(() => {
                        this.confirmDeleteMessage();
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
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            if (!this.deleting) {
              this.deleteTarget = null;
            }
          })
        }

        if (this.activeLinkUrl.length > 0) {
          LinkActionDialog({
            url: this.activeLinkUrl,
            onClose: () => {
              this.activeLinkUrl = '';
            }
          })
        }

        if (this.showImageViewer) {
          ImageViewerOverlay({
            images: this.viewerImages,
            initialIndex: this.viewerIndex,
            onClose: () => {
              this.showImageViewer = false;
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
      const params = ctx.pathInfo.param as MessageChatRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        this.targetUid = params.uid === undefined ? 0 : params.uid;
        this.targetName = params.name === undefined ? '' : params.name;
        this.targetAvatarUrl = params.avatarUrl === undefined ? '' : params.avatarUrl;
      }
      this.pageVisible = true;
      this.bootstrap();
    })
    .onShown(() => {
      this.pageVisible = true;
      if (!this.bootstrapped) {
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadLatest(true, false);
      }
      this.startPolling();
    })
    .onHidden(() => {
      this.pageVisible = false;
      this.stopPolling();
    })
    .onBackPressed(() => {
      if (this.showImageViewer) {
        this.showImageViewer = false;
        return true;
      }
      if (this.activeLinkUrl.length > 0) {
        this.activeLinkUrl = '';
        return true;
      }
      if (this.deleteTarget !== null) {
        if (!this.deleting) {
          this.deleteTarget = null;
        }
        return true;
      }
      if (this.showEmotionPicker) {
        this.showEmotionPicker = false;
        return true;
      }
      return false;
    })
  }
}
