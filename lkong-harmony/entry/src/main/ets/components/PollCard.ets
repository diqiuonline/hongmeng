import { PollItem } from '../model/Models';
import { formatDateTime } from '../utils/TimeUtils';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { showToast } from '../utils/UiUtils';

/**
 * 龙空官方楼层投票卡片：展示单选/多选选项、投票进度条与票数占比，并支持原生提交 votePoll。
 */
@Component
export struct PollCard {
  @Prop @Watch('onPollUpdated') poll: PollItem = {
    pollId: '',
    uid: 0,
    title: '',
    size: 0,
    max: 1,
    items: [],
    results: [],
    endTime: '',
    dateline: '',
    finished: false,
    status: '',
    votes: 0,
    myPoll: [],
    permission: false
  };
  @Prop voting: boolean = false;
  onSubmitVote: (pollId: string, selectedIndices: number[]) => void = () => {
  };

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @State selectedIndices: number[] = [];

  onPollUpdated(): void {
    if (this.poll.myPoll.length > 0 || this.poll.finished) {
      this.selectedIndices = [];
    }
  }

  private hasVoted(): boolean {
    return this.poll.myPoll.length > 0;
  }

  private canVoteNow(): boolean {
    return !this.poll.finished && !this.hasVoted() && this.poll.status !== 'removed' && this.poll.items.length > 0;
  }

  private canViewResults(): boolean {
    return this.hasVoted() || this.poll.finished || this.poll.permission;
  }

  private isOptionSelected(idx: number): boolean {
    return this.selectedIndices.indexOf(idx) >= 0;
  }

  private isMyVotedOption(idx: number): boolean {
    return this.poll.myPoll.indexOf(idx) >= 0;
  }

  private optionVotes(idx: number): number {
    if (idx >= 0 && idx < this.poll.results.length) {
      return Math.max(0, this.poll.results[idx]);
    }
    return 0;
  }

  private totalOptionVotes(): number {
    let sum = 0;
    for (const v of this.poll.results) {
      if (v > 0) {
        sum += v;
      }
    }
    return sum > 0 ? sum : Math.max(0, this.poll.votes);
  }

  private optionPercent(idx: number): number {
    const total = this.totalOptionVotes();
    if (total <= 0) {
      return 0;
    }
    return Math.round((this.optionVotes(idx) / total) * 100);
  }

  private toggleOption(idx: number): void {
    if (!this.canVoteNow() || this.voting) {
      return;
    }
    const maxSelect = this.poll.max > 0 ? this.poll.max : 1;
    if (maxSelect === 1) {
      this.selectedIndices = [idx];
      return;
    }
    const existingIdx = this.selectedIndices.indexOf(idx);
    const next: number[] = [];
    if (existingIdx >= 0) {
      for (const v of this.selectedIndices) {
        if (v !== idx) {
          next.push(v);
        }
      }
    } else {
      if (this.selectedIndices.length >= maxSelect) {
        showToast(this.getUIContext(), `最多只能选择 ${maxSelect} 项`);
        return;
      }
      for (const v of this.selectedIndices) {
        next.push(v);
      }
      next.push(idx);
    }
    this.selectedIndices = next;
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text('投票')
          .fontSize(10)
          .fontColor(Color.White)
          .backgroundColor(getTheme(this.isDark).accentSolid)
          .borderRadius(4)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        Text(this.poll.title.length > 0 ? this.poll.title : '坛友投票')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(getTheme(this.isDark).textPrimary)
          .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text(this.poll.max > 1 ? `多选（最多 ${this.poll.max} 项）` : '单选')
          .fontSize(11)
          .fontColor(getTheme(this.isDark).textSecondary)
        Text(`${this.poll.votes} 人参与`)
          .fontSize(11)
          .fontColor(getTheme(this.isDark).textSecondary)
        if (this.poll.finished) {
          Text('已截止')
            .fontSize(11)
            .fontColor(getTheme(this.isDark).dangerText)
        } else if (this.poll.endTime.length > 0) {
          Text(`截止 ${formatDateTime(this.poll.endTime)}`)
            .fontSize(11)
            .fontColor(getTheme(this.isDark).textMuted)
        }
      }
      .width('100%')

