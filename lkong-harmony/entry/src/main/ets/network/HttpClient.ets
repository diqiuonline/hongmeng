import { http } from '@kit.NetworkKit';
import { ApiError, ErrorKind } from '../model/Models';
import { CookieStore } from '../store/CookieStore';
import { AppConfig } from '../utils/AppConfig';

/**
 * 单例 HTTP 客户端，服务 GraphQL API、官方图床上传与官方图片下载。
 *
 * 安全约束：
 * 1. postJson 只允许 https://api.lkong.com/api；uploadImage 只允许 https://images.lkong.com/upload；
 *    downloadImage 只允许 https://images.lkong.com/ 与 https://image.lkong.com/ 且不携带 Cookie；
 * 2. GraphQL 与上传请求采用链式排队节流并保持至少 800ms 间隔，防止时钟回拨卡死；
 * 3. 禁用 NetworkKit 自动 Cookie 罐，统一以 CookieStore 为单一会话源，避免退出登录残留；
 * 4. 账号密码只用于登录请求体，不写入本地存储或日志。
 */

const MIN_INTERVAL_MS = 800;
const MAX_IMAGE_DOWNLOAD_BYTES = 20 * 1024 * 1024;
const USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 LkongHarmony/' + AppConfig.APP_VERSION;

export interface HttpJsonResponse {
  body: string;
  cookies: string;
  statusCode: number;
}

export interface HttpPostOptions {
  skipAuthCookie?: boolean;
  overrideCookie?: string;
  shouldContinue?: () => boolean;
}

export class HttpClient {
  private static instance: HttpClient = new HttpClient();
  private apiLastRequestAt: number = 0;
  private apiQueueTail: Promise<void> = Promise.resolve();
  private uploadLastRequestAt: number = 0;
  private uploadQueueTail: Promise<void> = Promise.resolve();

  static getInstance(): HttpClient {
    return HttpClient.instance;
  }

  /**
   * 判定给定图片 URL 是否允许通过官方白名单下载保存。
   */
  isAllowedImageDownloadUrl(url: string): boolean {
    return normalizeAllowedImageUrl(url).length > 0;
  }

  /**
   * GraphQL 请求统一走这里。密码只在 payload 中短暂存在，不落盘。
   * 注意：HTTP 非 200 时也返回 body，交由 GraphqlClient 解析 GraphQL errors。
   */
  async postJson(url: string, payload: string, options?: HttpPostOptions): Promise<HttpJsonResponse> {
    this.assertAllowedApiUrl(url);
    const shouldContinue = options !== undefined ? options.shouldContinue : undefined;
    if (shouldContinue !== undefined && !shouldContinue()) {
      throw new ApiError(ErrorKind.CANCELLED, '请求已取消。');
    }

    await this.waitForQueueSlot(false, shouldContinue);

    const skipCookie = options !== undefined && options.skipAuthCookie === true;
    const overrideCookie = options !== undefined ? options.overrideCookie : undefined;
    const header = this.buildCommonHeader(skipCookie, overrideCookie);
    header['Accept'] = '*/*';
    header['Content-Type'] = 'application/json';

    const request = http.createHttp();
    try {
      const response = await request.request(url, {
        method: http.RequestMethod.POST,
        header: header,
        extraData: payload,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 20000,
        usingCache: false
      });

      // 优先使用本次响应头 Set-Cookie（含滚动续期/登录新会话），再拼接 response.cookies 兜底
      const setCookie = extractSetCookie(response.header);
      const rawRespCookies = typeof response.cookies === 'string' ? response.cookies : '';
      let cookies = '';
      if (setCookie.length > 0 && rawRespCookies.length > 0) {
        cookies = `${setCookie}; ${rawRespCookies}`;
      } else if (setCookie.length > 0) {
        cookies = setCookie;
      } else {
        cookies = rawRespCookies;
      }

      const result: HttpJsonResponse = {
        body: typeof response.result === 'string' ? response.result : '',
        cookies: cookies,
        statusCode: response.responseCode as number
      };
      return result;
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      throw new ApiError(ErrorKind.NETWORK, buildNetworkErrorText('网络请求失败，请检查网络连接后重试。', error));
    } finally {
      request.destroy();
    }
  }

