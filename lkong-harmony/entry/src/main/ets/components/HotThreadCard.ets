import { HotThread } from '../model/Models';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';

/**
 * 复用热帖榜单卡片，供首页今日热帖与版块今日热门共用。
 */
@Component
export struct HotThreadCard {
  @Prop item: HotThread = {
    tid: 0,
    title: '',
    authorName: '',
    authorId: 0
  };
  @Prop rank: number = 1;
  onOpenThread: (tid: number, title: string) => void = () => {
  };
  onOpenAuthor: (uid: number, name: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  build() {
    Row({ space: 12 }) {
      Text(`${this.rank}`)
        .width(28)
        .height(28)
        .borderRadius(6)
        .textAlign(TextAlign.Center)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .backgroundColor(
          this.rank <= 3 ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
        )
        .fontColor(
          this.rank <= 3 ? Color.White : getTheme(this.isDark).textSecondary
        )

      Column({ space: 6 }) {
        Text(this.item.title)
          .width('100%')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(getTheme(this.isDark).textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.item.authorName.length > 0) {
          Text(`作者：${this.item.authorName}`)
            .fontSize(12)
            .fontColor(
              this.item.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary
            )
            .onClick(() => {
              if (this.item.authorId > 0) {
                this.onOpenAuthor(this.item.authorId, this.item.authorName);
              }
            })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(getTheme(this.isDark).cardBg)
    .borderRadius(12)
    .alignItems(VerticalAlign.Top)
    .onClick(() => {
      this.onOpenThread(this.item.tid, this.item.title);
    })
  }
}
