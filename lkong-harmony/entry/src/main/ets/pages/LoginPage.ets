import { ApiError, ErrorKind } from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { AppNavigator } from '../utils/AppRouter';
import { getTheme, KEY_IS_DARK } from '../utils/Theme';
import { getHostContext, showToast } from '../utils/UiUtils';

/**
 * 登录页：支持账号密码登录、twoWay 二次验证码登录与高级 Cookie 导入登录。
 * 密码只用于本次 Login mutation 请求体，不写入本地存储；登录成功后仅安全保存会话 Cookie。
 */
@Component
export struct LoginPage {
  @State email: string = '';
  @State password: string = '';
  @State twoWayToken: string = '';
  @State twoWayServerTime: string = '';
  @State twoWayCode: string = '';
  @State showCookieImport: boolean = false;
  @State cookieInput: string = '';
  @State loading: boolean = false;
  @StorageProp(KEY_IS_DARK) isDark: boolean = false;

  private disappeared: boolean = false;

  aboutToAppear(): void {
    DisplayPrefs.getInstance().ensureInit(getHostContext(this.getUIContext())).catch(() => {
    });
  }

  aboutToDisappear(): void {
    this.disappeared = true;
    this.password = '';
    this.cookieInput = '';
    this.resetTwoWay();
  }

  private async doLogin(): Promise<void> {
    if (this.loading) {
      return;
    }
    if (this.email.trim().length === 0 || this.password.length === 0) {
      showToast(this.getUIContext(), '请输入邮箱/手机号和密码。');
      return;
    }

    this.loading = true;
    try {
      await CookieStore.getInstance().ensureInit(getHostContext(this.getUIContext()));
      const result = await LkongApi.getInstance().login(this.email.trim(), this.password);
      if (this.disappeared) {
        return;
      }
      this.password = '';
      if (result.twoWay.length > 0) {
        this.twoWayToken = result.twoWay;
        this.twoWayServerTime = result.serverTime;
        this.twoWayCode = '';
        showToast(this.getUIContext(), '请输入二次验证码完成登录');
        return;
      }
      showToast(this.getUIContext(), `登录成功：${result.name}`);
      AppNavigator.getInstance().pop();
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      // 仅在密码/账号鉴权错误时清空密码，网络或限流超时等保留输入便于直接重试
      if (error instanceof ApiError && error.kind === ErrorKind.AUTH) {
        this.password = '';
      }
      const message = error instanceof ApiError ? error.message : '登录失败，请稍后重试。';
      showToast(this.getUIContext(), message);
    } finally {
      if (!this.disappeared) {
        this.loading = false;
      }
    }
  }

  private async doTwoWayLogin(): Promise<void> {
    if (this.loading) {
      return;
    }
    const code = this.twoWayCode.trim();
    if (code.length === 0) {
      showToast(this.getUIContext(), '请输入动态验证码。');
      return;
    }
    this.loading = true;
    try {
      await CookieStore.getInstance().ensureInit(getHostContext(this.getUIContext()));
      const result = await LkongApi.getInstance().twoWayLogin(
        this.twoWayToken,
        code,
        this.twoWayServerTime
      );
      if (this.disappeared) {
        return;
      }
      showToast(this.getUIContext(), `登录成功：${result.name}`);
      AppNavigator.getInstance().pop();
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      const message = error instanceof ApiError ? error.message : '二次验证失败，请核对验证码后重试。';
      showToast(this.getUIContext(), message);
    } finally {
      if (!this.disappeared) {
        this.loading = false;
      }
    }
  }

  private async doCookieImport(): Promise<void> {
    if (this.loading) {
      return;
    }
    const raw = this.cookieInput.trim();
    if (raw.length === 0) {
      showToast(this.getUIContext(), '请粘贴包含 EGG_SESS 的 Cookie 字符串');
      return;
    }
    this.loading = true;
    try {
      await CookieStore.getInstance().ensureInit(getHostContext(this.getUIContext()));
      const me = await LkongApi.getInstance().importCookieAndVerify(raw);
      if (this.disappeared) {
        return;
      }
      this.cookieInput = '';
      showToast(this.getUIContext(), `Cookie 验证成功：${me.name.length > 0 ? me.name : `UID ${me.uid}`}`);
      AppNavigator.getInstance().pop();
    } catch (error) {
      if (this.disappeared) {
        return;
      }
      const message = error instanceof ApiError ? error.message : 'Cookie 导入验证失败，请检查内容。';
      showToast(this.getUIContext(), message);
    } finally {
      if (!this.disappeared) {
        this.loading = false;
      }
    }
  }

  private resetTwoWay(): void {
    this.twoWayToken = '';
    this.twoWayServerTime = '';
    this.twoWayCode = '';
  }

  private handleBackAction(): void {
    if (this.loading) {
      return;
    }
    if (this.twoWayToken.length > 0) {
      this.resetTwoWay();
      return;
    }
    AppNavigator.getInstance().pop();
  }