      if (this.poll.status === 'pending') {
        Text('投票内容正在审核中')
          .fontSize(11)
          .fontColor(getTheme(this.isDark).accent)
      } else if (this.poll.status === 'removed') {
        Text('该投票已被删除')
          .fontSize(11)
          .fontColor(getTheme(this.isDark).dangerText)
      }

      Column({ space: 6 }) {
        ForEach(this.poll.items, (label: string, idx: number) => {
          Column({ space: 4 }) {
            Row({ space: 8 }) {
              if (this.canVoteNow()) {
                Text(this.isOptionSelected(idx) ? '●' : '○')
                  .fontSize(13)
                  .fontColor(
                    this.isOptionSelected(idx) ? getTheme(this.isDark).accent : getTheme(this.isDark).textMuted
                  )
              } else if (this.isMyVotedOption(idx)) {
                Text('✓')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(getTheme(this.isDark).accent)
              }

              Text(label)
                .fontSize(13)
                .fontColor(getTheme(this.isDark).textPrimary)
                .layoutWeight(1)

              if (this.canViewResults()) {
                Text(`${this.optionVotes(idx)}票 (${this.optionPercent(idx)}%)`)
                  .fontSize(11)
                  .fontColor(getTheme(this.isDark).textSecondary)
              }
            }
            .width('100%')

            if (this.canViewResults()) {
              Stack({ alignContent: Alignment.Start }) {
                Row()
                  .width('100%')
                  .height(5)
                  .backgroundColor(getTheme(this.isDark).divider)
                  .borderRadius(3)
                Row()
                  .width(`${Math.max(0, Math.min(100, this.optionPercent(idx)))}%`)
                  .height(5)
                  .backgroundColor(
                    this.isMyVotedOption(idx)
                      ? (this.isDark ? getTheme(this.isDark).accent : getTheme(this.isDark).accentSolid)
                      : (this.isDark ? '#3A6EA8' : getTheme(this.isDark).accent)
                  )
                  .borderRadius(3)
              }
              .width('100%')
              .height(5)
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .backgroundColor(
            this.isOptionSelected(idx) || this.isMyVotedOption(idx)
              ? getTheme(this.isDark).accentBg
              : getTheme(this.isDark).cardBg
          )
          .border({
            width: 1,
            color: this.isOptionSelected(idx) || this.isMyVotedOption(idx)
              ? getTheme(this.isDark).accent
              : getTheme(this.isDark).divider
          })
          .borderRadius(8)
          .onClick(() => {
            this.toggleOption(idx);
          })
        }, (label: string, idx: number) =>
          `${this.isDark ? 'd' : 'l'}_${this.poll.pollId}_${idx}_${this.selectedIndices.join(',')}_${this.poll.votes}_${this.poll.myPoll.join(',')}_${this.poll.finished ? 1 : 0}_${this.poll.permission ? 1 : 0}_${this.poll.status}`
        )
      }
      .width('100%')

      if (this.canVoteNow()) {
        Button(this.voting ? '提交投票中...' : `提交投票${this.selectedIndices.length > 0 ? `（已选 ${this.selectedIndices.length} 项）` : ''}`)
          .fontSize(12)
          .height(34)
          .width('100%')
          .backgroundColor(
            this.selectedIndices.length > 0 && !this.voting
              ? getTheme(this.isDark).accentSolid
              : getTheme(this.isDark).disabledBtnBg
          )
          .fontColor(
            this.selectedIndices.length > 0 && !this.voting
              ? Color.White
              : getTheme(this.isDark).disabledBtnText
          )
          .enabled(this.selectedIndices.length > 0 && !this.voting)
          .onClick(() => {
            this.onSubmitVote(this.poll.pollId, this.selectedIndices);
          })
      } else if (this.hasVoted()) {
        Text('你已参与此投票')
          .fontSize(11)
          .fontColor(getTheme(this.isDark).successText)
      } else if (this.poll.status === 'removed') {
        Text('该投票已不可用')
          .fontSize(11)
          .fontColor(getTheme(this.isDark).dangerText)
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(getTheme(this.isDark).surfaceMuted)
    .borderRadius(10)
    .alignItems(HorizontalAlign.Start)
  }
}
