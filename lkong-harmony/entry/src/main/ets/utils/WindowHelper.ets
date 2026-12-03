import { window } from '@kit.ArkUI';

/**
 * 主窗口外观协调工具：负责在全屏深色看图等场景临时切换状态栏图标为白色，并在关闭后恢复与当前主题一致。
 */
export class WindowHelper {
  private static instance: WindowHelper = new WindowHelper();
  private mainWindow: window.Window | null = null;
  private overlayDepth: number = 0;

  static getInstance(): WindowHelper {
    return WindowHelper.instance;
  }

  setMainWindow(win: window.Window | null): void {
    this.mainWindow = win;
    if (win === null) {
      this.overlayDepth = 0;
    }
  }

  applyThemeSystemBar(isDark: boolean): void {
    if (this.mainWindow === null || this.overlayDepth > 0) {
      return;
    }
    try {
      const props: window.SystemBarProperties = {
        statusBarContentColor: isDark ? '#E8EAED' : '#222222',
        navigationBarContentColor: isDark ? '#E8EAED' : '#222222'
      };
      this.mainWindow.setWindowSystemBarProperties(props).catch(() => {
      });
    } catch (error) {
      // 忽略异常窗口状态。
    }
  }

  enterDarkOverlay(): void {
    this.overlayDepth = this.overlayDepth + 1;
    if (this.mainWindow === null) {
      return;
    }
    try {
      const props: window.SystemBarProperties = {
        statusBarContentColor: '#FFFFFF',
        navigationBarContentColor: '#FFFFFF'
      };
      this.mainWindow.setWindowSystemBarProperties(props).catch(() => {
      });
    } catch (error) {
      // 忽略异常窗口状态。
    }
  }

  leaveDarkOverlay(appIsDark: boolean): void {
    this.overlayDepth = Math.max(0, this.overlayDepth - 1);
    if (this.overlayDepth === 0) {
      this.applyThemeSystemBar(appIsDark);
    }
  }
}
