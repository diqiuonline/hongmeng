import { ApiError, ThreadImageItem } from '../model/Models';
import { HttpClient } from '../network/HttpClient';
import { saveImageUrlToGallery } from '../utils/ImageSaveUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';
import { WindowHelper } from '../utils/WindowHelper';

/**
 * 全屏多图看图器：
 * - 未缩放时禁用 PanGesture（PanDirection.None），彻底解除与 Swiper 左右滑切图的冲突；
 * - 顶底控制栏阻断点击穿透，避免误触关闭看图器；
 * - 基于实测容器宽高动态计算拖移边界，支持双指捏合/双击缩放、大图加载与失败重试、状态栏沉浸适配与 SaveButton 免权限保存。
 */
@Component
export struct ImageViewerOverlay {
  @Prop images: ThreadImageItem[] = [];
  @Prop initialIndex: number = 0;
  onClose: () => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State currentIndex: number = 0;
  @State scaleValue: number = 1;
  @State offsetX: number = 0;
  @State offsetY: number = 0;
  @State showControls: boolean = true;
  @State saving: boolean = false;
  @State viewWidth: number = 360;
  @State viewHeight: number = 720;
  @State loadedUrls: string[] = [];
  @State failedUrls: string[] = [];
  @State perImageRetry: number[] = [];

  private pinchBaseScale: number = 1;
  private panBaseX: number = 0;
  private panBaseY: number = 0;

  aboutToAppear(): void {
    if (this.initialIndex >= 0 && this.initialIndex < this.images.length) {
      this.currentIndex = this.initialIndex;
    } else {
      this.currentIndex = 0;
    }
    this.resetTransform();
    WindowHelper.getInstance().enterDarkOverlay();
  }

  aboutToDisappear(): void {
    WindowHelper.getInstance().leaveDarkOverlay(this.isDark);
  }

  private resetTransform(): void {
    this.scaleValue = 1;
    this.pinchBaseScale = 1;
    this.offsetX = 0;
    this.offsetY = 0;
    this.panBaseX = 0;
    this.panBaseY = 0;
  }

  private clampScale(value: number): number {
    if (value < 1) {
      return 1;
    }
    if (value > 4) {
      return 4;
    }
    return value;
  }

  private clampOffsetX(value: number, scale: number): number {
    const maxOffset = Math.max(0, (scale - 1) * this.viewWidth * 0.55);
    if (value > maxOffset) {
      return maxOffset;
    }
    if (value < -maxOffset) {
      return -maxOffset;
    }
    return value;
  }

  private clampOffsetY(value: number, scale: number): number {
    const maxOffset = Math.max(0, (scale - 1) * this.viewHeight * 0.55);
    if (value > maxOffset) {
      return maxOffset;
    }
    if (value < -maxOffset) {
      return -maxOffset;
    }
    return value;
  }

  private currentImage(): ThreadImageItem | null {
    if (this.currentIndex >= 0 && this.currentIndex < this.images.length) {
      return this.images[this.currentIndex];
    }
    return null;
  }

  private canSaveCurrent(): boolean {
    const cur = this.currentImage();
    if (cur === null || cur.url.length === 0) {
      return false;
    }
    return HttpClient.getInstance().isAllowedImageDownloadUrl(cur.url);
  }

  private isLoaded(url: string): boolean {
    return this.loadedUrls.indexOf(url) >= 0;
  }

  private isFailed(url: string): boolean {
    return this.failedUrls.indexOf(url) >= 0;
  }

  private markLoaded(url: string): void {
    if (!this.isLoaded(url)) {
      const next: string[] = [];
      for (const u of this.loadedUrls) {
        next.push(u);
      }
      next.push(url);
      this.loadedUrls = next;
    }
    if (this.isFailed(url)) {
      const nextF: string[] = [];
      for (const u of this.failedUrls) {
        if (u !== url) {
          nextF.push(u);
        }
      }
      this.failedUrls = nextF;
    }
  }

  private markFailed(url: string): void {
    if (!this.isFailed(url)) {
      const next: string[] = [];
      for (const u of this.failedUrls) {
        next.push(u);
      }
      next.push(url);
      this.failedUrls = next;
    }
  }

