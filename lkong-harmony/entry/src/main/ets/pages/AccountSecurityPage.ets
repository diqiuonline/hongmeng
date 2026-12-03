import { AccountBindInfo, ApiError, ErrorKind } from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { StateView } from '../components/StateView';
import { KEY_SESSION_EPOCH } from '../utils/AppConfig';
import { AppNavigator, Routes } from '../utils/AppRouter';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

interface GenderOption {
  value: number;
  label: string;
}

const GENDER_OPTIONS: GenderOption[] = [
  { value: 0, label: '保密' },
  { value: 1, label: '男' },
  { value: 2, label: '女' }
];

const EMAIL_PATTERN: RegExp = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PHONE_PATTERN: RegExp = /^(?:1\d{10}|\+?\d{7,15})$/;

/**
 * 账号与安全页：支持性别修改，以及基于官方两步身份验证（发送/核验身份验证码 -> key）的
 * 修改密码、换绑邮箱与换绑手机号。
 */
@Component
export struct AccountSecurityPage {
  @State info: AccountBindInfo | null = null;
  @State loading: boolean = true;
  @State errorMessage: string = '';
  @State needLogin: boolean = false;
  @State genderSubmitting: boolean = false;

  // 敏感操作流程：'' | 'password' | 'email' | 'phone'
  @State activeAction: string = '';
  @State verifyChannel: string = 'phone'; // 'phone' | 'email'
  @State identityCode: string = '';
  @State verifyKey: string = '';
  @State sendingIdentityCode: boolean = false;
  @State identityCooldown: number = 0;
  @State verifyingIdentity: boolean = false;

  // 第 2 步表单
  @State newPassword: string = '';
  @State confirmPassword: string = '';
  @State newTargetInput: string = '';
  @State newTargetCode: string = '';
  @State sendingNewCode: boolean = false;
  @State newCodeCooldown: number = 0;
  @State submittingChange: boolean = false;

  @StorageProp(KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(KEY_SESSION_EPOCH) @Watch('onSessionEpochChange') sessionEpoch: number = 0;

  private mainScroller: Scroller = new Scroller();
  private bootstrapped: boolean = false;
  private disappeared: boolean = false;
  private identityTimerId: number = -1;
  private newCodeTimerId: number = -1;

  aboutToAppear(): void {
    this.bootstrap();
  }

  aboutToDisappear(): void {
    this.disappeared = true;
    this.newPassword = '';
    this.confirmPassword = '';
    this.stopTimers();
  }

  onSessionEpochChange(): void {
    if (!this.bootstrapped || this.disappeared) {
      return;
    }
    this.cancelAction();
    this.stopTimers();
    this.identityCooldown = 0;
    this.newCodeCooldown = 0;
    this.loadBindInfo();
  }

  private scrollActionIntoView(): void {
    setTimeout(() => {
      if (!this.disappeared) {
        this.mainScroller.scrollEdge(Edge.Bottom);
      }
    }, 60);
  }

  private handleActionError(error: Object | Error | undefined | null, fallbackMsg: string): void {
    if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
      this.cancelAction();
      this.stopTimers();
      this.identityCooldown = 0;
      this.newCodeCooldown = 0;
      this.newPassword = '';
      this.confirmPassword = '';
      showToast(this.getUIContext(), error.message);
      AppNavigator.getInstance().push(Routes.LOGIN);
      return;
    }
    showToast(this.getUIContext(), error instanceof ApiError ? error.message : fallbackMsg);
  }

  private stopTimers(): void {
    if (this.identityTimerId >= 0) {
      clearInterval(this.identityTimerId);
      this.identityTimerId = -1;
    }
    if (this.newCodeTimerId >= 0) {
      clearInterval(this.newCodeTimerId);
      this.newCodeTimerId = -1;
    }
  }

  private startIdentityCooldown(): void {
    if (this.identityTimerId >= 0) {
      clearInterval(this.identityTimerId);
    }
    this.identityCooldown = 60;
    this.identityTimerId = setInterval(() => {
      if (this.disappeared || this.identityCooldown <= 1) {
        this.identityCooldown = 0;
        if (this.identityTimerId >= 0) {
          clearInterval(this.identityTimerId);
          this.identityTimerId = -1;
        }
      } else {
        this.identityCooldown = this.identityCooldown - 1;
      }
    }, 1000);
  }