  build() {
    NavDestination() {
      Column() {
        Row() {
          Button('返回')
            .fontSize(12)
            .height(32)
            .backgroundColor(getTheme(this.isDark).accentBg)
            .fontColor(getTheme(this.isDark).accent)
            .margin({ right: 8 })
            .enabled(!this.loading)
            .onClick(() => {
              this.handleBackAction();
            })
          Text('登录龙空')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(getTheme(this.isDark).textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })

        Scroll() {
          Column({ space: 12 }) {
            if (this.twoWayToken.length > 0) {
              Column({ space: 12 }) {
                Text('二次验证（2FA）')
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)

                Text('该账号已开启二次验证，请输入验证器中的 6 位动态验证码。')
                  .fontSize(12)
                  .fontColor(getTheme(this.isDark).textSecondary)
                  .lineHeight(18)

                TextInput({
                  placeholder: '6 位数字动态验证码',
                  text: this.twoWayCode
                })
                  .type(InputType.Number)
                  .maxLength(8)
                  .height(42)
                  .fontSize(15)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .placeholderColor(getTheme(this.isDark).textMuted)
                  .backgroundColor(getTheme(this.isDark).inputBg)
                  .onChange((value: string) => {
                    this.twoWayCode = value;
                  })
                  .onSubmit(() => {
                    this.doTwoWayLogin();
                  })

                Button(this.loading ? '验证中...' : '验证并登录')
                  .height(40)
                  .width('100%')
                  .backgroundColor(
                    this.loading ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                  )
                  .fontColor(this.loading ? getTheme(this.isDark).disabledBtnText : Color.White)
                  .enabled(!this.loading)
                  .onClick(() => {
                    this.doTwoWayLogin();
                  })

                Button('返回账号密码登录')
                  .height(36)
                  .width('100%')
                  .backgroundColor(getTheme(this.isDark).surfaceMuted)
                  .fontColor(getTheme(this.isDark).textSecondary)
                  .enabled(!this.loading)
                  .onClick(() => {
                    this.resetTwoWay();
                  })
              }
              .width('100%')
              .padding(16)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)
            } else {
              Column({ space: 12 }) {
                Text('账号密码登录')
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(getTheme(this.isDark).textPrimary)

                TextInput({
                  placeholder: '邮箱或手机号',
                  text: this.email
                })
                  .type(InputType.Normal)
                  .height(42)
                  .fontSize(14)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .placeholderColor(getTheme(this.isDark).textMuted)
                  .backgroundColor(getTheme(this.isDark).inputBg)
                  .onChange((value: string) => {
                    this.email = value;
                    if (this.twoWayToken.length > 0) {
                      this.resetTwoWay();
                    }
                  })

                TextInput({
                  placeholder: '密码',
                  text: this.password
                })
                  .type(InputType.Password)
                  .height(42)
                  .fontSize(14)
                  .fontColor(getTheme(this.isDark).textPrimary)
                  .placeholderColor(getTheme(this.isDark).textMuted)
                  .backgroundColor(getTheme(this.isDark).inputBg)
                  .onChange((value: string) => {
                    this.password = value;
                  })
                  .onSubmit(() => {
                    this.doLogin();
                  })

                Button(this.loading ? '登录中...' : '登录')
                  .height(40)
                  .width('100%')
                  .backgroundColor(
                    this.loading ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentSolid
                  )
                  .fontColor(this.loading ? getTheme(this.isDark).disabledBtnText : Color.White)
                  .enabled(!this.loading)
                  .onClick(() => {
                    this.doLogin();
                  })

                Text('密码只用于本次登录请求，客户端不保存。登录态以会话 Cookie 形式经硬件密钥安全保存在本机，不参与云备份。')
                  .fontSize(11)
                  .fontColor(getTheme(this.isDark).textMuted)
                  .lineHeight(17)
              }
              .width('100%')
              .padding(16)
              .backgroundColor(getTheme(this.isDark).cardBg)
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 10 }) {
                Row() {
                  Text('高级：使用已有 Cookie 导入登录')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(getTheme(this.isDark).textSecondary)
                    .layoutWeight(1)
                  Text(this.showCookieImport ? '收起' : '展开')
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).accent)
                }
                .width('100%')
                .onClick(() => {
                  this.showCookieImport = !this.showCookieImport;
                  if (this.showCookieImport && this.twoWayToken.length > 0) {
                    this.resetTwoWay();
                  }
                })

                if (this.showCookieImport) {
                  Text('如果你已在浏览器登录龙空，可粘贴 EGG_SESS=... 会话 Cookie 并实时校验登录。请勿泄露给他人。')
                    .fontSize(11)
                    .lineHeight(17)
                    .fontColor(getTheme(this.isDark).textMuted)

                  TextArea({
                    placeholder: '粘贴 EGG_SESS=...',
                    text: this.cookieInput
                  })
                    .width('100%')
                    .height(84)
                    .fontSize(12)
                    .fontColor(getTheme(this.isDark).textPrimary)
                    .placeholderColor(getTheme(this.isDark).textMuted)
                    .backgroundColor(getTheme(this.isDark).inputBg)
                    .onChange((val: string) => {
                      this.cookieInput = val;
                    })

                  Button(this.loading ? '验证中...' : '验证并导入 Cookie')
                    .height(38)
                    .width('100%')
                    .backgroundColor(
                      this.loading ? getTheme(this.isDark).disabledBtnBg : getTheme(this.isDark).accentBg
                    )
                    .fontColor(this.loading ? getTheme(this.isDark).disabledBtnText : getTheme(this.isDark).accent)
                    .enabled(!this.loading)
                    .onClick(() => {
                      this.doCookieImport();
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
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 24 })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(getTheme(this.isDark).pageBg)
    }
    .hideTitleBar(true)
    .onBackPressed(() => {
      if (this.loading) {
        return true;
      }
      if (this.twoWayToken.length > 0) {
        this.resetTwoWay();
        return true;
      }
      return false;
    })
  }
}
