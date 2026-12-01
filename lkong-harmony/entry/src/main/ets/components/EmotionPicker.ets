import {
  EMOTION_GROUPS,
  EmotionGroup,
  emotionImageUrl,
  getRecentEmotions,
  recordRecentEmotion
} from '../utils/PostComposerUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';

@Component
struct EmotionCell {
  @Prop emotionId: number = 0;
  onPick: (id: number) => void = () => {
  };
  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State failed: boolean = false;

  build() {
    Column() {
      if (this.failed) {
        Text(`em${this.emotionId}`)
          .fontSize(10)
          .fontColor(getTheme(this.isDark).textMuted)
          .maxLines(1)
      } else {
        Image(emotionImageUrl(this.emotionId))
          .width(36)
          .height(36)
          .objectFit(ImageFit.Contain)
          .onError(() => {
            this.failed = true;
          })
      }
    }
    .width('100%')
    .height(44)
    .justifyContent(FlexAlign.Center)
    .borderRadius(6)
    .backgroundColor(getTheme(this.isDark).surfaceMuted)
    .onClick(() => {
      this.onPick(this.emotionId);
    })
  }
}

/**
 * 龙空官方表情面板：收录官网 4 大分组 + 「最近」分组，横向可滚动分组条，切组自动回顶。
 */
@Component
export struct EmotionPicker {
  @Prop @Watch('onActiveGroupPropChange') activeGroupIndex: number = 0;
  onSelect: (id: number) => void = () => {
  };
  onBackspace: () => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State selectedKey: string = 'monkey';
  @State recentIds: number[] = [];
  private gridScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.recentIds = getRecentEmotions();
    this.syncFromIndexProp();
  }

  onActiveGroupPropChange(): void {
    this.syncFromIndexProp();
  }

  private syncFromIndexProp(): void {
    if (this.activeGroupIndex >= 0 && this.activeGroupIndex < EMOTION_GROUPS.length) {
      this.selectedKey = EMOTION_GROUPS[this.activeGroupIndex].name;
    }
  }

  private switchGroup(key: string): void {
    if (this.selectedKey === key) {
      return;
    }
    this.selectedKey = key;
    try {
      this.gridScroller.scrollToIndex(0);
    } catch (e) {
      // 忽略滚动复位异常。
    }
  }

  private currentIds(): number[] {
    if (this.selectedKey === 'recent') {
      return this.recentIds;
    }
    for (const group of EMOTION_GROUPS) {
      if (group.name === this.selectedKey) {
        return group.ids;
      }
    }
    return EMOTION_GROUPS[0].ids;
  }

  private handleSelect(id: number): void {
    recordRecentEmotion(id);
    this.recentIds = getRecentEmotions();
    this.onSelect(id);
  }

  @Builder
  private renderTabPill(key: string, title: string) {
    Button(title)
      .fontSize(11)
      .height(28)
      .padding({ left: 10, right: 10 })
      .backgroundColor(
        this.selectedKey === key
          ? getTheme(this.isDark).accentSolid
          : getTheme(this.isDark).surfaceMuted
      )
      .fontColor(
        this.selectedKey === key
          ? Color.White
          : getTheme(this.isDark).textSecondary
      )
      .onClick(() => {
        this.switchGroup(key);
      })
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Scroll() {
          Row({ space: 6 }) {
            if (this.recentIds.length > 0) {
              this.renderTabPill('recent', '最近')
            }
            ForEach(EMOTION_GROUPS, (group: EmotionGroup) => {
              this.renderTabPill(group.name, group.title)
            }, (group: EmotionGroup) => group.name)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)

        Button('退格')
          .fontSize(11)
          .height(28)
          .padding({ left: 10, right: 10 })
          .backgroundColor(getTheme(this.isDark).surfaceMuted)
          .fontColor(getTheme(this.isDark).textPrimary)
          .onClick(() => {
            this.onBackspace();
          })
      }
      .width('100%')

      Grid(this.gridScroller) {
        ForEach(this.currentIds(), (id: number) => {
          GridItem() {
            EmotionCell({
              emotionId: id,
              onPick: (pickedId: number) => {
                this.handleSelect(pickedId);
              }
            })
          }
        }, (id: number) => `em_${this.selectedKey}_${id}`)
      }
      .columnsTemplate('1fr 1fr 1fr 1fr 1fr 1fr')
      .columnsGap(6)
      .rowsGap(6)
      .width('100%')
      .height(190)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .padding(10)
    .backgroundColor(getTheme(this.isDark).cardBg)
    .borderRadius(12)
  }
}
