import { uploadedImageUrl } from '../utils/PostComposerUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';

export interface AttachmentItem {
  localId: string;
  localUri: string;
  status: string;
  errorText: string;
  key: string;
  width: number;
  height: number;
}

@Component
struct AttachmentThumb {
  @Prop @Watch('onItemChange') item: AttachmentItem = {
    localId: '',
    localUri: '',
    status: 'done',
    errorText: '',
    key: '',
    width: 0,
    height: 0
  };
  @Prop index: number = 0;
  @Prop total: number = 0;
  onRetry: (localId: string) => void = () => {
  };
  onRemove: (localId: string) => void = () => {
  };
  onPreview: (item: AttachmentItem) => void = () => {
  };
  onMoveLeft: (localId: string) => void = () => {
  };
  onMoveRight: (localId: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State imgFailed: boolean = false;
  private lastPreviewSrc: string = '';

  aboutToAppear(): void {
    this.lastPreviewSrc = this.previewSrc();
  }

  onItemChange(): void {
    const nextSrc = this.previewSrc();
    if (nextSrc !== this.lastPreviewSrc) {
      this.lastPreviewSrc = nextSrc;
      this.imgFailed = false;
    }
  }

  private previewSrc(): string {
    if (this.item.localUri.length > 0) {
      return this.item.localUri;
    }
    if (this.item.key.length > 0) {
      return uploadedImageUrl(this.item.key);
    }
    return '';
  }

  build() {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.previewSrc().length > 0 && !this.imgFailed) {
            Image(this.previewSrc())
              .width(82)
              .height(82)
              .borderRadius(8)
              .objectFit(ImageFit.Cover)
              .onError(() => {
                this.imgFailed = true;
              })
              .onClick(() => {
                if (this.item.status === 'done') {
                  this.onPreview(this.item);
                }
              })
          } else {
            Column() {
              Text(`图${this.index + 1}`)
                .fontSize(11)
                .fontColor(getTheme(this.isDark).textMuted)
            }
            .width(82)
            .height(82)
            .borderRadius(8)
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .justifyContent(FlexAlign.Center)
          }

          if (this.item.status === 'uploading') {
            Column({ space: 4 }) {
              LoadingProgress()
                .width(24)
                .height(24)
                .color(Color.White)
              Text('上传中')
                .fontSize(10)
                .fontColor(Color.White)
            }
            .width(82)
            .height(82)
            .borderRadius(8)
            .backgroundColor('#80000000')
            .justifyContent(FlexAlign.Center)
          } else if (this.item.status === 'error') {
            Column({ space: 2 }) {
              Text('上传失败')
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontColor(Color.White)
              if (this.item.errorText.length > 0) {
                Text(this.item.errorText)
                  .fontSize(9)
                  .fontColor('#FFCDD2')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding({ left: 4, right: 4 })
              }
              Text('点此重试')
                .fontSize(10)
                .fontColor('#FFD56B')
            }
            .width(82)
            .height(82)
            .borderRadius(8)
            .backgroundColor('#AA000000')
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.onRetry(this.item.localId);
            })
          }
        }
        .width(82)
        .height(82)

        Text('×')
          .width(24)
          .height(24)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .backgroundColor('#CC000000')
          .borderRadius(12)
          .margin({ top: 2, right: 2 })
          .onClick(() => {
            this.onRemove(this.item.localId);
          })
      }
      .width(82)
      .height(82)

      if (this.total > 1) {
        Row({ space: 4 }) {
          Text('←')
            .fontSize(11)
            .fontColor(this.index > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).disabledBtnText)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .borderRadius(4)
            .onClick(() => {
              if (this.index > 0) {
                this.onMoveLeft(this.item.localId);
              }
            })
          Text(`#${this.index + 1}`)
            .fontSize(10)
            .fontColor(getTheme(this.isDark).textMuted)
          Text('→')
            .fontSize(11)
            .fontColor(this.index < this.total - 1 ? getTheme(this.isDark).accent : getTheme(this.isDark).disabledBtnText)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .borderRadius(4)
            .onClick(() => {
              if (this.index < this.total - 1) {
                this.onMoveRight(this.item.localId);
              }
            })
        }
        .justifyContent(FlexAlign.Center)
      }
    }
    .alignItems(HorizontalAlign.Center)
  }
}

/**
 * 发帖/回帖图片附件条：展示缩略图、上传进度、错误详情重试、预览、调序与删除。
 */
@Component
export struct ImageAttachmentBar {
  @Prop items: AttachmentItem[] = [];
  @Prop maxCount: number = 9;
  onRetry: (localId: string) => void = () => {
  };
  onRemove: (localId: string) => void = () => {
  };
  onPreview: (item: AttachmentItem) => void = () => {
  };
  onMoveLeft: (localId: string) => void = () => {
  };
  onMoveRight: (localId: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  private effectiveCap(): number {
    return Math.max(this.maxCount, this.items.length);
  }

  build() {
    if (this.items.length > 0) {
      Column({ space: 6 }) {
        Row() {
          Text(`图片附件 (${this.items.length}/${this.effectiveCap()})`)
            .fontSize(12)
            .fontColor(getTheme(this.isDark).textSecondary)
          Blank()
          Text('点击缩略图预览，可调整顺序')
            .fontSize(11)
            .fontColor(getTheme(this.isDark).textMuted)
        }
        .width('100%')

        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.items, (item: AttachmentItem, idx: number) => {
              AttachmentThumb({
                item: item,
                index: idx,
                total: this.items.length,
                onRetry: (id: string) => {
                  this.onRetry(id);
                },
                onRemove: (id: string) => {
                  this.onRemove(id);
                },
                onPreview: (target: AttachmentItem) => {
                  this.onPreview(target);
                },
                onMoveLeft: (id: string) => {
                  this.onMoveLeft(id);
                },
                onMoveRight: (id: string) => {
                  this.onMoveRight(id);
                }
              })
            }, (item: AttachmentItem, idx: number) =>
              `${item.localId}_${item.status}_${item.key}_${item.errorText}_${idx}_${this.items.length}`
            )
          }
          .padding({ top: 2, bottom: 2 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }
      .width('100%')
      .padding(12)
      .backgroundColor(getTheme(this.isDark).cardBg)
      .borderRadius(12)
      .alignItems(HorizontalAlign.Start)
    }
  }
}