  async uploadImage(
    url: string,
    data: ArrayBuffer,
    fileName: string,
    contentType: string,
    shouldContinue?: () => boolean
  ): Promise<HttpJsonResponse> {
    this.assertAllowedUploadUrl(url);
    if (!CookieStore.getInstance().hasCookie()) {
      throw new ApiError(ErrorKind.AUTH, '请先登录后再上传图片。');
    }
    if (shouldContinue !== undefined && !shouldContinue()) {
      throw new ApiError(ErrorKind.CANCELLED, '上传已取消。');
    }
    await this.waitForQueueSlot(true, shouldContinue);

    const header = this.buildCommonHeader(false);
    header['Accept'] = '*/*';
    header['Content-Type'] = 'multipart/form-data';

    const formPart: http.MultiFormData = {
      name: 'file',
      contentType: contentType,
      remoteFileName: fileName,
      data: data
    };
    const multiFormDataList: http.MultiFormData[] = [formPart];

    const request = http.createHttp();
    try {
      const response = await request.request(url, {
        method: http.RequestMethod.POST,
        header: header,
        multiFormDataList: multiFormDataList,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 20000,
        readTimeout: 45000,
        usingCache: false
      });

      const result: HttpJsonResponse = {
        body: typeof response.result === 'string' ? response.result : '',
        cookies: '',
        statusCode: response.responseCode as number
      };
      return result;
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      throw new ApiError(ErrorKind.NETWORK, buildNetworkErrorText('图片上传失败，请检查网络连接后重试。', error));
    } finally {
      request.destroy();
    }
  }

  /**
   * 仅用于保存图片到相册时下载官方静态图片，严格限制域名白名单且绝不携带 Cookie。
   * 放开 maxLimit 至 20MB 以支持保存超过默认 5MB 上限的高清原图与 GIF 动图。
   */
  async downloadImage(url: string): Promise<ArrayBuffer> {
    const safeUrl = normalizeAllowedImageUrl(url);
    if (safeUrl.length === 0) {
      throw new ApiError(ErrorKind.UNKNOWN, '图片地址不在官方域名白名单内。');
    }

    const header: Record<string, string> = {
      'User-Agent': USER_AGENT,
      'Accept': 'image/*',
      'Referer': 'https://www.lkong.com/'
    };

    const request = http.createHttp();
    try {
      const response = await request.request(safeUrl, {
        method: http.RequestMethod.GET,
        header: header,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 15000,
        readTimeout: 30000,
        maxLimit: MAX_IMAGE_DOWNLOAD_BYTES,
        usingCache: true
      });
      const statusCode = response.responseCode as number;
      if (statusCode !== 200) {
        throw new ApiError(ErrorKind.HTTP, `图片下载失败（HTTP ${statusCode}）`, statusCode);
      }
      if (!(response.result instanceof ArrayBuffer)) {
        throw new ApiError(ErrorKind.PARSE, '图片数据格式无效。');
      }
      const buf = response.result as ArrayBuffer;
      if (buf.byteLength === 0) {
        throw new ApiError(ErrorKind.PARSE, '图片数据为空。');
      }
      return buf;
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      throw new ApiError(ErrorKind.NETWORK, buildNetworkErrorText('图片下载失败，请检查网络连接后重试。', error));
    } finally {
      request.destroy();
    }
  }

  private buildCommonHeader(skipCookie: boolean, overrideCookie?: string): Record<string, string> {
    const header: Record<string, string> = {
      'User-Agent': USER_AGENT,
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'Referer': 'https://www.lkong.com/'
    };
    if (!skipCookie) {
      const cookie = overrideCookie !== undefined && overrideCookie.length > 0
        ? overrideCookie
        : CookieStore.getInstance().getCookie();
      if (cookie.length > 0) {
        header['Cookie'] = cookie;
      }
    }
    return header;
  }

