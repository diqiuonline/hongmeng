import { UserPostItem } from '../model/Models';
import { renderPostSummary } from '../utils/ContentUtils';
import { formatTime } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { formatReviewStarScore } from '../utils/UiUtils';
import { PostCard } from './PostCard';

export function formatUserPostTypeLabel(typeName: string): string {
  if (typeName === 'MajorPost') {
    return '主贴';
  }
  if (typeName === 'MajorReply' || typeName === 'MinorPost') {
    return '回复';
  }
  if (typeName === 'MajorBookReview') {
    return '书评';
  }
  if (typeName === 'MajorBookReviewReply') {
    return '书评回复';
  }
  return '帖子';
}

/**
 * 个人主页帖子与精华卡片：默认摘要态防止一次展开 20 张卡片导致并发拉图风暴，
 * 支持单卡切换展开与全局「全部展开/收起」，完整展示书评元信息并支持直达书籍详情。
 */
@Component
export struct UserPostCard {
  @Prop @Watch('onItemChange') item: UserPostItem = {
    pid: '',
    tid: 0,
    title: '',
    forumName: '',
    fid: 0,
    authorId: 0,
    authorName: '',
    dateline: '',
    contentHtml: '',
    typeName: '',
    quotePid: '',
    quoteAuthorId: 0,
    quoteAuthorName: '',
    quoteContentHtml: '',
    bookBid: 0,
    bookTitle: '',
    bookAuthor: '',
    bookScore: 0
  };
  @Prop authorName: string = '';
  @Prop @Watch('onDefaultExpandedChange') defaultExpanded: boolean = false;
  onOpenThread: (item: UserPostItem) => void = () => {
  };
  onOpenForum: (fid: number, name: string) => void = () => {
  };
  onOpenBook: (bid: number, title: string) => void = () => {
  };
  onOpenImage: (item: UserPostItem, url: string) => void = () => {
  };
  onOpenLink: (url: string) => void = () => {
  };
  onOpenAuthor: (uid: number, name: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State expanded: boolean = false;
  @State cachedSummary: string = '';
  @State cachedQuoteSummary: string = '';

  aboutToAppear(): void {
    this.expanded = this.defaultExpanded;
    this.refreshSummaries();
  }

  onItemChange(): void {
    this.refreshSummaries();
  }

  private refreshSummaries(): void {
    this.cachedSummary = renderPostSummary(this.item.contentHtml, 160);
    this.cachedQuoteSummary = this.item.quoteContentHtml.length > 0
      ? renderPostSummary(this.item.quoteContentHtml, 90)
      : '';
  }

  onDefaultExpandedChange(): void {
    this.expanded = this.defaultExpanded;
  }

  private displayScoreText(): string {
    return formatReviewStarScore(this.item.bookScore);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text(formatUserPostTypeLabel(this.item.typeName))
          .fontSize(10)
          .fontColor(getTheme(this.isDark).accent)
          .backgroundColor(getTheme(this.isDark).accentBg)
          .borderRadius(4)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })

        if (this.item.forumName.length > 0) {
          Text(this.item.forumName)
            .fontSize(10)
            .fontColor(this.item.fid > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textSecondary)
            .backgroundColor(getTheme(this.isDark).surfaceMuted)
            .borderRadius(4)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 110 })
            .onClick(() => {
              if (this.item.fid > 0) {
                this.onOpenForum(this.item.fid, this.item.forumName);
              }
            })
        }

        if (this.displayScoreText().length > 0) {
          Text(this.displayScoreText())
            .fontSize(10)
            .fontColor(getTheme(this.isDark).bannerText)
            .backgroundColor(getTheme(this.isDark).bannerBg)
            .borderRadius(4)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }

        Blank()

        Text(formatTime(this.item.dateline))
          .fontSize(11)
          .fontColor(getTheme(this.isDark).textMuted)
      }
      .width('100%')

      if (this.item.bookBid > 0 && this.item.bookTitle.length > 0) {
        Row({ space: 6 }) {
          Text(`《${this.item.bookTitle}》`)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(getTheme(this.isDark).accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.item.bookAuthor.length > 0) {
            Text(this.item.bookAuthor)
              .fontSize(11)
              .fontColor(getTheme(this.isDark).textMuted)
              .maxLines(1)
          }
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(getTheme(this.isDark).surfaceMuted)
        .borderRadius(6)
        .onClick(() => {
          this.onOpenBook(this.item.bookBid, this.item.bookTitle);
        })
      }

      if (this.item.title.length > 0) {
        Text(this.item.title)
          .width('100%')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(getTheme(this.isDark).textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (!this.expanded) {
        if (this.cachedQuoteSummary.length > 0) {
          Text(
            this.item.quoteAuthorName.length > 0
              ? `引用 @${this.item.quoteAuthorName}：${this.cachedQuoteSummary}`
              : `引用：${this.cachedQuoteSummary}`
          )
            .width('100%')
            .fontSize(12)
            .lineHeight(18)
            .fontColor(getTheme(this.isDark).textSecondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(getTheme(this.isDark).quoteBg)
            .border({ width: { left: 3 }, color: getTheme(this.isDark).quoteBorder })
            .borderRadius(6)
        }

        Text(this.cachedSummary)
          .width('100%')
          .fontSize(13)
          .lineHeight(20)
          .fontColor(getTheme(this.isDark).textSecondary)
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else {
        PostCard({
          pid: this.item.pid,
          floor: '',
          authorName: this.authorName,
          authorId: 0,
          postTime: formatTime(this.item.dateline),
          contentHtml: this.item.contentHtml,
          isAuthor: false,
          quotePid: this.item.quotePid,
          quoteStatus: '',
          quoteAuthorId: this.item.quoteAuthorId,
          quoteAuthorName: this.item.quoteAuthorName,
          quoteContentHtml: this.item.quoteContentHtml,
          canReply: false,
          canEdit: false,
          canRate: false,
          canFavorite: false,
          showHeader: false,
          embedded: true,
          onImageClick: (url: string) => {
            this.onOpenImage(this.item, url);
          },
          onLinkClick: (url: string) => {
            this.onOpenLink(url);
          },
          onAuthorClick: (uid: number, name: string) => {
            this.onOpenAuthor(uid, name);
          }
        })
      }

      Row({ space: 8 }) {
        Blank()

        Text(this.expanded ? '收起详情' : '展开全文')
          .fontSize(11)
          .fontColor(getTheme(this.isDark).accent)
          .backgroundColor(getTheme(this.isDark).accentBg)
          .borderRadius(6)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .onClick(() => {
            this.expanded = !this.expanded;
          })

        if (this.item.tid > 0 || this.item.bookBid > 0) {
          Text(this.item.tid > 0 ? '查看原帖 >' : '查看书籍 >')
            .fontSize(11)
            .fontColor(Color.White)
            .backgroundColor(getTheme(this.isDark).accentSolid)
            .borderRadius(6)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .onClick(() => {
              if (this.item.tid > 0) {
                this.onOpenThread(this.item);
              } else {
                this.onOpenBook(this.item.bookBid, this.item.bookTitle);
              }
            })
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(getTheme(this.isDark).cardBg)
    .borderRadius(12)
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      if (this.item.tid > 0) {
        this.onOpenThread(this.item);
      } else if (this.item.bookBid > 0) {
        this.onOpenBook(this.item.bookBid, this.item.bookTitle);
      }
    })
  }
}
