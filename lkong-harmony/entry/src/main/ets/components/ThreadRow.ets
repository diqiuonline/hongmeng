import { LengthMetrics } from '@kit.ArkUI';
import { ThreadTag } from '../model/Models';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';

const HIGHLIGHT_LIGHT: string[] = [
  '', '#D32F2F', '#E65100', '#B28704', '#2E7D32', '#00838F', '#1565C0', '#6A1B9A', '#C2185B'
];
const HIGHLIGHT_DARK: string[] = [
  '', '#EF5350', '#FFA726', '#FFD54F', '#66BB6A', '#26C6DA', '#64B5F6', '#BA68C8', '#F06292'
];

function resolveHighlightColor(highlight: number, isDark: boolean, fallback: string): string {
  if (highlight >= 1 && highlight < HIGHLIGHT_LIGHT.length) {
    return isDark ? HIGHLIGHT_DARK[highlight] : HIGHLIGHT_LIGHT[highlight];
  }
  return fallback;
}

/**
 * 帖子列表行：展示真实置顶、精华、锁定、高亮色与标签，支持点击作者或版块徽标直达。
 */
@Component
export struct ThreadRow {
  @Prop title: string = '';
  @Prop authorName: string = '';
  @Prop authorId: number = 0;
  @Prop forumName: string = '';
  @Prop fid: number = 0;
  @Prop replyCount: number = 0;
  @Prop viewCount: number = 0;
  @Prop lastPostTime: string = '';
  @Prop isDigest: boolean = false;
  @Prop isTop: boolean = false;
  @Prop highlight: number = 0;
  @Prop isLocked: boolean = false;
  @Prop tags: ThreadTag[] = [];
  onOpen: () => void = () => {
  };
  onAuthorClick: (uid: number, name: string) => void = () => {
  };
  onForumClick: (fid: number, name: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  build() {
    Column({ space: 6 }) {
      Row({ space: 5 }) {
        if (this.isTop) {
          Text('置顶')
            .fontSize(10)
            .fontColor(Color.White)
            .backgroundColor('#E53935')
            .borderRadius(3)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
        }
        if (this.isDigest) {
          Text('精华')
            .fontSize(10)
            .fontColor(Color.White)
            .backgroundColor('#E65100')
            .borderRadius(3)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
        }
        if (this.isLocked) {
          Text('锁')
            .fontSize(10)
            .fontColor(getTheme(this.isDark).textSecondary)
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .borderRadius(3)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
        }
        Text(this.title)
          .fontSize(15)
          .fontWeight(this.highlight > 0 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(resolveHighlightColor(this.highlight, this.isDark, getTheme(this.isDark).textPrimary))
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (this.tags.length > 0) {
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(4) } }) {
          ForEach(this.tags.slice(0, 4), (tag: ThreadTag) => {
            Text(`#${tag.name}`)
              .fontSize(10)
              .fontColor(getTheme(this.isDark).accent)
              .backgroundColor(getTheme(this.isDark).accentBg)
              .borderRadius(4)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .maxLines(1)
          }, (tag: ThreadTag, idx: number) => `${this.isDark ? 'd' : 'l'}_t_${idx}_${tag.id}_${tag.name}`)
        }
        .width('100%')
      }

      Row({ space: 8 }) {
        Text(this.authorName.length > 0 ? this.authorName : '匿名用户')
          .fontSize(12)
          .fontColor(
            this.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
          )
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 110 })
          .onClick(() => {
            if (this.authorId > 0) {
              this.onAuthorClick(this.authorId, this.authorName);
            }
          })
        if (this.forumName.length > 0) {
          Text(this.forumName)
            .fontSize(11)
            .fontColor(this.fid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .borderRadius(4)
            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 96 })
            .onClick(() => {
              if (this.fid > 0) {
                this.onForumClick(this.fid, this.forumName);
              }
            })
        }
        Text(`回 ${this.replyCount}`)
          .fontSize(12)
          .fontColor(getTheme(this.isDark).textMuted)
        Text(`阅 ${this.viewCount}`)
          .fontSize(12)
          .fontColor(getTheme(this.isDark).textMuted)
        Blank()
        Text(this.lastPostTime)
          .fontSize(12)
          .fontColor(getTheme(this.isDark).textMuted)
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(getTheme(this.isDark).cardBg)
    .borderRadius(12)
    .onClick(() => {
      this.onOpen();
    })
  }
}
