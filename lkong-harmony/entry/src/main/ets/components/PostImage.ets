import { getTheme, KEY_IS_DARK } from '../utils/Theme';

/**
 * 帖子正文图片块：按设备像素密度正确换算小图宽度，深色模式提供透明图友好衬底，支持点击重试与全屏看图。
 */
@Component
export struct PostImage {
  @Prop @Watch('onUrlChange') url: string = '';
  @Prop altText: string = '';
  @Prop initialWidth: number = 0;
  @Prop initialHeight: number = 0;
  onPreview: (url: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State aspectRatioValue: number = 0;
  @State naturalWidthVp: number = 0;
  @State loaded: boolean = false;
  @State failed: boolean = false;
  @State retryTick: number = 0;

  aboutToAppear(): void {
    this.initDimensions();
  }

  onUrlChange(): void {
    this.loaded = false;
    this.failed = false;
    this.retryTick = 0;
    this.initDimensions();
  }

  private pxToVpSafe(px: number): number {
    try {
      return this.getUIContext().px2vp(px);
    } catch (e) {
      return Math.round(px / 3);
    }
  }

  private initDimensions(): void {
    if (this.initialWidth > 0 && this.initialHeight > 0) {
      this.naturalWidthVp = this.pxToVpSafe(this.initialWidth);
      this.aspectRatioValue = clampRatio(this.initialWidth / this.initialHeight);
    } else {
      this.naturalWidthVp = 0;
      this.aspectRatioValue = 0;
    }
  }

  private buildSourceUrl(): string {
    // 含查询参数的 URL（可能是带签名的外链）不拼接 &_r= 防止签名失效
    if (this.retryTick === 0 || this.url.includes('?')) {
      return this.url;
    }
    return `${this.url}?_r=${this.retryTick}`;
  }

  private computeWidth(): Length {
    if (this.naturalWidthVp > 0 && this.naturalWidthVp < 260 && this.aspectRatioValue > 0) {
      return Math.max(64, Math.round(this.naturalWidthVp));
    }
    return '100%';
  }

  private computeAspectRatio(): number {
    return this.aspectRatioValue > 0 ? this.aspectRatioValue : 1.5;
  }

  private imageBackdropColor(): string | Color {
    if (!this.loaded) {
      return getTheme(this.isDark).surfaceMuted;
    }
    // 深色模式下保留柔和浅灰衬底，避免黑字透明背景 PNG 融进纯黑底色不可读
    return this.isDark ? '#2F333C' : Color.Transparent;
  }

  build() {
    if (this.failed) {
      Column({ space: 4 }) {
        Text(this.altText.length > 0 ? `图片加载失败（${this.altText}），点击重试` : '图片加载失败，点击重试')
          .fontSize(12)
          .fontColor(getTheme(this.isDark).textSecondary)
      }
      .width('100%')
      .padding(12)
      .backgroundColor(getTheme(this.isDark).surfaceMuted)
      .border({ width: 1, color: getTheme(this.isDark).divider })
      .borderRadius(8)
      .onClick(() => {
        this.failed = false;
        this.loaded = false;
        this.retryTick = this.retryTick + 1;
      })
    } else {
      Image(this.buildSourceUrl())
        .width(this.computeWidth())
        .aspectRatio(this.computeAspectRatio())
        .objectFit(ImageFit.Contain)
        .borderRadius(8)
        .backgroundColor(this.imageBackdropColor())
        .onComplete((event) => {
          if (event !== undefined && event.width > 0 && event.height > 0) {
            const nextWidthVp = this.pxToVpSafe(event.width);
            const nextRatio = clampRatio(event.width / event.height);
            if (!this.loaded || this.naturalWidthVp !== nextWidthVp || this.aspectRatioValue !== nextRatio) {
              this.naturalWidthVp = nextWidthVp;
              this.aspectRatioValue = nextRatio;
              this.loaded = true;
            }
          }
        })
        .onError(() => {
          this.failed = true;
        })
        .onClick(() => {
          this.onPreview(this.url);
        })
    }
  }
}

function clampRatio(ratio: number): number {
  if (!isFinite(ratio) || ratio <= 0) {
    return 1.5;
  }
  if (ratio < 0.3) {
    return 0.3;
  }
  if (ratio > 4.0) {
    return 4.0;
  }
  return ratio;
}
