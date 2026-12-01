import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { HttpClient } from '../network/HttpClient';
import { detectImageFormat } from './ImageFormatUtils';

export function detectImageExtension(buffer: ArrayBuffer, url: string): string {
  return detectImageFormat(buffer, url).ext;
}

/**
 * 配合系统 SaveButton 安全控件免存储写权限异步保存图片至系统相册。
 */
export async function saveImageUrlToGallery(context: common.Context, imageUrl: string): Promise<void> {
  const buffer = await HttpClient.getInstance().downloadImage(imageUrl);
  const ext = detectImageExtension(buffer, imageUrl);
  const helper = photoAccessHelper.getPhotoAccessHelper(context);
  const assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, ext);
  let file: fileIo.File | null = null;
  let writeSucceeded = false;
  try {
    file = await fileIo.open(assetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
    await fileIo.write(file.fd, buffer);
    writeSucceeded = true;
  } finally {
    if (file !== null) {
      try {
        await fileIo.close(file);
      } catch (closeErr) {
        // 忽略关闭异常。
      }
    }
    if (!writeSucceeded) {
      try {
        await fileIo.unlink(assetUri);
      } catch (cleanupErr) {
        // 忽略清理占位文件异常。
      }
    }
  }
}
