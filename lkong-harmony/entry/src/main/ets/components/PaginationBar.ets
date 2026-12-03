import { getTheme, KEY_IS_DARK } from '../utils/Theme';

/**
 * 统一分页控制栏：即使当前页为空也会保留「上一页」出口避免空页死胡同，支持点击页码触发跳页。
 */
@Component
export struct PaginationBar {
  @Prop page: number = 1;
  @Prop totalPages: number = 0;
  @Prop hasMore: boolean = false;
  @Prop loading: boolean = false;
  @Prop customLabel: string = '';
  @Prop prevText: string = '上一页';
  @Prop nextText: string = '下一页';
  @Prop canPrevOverride: boolean = false;
  @Prop canPrev: boolean = false;
  @Prop canNextOverride: boolean = false;
  @Prop canNext: boolean = false;
  @Prop jumpable: boolean = false;
  onPrev: () => void = () => {
  };
  onNext: () => void = () => {
  };
  onJumpClick: () => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  private allowPrev(): boolean {
    if (this.loading) {
      return false;
    }
    return this.canPrevOverride ? this.canPrev : this.page > 1;
  }

  private allowNext(): boolean {
    if (this.loading) {
      return false;
    }
    return this.canNextOverride ? this.canNext : this.hasMore;
  }

  private pageText(): string {
    if (this.customLabel.length > 0) {
      return this.jumpable ? `${this.customLabel} ▾` : this.customLabel;
    }
    const base = this.totalPages > 0 ? `第 ${this.page} / ${this.totalPages} 页` : `第 ${this.page} 页`;
    return this.jumpable ? `${base} ▾` : base;
  }

  build() {
    Row({ space: 10 }) {
      Button(this.prevText)
        .fontSize(12)
        .height(34)
        .backgroundColor(
          this.allowPrev() ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).disabledBtnBg
        )
        .fontColor(this.allowPrev() ? Color.White : getTheme(this.isDark).disabledBtnText)
        .enabled(this.allowPrev())
        .onClick(() => {
          this.onPrev();
        })

      if (this.jumpable) {
        Button(this.pageText())
          .fontSize(12)
          .height(34)
          .backgroundColor(getTheme(this.isDark).cardBg)
          .fontColor(this.loading ? getTheme(this.isDark).disabledBtnText : getTheme(this.isDark).textPrimary)
          .enabled(!this.loading)
          .onClick(() => {
            this.onJumpClick();
          })
      } else {
        Text(this.pageText())
          .fontSize(13)
          .fontColor(getTheme(this.isDark).textSecondary)
      }

      Button(this.nextText)
        .fontSize(12)
        .height(34)
        .backgroundColor(
          this.allowNext() ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).disabledBtnBg
        )
        .fontColor(this.allowNext() ? Color.White : getTheme(this.isDark).disabledBtnText)
        .enabled(this.allowNext())
        .onClick(() => {
          this.onNext();
        })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
  }
}
