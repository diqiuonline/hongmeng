import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { ApiError, ErrorKind } from '../model/Models';
import { HttpClient } from '../network/HttpClient';
import { detectImageFormat } from './ImageFormatUtils';

export function detectImageExtension(buffer: ArrayBuffer, url: string): string {
  return detectImageFormat(buffer, url).rawExt;
}

/**
 * 配合系统 SaveButton 安全控件免存储写权限原子保存图片至系统相册，并确保释放 PhotoAccessHelper 句柄。
 */
export async function saveImageUrlToGallery(context: common.Context, imageUrl: string): Promise<void> {
  const buffer = await HttpClient.getInstance().downloadImage(imageUrl);
  const spec = detectImageFormat(buffer, imageUrl);
  const helper = photoAccessHelper.getPhotoAccessHelper(context);
  try {
    const request = photoAccessHelper.MediaAssetChangeRequest.createAssetRequest(
      context,
      photoAccessHelper.PhotoType.IMAGE,
      spec.rawExt
    );
    request.addResource(photoAccessHelper.ResourceType.IMAGE_RESOURCE, buffer);
    await helper.applyChanges(request);
  } catch (error) {
    if (error instanceof ApiError) {
      throw error;
    }
    const errRec = error as Record<string, Object>;
    const code = typeof errRec['code'] === 'number' ? (errRec['code'] as number) : 0;
    if (code === 201) {
      throw new ApiError(ErrorKind.UNKNOWN, '保存授权已超时，请再次点击保存重试。');
    }
    throw new ApiError(ErrorKind.UNKNOWN, code > 0 ? `保存图片失败（错误码 ${code}）` : '保存图片失败，请稍后重试。');
  } finally {
    try {
      await helper.release();
    } catch (releaseErr) {
      // 忽略媒体库句柄释放异常。
    }
  }
}
