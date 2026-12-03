import { LengthMetrics } from '@kit.ArkUI';
import { BlockKind, InlineKind, PollItem, PostBlock, PostInline, PostRateItem } from '../model/Models';
import { safeAvatarInitial } from '../utils/AvatarUtils';
import { parsePostBlocks, renderPostContent, renderPostSummary } from '../utils/ContentUtils';
import { formatTime } from '../utils/TimeUtils';
import { formatLongjingAmount } from '../utils/UiUtils';
import {
  FontSizePreset,
  getTheme,
  KEY_FONT_SIZE,
  KEY_IS_DARK,
  ThemePalette
} from '../utils/Theme';
import { PollCard } from './PollCard';
import { PostImage } from './PostImage';

/**
 * 楼层卡片：支持富文本复制、行内表情、自适应图片、投票卡片、视频外链卡片、
 * 引用楼层跳转原楼、屏蔽楼层折叠与临时展开、楼层评分展示以及加大触控区操作栏。
 */
@Component
export struct PostCard {
  @Prop pid: string = '';
  @Prop floor: string = '';
  @Prop authorName: string = '';
  @Prop authorId: number = 0;
  @Prop @Watch('onAuthorAvatarChange') authorAvatarUrl: string = '';
  @Prop postTime: string = '';
  @Prop @Watch('onContentChange') contentHtml: string = '';
  @Prop isAuthor: boolean = false;
  @Prop quotePid: string = '';
  @Prop quoteStatus: string = '';
  @Prop quoteAuthorId: number = 0;
  @Prop quoteAuthorName: string = '';
  @Prop @Watch('onQuoteChange') quoteContentHtml: string = '';
  @Prop @Watch('onRatesChange') rates: PostRateItem[] = [];
  @Prop longjing: number = 0;
  @Prop initialRatesExpanded: boolean = false;
  @Prop polls: PollItem[] = [];
  @Prop votingPollId: string = '';
  @Prop @Watch('onBlockReasonChange') blockReason: string = '';
  @Prop isHighlighted: boolean = false;
  @Prop canReply: boolean = true;
  @Prop canEdit: boolean = false;
  @Prop canRate: boolean = true;
  @Prop canFavorite: boolean = true;
  @Prop canMore: boolean = false;
  @Prop showHeader: boolean = true;
  @Prop embedded: boolean = false;
  onImageClick: (url: string) => void = () => {
  };
  onLinkClick: (url: string) => void = () => {
  };
  onAuthorClick: (uid: number, name: string) => void = () => {
  };
  onFavoriteClick: (pid: string, floor: string) => void = () => {
  };
  onReplyClick: (pid: string, floor: string, authorName: string, summary: string) => void = () => {
  };
  onEditClick: (pid: string, floor: string) => void = () => {
  };
  onRateClick: (pid: string, floor: string, authorName: string) => void = () => {
  };
  onQuoteJump: (quotePid: string) => void = () => {
  };
  onVotePoll: (pollId: string, selectedIndices: number[]) => void = () => {
  };
  onMoreClick: (pid: string, floor: string, authorId: number, authorName: string, contentHtml: string) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_FONT_SIZE) bodyFontSize: number = FontSizePreset.STANDARD;
  @State blocks: PostBlock[] = [];
  @State contentRevision: number = 0;
  @State quotePlainText: string = '';
  @State quoteExpanded: boolean = false;
  @State ratesExpanded: boolean = false;
  @State unmasked: boolean = false;
  @State authorAvatarFailed: boolean = false;

  onAuthorAvatarChange(): void {
    this.authorAvatarFailed = false;
  }

  aboutToAppear(): void {
    this.refreshBlocks();
    this.refreshQuote();
    this.ratesExpanded = this.initialRatesExpanded || (this.rates.length > 0 && this.rates.length <= 3);
  }

  onContentChange(): void {
    this.refreshBlocks();
  }

  onQuoteChange(): void {
    this.refreshQuote();
  }

  onBlockReasonChange(): void {
    if (this.blockReason.length === 0) {
      this.unmasked = false;
    }
  }

  onRatesChange(): void {
    if (this.rates.length > 0) {
      this.ratesExpanded = true;
    }
  }

  private totalRateCoins(): number {
    let total = 0;
    for (const rate of this.rates) {
      total += rate.num;
    }
    return total;
  }

  private refreshBlocks(): void {
    this.blocks = parsePostBlocks(this.contentHtml);
    this.contentRevision = this.contentRevision + 1;
  }

  private refreshQuote(): void {
    this.quoteExpanded = false;
    if (this.quoteContentHtml.length === 0) {
      this.quotePlainText = '';
      return;
    }
    this.quotePlainText = renderPostContent(this.quoteContentHtml).trim();
  }

  private hasQuote(): boolean {
    return this.quotePid.length > 0 || this.quoteStatus.length > 0 || this.quoteContentHtml.length > 0;
  }

  private canToggleQuoteExpand(): boolean {
    return this.quotePlainText.length > 72 || this.quotePlainText.includes('\n');
  }

  private findPoll(pollId: string): PollItem | null {
    for (const p of this.polls) {
      if (p.pollId === pollId) {
        return p;
      }
    }
    return null;
  }

  private resolveDecoration(inline: PostInline): TextDecorationType {
    if (inline.href.length > 0 || inline.underline) {
      return TextDecorationType.Underline;
    }
    if (inline.strike) {
      return TextDecorationType.LineThrough;
    }
    return TextDecorationType.None;
  }

  @Builder
  private renderRichText(
    block: PostBlock,
    textColor: string,
    theme: ThemePalette,
    isHeading: boolean,
    isCodeBlock: boolean
  ) {
    Text() {
      ForEach(block.inlines, (inline: PostInline, iIdx: number) => {
        if (inline.kind === InlineKind.EMOTION && inline.url.length > 0) {
          ImageSpan(inline.url)
            .width(Math.round(this.bodyFontSize * 2.0))
            .height(Math.round(this.bodyFontSize * 2.0))
            .objectFit(ImageFit.Contain)
            .verticalAlign(ImageSpanAlignment.CENTER)
            .margin({ left: 2, right: 2 })
        } else if (inline.href.length > 0) {
          Span(inline.text)
            .fontSize(
              isHeading
                ? this.bodyFontSize + 2
                : (isCodeBlock || inline.code ? Math.max(12, this.bodyFontSize - 1) : this.bodyFontSize)
            )
            .fontColor(theme.accent)
            .fontWeight((isHeading || inline.bold) ? FontWeight.Bold : FontWeight.Normal)
            .fontStyle(inline.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontFamily((isCodeBlock || inline.code) ? 'monospace' : 'HarmonyOS Sans')
            .decoration({
              type: TextDecorationType.Underline,
              color: theme.accent
            })
            .onClick(() => {
              this.onLinkClick(inline.href);
            })
        } else {
          Span(inline.text)
            .fontSize(
              isHeading
                ? this.bodyFontSize + 2
                : (isCodeBlock || inline.code ? Math.max(12, this.bodyFontSize - 1) : this.bodyFontSize)
            )
            .fontColor(inline.code && !isCodeBlock ? theme.codeText : textColor)
            .fontWeight((isHeading || inline.bold) ? FontWeight.Bold : FontWeight.Normal)
            .fontStyle(inline.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontFamily((isCodeBlock || inline.code) ? 'monospace' : 'HarmonyOS Sans')
            .decoration({
              type: this.resolveDecoration(inline),
              color: textColor
            })
            .textBackgroundStyle({
              color: (inline.code && !isCodeBlock) ? theme.codeBg : Color.Transparent,
              radius: 4
            })
        }
      }, (inline: PostInline, iIdx: number) =>
        `${this.isDark ? 'd' : 'l'}_${this.bodyFontSize}_${this.contentRevision}_${iIdx}_${inline.kind}_${inline.url}_${inline.href}`
      )
    }
    .width('100%')
    .minLineHeight(LengthMetrics.vp(Math.round(this.bodyFontSize * 1.55)))
    .copyOption(CopyOptions.LocalDevice)
  }

  build() {
    if (this.blockReason.length > 0 && !this.unmasked && !this.embedded) {
      Row({ space: 8 }) {
        Text(`${this.floor.length > 0 ? `${this.floor} 楼 · ` : ''}已隐藏该楼层（${this.blockReason}）`)
          .fontSize(12)
          .fontColor(getTheme(this.isDark).textMuted)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('临时查看')
          .fontSize(12)
          .fontColor(getTheme(this.isDark).accent)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            this.unmasked = true;
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(getTheme(this.isDark).surfaceMuted)
      .borderRadius(10)
    } else {
      Column({ space: 8 }) {
        if (this.showHeader) {
          Row({ space: 8 }) {
            if (this.authorAvatarUrl.length > 0 && !this.authorAvatarFailed) {
              Image(this.authorAvatarUrl)
                .width(24)
                .height(24)
                .borderRadius(12)
                .objectFit(ImageFit.Cover)
                .onError(() => {
                  this.authorAvatarFailed = true;
                })
                .onClick(() => {
                  if (this.authorId > 0) {
                    this.onAuthorClick(this.authorId, this.authorName);
                  }
                })
            } else {
              Text(safeAvatarInitial(this.authorName.length > 0 ? this.authorName : '匿'))
                .width(24)
                .height(24)
                .borderRadius(12)
                .backgroundColor(getTheme(this.isDark).accentBg)
                .fontColor(getTheme(this.isDark).accent)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  if (this.authorId > 0) {
                    this.onAuthorClick(this.authorId, this.authorName);
                  }
                })
            }
            Text(this.floor.length > 0 ? `${this.floor} 楼` : '楼主')
              .fontSize(12)
              .fontColor(getTheme(this.isDark).accent)
            Text(this.authorName.length > 0 ? this.authorName : '匿名用户')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(
                this.authorId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textPrimary
              )
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .onClick(() => {
                if (this.authorId > 0) {
                  this.onAuthorClick(this.authorId, this.authorName);
                }
              })
            if (this.isAuthor) {
              Text('作者')
                .fontSize(10)
                .fontColor(Color.White)
                .backgroundColor(getTheme(this.isDark).accentSolid)
                .borderRadius(3)
                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            }
            Text(this.postTime)
              .fontSize(12)
              .fontColor(getTheme(this.isDark).textMuted)
          }
          .width('100%')
        }

        if (this.hasQuote()) {
          Column({ space: 4 }) {
            if (this.quoteStatus === 'removed') {
              Text('该引用楼层已被删除')
                .fontSize(Math.max(12, this.bodyFontSize - 2))
                .fontStyle(FontStyle.Italic)
                .fontColor(getTheme(this.isDark).textMuted)
            } else {
              Row({ space: 6 }) {
                Text(
                  this.quoteAuthorName.length > 0
                    ? `回复 @${this.quoteAuthorName}`
                    : '引用楼层'
                )
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    this.quoteAuthorId > 0
                      ? getTheme(this.isDark).accent
                      : getTheme(this.isDark).textSecondary
                  )
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .onClick(() => {
                    if (this.quoteAuthorId > 0) {
                      this.onAuthorClick(this.quoteAuthorId, this.quoteAuthorName);
                    }
                  })
                if (this.quotePid.length > 0 && !this.embedded) {
                  Text('查看原楼')
                    .fontSize(11)
                    .fontColor(getTheme(this.isDark).accent)
                    .padding({ left: 6, right: 4, top: 2, bottom: 2 })
                    .onClick(() => {
                      this.onQuoteJump(this.quotePid);
                    })
                }
              }
              .width('100%')

              Text(this.quotePlainText.length > 0 ? this.quotePlainText : '（无引用文本内容）')
                .width('100%')
                .fontSize(Math.max(12, this.bodyFontSize - 2))
                .lineHeight(Math.round(Math.max(12, this.bodyFontSize - 2) * 1.45))
                .fontColor(getTheme(this.isDark).textSecondary)
                .maxLines(this.quoteExpanded ? 100 : 3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (this.canToggleQuoteExpand()) {
                Text(this.quoteExpanded ? '收起引用' : '展开引用')
                  .fontSize(11)
                  .fontColor(getTheme(this.isDark).accent)
                  .onClick(() => {
                    this.quoteExpanded = !this.quoteExpanded;
                  })
              }
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .backgroundColor(getTheme(this.isDark).quoteBg)
          .border({ width: { left: 3 }, color: getTheme(this.isDark).quoteBorder })
          .borderRadius(6)
          .alignItems(HorizontalAlign.Start)
        }

        Column({ space: 8 }) {
          ForEach(this.blocks, (block: PostBlock, bIdx: number) => {
            if (block.kind === BlockKind.IMAGE) {
              PostImage({
                url: block.imageUrl,
                altText: block.imageAlt,
                initialWidth: block.imageWidth,
                initialHeight: block.imageHeight,
                onPreview: (url: string) => {
                  this.onImageClick(url);
                }
              })
            } else if (block.kind === BlockKind.POLL) {
              if (this.findPoll(block.pollId) !== null) {
                PollCard({
                  poll: this.findPoll(block.pollId) as PollItem,
                  voting: this.votingPollId === block.pollId,
                  onSubmitVote: (pollId: string, selectedIndices: number[]) => {
                    this.onVotePoll(pollId, selectedIndices);
                  }
                })
              } else {
                Row({ space: 8 }) {
                  Text('投票')
                    .fontSize(10)
                    .fontColor(Color.White)
                    .backgroundColor(getTheme(this.isDark).accentSolid)
                    .borderRadius(4)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  Text(`投票卡片 #${block.pollId}（加载中或暂不可用）`)
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).textSecondary)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding(10)
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .borderRadius(8)
              }
            } else if (block.kind === BlockKind.VIDEO) {
              Row({ space: 8 }) {
                Text('视频')
                  .fontSize(10)
                  .fontColor(Color.White)
                  .backgroundColor(getTheme(this.isDark).accentSolid)
                  .borderRadius(4)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                Text(block.videoUrl.length > 0 ? block.videoUrl : '嵌入视频（点此打开）')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).accent)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .padding(10)
              .backgroundColor(getTheme(this.isDark).surfaceMuted)
              .borderRadius(8)
              .onClick(() => {
                if (block.videoUrl.length > 0) {
                  this.onLinkClick(block.videoUrl);
                }
              })
            } else if (block.kind === BlockKind.DIVIDER) {
              Divider()
                .color(getTheme(this.isDark).divider)
                .strokeWidth(1)
            } else if (block.kind === BlockKind.HEADING) {
              this.renderRichText(
                block,
                getTheme(this.isDark).textPrimary,
                getTheme(this.isDark),
                true,
                false
              )
            } else if (block.kind === BlockKind.CODE_BLOCK) {
              Column() {
                this.renderRichText(
                  block,
                  getTheme(this.isDark).textPrimary,
                  getTheme(this.isDark),
                  false,
                  true
                )
              }
              .width('100%')
              .padding(10)
              .backgroundColor(getTheme(this.isDark).codeBlockBg)
              .border({ width: 1, color: getTheme(this.isDark).divider })
              .borderRadius(6)
              .alignItems(HorizontalAlign.Start)
            } else if (block.kind === BlockKind.QUOTE) {
              Column() {
                this.renderRichText(
                  block,
                  getTheme(this.isDark).textSecondary,
                  getTheme(this.isDark),
                  false,
                  false
                )
              }
              .width('100%')
              .padding({ left: 10, top: 4, bottom: 4, right: 8 })
              .backgroundColor(getTheme(this.isDark).quoteBg)
              .border({ width: { left: 3 }, color: getTheme(this.isDark).quoteBorder })
              .borderRadius(4)
              .alignItems(HorizontalAlign.Start)
            } else {
              this.renderRichText(
                block,
                getTheme(this.isDark).textPrimary,
                getTheme(this.isDark),
                false,
                false
              )
            }
          }, (block: PostBlock, bIdx: number) =>
            block.kind === BlockKind.IMAGE
              ? `${this.contentRevision}_${bIdx}_img_${block.imageUrl}`
              : (block.kind === BlockKind.POLL
                ? `${this.isDark ? 'd' : 'l'}_${bIdx}_poll_${block.pollId}_${this.polls.length}_${this.votingPollId}`
                : `${this.isDark ? 'd' : 'l'}_${this.bodyFontSize}_${this.contentRevision}_${bIdx}_${block.kind}`)
          )
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        if (this.longjing !== 0) {
          Row({ space: 6 }) {
            Text(
              this.longjing > 0
                ? `本帖获得 龙晶 ×${formatLongjingAmount(this.longjing)}`
                : `本帖扣除 龙晶 ×${formatLongjingAmount(this.longjing)}`
            )
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(
                this.longjing > 0 ? getTheme(this.isDark).bannerText : getTheme(this.isDark).dangerText
              )
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(
            this.longjing > 0 ? getTheme(this.isDark).bannerBg : getTheme(this.isDark).dangerBg
          )
          .borderRadius(8)
        }

        if (this.rates.length > 0) {
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Text(`共 ${this.rates.length} 条评分，共 ${this.totalRateCoins()} 龙币`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(getTheme(this.isDark).textSecondary)
                .layoutWeight(1)
              Text(this.ratesExpanded ? '收起' : '展开')
                .fontSize(12)
                .fontColor(getTheme(this.isDark).accent)
                .padding({ left: 6, right: 4, top: 2, bottom: 2 })
                .onClick(() => {
                  this.ratesExpanded = !this.ratesExpanded;
                })
            }
            .width('100%')

            if (this.ratesExpanded) {
              ForEach(this.rates, (rate: PostRateItem, rIdx: number) => {
                Row({ space: 6 }) {
                  Text(rate.userName.length > 0 ? rate.userName : '匿名用户')
                    .fontSize(12)
                    .fontColor(
                      rate.userId > 0 ? getTheme(this.isDark).accent : getTheme(this.isDark).textPrimary
                    )
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 100 })
                    .onClick(() => {
                      if (rate.userId > 0) {
                        this.onAuthorClick(rate.userId, rate.userName);
                      }
                    })
                  Text(`${rate.num > 0 ? '+' : ''}${rate.num} 龙币`)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(
                      rate.num >= 0 ? getTheme(this.isDark).successText : getTheme(this.isDark).dangerText
                    )
                    .backgroundColor(
                      rate.num >= 0 ? getTheme(this.isDark).successBg : getTheme(this.isDark).dangerBg
                    )
                    .borderRadius(4)
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  if (rate.reason.length > 0) {
                    Text(rate.reason)
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .layoutWeight(1)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  } else {
                    Blank()
                  }
                  if (rate.dateline.length > 0) {
                    Text(formatTime(rate.dateline))
                      .fontSize(11)
                      .fontColor(getTheme(this.isDark).textMuted)
                  }
                }
                .width('100%')
              }, (rate: PostRateItem, rIdx: number) =>
                `${this.isDark ? 'd' : 'l'}_rate_${this.pid}_${rate.id}_${rIdx}`
              )
            }
          }
          .width('100%')
          .padding(10)
          .backgroundColor(getTheme(this.isDark).surfaceMuted)
          .borderRadius(8)
          .alignItems(HorizontalAlign.Start)
        }

        if (this.pid.length > 0 && (this.canReply || this.canEdit || this.canRate || this.canFavorite || this.canMore)) {
          Row({ space: 6 }) {
            if (this.blockReason.length > 0 && this.unmasked) {
              Text('重新隐藏')
                .fontSize(11)
                .fontColor(getTheme(this.isDark).textMuted)
                .padding({ left: 6, right: 6, top: 5, bottom: 5 })
                .onClick(() => {
                  this.unmasked = false;
                })
            }
            Blank()
            if (this.canEdit) {
              Text('编辑')
                .fontSize(11)
                .fontColor(getTheme(this.isDark).textPrimary)
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .borderRadius(6)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.onEditClick(this.pid, this.floor);
                })
            }
            if (this.canReply) {
              Text('回复')
                .fontSize(11)
                .fontColor(getTheme(this.isDark).accent)
                .backgroundColor(getTheme(this.isDark).accentBg)
                .borderRadius(6)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  const summary = renderPostSummary(this.contentHtml, 90);
                  this.onReplyClick(this.pid, this.floor, this.authorName, summary);
                })
            }
            if (this.canRate) {
              Text('评分')
                .fontSize(11)
                .fontColor(getTheme(this.isDark).accent)
                .backgroundColor(getTheme(this.isDark).accentBg)
                .borderRadius(6)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.onRateClick(this.pid, this.floor, this.authorName);
                })
            }
            if (this.canFavorite) {
              Text('收藏')
                .fontSize(11)
                .fontColor(getTheme(this.isDark).accent)
                .backgroundColor(getTheme(this.isDark).accentBg)
                .borderRadius(6)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.onFavoriteClick(this.pid, this.floor);
                })
            }
            if (this.canMore) {
              Text('更多')
                .fontSize(11)
                .fontColor(getTheme(this.isDark).textSecondary)
                .backgroundColor(getTheme(this.isDark).surfaceMuted)
                .borderRadius(6)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.onMoreClick(this.pid, this.floor, this.authorId, this.authorName, this.contentHtml);
                })
            }
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding(this.embedded ? 0 : 14)
      .backgroundColor(this.embedded ? Color.Transparent : getTheme(this.isDark).cardBg)
      .border(
        this.isHighlighted
          ? { width: 1.5, color: getTheme(this.isDark).accent }
          : { width: 0, color: Color.Transparent }
      )
      .borderRadius(this.embedded ? 0 : 12)
      .alignItems(HorizontalAlign.Start)
    }
  }
}