  private retryCountAt(idx: number): number {
    return idx >= 0 && idx < this.perImageRetry.length ? this.perImageRetry[idx] : 0;
  }

  private sourceUrlFor(url: string, idx: number): string {
    const count = this.retryCountAt(idx);
    if (count <= 0) {
      return url;
    }
    if (url.indexOf('?') >= 0 || url.indexOf('#') >= 0) {
      return url;
    }
    return `${url}?_r=${count}`;
  }

  private retryUrl(url: string, idx: number): void {
    const nextF: string[] = [];
    for (const u of this.failedUrls) {
      if (u !== url) {
        nextF.push(u);
      }
    }
    this.failedUrls = nextF;
    const nextRetry: number[] = [];
    const targetLen = Math.max(this.perImageRetry.length, idx + 1);
    for (let i = 0; i < targetLen; i++) {
      nextRetry.push(i < this.perImageRetry.length ? this.perImageRetry[i] : 0);
    }
    nextRetry[idx] = nextRetry[idx] + 1;
    this.perImageRetry = nextRetry;
  }

  private currentMetaLabel(): string {
    const total = this.images.length;
    const idxLabel = total > 0 ? `${this.currentIndex + 1} / ${total}` : '0 / 0';
    const cur = this.currentImage();
    if (cur === null) {
      return idxLabel;
    }
    const parts: string[] = [idxLabel];
    if (cur.floor.length > 0) {
      parts.push(cur.floor);
    }
    if (cur.authorName.length > 0) {
      parts.push(cur.authorName);
    }
    return parts.join(' · ');
  }

  private async saveCurrentImage(): Promise<void> {
    if (this.saving) {
      return;
    }
    const cur = this.currentImage();
    if (cur === null || cur.url.length === 0) {
      showToast(this.getUIContext(), '当前无可保存的图片');
      return;
    }
    if (!this.canSaveCurrent()) {
      showToast(this.getUIContext(), '仅支持保存龙空官方图床图片');
      return;
    }
    this.saving = true;
    try {
      const ctx = getHostContext(this.getUIContext());
      await saveImageUrlToGallery(ctx, cur.url);
      showToast(this.getUIContext(), '图片已保存到系统相册');
    } catch (error) {
      const msg = error instanceof ApiError ? error.message : '保存图片失败，请稍后重试。';
      showToast(this.getUIContext(), msg);
    } finally {
      this.saving = false;
    }
  }