  private assertAllowedApiUrl(url: string): void {
    if (url !== AppConfig.API_URL) {
      throw new ApiError(ErrorKind.UNKNOWN, '接口请求域名不在白名单内。');
    }
  }

  private assertAllowedUploadUrl(url: string): void {
    if (url !== AppConfig.UPLOAD_URL) {
      throw new ApiError(ErrorKind.UNKNOWN, '上传地址不在白名单内。');
    }
  }

  /**
   * 链式排队节流：按域名拆分 GraphQL API 与图床上传队列，各自保持至少 800ms 间隔，
   * 既防止时钟回拨卡死，又避免多图上传阻塞论坛浏览查询。
   */
  private async waitForQueueSlot(isUpload: boolean, shouldContinue?: () => boolean): Promise<void> {
    const previous = isUpload ? this.uploadQueueTail : this.apiQueueTail;
    let release: () => void = () => {
    };
    const next = new Promise<void>((resolve) => {
      release = resolve;
    });
    if (isUpload) {
      this.uploadQueueTail = next;
    } else {
      this.apiQueueTail = next;
    }
    await previous;
    try {
      if (shouldContinue !== undefined && !shouldContinue()) {
        throw new ApiError(ErrorKind.CANCELLED, '请求已取消。');
      }
      const lastAt = isUpload ? this.uploadLastRequestAt : this.apiLastRequestAt;
      const now = Date.now();
      const elapsed = now - lastAt;
      let wait = 0;
      if (lastAt > 0 && elapsed >= 0 && elapsed < MIN_INTERVAL_MS) {
        wait = MIN_INTERVAL_MS - elapsed;
      }
      if (wait > 0) {
        await new Promise<void>((resolve) => {
          setTimeout(() => {
            resolve();
          }, wait);
        });
      }
      if (shouldContinue !== undefined && !shouldContinue()) {
        throw new ApiError(ErrorKind.CANCELLED, '请求已取消。');
      }
      const doneAt = Date.now();
      if (isUpload) {
        this.uploadLastRequestAt = doneAt;
      } else {
        this.apiLastRequestAt = doneAt;
      }
    } finally {
      release();
    }
  }
}

function normalizeAllowedImageUrl(rawUrl: string): string {
  const trimmed = rawUrl.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const lower = trimmed.toLowerCase();
  if (lower.startsWith('https://images.lkong.com/') || lower.startsWith('https://image.lkong.com/')) {
    return trimmed;
  }
  if (lower.startsWith('http://images.lkong.com/')) {
    return 'https://images.lkong.com/' + trimmed.substring('http://images.lkong.com/'.length);
  }
  if (lower.startsWith('http://image.lkong.com/')) {
    return 'https://image.lkong.com/' + trimmed.substring('http://image.lkong.com/'.length);
  }
  return '';
}

function buildNetworkErrorText(fallback: string, error: Object): string {
  try {
    const rec = error as Record<string, Object>;
    const code = typeof rec['code'] === 'number' ? (rec['code'] as number) : 0;
    if (code > 0) {
      return `${fallback}（错误码 ${code}）`;
    }
  } catch (e) {
    // 忽略异常提取失败。
  }
  return fallback;
}

/**
 * 从响应头中提取 Set-Cookie。Header key 大小写在不同实现中可能不同。
 */
function extractSetCookie(header: Object): string {
  try {
    const headers = header as Record<string, Object>;
    const keys = Object.keys(headers);
    for (const key of keys) {
      if (key.toLowerCase() === 'set-cookie') {
        return headerValueToString(headers[key]);
      }
    }
  } catch (error) {
    return '';
  }
  return '';
}

function headerValueToString(value: Object | undefined): string {
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value === 'string') {
    return value;
  }
  if (Array.isArray(value)) {
    const values = value as string[];
    return values.join('; ');
  }
  return '';
}
