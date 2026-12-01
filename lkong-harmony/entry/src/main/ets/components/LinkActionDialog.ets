import { common, Want } from '@kit.AbilityKit';
import {
  AppNavigator,
  BookDetailRouteParams,
  BookListDetailRouteParams,
  BookReviewDetailRouteParams,
  FavoriteDetailRouteParams,
  ForumRouteParams,
  Routes,
  ThreadRouteParams,
  UserProfileRouteParams
} from '../utils/AppRouter';
import { LkongLinkKind, parseLkongUrl } from '../utils/LkongLinkUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { copyTextToClipboard, getHostContextOrNull, showToast } from '../utils/UiUtils';

export function describeLkongLinkTarget(rawUrl: string): string {
  const parsed = parseLkongUrl(rawUrl);
  if (parsed.kind === LkongLinkKind.THREAD) {
    return '打开帖子';
  }
  if (parsed.kind === LkongLinkKind.FORUM) {
    return '打开版块';
  }
  if (parsed.kind === LkongLinkKind.USER) {
    return '打开用户主页';
  }
  if (parsed.kind === LkongLinkKind.COLLECTION) {
    return '打开云端收藏夹';
  }
  if (parsed.kind === LkongLinkKind.BOOK) {
    return '打开书籍详情';
  }
  if (parsed.kind === LkongLinkKind.BOOKLIST) {
    return '打开书单详情';
  }
  if (parsed.kind === LkongLinkKind.BOOKREVIEW) {
    return '打开书评详情';
  }
  return '';
}

/**
 * 若 URL 属于已支持的龙空站内资源，直接导航至对应原生页面并返回 true。
 */
export function navigateByLkongUrl(rawUrl: string): boolean {
  const parsed = parseLkongUrl(rawUrl);
  if (parsed.kind === LkongLinkKind.THREAD) {
    const params: ThreadRouteParams = {
      tid: parsed.id,
      title: `帖子 #${parsed.id}`,
      pid: parsed.pid,
      page: parsed.page > 1 ? parsed.page : undefined
    };
    AppNavigator.getInstance().push(Routes.THREAD, params);
    return true;
  }
  if (parsed.kind === LkongLinkKind.FORUM) {
    const params: ForumRouteParams = {
      fid: parsed.id,
      name: `版块 #${parsed.id}`
    };
    AppNavigator.getInstance().push(Routes.FORUM, params);
    return true;
  }
  if (parsed.kind === LkongLinkKind.USER) {
    const params: UserProfileRouteParams = {
      uid: parsed.id,
      name: ''
    };
    AppNavigator.getInstance().push(Routes.USER_PROFILE, params);
    return true;
  }
  if (parsed.kind === LkongLinkKind.COLLECTION) {
    const params: FavoriteDetailRouteParams = {
      groupId: parsed.id,
      title: `收藏夹 #${parsed.id}`,
      isMine: false
    };
    AppNavigator.getInstance().push(Routes.FAVORITE_DETAIL, params);
    return true;
  }
  if (parsed.kind === LkongLinkKind.BOOK) {
    const params: BookDetailRouteParams = {
      bid: parsed.id,
      title: `书籍 #${parsed.id}`
    };
    AppNavigator.getInstance().push(Routes.BOOK_DETAIL, params);
    return true;
  }
  if (parsed.kind === LkongLinkKind.BOOKLIST && parsed.strId.length > 0) {
    const params: BookListDetailRouteParams = {
      listId: parsed.strId,
      title: '书单详情'
    };
    AppNavigator.getInstance().push(Routes.BOOK_LIST_DETAIL, params);
    return true;
  }
  if (parsed.kind === LkongLinkKind.BOOKREVIEW) {
    const params: BookReviewDetailRouteParams = {
      rid: parsed.id,
      title: `书评 #${parsed.id}`,
      pid: parsed.pid
    };
    AppNavigator.getInstance().push(Routes.BOOK_REVIEW_DETAIL, params);
    return true;
  }
  return false;
}

export async function openUrlInSystemBrowser(uiContext: UIContext, rawUrl: string): Promise<void> {
  const trimmed = rawUrl.trim();
  const lower = trimmed.toLowerCase();
  if (!lower.startsWith('https://') && !lower.startsWith('http://')) {
    showToast(uiContext, '仅支持在浏览器打开 http/https 链接');
    return;
  }
  const hostCtx = getHostContextOrNull(uiContext);
  if (hostCtx === null) {
    showToast(uiContext, '无法拉起系统浏览器，请复制链接打开');
    return;
  }
  try {
    const abilityCtx = hostCtx as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: trimmed
    };
    await abilityCtx.startAbility(want);
  } catch (error) {
    showToast(uiContext, '未找到可用浏览器，请复制链接查看');
  }
}

/**
 * 统一链接操作弹窗：支持站内原生路由直达（帖子/版块/用户/收藏夹/书籍/书单/书评）、
 * 外部浏览器打开与复制链接，超长链接可滚动查看。
 */
@Component
export struct LinkActionDialog {
  @Prop url: string = '';
  onClose: () => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  private isWebUrl(): boolean {
    const lower = this.url.trim().toLowerCase();
    return lower.startsWith('https://') || lower.startsWith('http://');
  }

  build() {
    if (this.url.length > 0) {
      Column() {
        Column({ space: 12 }) {
          Text('链接操作')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(getTheme(this.isDark).textPrimary)

          Scroll() {
            Text(this.url)
              .fontSize(12)
              .fontColor(getTheme(this.isDark).textSecondary)
              .lineHeight(18)
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 110 })
          .padding(10)
          .backgroundColor(getTheme(this.isDark).surfaceMuted)
          .borderRadius(8)

          Column({ space: 8 }) {
            if (describeLkongLinkTarget(this.url).length > 0) {
              Button(`应用内${describeLkongLinkTarget(this.url)}`)
                .fontSize(13)
                .height(38)
                .width('100%')
                .backgroundColor(getTheme(this.isDark).accentSolid)
                .fontColor(Color.White)
                .onClick(() => {
                  const target = this.url;
                  this.onClose();
                  navigateByLkongUrl(target);
                })
            }

            Row({ space: 8 }) {
              if (this.isWebUrl()) {
                Button('浏览器打开')
                  .fontSize(13)
                  .height(36)
                  .layoutWeight(1)
                  .backgroundColor(getTheme(this.isDark).accentBg)
                  .fontColor(getTheme(this.isDark).accent)
                  .onClick(() => {
                    const target = this.url;
                    this.onClose();
                    openUrlInSystemBrowser(this.getUIContext(), target);
                  })
              }

              Button('复制链接')
                .fontSize(13)
                .height(36)
                .layoutWeight(1)
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .fontColor(getTheme(this.isDark).textPrimary)
                .onClick(() => {
                  const target = this.url;
                  copyTextToClipboard(this.getUIContext(), target, '链接已复制到剪贴板');
                  this.onClose();
                })
            }
            .width('100%')

            Button('取消')
              .fontSize(13)
              .height(34)
              .width('100%')
              .backgroundColor(Color.Transparent)
              .fontColor(getTheme(this.isDark).textMuted)
              .onClick(() => {
                this.onClose();
              })
          }
          .width('100%')
        }
        .width('86%')
        .constraintSize({ maxWidth: 420 })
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
        this.onClose();
      })
    }
  }
}
