import { inputMethod } from '@kit.IMEKit';
import { ApiError, ErrorKind, QuickUserItem, ThreadImageItem, UploadedImage } from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DraftPrefs } from '../store/DraftPrefs';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { EmotionPicker } from '../components/EmotionPicker';
import { AttachmentItem, ImageAttachmentBar } from '../components/ImageAttachmentBar';
import { ImageViewerOverlay } from '../components/ImageViewerOverlay';
import { LinkActionDialog } from '../components/LinkActionDialog';
import { PostCard } from '../components/PostCard';
import { StateView } from '../components/StateView';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { extractImagesFromContent } from '../utils/ContentUtils';
import { pickImageUris, prepareAndUploadImage } from '../utils/ImageUploadUtils';
import {
  buildPostContentJson,
  formatEmotionToken,
  hasPublishableContent,
  insertTextAt,
  MentionRef,
  parseEditablePostContent,
  remapImagePlaceholders,
  removeTokenOrCharAt,
  uploadedImageUrl
} from '../utils/PostComposerUtils';
import {
  KEY_FORUM_REFRESH_FID,
  KEY_THREAD_REFRESH_LOU,
  KEY_THREAD_REFRESH_PID,
  KEY_THREAD_REFRESH_SEQ,
  KEY_THREAD_REFRESH_TID
} from '../utils/AppConfig';
import { AppNavigator, ComposeRouteParams, Routes, ThreadRouteParams } from '../utils/AppRouter';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

const MAX_TITLE_LENGTH: number = 26;
const MAX_ATTACHMENTS: number = 9;

/**
 * 统一发布与编辑页：支持发新帖（mode='new'）、回复/引用回复（mode='reply'）与编辑自己的主楼/楼层（mode='edit'）。
 * 支持光标处插入官方表情与 @提及用户、系统相册选图压缩调序上传、无损编辑风险提示、实时预览看图与 UID 隔离草稿。
 */
@Component
export struct ComposePage {
  @State mode: string = 'reply';
  @State fid: number = 0;
  @State forumName: string = '';
  @State tid: number = 0;
  @State threadTitle: string = '';
  @State quotePid: string = '';
  @State quoteFloor: string = '';
  @State quoteAuthorName: string = '';
  @State quoteSummary: string = '';
  @State editPid: string = '';
  @State isPrimaryPost: boolean = false;

  @State loadingEdit: boolean = false;
  @State editLoadError: string = '';
  @State editNeedLogin: boolean = false;
  @State editLocked: boolean = false;
  @State editLossWarnings: string[] = [];

  @State titleText: string = '';
  @State contentText: string = '';
  @State attachments: AttachmentItem[] = [];
  @State mentionRefs: MentionRef[] = [];
  @State showEmotionPicker: boolean = false;
  @State previewMode: boolean = false;
  @State previewJson: string = '';
  @State submitting: boolean = false;
  @State draftRestored: boolean = false;

  @State showMentionModal: boolean = false;
  @State mentionQuery: string = '';
  @State mentionSearching: boolean = false;
  @State mentionResults: QuickUserItem[] = [];
  @State mentionSearchHint: string = '输入龙空用户名关键词搜索，点击即可 @提及';

  @State showLossConfirmModal: boolean = false;
  @State showLeaveConfirmModal: boolean = false;
  @State activeLinkUrl: string = '';

  @State showImageViewer: boolean = false;
  @State viewerImages: ThreadImageItem[] = [];
  @State viewerIndex: number = 0;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  private contentController: TextAreaController = new TextAreaController();
  private selectionStart: number = 0;
  private selectionEnd: number = 0;
  private draftKey: string = '';
  private draftInitialized: boolean = false;
  private draftTimerId: number = -1;
  private uploadRunning: boolean = false;
  private submitted: boolean = false;
  private attachmentSeq: number = 0;
  private readyHandled: boolean = false;
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private userEditedBeforeBootstrap: boolean = false;
  private originalTitle: string = '';
  private originalTitleLen: number = 0;
  private originalContent: string = '';
  private originalImagesSig: string = '';
  private mentionSearchSeq: number = 0;

  aboutToDisappear(): void {
    this.disappeared = true;
    if (this.draftTimerId >= 0) {
      clearTimeout(this.draftTimerId);
      this.draftTimerId = -1;
    }
    if (this.draftInitialized && !this.submitted && this.mode !== 'edit') {
      this.saveDraftNow();
    }
  }

  private hideKeyboard(): void {
    try {
      if (canIUse('SystemCapability.MiscServices.InputMethodFramework')) {
        inputMethod.getController().stopInputSession().catch(() => {
        });
      }
    } catch (error) {
      // 忽略软键盘未弹出时的收起异常。
    }
  }

  private async resolveCurrentUid(): Promise<number> {
    const cached = LkongApi.getInstance().getCachedCurrentUser();
    if (cached !== null && cached.uid > 0) {
      return cached.uid;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      return 0;
    }
    try {
      const me = await LkongApi.getInstance().ensureCurrentUser();
      return me.uid;
    } catch (error) {
      return 0;
    }
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    await DraftPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }

    const uid = await this.resolveCurrentUid();
    if (this.disappeared) {
      return;
    }
    if (this.mode === 'new') {
      this.draftKey = DraftPrefs.buildNewThreadDraftKey(this.fid, uid);
    } else if (this.mode === 'reply') {
      this.draftKey = DraftPrefs.buildReplyDraftKey(this.tid, this.quotePid, uid);
    } else {
      this.draftKey = '';
    }
    this.bootstrapped = true;

    if (this.mode === 'edit') {
      await this.loadPostForEdit();
      return;
    }