  build() {
    Stack() {
      Swiper() {
        ForEach(this.images, (item: ThreadImageItem, idx: number) => {
          Stack({ alignContent: Alignment.Center }) {
            if (this.isFailed(item.url)) {
              Column({ space: 10 }) {
                Text('大图加载失败')
                  .fontSize(14)
                  .fontColor(Color.White)
                Button('点击重试')
                  .fontSize(12)
                  .height(32)
                  .backgroundColor('#33FFFFFF')
                  .fontColor(Color.White)
                  .onClick(() => {
                    this.retryUrl(item.url, idx);
                  })
              }
              .justifyContent(FlexAlign.Center)
            } else {
              Image(this.sourceUrlFor(item.url, idx))
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .scale(
                  idx === this.currentIndex
                    ? { x: this.scaleValue, y: this.scaleValue }
                    : { x: 1, y: 1 }
                )
                .translate(
                  idx === this.currentIndex
                    ? { x: this.offsetX, y: this.offsetY }
                    : { x: 0, y: 0 }
                )
                .onComplete(() => {
                  this.markLoaded(item.url);
                })
                .onError(() => {
                  this.markFailed(item.url);
                })
                .gesture(
                  GestureGroup(
                    GestureMode.Exclusive,
                    TapGesture({ count: 2 })
                      .onAction(() => {
                        if (this.scaleValue > 1.05) {
                          this.resetTransform();
                        } else {
                          this.scaleValue = 2.5;
                          this.pinchBaseScale = 2.5;
                          this.offsetX = 0;
                          this.offsetY = 0;
                        }
                      }),
                    TapGesture({ count: 1 })
                      .onAction(() => {
                        if (this.scaleValue <= 1.05) {
                          this.onClose();
                        } else {
                          this.showControls = !this.showControls;
                        }
                      }),
                    PinchGesture({ fingers: 2 })
                      .onActionStart(() => {
                        this.pinchBaseScale = this.scaleValue;
                      })
                      .onActionUpdate((event: GestureEvent) => {
                        const nextScale = this.clampScale(this.pinchBaseScale * event.scale);
                        this.scaleValue = nextScale;
                        this.offsetX = this.clampOffsetX(this.offsetX, nextScale);
                        this.offsetY = this.clampOffsetY(this.offsetY, nextScale);
                      })
                      .onActionEnd(() => {
                        if (this.scaleValue < 1.05) {
                          this.resetTransform();
                        } else {
                          this.pinchBaseScale = this.scaleValue;
                        }
                      }),
                    // 未放大时设为 PanDirection.None，将单指横滑完全交还外层 Swiper 切换图片
                    PanGesture({
                      fingers: 1,
                      direction: this.scaleValue > 1.05 ? PanDirection.All : PanDirection.None
                    })
                      .onActionStart(() => {
                        this.panBaseX = this.offsetX;
                        this.panBaseY = this.offsetY;
                      })
                      .onActionUpdate((event: GestureEvent) => {
                        if (this.scaleValue <= 1.05) {
                          return;
                        }
                        this.offsetX = this.clampOffsetX(this.panBaseX + event.offsetX, this.scaleValue);
                        this.offsetY = this.clampOffsetY(this.panBaseY + event.offsetY, this.scaleValue);
                      })
                  )
                )

              if (!this.isLoaded(item.url)) {
                LoadingProgress()
                  .width(36)
                  .height(36)
                  .color(Color.White)
              }
            }
          }
          .width('100%')
          .height('100%')
          .padding({ left: 8, right: 8 })
        }, (item: ThreadImageItem, idx: number) => `${idx}_${item.pid}_${item.url}_${this.retryCountAt(idx)}`)
      }
      .width('100%')
      .height('100%')
      .index(this.currentIndex)
      .cachedCount(1)
      .loop(false)
      .indicator(false)
      .disableSwipe(this.scaleValue > 1.05)
      .onChange((idx: number) => {
        this.currentIndex = idx;
        this.resetTransform();
      })

      if (this.showControls) {
        Column() {
          Row({ space: 8 }) {
            Text(this.currentMetaLabel())
              .fontSize(13)
              .fontColor(Color.White)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.scaleValue > 1.05) {
              Button('复位')
                .fontSize(12)
                .height(30)
                .backgroundColor('#33FFFFFF')
                .fontColor(Color.White)
                .onClick(() => {
                  this.resetTransform();
                })
            }

            Button('关闭')
              .fontSize(12)
              .height(30)
              .backgroundColor('#33FFFFFF')
              .fontColor(Color.White)
              .onClick(() => {
                this.onClose();
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 12 })
          .backgroundColor('#66000000')
          .onClick(() => {
            // 拦截顶部栏点击，避免穿透关闭看图器。
          })

          Blank()

          Row({ space: 12 }) {
            Text(this.saving ? '正在保存...' : '双指捏合/双击缩放，左右滑切图')
              .fontSize(11)
              .fontColor('#CCFFFFFF')
              .layoutWeight(1)

            if (this.canSaveCurrent()) {
              SaveButton({
                icon: SaveIconStyle.FULL_FILLED,
                text: SaveDescription.SAVE_IMAGE,
                buttonType: ButtonType.Capsule
              })
                .fontSize(13)
                .fontColor(Color.White)
                .iconColor(Color.White)
                .backgroundColor(getTheme(this.isDark).accentSolid)
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
                  if (result === SaveButtonOnClickResult.SUCCESS) {
                    this.saveCurrentImage();
                  } else {
                    showToast(this.getUIContext(), '未获得相册保存授权，请重试');
                  }
                })
            } else {
              Text('外链图片不支持直存')
                .fontSize(11)
                .fontColor('#AAFFFFFF')
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 18 })
          .backgroundColor('#66000000')
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            // 拦截底部栏点击，避免穿透关闭看图器。
          })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F0000000')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w = Number(newArea.width);
      const h = Number(newArea.height);
      if (isFinite(w) && w > 0) {
        this.viewWidth = w;
      }
      if (isFinite(h) && h > 0) {
        this.viewHeight = h;
      }
    })
  }
}