  private startNewCodeCooldown(): void {
    if (this.newCodeTimerId >= 0) {
      clearInterval(this.newCodeTimerId);
    }
    this.newCodeCooldown = 60;
    this.newCodeTimerId = setInterval(() => {
      if (this.disappeared || this.newCodeCooldown <= 1) {
        this.newCodeCooldown = 0;
        if (this.newCodeTimerId >= 0) {
          clearInterval(this.newCodeTimerId);
          this.newCodeTimerId = -1;
        }
      } else {
        this.newCodeCooldown = this.newCodeCooldown - 1;
      }
    }, 1000);
  }

  private async bootstrap(): Promise<void> {
    const ctx = getHostContext(this.getUIContext());
    await CookieStore.getInstance().ensureInit(ctx);
    await DisplayPrefs.getInstance().ensureInit(ctx);
    if (this.disappeared) {
      return;
    }
    this.bootstrapped = true;
    await this.loadBindInfo();
  }

  private async loadBindInfo(): Promise<void> {
    this.loading = true;
    this.errorMessage = '';
    this.needLogin = false;
    try {
      const data = await LkongApi.getInstance().getMyAccountBindInfo();
      if (this.disappeared) {
        return;
      }
      this.info = data;
      if (data.phone.length > 0) {
        this.verifyChannel = 'phone';
      } else if (data.email.length > 0) {
        this.verifyChannel = 'email';
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.needLogin = true;
        this.errorMessage = error.message;
      } else {
        this.errorMessage = error instanceof ApiError ? error.message : '账号安全信息加载失败，请重试。';
      }
    } finally {
      if (!this.disappeared) {
        this.loading = false;
      }
    }
  }

