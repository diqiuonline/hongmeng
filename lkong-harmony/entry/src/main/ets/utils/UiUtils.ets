import { bundleManager, common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { AppConfig } from './AppConfig';

let cachedVersionName: string = '';

/**
 * 统一封装基于 UIContext 的提示、剪贴板、宿主 Context 与应用版本读取。
 */
export function showToast(uiContext: UIContext, message: string): void {
  try {
    uiContext.getPromptAction().showToast({ message: message });
  } catch (error) {
    // 忽略页面退出等场景下的弹窗异常。
  }
}

export function getHostContext(uiContext: UIContext): common.Context {
  const ctx = uiContext.getHostContext();
  if (ctx === undefined || ctx === null) {
    throw new Error('Host context unavailable');
  }
  return ctx as common.Context;
}

export function getHostContextOrNull(uiContext: UIContext): common.Context | null {
  try {
    const ctx = uiContext.getHostContext();
    if (ctx === undefined || ctx === null) {
      return null;
    }
    return ctx as common.Context;
  } catch (error) {
    return null;
  }
}

export async function copyTextToClipboard(uiContext: UIContext, text: string, successToast: string): Promise<boolean> {
  if (text.length === 0) {
    return false;
  }
  try {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    await pasteboard.getSystemPasteboard().setData(data);
    if (successToast.length > 0) {
      showToast(uiContext, successToast);
    }
    return true;
  } catch (error) {
    showToast(uiContext, '复制失败，请稍后重试');
    return false;
  }
}

export function getAppVersionName(): string {
  if (cachedVersionName.length > 0) {
    return cachedVersionName;
  }
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    if (info.versionName.length > 0) {
      cachedVersionName = info.versionName;
      return cachedVersionName;
    }
  } catch (error) {
    // 回退至静态默认版本号。
  }
  return AppConfig.APP_VERSION;
}

/**
 * 个人资产 userCount.gems 原始值为 0.01 龙晶单位，按官网规则除以 100 保留 1 位小数，支持负数展示。
 */
export function formatGems(rawGems: number): string {
  const safe = isFinite(rawGems) ? rawGems : 0;
  return (safe / 100).toFixed(1);
}

/**
 * 书籍均分与书评星级格式化：明确区分 0~100 均分与 1~5 星级两个量纲。
 */
export function formatBookAvgScore(score: number): string {
  if (!isFinite(score) || score <= 0) {
    return '暂无评分';
  }
  return `${(score / 10).toFixed(1)} 分`;
}

export function formatReviewStarScore(score: number): string {
  if (!isFinite(score) || score <= 0) {
    return '';
  }
  const stars = Math.min(5, Math.max(1, Math.round(score)));
  return `${stars} 星`;
}

/**
 * 帖子楼层 post.longjing 为直接龙晶数值，规整浮点尾数并保留自然数字格式（如 1、3、0.5）。
 */
export function formatLongjingAmount(value: number): string {
  const abs = isFinite(value) ? Math.abs(value) : 0;
  if (Number.isInteger(abs)) {
    return String(abs);
  }
  return String(Math.round(abs * 100) / 100);
}
