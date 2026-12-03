/**
 * 统一图片格式魔数识别，供上传（含 HEIC/HEIF 转码判定）与相册保存共用。
 */

export interface ImageFormatSpec {
  ext: string;
  rawExt: string;
  fileName: string;
  contentType: string;
  isGif: boolean;
  isHeif: boolean;
}

export function detectImageFormat(buffer: ArrayBuffer, pathOrUrl: string): ImageFormatSpec {
  const bytes = new Uint8Array(buffer);

  // GIF87a / GIF89a
  if (
    bytes.length >= 4 &&
    bytes[0] === 0x47 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x38
  ) {
    return {
      ext: 'gif',
      rawExt: 'gif',
      fileName: 'upload.gif',
      contentType: 'image/gif',
      isGif: true,
      isHeif: false
    };
  }

  // PNG
  if (
    bytes.length >= 4 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4E &&
    bytes[3] === 0x47
  ) {
    return {
      ext: 'png',
      rawExt: 'png',
      fileName: 'upload.png',
      contentType: 'image/png',
      isGif: false,
      isHeif: false
    };
  }

  // WEBP (RIFF....WEBP)
  if (
    bytes.length >= 12 &&
    bytes[0] === 0x52 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x46 &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50
  ) {
    return {
      ext: 'webp',
      rawExt: 'webp',
      fileName: 'upload.webp',
      contentType: 'image/webp',
      isGif: false,
      isHeif: false
    };
  }

  // HEIC / HEIF / AVIF ISO BMFF: bytes[4..7] === 'ftyp'
  if (
    bytes.length >= 12 &&
    bytes[4] === 0x66 &&
    bytes[5] === 0x74 &&
    bytes[6] === 0x79 &&
    bytes[7] === 0x70
  ) {
    const brand = String.fromCharCode(bytes[8], bytes[9], bytes[10], bytes[11]).toLowerCase();
    if (
      brand === 'heic' ||
      brand === 'heix' ||
      brand === 'hevc' ||
      brand === 'hevx' ||
      brand === 'mif1' ||
      brand === 'msf1' ||
      brand === 'heif' ||
      brand === 'avif'
    ) {
      let rawExt = 'heif';
      if (brand === 'avif') {
        rawExt = 'avif';
      } else if (brand === 'heic' || brand === 'heix' || brand === 'hevc' || brand === 'hevx') {
        rawExt = 'heic';
      }
      return {
        ext: 'jpg',
        rawExt: rawExt,
        fileName: 'upload.jpg',
        contentType: 'image/jpeg',
        isGif: false,
        isHeif: true
      };
    }
  }

  // JPEG (FF D8 FF)
  if (bytes.length >= 3 && bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return {
      ext: 'jpg',
      rawExt: 'jpg',
      fileName: 'upload.jpg',
      contentType: 'image/jpeg',
      isGif: false,
      isHeif: false
    };
  }

  const lower = pathOrUrl.toLowerCase().split('?')[0];
  if (lower.endsWith('.gif')) {
    return { ext: 'gif', rawExt: 'gif', fileName: 'upload.gif', contentType: 'image/gif', isGif: true, isHeif: false };
  }
  if (lower.endsWith('.png')) {
    return { ext: 'png', rawExt: 'png', fileName: 'upload.png', contentType: 'image/png', isGif: false, isHeif: false };
  }
  if (lower.endsWith('.webp')) {
    return {
      ext: 'webp',
      rawExt: 'webp',
      fileName: 'upload.webp',
      contentType: 'image/webp',
      isGif: false,
      isHeif: false
    };
  }
  if (lower.endsWith('.avif')) {
    return { ext: 'jpg', rawExt: 'avif', fileName: 'upload.jpg', contentType: 'image/jpeg', isGif: false, isHeif: true };
  }
  if (lower.endsWith('.heic') || lower.endsWith('.heif')) {
    return {
      ext: 'jpg',
      rawExt: lower.endsWith('.heic') ? 'heic' : 'heif',
      fileName: 'upload.jpg',
      contentType: 'image/jpeg',
      isGif: false,
      isHeif: true
    };
  }
  return { ext: 'jpg', rawExt: 'jpg', fileName: 'upload.jpg', contentType: 'image/jpeg', isGif: false, isHeif: false };
}