  private async submitGender(gender: number): Promise<void> {
    if (this.info === null || this.genderSubmitting || this.info.gender === gender) {
      return;
    }
    this.genderSubmitting = true;
    try {
      const ok = await LkongApi.getInstance().changeGender(gender);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.info = {
          uid: this.info.uid,
          name: this.info.name,
          email: this.info.email,
          phone: this.info.phone,
          gender: gender,
          money: this.info.money,
          disableChangeAvatar: this.info.disableChangeAvatar,
          disableDeactivate: this.info.disableDeactivate
        };
        showToast(this.getUIContext(), '性别已更新');
      } else {
        showToast(this.getUIContext(), '性别修改未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      this.handleActionError(error, '修改失败，请重试');
    } finally {
      if (!this.disappeared) {
        this.genderSubmitting = false;
      }
    }
  }

  private startAction(action: string): void {
    if (this.info !== null && this.info.phone.length === 0 && this.info.email.length === 0) {
      showToast(this.getUIContext(), '当前账号未绑定手机或邮箱，暂无法进行身份验证');
      return;
    }
    if (this.activeAction !== action) {
      this.stopTimers();
      this.identityCooldown = 0;
      this.newCodeCooldown = 0;
    }
    this.activeAction = action;
    this.identityCode = '';
    this.verifyKey = '';
    this.newPassword = '';
    this.confirmPassword = '';
    this.newTargetInput = '';
    this.newTargetCode = '';
    if (this.info !== null) {
      if (this.info.phone.length > 0) {
        this.verifyChannel = 'phone';
      } else if (this.info.email.length > 0) {
        this.verifyChannel = 'email';
      }
    }
    this.scrollActionIntoView();
  }

  private cancelAction(): void {
    this.activeAction = '';
    this.identityCode = '';
    this.verifyKey = '';
    this.newPassword = '';
    this.confirmPassword = '';
    this.newTargetInput = '';
    this.newTargetCode = '';
    this.stopTimers();
    this.identityCooldown = 0;
    this.newCodeCooldown = 0;
  }

  private hasBoundChannel(channel: string): boolean {
    if (this.info === null) {
      return false;
    }
    return channel === 'phone' ? this.info.phone.length > 0 : this.info.email.length > 0;
  }

  private async sendIdentityCode(): Promise<void> {
    if (this.sendingIdentityCode || this.identityCooldown > 0) {
      return;
    }
    if (!this.hasBoundChannel(this.verifyChannel)) {
      showToast(this.getUIContext(), this.verifyChannel === 'phone' ? '当前账号未绑定手机号' : '当前账号未绑定邮箱');
      return;
    }
    this.sendingIdentityCode = true;
    try {
      const ok = await LkongApi.getInstance().sendIdentityVerifyCode(this.verifyChannel);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.startIdentityCooldown();
        showToast(
          this.getUIContext(),
          this.verifyChannel === 'phone' ? '验证码已发送至当前绑定手机' : '验证码已发送至当前绑定邮箱'
        );
      } else {
        showToast(this.getUIContext(), '发送验证码未生效，请稍后重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      this.handleActionError(error, '发送验证码失败');
    } finally {
      if (!this.disappeared) {
        this.sendingIdentityCode = false;
      }
    }
  }

  private async verifyIdentity(): Promise<void> {
    if (this.verifyingIdentity) {
      return;
    }
    const code = this.identityCode.trim();
    if (code.length === 0) {
      showToast(this.getUIContext(), '请输入收到的身份验证码');
      return;
    }
    this.verifyingIdentity = true;
    try {
      const key = await LkongApi.getInstance().verifyIdentityCode(this.verifyChannel, code);
      if (this.disappeared) {
        return;
      }
      this.verifyKey = key;
      showToast(this.getUIContext(), '身份验证通过，请完成下一步');
      this.scrollActionIntoView();
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      this.handleActionError(error, '身份验证失败，请核对验证码');
    } finally {
      if (!this.disappeared) {
        this.verifyingIdentity = false;
      }
    }
  }

  private validateTargetInput(target: string): boolean {
    if (this.activeAction === 'email') {
      if (!EMAIL_PATTERN.test(target)) {
        showToast(this.getUIContext(), '请输入格式正确的邮箱地址');
        return false;
      }
      return true;
    }
    if (!PHONE_PATTERN.test(target)) {
      showToast(this.getUIContext(), '请输入有效的手机号码');
      return false;
    }
    return true;
  }

  private async sendNewTargetCode(): Promise<void> {
    if (this.sendingNewCode || this.newCodeCooldown > 0 || this.verifyKey.length === 0) {
      return;
    }
    const target = this.newTargetInput.trim();
    if (target.length === 0) {
      showToast(this.getUIContext(), this.activeAction === 'email' ? '请输入新邮箱地址' : '请输入新手机号');
      return;
    }
    if (!this.validateTargetInput(target)) {
      return;
    }
    this.sendingNewCode = true;
    try {
      const ok = this.activeAction === 'email'
        ? await LkongApi.getInstance().sendNewEmailCode(target, this.verifyKey)
        : await LkongApi.getInstance().sendNewPhoneCode(target, this.verifyKey);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        this.startNewCodeCooldown();
        showToast(this.getUIContext(), '新目标验证码已发送');
      } else {
        showToast(this.getUIContext(), '发送验证码未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      this.handleActionError(error, '发送验证码失败');
    } finally {
      if (!this.disappeared) {
        this.sendingNewCode = false;
      }
    }
  }

  private async submitFinalChange(): Promise<void> {
    if (this.submittingChange || this.verifyKey.length === 0) {
      return;
    }
    if (this.activeAction === 'password') {
      if (this.newPassword.length < 6) {
        showToast(this.getUIContext(), '新密码长度不能少于 6 位');
        return;
      }
      if (this.newPassword !== this.confirmPassword) {
        showToast(this.getUIContext(), '两次输入的新密码不一致');
        return;
      }
      this.submittingChange = true;
      try {
        const ok = await LkongApi.getInstance().changePassword(this.newPassword, this.verifyKey);
        if (this.disappeared) {
          return;
        }
        if (ok) {
          this.newPassword = '';
          this.confirmPassword = '';
          this.cancelAction();
          showToast(this.getUIContext(), '密码修改成功');
        } else {
          showToast(this.getUIContext(), '密码修改未生效，请重试');
        }
      } catch (error) {
        if (this.disappeared) {
          return;
        }
        this.handleActionError(error, '密码修改失败');
      } finally {
        if (!this.disappeared) {
          this.submittingChange = false;
        }
      }
      return;
    }

    const target = this.newTargetInput.trim();
    const code = this.newTargetCode.trim();
    if (target.length === 0 || code.length === 0) {
      showToast(this.getUIContext(), '请填写新绑定信息与验证码');
      return;
    }
    if (!this.validateTargetInput(target)) {
      return;
    }
    this.submittingChange = true;
    try {
      const ok = this.activeAction === 'email'
        ? await LkongApi.getInstance().changeUserEmail(target, code, this.verifyKey)
        : await LkongApi.getInstance().changeUserPhone(target, code, this.verifyKey);
      if (this.disappeared) {
        return;
      }
      if (ok) {
        showToast(this.getUIContext(), this.activeAction === 'email' ? '邮箱换绑成功' : '手机号换绑成功');
        this.cancelAction();
        this.loadBindInfo();
      } else {
        showToast(this.getUIContext(), '换绑操作未生效，请重试');
      }
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      this.handleActionError(error, '换绑失败，请核对信息');
    } finally {
      if (!this.disappeared) {
        this.submittingChange = false;
      }
    }
  }

  private actionTitle(): string {
    if (this.activeAction === 'password') {
      return '修改登录密码';
    }
    if (this.activeAction === 'email') {
      return '换绑邮箱';
    }
    return '换绑手机号';
  }

  build() {
    NavDestination() {
      Column() {
        Row({ space: 8 }) {
          Button('返回')
            .fontSize(12)
            .height(32)
            .backgroundColor(getTheme(this.isDark).accentBg)
            .fontColor(getTheme(this.isDark).accent)
            .onClick(() => {
              if (this.activeAction.length > 0) {
                this.cancelAction();
              } else {
                AppNavigator.getInstance().pop();
              }
            })
          Text('账号与安全')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(getTheme(this.isDark).textPrimary)
            .layoutWeight(1)
          Button('刷新')
            .fontSize(12)
            .height(32)
            .backgroundColor(getTheme(this.isDark).accentBg)
            .fontColor(getTheme(this.isDark).accent)
            .onClick(() => {
              this.loadBindInfo();
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })

        if (this.loading) {
          Column() {
            LoadingProgress().width(40).height(40).color(getTheme(this.isDark).accent)
            Text('正在加载账号信息...').fontSize(13).fontColor(getTheme(this.isDark).textSecondary).margin({ top: 8 })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.needLogin) {
          Column() {
            StateView({
              title: '需要登录',
              message: '管理账号资料与安全设置需要先登录龙空账号。',
              actionText: '去登录',
              onAction: () => {
                AppNavigator.getInstance().push(Routes.LOGIN);
              }
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.errorMessage.length > 0 || this.info === null) {
          Column() {
            StateView({
              title: '加载失败',
              message: this.errorMessage.length > 0 ? this.errorMessage : '未能获取到账号安全信息。',
              actionText: '重试',
              onAction: () => {
                this.loadBindInfo();
              }
            })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll(this.mainScroller) {
            Column({ space: 12 }) {
              Column({ space: 8 }) {
                Text('基本资料')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(getTheme(this.isDark).textPrimary)
                Text(`用户名：${this.info.name.length > 0 ? this.info.name : `UID ${this.info.uid}`}`)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textSecondary)
                Text(`UID：${this.info.uid} · 龙币：${this.info.money}`)
                  .fontSize(13)
                  .fontColor(getTheme(this.isDark).textSecondary)

                Row({ space: 8 }) {
                  Text('性别：')
                    .fontSize(13)
                    .fontColor(getTheme(this.isDark).textSecondary)
                  ForEach(GENDER_OPTIONS, (opt: GenderOption) => {
                    Button(opt.label)
                      .fontSize(12)
                      .height(30)
                      .layoutWeight(1)
                      .backgroundColor(
                        this.info !== null && this.info.gender === opt.value
                          ? getTheme(this.isDark).accentSolid
                          : getTheme(this.isDark).surfaceMuted
                      )
                      .fontColor(
                        this.info !== null && this.info.gender === opt.value
                          ? Color.White
                          : getTheme(this.isDark).textPrimary
                      )
                      .enabled(!this.genderSubmitting)
                      .onClick(() => {
                        this.submitGender(opt.value);
                      })
                  }, (opt: GenderOption) =>
                    `${this.isDark ? 'd' : 'l'}_g_${opt.value}_${this.info !== null ? this.info.gender : 0}`
                  )
                }
                .width('100%')
                .margin({ top: 4 })
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 10 }) {
                Text('安全绑定与密码')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(getTheme(this.isDark).textPrimary)

                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    Text('绑定手机')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Text(this.info.phone.length > 0 ? this.info.phone : '未绑定')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Button('换绑手机')
                    .fontSize(12)
                    .height(30)
                    .backgroundColor(getTheme(this.isDark).accentBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .onClick(() => {
                      this.startAction('phone');
                    })
                }
                .width('100%')

                Divider().color(getTheme(this.isDark).divider).strokeWidth(1)

                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    Text('绑定邮箱')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Text(this.info.email.length > 0 ? this.info.email : '未绑定')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Button('换绑邮箱')
                    .fontSize(12)
                    .height(30)
                    .backgroundColor(getTheme(this.isDark).accentBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .onClick(() => {
                      this.startAction('email');
                    })
                }
                .width('100%')

                Divider().color(getTheme(this.isDark).divider).strokeWidth(1)

                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    Text('登录密码')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Text('需先验证当前绑定的手机或邮箱后修改')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Button('修改密码')
                    .fontSize(12)
                    .height(30)
                    .backgroundColor(getTheme(this.isDark).accentBg)
                    .fontColor(getTheme(this.isDark).accent)
                    .onClick(() => {
                      this.startAction('password');
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(14)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              if (this.activeAction.length > 0) {
                Column({ space: 10 }) {
                  Row() {
                    Text(this.actionTitle())
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getTheme(this.isDark).textPrimary)
                    Blank()
                    Text('取消')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).textSecondary)
                      .onClick(() => {
                        this.cancelAction();
                      })
                  }
                  .width('100%')

                  if (this.verifyKey.length === 0) {
                    Text('第 1 步：验证当前账号身份')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).accent)

                    Row({ space: 8 }) {
                      if (this.info.phone.length > 0) {
                        Button(`通过手机 (${this.info.phone})`)
                          .fontSize(11)
                          .height(30)
                          .layoutWeight(1)
                          .backgroundColor(
                            this.verifyChannel === 'phone' ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                          )
                          .fontColor(this.verifyChannel === 'phone' ? Color.White : getTheme(this.isDark).textPrimary)
                          .onClick(() => {
                            if (this.verifyChannel !== 'phone') {
                              this.verifyChannel = 'phone';
                              this.identityCode = '';
                              this.identityCooldown = 0;
                              if (this.identityTimerId >= 0) {
                                clearInterval(this.identityTimerId);
                                this.identityTimerId = -1;
                              }
                            }
                          })
                      }
                      if (this.info.email.length > 0) {
                        Button(`通过邮箱`)
                          .fontSize(11)
                          .height(30)
                          .layoutWeight(1)
                          .backgroundColor(
                            this.verifyChannel === 'email' ? getTheme(this.isDark).accentSolid : getTheme(this.isDark).surfaceMuted
                          )
                          .fontColor(this.verifyChannel === 'email' ? Color.White : getTheme(this.isDark).textPrimary)
                          .onClick(() => {
                            if (this.verifyChannel !== 'email') {
                              this.verifyChannel = 'email';
                              this.identityCode = '';
                              this.identityCooldown = 0;
                              if (this.identityTimerId >= 0) {
                                clearInterval(this.identityTimerId);
                                this.identityTimerId = -1;
                              }
                            }
                          })
                      }
                    }
                    .width('100%')

                    Row({ space: 8 }) {
                      TextInput({
                        placeholder: this.verifyChannel === 'email' ? '输入邮箱验证码' : '输入短信验证码',
                        text: this.identityCode
                      })
                        .type(this.verifyChannel === 'phone' ? InputType.Number : InputType.Normal)
                        .height(40)
                        .fontSize(14)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .layoutWeight(1)
                        .onChange((val: string) => {
                          this.identityCode = val;
                        })

                      Button(
                        this.sendingIdentityCode
                          ? '发送中'
                          : (this.identityCooldown > 0 ? `${this.identityCooldown}s` : '获取验证码')
                      )
                        .fontSize(12)
                        .height(40)
                        .backgroundColor(getTheme(this.isDark).accentBg)
                        .fontColor(getTheme(this.isDark).accent)
                        .enabled(!this.sendingIdentityCode && this.identityCooldown === 0)
                        .onClick(() => {
                          this.sendIdentityCode();
                        })
                    }
                    .width('100%')

                    Button(this.verifyingIdentity ? '验证中...' : '验证身份并进入下一步')
                      .fontSize(13)
                      .height(38)
                      .width('100%')
                      .backgroundColor(getTheme(this.isDark).accentSolid)
                      .fontColor(Color.White)
                      .enabled(!this.verifyingIdentity)
                      .onClick(() => {
                        this.verifyIdentity();
                      })
                  } else {
                    Text('第 2 步：已通过身份验证，提交新设置')
                      .fontSize(12)
                      .fontColor(getTheme(this.isDark).successText)

                    if (this.activeAction === 'password') {
                      TextInput({
                        placeholder: '输入新密码（至少 6 位）',
                        text: this.newPassword
                      })
                        .type(InputType.Password)
                        .height(40)
                        .fontSize(14)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .onChange((val: string) => {
                          this.newPassword = val;
                        })

                      TextInput({
                        placeholder: '再次确认新密码',
                        text: this.confirmPassword
                      })
                        .type(InputType.Password)
                        .height(40)
                        .fontSize(14)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .onChange((val: string) => {
                          this.confirmPassword = val;
                        })
                    } else {
                      TextInput({
                        placeholder: this.activeAction === 'email' ? '输入新邮箱地址' : '输入新手机号',
                        text: this.newTargetInput
                      })
                        .type(this.activeAction === 'email' ? InputType.Email : InputType.PhoneNumber)
                        .height(40)
                        .fontSize(14)
                        .fontColor(getTheme(this.isDark).textPrimary)
                        .placeholderColor(getTheme(this.isDark).textMuted)
                        .backgroundColor(getTheme(this.isDark).inputBg)
                        .onChange((val: string) => {
                          this.newTargetInput = val;
                        })

                      Row({ space: 8 }) {
                        TextInput({
                          placeholder: this.activeAction === 'email' ? '输入新邮箱验证码' : '输入新手机验证码',
                          text: this.newTargetCode
                        })
                          .type(this.activeAction === 'phone' ? InputType.Number : InputType.Normal)
                          .height(40)
                          .fontSize(14)
                          .fontColor(getTheme(this.isDark).textPrimary)
                          .placeholderColor(getTheme(this.isDark).textMuted)
                          .backgroundColor(getTheme(this.isDark).inputBg)
                          .layoutWeight(1)
                          .onChange((val: string) => {
                            this.newTargetCode = val;
                          })

                        Button(
                          this.sendingNewCode
                            ? '发送中'
                            : (this.newCodeCooldown > 0 ? `${this.newCodeCooldown}s` : '发验证码')
                        )
                          .fontSize(12)
                          .height(40)
                          .backgroundColor(getTheme(this.isDark).accentBg)
                          .fontColor(getTheme(this.isDark).accent)
                          .enabled(!this.sendingNewCode && this.newCodeCooldown === 0)
                          .onClick(() => {
                            this.sendNewTargetCode();
                          })
                      }
                      .width('100%')
                    }

                    Button(this.submittingChange ? '提交中...' : '确认提交')
                      .fontSize(13)
                      .height(38)
                      .width('100%')
                      .backgroundColor(getTheme(this.isDark).accentSolid)
                      .fontColor(Color.White)
                      .enabled(!this.submittingChange)
                      .onClick(() => {
                        this.submitFinalChange();
                      })
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(getTheme(this.isDark).cardBg)
                .borderRadius(12)
                .alignItems(HorizontalAlign.Start)
              }
            }
            .padding({ left: 16, right: 16, bottom: 20 })
          }
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(getTheme(this.isDark).pageBg)
    }
    .hideTitleBar(true)
    .onShown(() => {
      if (!this.bootstrapped) {
        return;
      }
      if (this.needLogin && CookieStore.getInstance().hasCookie()) {
        this.loadBindInfo();
      }
    })
    .onBackPressed(() => {
      if (this.activeAction.length > 0) {
        this.cancelAction();
        return true;
      }
      return false;
    })
  }
}