    const saved = await DraftPrefs.getInstance().getDraft(this.draftKey);
    if (this.disappeared) {
      return;
    }
    if (saved !== null && !this.userEditedBeforeBootstrap) {
      this.titleText = this.mode === 'new' ? saved.title : '';
      this.contentText = saved.content;
      this.selectionStart = saved.content.length;
      this.selectionEnd = saved.content.length;
      const restoredItems: AttachmentItem[] = [];
      for (const img of saved.images) {
        this.attachmentSeq = this.attachmentSeq + 1;
        restoredItems.push({
          localId: `draft_${this.attachmentSeq}`,
          localUri: '',
          status: 'done',
          errorText: '',
          key: img.key,
          width: img.width,
          height: img.height
        });
      }
      this.attachments = restoredItems;
      const restoredMentions: MentionRef[] = [];
      if (saved.mentions !== undefined) {
        for (const m of saved.mentions) {
          if (m.uid > 0 && m.name.length > 0) {
            restoredMentions.push({ uid: m.uid, name: m.name });
          }
        }
      }
      this.mentionRefs = restoredMentions;
      this.draftRestored = true;
      showToast(this.getUIContext(), '已恢复上次未发送的本地草稿');
    }
    this.draftInitialized = true;
  }

  private buildImagesSignature(items: AttachmentItem[]): string {
    const keys: string[] = [];
    for (const item of items) {
      if (item.status === 'done' && item.key.length > 0) {
        keys.push(item.key);
      }
    }
    return keys.join('|');
  }

  private async loadPostForEdit(): Promise<void> {
    if (this.tid <= 0 || this.editPid.length === 0) {
      this.editLoadError = '无效的编辑帖子参数。';
      this.editNeedLogin = false;
      return;
    }
    this.loadingEdit = true;
    this.editLoadError = '';
    this.editNeedLogin = false;
    this.editLossWarnings = [];
    try {
      const post = await LkongApi.getInstance().getPostForEdit(this.tid, this.editPid);
      if (this.disappeared) {
        return;
      }
      if (post.firstPid.length > 0) {
        this.isPrimaryPost = post.firstPid === this.editPid;
      }
      this.editLocked = post.isLocked;
      if (this.isPrimaryPost) {
        this.titleText = post.title.length > 0 ? post.title : this.threadTitle;
      }
      const parsed = parseEditablePostContent(post.content);
      this.contentText = parsed.text;
      this.selectionStart = parsed.text.length;
      this.selectionEnd = parsed.text.length;
      this.mentionRefs = parsed.mentions;
      this.editLossWarnings = parsed.lossWarnings;

      const loadedItems: AttachmentItem[] = [];
      for (const img of parsed.images) {
        this.attachmentSeq = this.attachmentSeq + 1;
        loadedItems.push({
          localId: `edit_${this.attachmentSeq}`,
          localUri: '',
          status: 'done',
          errorText: '',
          key: img.key,
          width: img.width,
          height: img.height
        });
      }
      this.attachments = loadedItems;

      this.originalTitle = this.titleText;
      this.originalTitleLen = this.titleText.length;
      this.originalContent = parsed.text;
      this.originalImagesSig = this.buildImagesSignature(loadedItems);

      if (post.isLocked) {
        showToast(this.getUIContext(), '该楼层已被锁定，禁止编辑');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.editNeedLogin = true;
        this.editLoadError = error.message;
      } else {
        this.editLoadError = error instanceof ApiError ? error.message : '加载原帖内容失败，请重试。';
      }
    } finally {
      if (!this.disappeared) {
        this.loadingEdit = false;
      }
    }
  }

  private effectiveMaxTitleLength(): number {
    if (this.mode === 'edit' && this.originalTitleLen > MAX_TITLE_LENGTH) {
      return this.originalTitleLen;
    }
    return MAX_TITLE_LENGTH;
  }

  private collectUploadedImages(): UploadedImage[] {
    const images: UploadedImage[] = [];
    for (const item of this.attachments) {
      if (item.status === 'done' && item.key.length > 0) {
        images.push({
          key: item.key,
          width: item.width,
          height: item.height
        });
      }
    }
    return images;
  }

  private scheduleDraftSave(): void {
    if (this.disappeared || this.mode === 'edit' || !this.draftInitialized || this.submitted) {
      return;
    }
    if (this.draftTimerId >= 0) {
      clearTimeout(this.draftTimerId);
    }
    this.draftTimerId = setTimeout(() => {
      this.draftTimerId = -1;
      if (!this.disappeared) {
        this.saveDraftNow();
      }
    }, 500);
  }

  private saveDraftNow(): void {
    if (this.mode === 'edit' || !this.draftInitialized || this.submitted || this.draftKey.length === 0) {
      return;
    }
    const savedMentions: QuickUserItem[] = [];
    for (const ref of this.mentionRefs) {
      if (ref.uid > 0 && ref.name.length > 0) {
        savedMentions.push({
          uid: ref.uid,
          name: ref.name,
          avatarUrl: ''
        });
      }
    }
    DraftPrefs.getInstance().saveDraft(this.draftKey, {
      title: this.mode === 'new' ? this.titleText : '',
      content: this.contentText,
      images: this.collectUploadedImages(),
      mentions: savedMentions,
      updatedAt: Date.now()
    });
  }

  private flushPendingDraftSave(): void {
    if (this.draftTimerId >= 0) {
      clearTimeout(this.draftTimerId);
      this.draftTimerId = -1;
      this.saveDraftNow();
    }
  }

  private async clearLocalDraft(): Promise<void> {
    this.titleText = '';
    this.contentText = '';
    this.selectionStart = 0;
    this.selectionEnd = 0;
    this.attachments = [];
    this.mentionRefs = [];
    this.draftRestored = false;
    this.previewJson = '';
    await DraftPrefs.getInstance().clearDraft(this.draftKey);
    if (!this.disappeared) {
      showToast(this.getUIContext(), '已清空草稿');
    }
  }

  private hasAnyDraftContent(): boolean {
    return this.titleText.trim().length > 0 || this.contentText.trim().length > 0 || this.attachments.length > 0;
  }

  private hasUnsavedChanges(): boolean {
    if (this.submitted) {
      return false;
    }
    if (this.mode === 'edit') {
      if (this.loadingEdit || this.editLoadError.length > 0) {
        return false;
      }
      if (this.isPrimaryPost && this.titleText !== this.originalTitle) {
        return true;
      }
      if (this.contentText !== this.originalContent) {
        return true;
      }
      return this.buildImagesSignature(this.attachments) !== this.originalImagesSig;
    }
    return this.hasUploadingImages();
  }

  private requestLeavePage(): void {
    if (this.submitting) {
      return;
    }
    this.flushPendingDraftSave();
    if (this.hasUnsavedChanges()) {
      this.hideKeyboard();
      this.showLeaveConfirmModal = true;
      return;
    }
    AppNavigator.getInstance().pop();
  }

  private hasUploadingImages(): boolean {
    for (const item of this.attachments) {
      if (item.status === 'uploading') {
        return true;
      }
    }
    return false;
  }

  private hasFailedImages(): boolean {
    for (const item of this.attachments) {
      if (item.status === 'error') {
        return true;
      }
    }
    return false;
  }

  private syncCaretLater(caret: number): void {
    setTimeout(() => {
      if (this.disappeared) {
        return;
      }
      try {
        this.contentController.caretPosition(caret);
      } catch (error) {
        // 忽略未聚焦时的光标同步异常。
      }
    }, 16);
  }

  private insertTokenAtCaret(token: string): void {
    this.userEditedBeforeBootstrap = true;
    const rawStart = Math.max(0, Math.min(this.contentText.length, this.selectionStart));
    const rawEnd = Math.max(rawStart, Math.min(this.contentText.length, this.selectionEnd));
    let baseText = this.contentText;
    if (rawEnd > rawStart) {
      baseText = baseText.slice(0, rawStart) + baseText.slice(rawEnd);
    }
    const edited = insertTextAt(baseText, rawStart, token);
    this.contentText = edited.text;
    this.selectionStart = edited.caret;
    this.selectionEnd = edited.caret;
    this.syncCaretLater(edited.caret);
    this.scheduleDraftSave();
  }

  private backspaceAtCaret(): void {
    this.userEditedBeforeBootstrap = true;
    const rawStart = Math.max(0, Math.min(this.contentText.length, this.selectionStart));
    const rawEnd = Math.max(rawStart, Math.min(this.contentText.length, this.selectionEnd));
    if (rawEnd > rawStart) {
      this.contentText = this.contentText.slice(0, rawStart) + this.contentText.slice(rawEnd);
      this.selectionStart = rawStart;
      this.selectionEnd = rawStart;
      this.syncCaretLater(rawStart);
      this.scheduleDraftSave();
      return;
    }
    if (rawStart <= 0) {
      return;
    }
    const edited = removeTokenOrCharAt(this.contentText, rawStart);
    this.contentText = edited.text;
    this.selectionStart = edited.caret;
    this.selectionEnd = edited.caret;
    this.syncCaretLater(edited.caret);
    this.scheduleDraftSave();
  }

  private openMentionModal(): void {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再使用 @提及');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    this.hideKeyboard();
    this.showEmotionPicker = false;
    this.mentionQuery = '';
    this.mentionResults = [];
    this.mentionSearchHint = '输入龙空用户名关键词搜索，点击即可 @提及';
    this.showMentionModal = true;
  }

  private async runMentionSearch(): Promise<void> {
    const q = this.mentionQuery.trim();
    if (q.length === 0) {
      showToast(this.getUIContext(), '请输入要搜索的用户名');
      return;
    }
    const seq = this.mentionSearchSeq + 1;
    this.mentionSearchSeq = seq;
    this.mentionSearching = true;
    this.mentionSearchHint = '';
    try {
      const list = await LkongApi.getInstance().quickSearchUsers(q, () => !this.disappeared && this.mentionSearchSeq === seq);
      if (this.disappeared || this.mentionSearchSeq !== seq) {
        return;
      }
      this.mentionResults = list;
      if (list.length === 0) {
        this.mentionSearchHint = `未找到包含「${q}」的用户`;
      }
    } catch (error) {
      if (this.disappeared || this.mentionSearchSeq !== seq) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.CANCELLED) {
        return;
      }
      this.mentionSearchHint = error instanceof ApiError ? error.message : '用户搜索失败，请重试。';
    } finally {
      if (!this.disappeared && this.mentionSearchSeq === seq) {
        this.mentionSearching = false;
      }
    }
  }

  private pickMentionUser(user: QuickUserItem): void {
    if (user.uid <= 0 || user.name.length === 0) {
      return;
    }
    let exists = false;
    for (const ref of this.mentionRefs) {
      if (ref.name === user.name) {
        exists = true;
        break;
      }
    }
    if (!exists) {
      const nextRefs: MentionRef[] = [];
      for (const ref of this.mentionRefs) {
        nextRefs.push(ref);
      }
      nextRefs.push({ uid: user.uid, name: user.name });
      this.mentionRefs = nextRefs;
    }
    this.showMentionModal = false;
    this.insertTokenAtCaret(`@${user.name} `);
  }

  private async pickImages(): Promise<void> {
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再上传图片');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    const remaining = MAX_ATTACHMENTS - this.attachments.length;
    if (remaining <= 0) {
      showToast(this.getUIContext(), `最多只能添加 ${MAX_ATTACHMENTS} 张图片`);
      return;
    }
    this.userEditedBeforeBootstrap = true;
    try {
      const uris = await pickImageUris(remaining);
      if (this.disappeared || uris.length === 0) {
        return;
      }
      const nextList: AttachmentItem[] = [];
      for (const existing of this.attachments) {
        nextList.push(existing);
      }
      for (const uri of uris) {
        if (nextList.length >= MAX_ATTACHMENTS) {
          break;
        }
        this.attachmentSeq = this.attachmentSeq + 1;
        nextList.push({
          localId: `img_${this.attachmentSeq}`,
          localUri: uri,
          status: 'uploading',
          errorText: '',
          key: '',
          width: 0,
          height: 0
        });
      }
      this.attachments = nextList;
      this.processUploadQueue();
    } catch (error) {
      if (!this.disappeared) {
        showToast(this.getUIContext(), '打开相册失败，请稍后重试');
      }
    }
  }

  private updateAttachmentItem(updated: AttachmentItem): void {
    const nextList: AttachmentItem[] = [];
    for (const item of this.attachments) {
      if (item.localId === updated.localId) {
        nextList.push(updated);
      } else {
        nextList.push(item);
      }
    }
    this.attachments = nextList;
  }

  private failRemainingUploading(errorText: string): void {
    const nextList: AttachmentItem[] = [];
    for (const item of this.attachments) {
      if (item.status === 'uploading') {
        nextList.push({
          localId: item.localId,
          localUri: item.localUri,
          status: 'error',
          errorText: errorText,
          key: '',
          width: 0,
          height: 0
        });
      } else {
        nextList.push(item);
      }
    }
    this.attachments = nextList;
  }

  private retryAttachment(localId: string): void {
    for (const item of this.attachments) {
      if (item.localId === localId && item.localUri.length > 0) {
        this.updateAttachmentItem({
          localId: item.localId,
          localUri: item.localUri,
          status: 'uploading',
          errorText: '',
          key: '',
          width: 0,
          height: 0
        });
        this.processUploadQueue();
        break;
      }
    }
  }

  private collectDoneKeyIndexMap(): Map<string, number> {
    const indexMap: Map<string, number> = new Map<string, number>();
    let doneIdx = 0;
    for (const item of this.attachments) {
      if (item.status === 'done' && item.key.length > 0) {
        indexMap.set(item.localId, doneIdx);
        doneIdx = doneIdx + 1;
      }
    }
    return indexMap;
  }

  private applyRemappedImagePlaceholders(beforeMap: Map<string, number>): void {
    if (beforeMap.size === 0) {
      return;
    }
    const afterMap = this.collectDoneKeyIndexMap();
    const oldToNew: Map<number, number> = new Map<number, number>();
    beforeMap.forEach((oldIdx: number, localId: string) => {
      const nextIdx = afterMap.get(localId);
      if (nextIdx !== undefined) {
        oldToNew.set(oldIdx, nextIdx);
      }
    });
    const remapped = remapImagePlaceholders(this.contentText, oldToNew);
    if (remapped !== this.contentText) {
      this.contentText = remapped;
      this.selectionStart = Math.min(this.selectionStart, remapped.length);
      this.selectionEnd = Math.min(this.selectionEnd, remapped.length);
    }
  }

  private removeAttachment(localId: string): void {
    const beforeMap = this.collectDoneKeyIndexMap();
    const nextList: AttachmentItem[] = [];
    for (const item of this.attachments) {
      if (item.localId !== localId) {
        nextList.push(item);
      }
    }
    this.attachments = nextList;
    this.applyRemappedImagePlaceholders(beforeMap);
    this.scheduleDraftSave();
  }

  private moveAttachment(localId: string, delta: number): void {
    let idx = -1;
    for (let i = 0; i < this.attachments.length; i++) {
      if (this.attachments[i].localId === localId) {
        idx = i;
        break;
      }
    }
    const targetIdx = idx + delta;
    if (idx < 0 || targetIdx < 0 || targetIdx >= this.attachments.length) {
      return;
    }
    const beforeMap = this.collectDoneKeyIndexMap();
    const nextList: AttachmentItem[] = [];
    for (const item of this.attachments) {
      nextList.push(item);
    }
    const tmp = nextList[idx];
    nextList[idx] = nextList[targetIdx];
    nextList[targetIdx] = tmp;
    this.attachments = nextList;
    this.applyRemappedImagePlaceholders(beforeMap);
    this.scheduleDraftSave();
  }

  private previewAttachment(target: AttachmentItem): void {
    const images: ThreadImageItem[] = [];
    let matchedIdx = 0;
    for (let i = 0; i < this.attachments.length; i++) {
      const item = this.attachments[i];
      if (item.status !== 'done') {
        continue;
      }
      const src = item.key.length > 0 ? uploadedImageUrl(item.key) : item.localUri;
      if (src.length === 0) {
        continue;
      }
      if (item.localId === target.localId) {
        matchedIdx = images.length;
      }
      images.push({
        url: src,
        pid: item.localId,
        floor: `附件 #${i + 1}`,
        authorName: '待发表'
      });
    }
    if (images.length === 0) {
      return;
    }
    this.viewerImages = images;
    this.viewerIndex = matchedIdx;
    this.showImageViewer = true;
  }

  private findNextUploading(): AttachmentItem | null {
    for (const item of this.attachments) {
      if (item.status === 'uploading') {
        return item;
      }
    }
    return null;
  }

  private async processUploadQueue(): Promise<void> {
    if (this.uploadRunning) {
      return;
    }
    this.uploadRunning = true;
    try {
      while (!this.disappeared) {
        const target = this.findNextUploading();
        if (target === null) {
          break;
        }
        try {
          const uploaded = await prepareAndUploadImage(target.localUri, () => !this.disappeared);
          if (this.disappeared) {
            break;
          }
          this.updateAttachmentItem({
            localId: target.localId,
            localUri: target.localUri,
            status: 'done',
            errorText: '',
            key: uploaded.key,
            width: uploaded.width,
            height: uploaded.height
          });
          this.scheduleDraftSave();
        } catch (error) {
          if (this.disappeared) {
            break;
          }
          const errMsg = error instanceof ApiError ? error.message : '上传失败';
          this.updateAttachmentItem({
            localId: target.localId,
            localUri: target.localUri,
            status: 'error',
            errorText: errMsg,
            key: '',
            width: 0,
            height: 0
          });
          showToast(this.getUIContext(), errMsg);
          if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
            this.failRemainingUploading('登录态已失效');
            AppNavigator.getInstance().push(Routes.LOGIN);
            break;
          }
        }
      }
    } finally {
      this.uploadRunning = false;
    }
  }

  private togglePreview(): void {
    if (!this.previewMode) {
      this.hideKeyboard();
      this.previewJson = buildPostContentJson(this.contentText, this.collectUploadedImages(), this.mentionRefs);
      this.showEmotionPicker = false;
      this.previewMode = true;
    } else {
      this.previewMode = false;
    }
  }

  private openPreviewImage(url: string): void {
    const images = extractImagesFromContent(this.previewJson, '预览', '我', '');
    let idx = 0;
    for (let i = 0; i < images.length; i++) {
      if (images[i].url === url) {
        idx = i;
        break;
      }
    }
    if (images.length === 0) {
      images.push({
        url: url,
        pid: '',
        floor: '预览',
        authorName: '我'
      });
    }
    this.viewerImages = images;
    this.viewerIndex = idx;
    this.showImageViewer = true;
  }

  private pageTitle(): string {
    if (this.mode === 'new') {
      return '发表新主题';
    }
    if (this.mode === 'edit') {
      return this.isPrimaryPost ? '编辑主楼主题' : '编辑回复';
    }
    if (this.quotePid.length > 0) {
      return this.quoteFloor.length > 0 ? `引用回复 ${this.quoteFloor} 楼` : '引用回复';
    }
    return '回复主题';
  }

  private needsTitleField(): boolean {
    return this.mode === 'new' || (this.mode === 'edit' && this.isPrimaryPost);
  }

  private notifyThreadRefresh(pid: string, lou: number): void {
    const prevSeq = AppStorage.get<number>(KEY_THREAD_REFRESH_SEQ);
    const nextSeq = (prevSeq === undefined ? 0 : prevSeq) + 1;
    AppStorage.setOrCreate(KEY_THREAD_REFRESH_TID, this.tid);
    AppStorage.setOrCreate(KEY_THREAD_REFRESH_PID, pid);
    AppStorage.setOrCreate(KEY_THREAD_REFRESH_LOU, lou);
    AppStorage.setOrCreate(KEY_THREAD_REFRESH_SEQ, nextSeq);
  }

  private requestSubmit(): void {
    if (this.mode === 'edit' && this.editLossWarnings.length > 0) {
      this.hideKeyboard();
      this.showLossConfirmModal = true;
      return;
    }
    this.submit();
  }

  private async submit(): Promise<void> {
    if (this.submitting || this.loadingEdit) {
      return;
    }
    if (!CookieStore.getInstance().hasCookie()) {
      showToast(this.getUIContext(), '请先登录后再发表');
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    if (this.mode === 'edit' && this.editLocked) {
      showToast(this.getUIContext(), '该楼层已被锁定，无法保存编辑');
      return;
    }
    if (this.hasUploadingImages()) {
      showToast(this.getUIContext(), '图片仍在上传中，请稍候');
      return;
    }
    if (this.hasFailedImages()) {
      showToast(this.getUIContext(), '存在上传失败的图片，请重试或移除后再发布');
      return;
    }

    const trimmedTitle = this.titleText.trim();
    const maxTitleLen = this.effectiveMaxTitleLength();
    if (this.needsTitleField()) {
      if (this.mode === 'new' && this.fid <= 0) {
        showToast(this.getUIContext(), '无效的版块 ID');
        return;
      }
      if (trimmedTitle.length === 0) {
        showToast(this.getUIContext(), '请输入主题标题');
        return;
      }
      if (trimmedTitle.length > maxTitleLen) {
        showToast(this.getUIContext(), `主题标题不能超过 ${maxTitleLen} 字`);
        return;
      }
    }
    if (this.mode !== 'new' && this.tid <= 0) {
      showToast(this.getUIContext(), '无效的主题 ID');
      return;
    }

    const images = this.collectUploadedImages();
    if (!hasPublishableContent(this.contentText, images)) {
      showToast(this.getUIContext(), '请输入正文内容或添加图片');
      return;
    }

    this.hideKeyboard();
    const contentJson = buildPostContentJson(this.contentText, images, this.mentionRefs);
    this.submitting = true;
    try {
      if (this.mode === 'new') {
        const newTid = await LkongApi.getInstance().createThread(this.fid, trimmedTitle, contentJson);
        this.submitted = true;
        await DraftPrefs.getInstance().clearDraft(this.draftKey);
        AppStorage.setOrCreate(KEY_FORUM_REFRESH_FID, this.fid);
        if (this.disappeared) {
          return;
        }
        showToast(this.getUIContext(), '发帖成功');
        const nextParams: ThreadRouteParams = {
          tid: newTid,
          title: trimmedTitle
        };
        AppNavigator.getInstance().replace(Routes.THREAD, nextParams);
      } else if (this.mode === 'edit') {
        const ok = await LkongApi.getInstance().editPost(
          this.tid,
          this.editPid,
          contentJson,
          this.isPrimaryPost ? trimmedTitle : undefined
        );
        if (this.disappeared) {
          return;
        }
        if (!ok) {
          showToast(this.getUIContext(), '编辑保存未生效，请稍后重试');
          return;
        }
        this.submitted = true;
        this.notifyThreadRefresh(this.editPid, 0);
        if (this.isPrimaryPost && this.fid > 0) {
          AppStorage.setOrCreate(KEY_FORUM_REFRESH_FID, this.fid);
        }
        showToast(this.getUIContext(), '已保存修改');
        AppNavigator.getInstance().pop();
      } else {
        const replyPost = await LkongApi.getInstance().replyThread(this.tid, contentJson, this.quotePid);
        this.submitted = true;
        await DraftPrefs.getInstance().clearDraft(this.draftKey);
        if (this.disappeared) {
          return;
        }
        const parsedLou = Number(replyPost.floor);
        this.notifyThreadRefresh(replyPost.pid, isNaN(parsedLou) ? 0 : parsedLou);
        showToast(this.getUIContext(), '回复成功');
        AppNavigator.getInstance().pop();
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        showToast(this.getUIContext(), error.message);
        AppNavigator.getInstance().push(Routes.LOGIN);
      } else {
        const message = error instanceof ApiError ? error.message : '发送失败，请稍后重试。';
        showToast(this.getUIContext(), message);
      }
    } finally {
      if (!this.disappeared) {
        this.submitting = false;
      }
    }
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          Row({ space: 8 }) {
            Button('取消')
              .fontSize(12)
              .height(32)
              .backgroundColor(getTheme(this.isDark).surfaceMuted)
              .fontColor(getTheme(this.isDark).textPrimary)
              .enabled(!this.submitting)
              .onClick(() => {
                this.requestLeavePage();
              })

            Text(this.pageTitle())
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(getTheme(this.isDark).textPrimary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Button(this.previewMode ? '继续编辑' : '预览')
              .fontSize(12)
              .height(32)
              .backgroundColor(
                this.previewMode ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).accentBg
              )
              .fontColor(this.previewMode ? Color.White : getTheme(this.isDark).accent)
              .enabled(!this.loadingEdit && this.editLoadError.length === 0 && !this.submitting)
              .onClick(() => {
                this.togglePreview();
              })

            Button(this.submitting ? '提交中...' : (this.mode === 'edit' ? '保存' : '发表'))
              .fontSize(12)
              .height(32)
              .backgroundColor(
                (this.submitting || this.loadingEdit || this.editLocked || this.editLoadError.length > 0)
                  ? getTheme(this.isDark).disabledBtnBg
                  : getTheme(this.isDark).accentSolid
              )
              .fontColor(
                (this.submitting || this.loadingEdit || this.editLocked || this.editLoadError.length > 0)
                  ? getTheme(this.isDark).disabledBtnText
                  : Color.White
              )
              .enabled(!this.submitting && !this.loadingEdit && !this.editLocked && this.editLoadError.length === 0)
              .onClick(() => {
                this.requestSubmit();
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 10 })

          if (this.loadingEdit) {
            Column() {
              LoadingProgress()
                .width(40)
                .height(40)
                .color(getTheme(this.isDark).accent)
              Text('正在加载原帖内容...')
                .fontSize(13)
                .fontColor(getTheme(this.isDark).textSecondary)
                .margin({ top: 8 })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.editLoadError.length > 0) {
            Column() {
              StateView({
                title: this.editNeedLogin ? '需要登录' : '加载失败',
                message: this.editLoadError,
                actionText: this.editNeedLogin ? '去登录' : '重试',
                onAction: () => {
                  if (this.editNeedLogin) {
                    AppNavigator.getInstance().push(Routes.LOGIN);
                  } else {
                    this.loadPostForEdit();
                  }
                }
              })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.previewMode) {
            Scroll() {
              Column({ space: 12 }) {
                if (this.needsTitleField()) {
                  Column({ space: 4 }) {
                    Text(this.titleText.trim().length > 0 ? this.titleText.trim() : '（未填写标题）')
                      .fontSize(17)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    if (this.mode === 'new' && this.forumName.length > 0) {
                      Text(`发表至：${this.forumName}`)
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textSecondary)
                    }
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                }

                PostCard({
                  pid: '',
                  floor: this.needsTitleField() ? '' : '预览',
                  authorName: '效果预览',
                  authorId: 0,
                  postTime: '刚刚',
                  contentHtml: this.previewJson,
                  isAuthor: false,
                  quotePid: this.quotePid,
                  quoteStatus: '',
                  quoteAuthorId: 0,
                  quoteAuthorName: this.quoteAuthorName,
                  quoteContentHtml: this.quoteSummary,
                  canReply: false,
                  canEdit: false,
                  canRate: false,
                  canFavorite: false,
                  onImageClick: (url: string) => {
                    this.openPreviewImage(url);
                  },
                  onLinkClick: (url: string) => {
                    this.activeLinkUrl = url;
                  }
                })
              }
              .padding({ left: 16, right: 16, bottom: 16 })
            }
            .layoutWeight(1)
          } else {
            Scroll() {
              Column({ space: 10 }) {
                if (this.mode === 'edit' && this.editLossWarnings.length > 0) {
                  Column({ space: 4 }) {
                    Text('排版保真提示')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).dangerText)
                    Text(`原帖包含 ${this.editLossWarnings.join('、')}，通过移动端纯文本编辑保存可能会简化这些富文本样式或特殊嵌入块。`)
                      .fontSize(12)
                      .lineHeight(18)
                      .fontColor(getTheme(this.isDark).dangerText)
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(getTheme(this.isDark).dangerBg)
                  .borderRadius(10)
                  .alignItems(HorizontalAlign.Start)
                }

                if (this.needsTitleField()) {
                  Column({ space: 8 }) {
                    Row() {
                      Text(
                        this.mode === 'edit'
                          ? '修改主题标题'
                          : (this.forumName.length > 0 ? `发表至：${this.forumName}` : `版块 #${this.fid}`)
                      )
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).textSecondary)
                      Blank()
                      Text(`${this.titleText.length}/${this.effectiveMaxTitleLength()}`)
                        .fontSize(12)
                        .fontColor(
                          this.titleText.length > this.effectiveMaxTitleLength()
                            ? getTheme(this.isDark).dangerText
                            : getTheme(this.isDark).textMuted
                        )
                    }
                    .width('100%')

                    TextInput({
                      placeholder: `在此输入主题（${this.effectiveMaxTitleLength()} 字内）`,
                      text: this.titleText
                    })
                      .height(42)
                      .fontSize(15)
                      .maxLength(this.effectiveMaxTitleLength())
                      .fontColor(getTheme(this.isDark).textPrimary)
                      .placeholderColor(getTheme(this.isDark).textMuted)
                      .backgroundColor(getTheme(this.isDark).inputBg)
                      .onFocus(() => {
                        this.showEmotionPicker = false;
                      })
                      .onChange((val: string) => {
                        this.userEditedBeforeBootstrap = true;
                        this.titleText = val;
                        this.scheduleDraftSave();
                      })
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                } else {
                  Column({ space: 6 }) {
                    if (this.threadTitle.length > 0) {
                      Text(this.threadTitle)
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    if (this.mode === 'edit') {
                      Text('正在编辑已有回复，提交后将立即更新楼层正文')
                        .fontSize(12)
                        .fontColor(getTheme(this.isDark).accent)
                    } else if (this.quotePid.length > 0) {
                      Column({ space: 3 }) {
                        Text(
                          this.quoteAuthorName.length > 0
                            ? `引用 ${this.quoteFloor.length > 0 ? `${this.quoteFloor} 楼 ` : ''}@${this.quoteAuthorName}`
                            : '引用回复楼层'
                        )
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(getTheme(this.isDark).accent)
                        if (this.quoteSummary.length > 0) {
                          Text(this.quoteSummary)
                            .fontSize(12)
                            .fontColor(getTheme(this.isDark).textSecondary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                      .backgroundColor(getTheme(this.isDark).quoteBg)
                      .border({ width: { left: 3 }, color: getTheme(this.isDark).quoteBorder })
                      .borderRadius(6)
                      .alignItems(HorizontalAlign.Start)
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(getTheme(this.isDark).cardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                }

                Column({ space: 6 }) {
                  TextArea({
                    placeholder: this.mode === 'edit'
                      ? '修改正文内容…（支持表情、图片、@提及与 [文本](链接)）'
                      : '输入正文内容…（支持表情、图片、@提及与 [文本](链接)，仅本机暂存草稿）',
                    text: this.contentText,
                    controller: this.contentController
                  })
                    .width('100%')
                    .height(this.showEmotionPicker ? 150 : 230)
                    .fontSize(15)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .placeholderColor(getTheme(this.isDark).textMuted)
                    .backgroundColor(getTheme(this.isDark).inputBg)
                    .onFocus(() => {
                      this.showEmotionPicker = false;
                    })
                    .onTextSelectionChange((start: number, end: number) => {
                      this.selectionStart = start;
                      this.selectionEnd = end;
                    })
                    .onChange((val: string) => {
                      this.userEditedBeforeBootstrap = true;
                      this.contentText = val;
                      this.scheduleDraftSave();
                    })

                  if (this.mode !== 'edit' && (this.draftRestored || this.hasAnyDraftContent())) {
                    Row({ space: 8 }) {
                      Text('本机按账号隔离暂存草稿')
                        .fontSize(11)
                        .fontColor(getTheme(this.isDark).textMuted)
                      Blank()
                      if (this.hasAnyDraftContent()) {
                        Text('清空草稿')
                          .fontSize(11)
                          .fontColor(getTheme(this.isDark).dangerText)
                          .onClick(() => {
                            this.clearLocalDraft();
                          })
                      }
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding(12)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)

                ImageAttachmentBar({
                  items: this.attachments,
                  maxCount: MAX_ATTACHMENTS,
                  onRetry: (localId: string) => {
                    this.retryAttachment(localId);
                  },
                  onRemove: (localId: string) => {
                    this.removeAttachment(localId);
                  },
                  onPreview: (item: AttachmentItem) => {
                    this.previewAttachment(item);
                  },
                  onMoveLeft: (localId: string) => {
                    this.moveAttachment(localId, -1);
                  },
                  onMoveRight: (localId: string) => {
                    this.moveAttachment(localId, 1);
                  }
                })
              }
              .padding({ left: 16, right: 16, bottom: 12 })
            }
            .layoutWeight(1)

            Column({ space: 8 }) {
              Row({ space: 8 }) {
                Button(this.showEmotionPicker ? '收起表情' : '表情')
                  .fontSize(12)
                  .height(32)
                  .backgroundColor(
                    this.showEmotionPicker ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).accentBg
                  )
                  .fontColor(this.showEmotionPicker ? Color.White : getTheme(this.isDark).accent)
                  .onClick(() => {
                    if (!this.showEmotionPicker) {
                      this.hideKeyboard();
                    }
                    this.showEmotionPicker = !this.showEmotionPicker;
                  })

                Button(`图片 (${this.attachments.length}/${MAX_ATTACHMENTS})`)
                  .fontSize(12)
                  .height(32)
                  .backgroundColor(getTheme(this.isDark).accentBg)
                  .fontColor(getTheme(this.isDark).accent)
                  .enabled(this.attachments.length < MAX_ATTACHMENTS)
                  .onClick(() => {
                    this.pickImages();
                  })

                Button('@提及')
                  .fontSize(12)
                  .height(32)
                  .backgroundColor(getTheme(this.isDark).accentBg)
                  .fontColor(getTheme(this.isDark).accent)
                  .onClick(() => {
                    this.openMentionModal();
                  })

                Blank()

                Text(`${this.contentText.length} 字`)
                  .fontSize(11)
                  .fontColor(getTheme(this.isDark).textMuted)
              }
              .width('100%')

              if (this.showEmotionPicker) {
                EmotionPicker({
                  onSelect: (id: number) => {
                    this.insertTokenAtCaret(formatEmotionToken(id));
                  },
                  onBackspace: () => {
                    this.backspaceAtCaret();
                  }
                })
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 12 })
            .backgroundColor(getTheme(this.isDark).tabBarBg)
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(getTheme(this.isDark).pageBg)

        if (this.showMentionModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 10 }) {
                  Row() {
                    Text('@提及坛友')
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Blank()
                    Text('关闭')
                      .fontSize(13)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        this.showMentionModal = false;
                      })
                  }
                  .width('100%')

              Row({ space: 8 }) {
                TextInput({
                  placeholder: '输入用户名搜索',
                  text: this.mentionQuery
                })
                  .height(38)
                  .fontSize(14)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .placeholderColor(getTheme(this.isDark).textMuted)
                  .backgroundColor(getTheme(this.isDark).inputBg)
                  .enterKeyType(EnterKeyType.Search)
                  .layoutWeight(1)
                  .onChange((val: string) => {
                    this.mentionQuery = val;
                  })
                  .onSubmit(() => {
                    this.runMentionSearch();
                  })

                Button(this.mentionSearching ? '搜索中' : '搜索')
                  .fontSize(12)
                  .height(38)
                  .backgroundColor(getTheme(this.isDark).accentSolid)
                  .fontColor(Color.White)
                  .enabled(!this.mentionSearching)
                  .onClick(() => {
                    this.runMentionSearch();
                  })
              }
              .width('100%')

              if (this.mentionSearching) {
                Row({ space: 8 }) {
                  LoadingProgress()
                    .width(20)
                    .height(20)
                    .color(getTheme(this.isDark).accent)
                  Text('正在搜索用户...')
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).textSecondary)
                }
                .padding({ top: 8, bottom: 8 })
              } else if (this.mentionResults.length > 0) {
                List({ space: 6 }) {
                  ForEach(this.mentionResults, (u: QuickUserItem) => {
                    ListItem() {
                      Row({ space: 10 }) {
                        Stack({ alignContent: Alignment.Center }) {
                          Text(safeAvatarInitial(u.name))
                            .width(32)
                            .height(32)
                            .borderRadius(16)
                            .backgroundColor(getTheme(this.isDark).accentBg)
                            .fontColor(getTheme(this.isDark).accent)
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .textAlign(TextAlign.Center)
                          if (u.avatarUrl.length > 0) {
                            Image(u.avatarUrl)
                              .width(32)
                              .height(32)
                              .borderRadius(16)
                              .objectFit(ImageFit.Cover)
                          }
                        }
                        .width(32)
                        .height(32)
                        Column({ space: 2 }) {
                          Text(u.name)
                            .fontSize(14)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(getTheme(this.isDark).textPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(`UID ${u.uid}`)
                            .fontSize(11)
                            .fontColor(getTheme(this.isDark).textMuted)
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .borderRadius(8)
                      .onClick(() => {
                        this.pickMentionUser(u);
                      })
                    }
                  }, (u: QuickUserItem) => `m_${u.uid}_${u.name}`)
                }
                .width('100%')
                .constraintSize({ maxHeight: 240 })
              } else if (this.mentionSearchHint.length > 0) {
                Text(this.mentionSearchHint)
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textMuted)
                  .padding({ top: 6, bottom: 6 })
              }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxHeight: '82%' })
              .scrollBar(BarState.Auto)
            }
            .width('88%')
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
            this.showMentionModal = false;
          })
        }

        if (this.showLossConfirmModal) {
          Column() {
            Column() {
              Scroll() {
                Column({ space: 12 }) {
                  Text('确认保存编辑')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(getTheme(this.isDark).textPrimary)
                  Text(`原帖包含 ${this.editLossWarnings.join('、')}，保存后这些特殊样式或节点可能无法保留。是否仍要提交保存？`)
                    .fontSize(13)
                    .lineHeight(20)
                    .fontColor(getTheme(this.isDark).textSecondary)
                  Row({ space: 10 }) {
                    Button('再想想')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).surfaceMuted)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        this.showLossConfirmModal = false;
                      })
                    Button('确认保存')
                      .fontSize(13)
                      .height(36)
                      .layoutWeight(1)
                      .backgroundColor(getTheme(this.isDark).dangerBg)
                      .fontColor(getTheme(this.isDark).dangerText)
                      .onClick(() => {
                        this.showLossConfirmModal = false;
                        this.submit();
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
            this.showLossConfirmModal = false;
          })
        }

        if (this.showLeaveConfirmModal) {
          Column() {
            Scroll() {
              Column({ space: 12 }) {
                Text(this.mode === 'edit' ? '放弃未保存的修改？' : '图片仍在上传中')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(getTheme(this.isDark).textPrimary)
                Text(
                  this.mode === 'edit'
                    ? '编辑内容尚未提交保存，退出将丢失当前修改。'
                    : '当前有图片仍在上传中，离开后未上传完成的图片不会被保存。'
                )
                  .fontSize(13)
                  .lineHeight(20)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Row({ space: 10 }) {
                  Button('继续编辑')
                    .fontSize(13)
                    .height(36)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).surfaceMuted)
                    .fontColor(getTheme(this.isDark).textSecondary)
                    .onClick(() => {
                      this.showLeaveConfirmModal = false;
                    })
                  Button('确定退出')
                    .fontSize(13)
                    .height(36)
                    .layoutWeight(1)
                    .backgroundColor(getTheme(this.isDark).dangerBg)
                    .fontColor(getTheme(this.isDark).dangerText)
                    .onClick(() => {
                      this.showLeaveConfirmModal = false;
                      this.flushPendingDraftSave();
                      AppNavigator.getInstance().pop();
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(16)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(14)
              .alignItems(HorizontalAlign.Start)
            }
            .width('86%')
            .constraintSize({ maxWidth: 400, maxHeight: '86%' })
            .scrollBar(BarState.Auto)
            .onClick(() => {
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.showLeaveConfirmModal = false;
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
      const params = ctx.pathInfo.param as ComposeRouteParams | undefined | null;
      if (params !== undefined && params !== null) {
        if (params.mode === 'new') {
          this.mode = 'new';
        } else if (params.mode === 'edit') {
          this.mode = 'edit';
        } else {
          this.mode = 'reply';
        }
        this.fid = params.fid === undefined ? 0 : params.fid;
        this.forumName = params.forumName === undefined ? '' : params.forumName;
        this.tid = params.tid === undefined ? 0 : params.tid;
        this.threadTitle = params.threadTitle === undefined ? '' : params.threadTitle;
        this.quotePid = params.quotePid === undefined ? '' : params.quotePid;
        this.quoteFloor = params.quoteFloor === undefined ? '' : params.quoteFloor;
        this.quoteAuthorName = params.quoteAuthorName === undefined ? '' : params.quoteAuthorName;
        this.quoteSummary = params.quoteSummary === undefined ? '' : params.quoteSummary;
        this.editPid = params.editPid === undefined ? '' : params.editPid;
        this.isPrimaryPost = params.isPrimaryPost === undefined ? false : params.isPrimaryPost;
      }
      this.bootstrap();
    })
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.mode === 'edit' && this.editLoadError.length > 0 && CookieStore.getInstance().hasCookie()) {
        this.loadPostForEdit();
      }
    })
    .onBackPressed(() => {
      if (this.submitting) {
        return true;
      }
      if (this.showImageViewer) {
        this.showImageViewer = false;
        return true;
      }
      if (this.activeLinkUrl.length > 0) {
        this.activeLinkUrl = '';
        return true;
      }
      if (this.showMentionModal) {
        this.showMentionModal = false;
        return true;
      }
      if (this.showLossConfirmModal) {
        this.showLossConfirmModal = false;
        return true;
      }
      if (this.showLeaveConfirmModal) {
        this.showLeaveConfirmModal = false;
        return true;
      }
      if (this.showEmotionPicker) {
        this.showEmotionPicker = false;
        return true;
      }
      if (this.previewMode) {
        this.previewMode = false;
        return true;
      }
      this.flushPendingDraftSave();
      if (this.hasUnsavedChanges()) {
        this.hideKeyboard();
        this.showLeaveConfirmModal = true;
        return true;
      }
      return false;
    })
  }
}
