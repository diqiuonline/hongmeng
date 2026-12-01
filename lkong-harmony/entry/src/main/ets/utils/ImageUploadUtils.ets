import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { ApiError, ErrorKind, UploadedImage } from '../model/Models';
import { LkongApi } from '../network/LkongApi';
import { detectImageFormat } from './ImageFormatUtils';

const MAX_IMAGE_FILE_BYTES: number = 15 * 1024 * 1024;
const COMPRESS_THRESHOLD_BYTES: number = 2 * 1024 * 1024;
const MAX_IMAGE_DIMENSION: number = 1920;
const READ_CHUNK_SIZE: number = 256 * 1024;

export async function pickImageUris(maxCount: number): Promise<string[]> {
  const safeCount = Math.max(1, Math.min(9, maxCount));
  const options = new photoAccessHelper.PhotoSelectOptions();
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = safeCount;
  const picker = new photoAccessHelper.PhotoViewPicker();
  const result = await picker.select(options);
  if (result === undefined || result === null || result.photoUris === undefined) {
    return [];
  }
  const uris: string[] = [];
  for (const uri of result.photoUris) {
    if (uri.length > 0) {
      uris.push(uri);
    }
  }
  return uris;
}

/**
 * 异步循环读取文件完整字节，避免单次 readSync 截断及阻塞 UI 线程。
 */
async function readAllBytesAsync(fd: number, expectedSize: number): Promise<ArrayBuffer> {
  const result = new Uint8Array(expectedSize);
  let offset = 0;
  while (offset < expectedSize) {
    const remaining = expectedSize - offset;
    const chunkLen = remaining < READ_CHUNK_SIZE ? remaining : READ_CHUNK_SIZE;
    const chunk = new ArrayBuffer(chunkLen);
    const readBytes = await fileIo.read(fd, chunk, { offset: offset, length: chunkLen });
    if (readBytes <= 0) {
      break;
    }
    result.set(new Uint8Array(chunk, 0, readBytes), offset);
    offset += readBytes;
  }
  if (offset === expectedSize) {
    return result.buffer;
  }
  return result.slice(0, offset).buffer;
}

export async function prepareAndUploadImage(
  uri: string,
  shouldContinue?: () => boolean
): Promise<UploadedImage> {
  if (uri.length === 0) {
    throw new ApiError(ErrorKind.UNKNOWN, '图片路径无效。');
  }

  let file: fileIo.File | null = null;
  let imageSource: image.ImageSource | null = null;
  let pixelMap: image.PixelMap | null = null;
  let packer: image.ImagePacker | null = null;

  try {
    file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
    const stat = await fileIo.stat(file.fd);
    if (stat.size <= 0) {
      throw new ApiError(ErrorKind.UNKNOWN, '图片文件为空。');
    }
    if (stat.size > MAX_IMAGE_FILE_BYTES) {
      throw new ApiError(ErrorKind.UNKNOWN, '图片大小不能超过 15MB。');
    }

    const effectiveBuffer = await readAllBytesAsync(file.fd, stat.size);
    if (effectiveBuffer.byteLength === 0) {
      throw new ApiError(ErrorKind.UNKNOWN, '读取图片内容失败。');
    }

    const spec = detectImageFormat(effectiveBuffer, uri);

    // GIF 保持原图直传，防止丢帧。
    if (spec.isGif) {
      return await LkongApi.getInstance().uploadImageBytes(
        effectiveBuffer,
        spec.fileName,
        spec.contentType,
        shouldContinue
      );
    }

    // 直接基于内存 ArrayBuffer 创建 ImageSource，彻底规避 FD 已到 EOF 的问题。
    imageSource = image.createImageSource(effectiveBuffer);
    const info = await imageSource.getImageInfo();
    const origW = info.size.width;
    const origH = info.size.height;
    const maxDim = Math.max(origW, origH);

    // 非 HEIC/HEIF 且尺寸与体积都在阈值内，直接原图上传（保留透明 PNG 等无损质量）。
    if (!spec.isHeif && maxDim <= MAX_IMAGE_DIMENSION && effectiveBuffer.byteLength <= COMPRESS_THRESHOLD_BYTES) {
      return await LkongApi.getInstance().uploadImageBytes(
        effectiveBuffer,
        spec.fileName,
        spec.contentType,
        shouldContinue
      );
    }

    let targetW = origW;
    let targetH = origH;
    if (maxDim > MAX_IMAGE_DIMENSION && origW > 0 && origH > 0) {
      const scale = MAX_IMAGE_DIMENSION / maxDim;
      targetW = Math.max(1, Math.round(origW * scale));
      targetH = Math.max(1, Math.round(origH * scale));
    }

    const decodeOpts: image.DecodingOptions = targetW > 0 && targetH > 0
      ? { desiredSize: { width: targetW, height: targetH } }
      : {};
    pixelMap = await imageSource.createPixelMap(decodeOpts);
    packer = image.createImagePacker();
    const packOpts: image.PackingOption = {
      format: 'image/jpeg',
      quality: 85
    };
    const packedBuffer = await packer.packToData(pixelMap, packOpts);

    // 若非 HEIC/HEIF 且尺寸未超限，且重编码后反而变大，则回退原图上传
    if (!spec.isHeif && maxDim <= MAX_IMAGE_DIMENSION && packedBuffer.byteLength >= effectiveBuffer.byteLength) {
      return await LkongApi.getInstance().uploadImageBytes(
        effectiveBuffer,
        spec.fileName,
        spec.contentType,
        shouldContinue
      );
    }

    return await LkongApi.getInstance().uploadImageBytes(
      packedBuffer,
      'upload.jpg',
      'image/jpeg',
      shouldContinue
    );
  } catch (error) {
    if (error instanceof ApiError) {
      throw error;
    }
    throw new ApiError(ErrorKind.UNKNOWN, '图片处理或上传失败，请重试。');
  } finally {
    if (packer !== null) {
      try {
        await packer.release();
      } catch (releaseErr) {
        // 忽略释放异常。
      }
    }
    if (pixelMap !== null) {
      try {
        await pixelMap.release();
      } catch (releaseErr) {
        // 忽略释放异常。
      }
    }
    if (imageSource !== null) {
      try {
        await imageSource.release();
      } catch (releaseErr) {
        // 忽略释放异常。
      }
    }
    if (file !== null) {
      try {
        await fileIo.close(file);
      } catch (closeErr) {
        // 忽略关闭异常。
      }
    }
  }
}
