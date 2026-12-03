import { ApiError, ErrorKind } from '../model/Models';
import { CookieStore, extractEggSession } from '../store/CookieStore';
import { AppConfig } from '../utils/AppConfig';
import { HttpClient, HttpJsonResponse, HttpPostOptions } from './HttpClient';
import { asArray, asRecord, pickString } from './JsonUtils';

export interface GraphqlResult {
  data: Object;
  cookies: string;
}

export interface GraphqlRequestOptions {
  skipAuthCookie?: boolean;
  overrideCookie?: string;
  shouldContinue?: () => boolean;
}

/**
 * ArkTS 不允许未声明类型的对象字面量，因此显式定义请求体。
 */
interface GraphqlRequestBody {
  operationName: string;
  variables: Object;
  query: string;
}

/**
 * 龙空 GraphQL 客户端。
 * 请求体格式：{ operationName, variables, query }
 */
export class GraphqlClient {
  private static instance: GraphqlClient = new GraphqlClient();
  private onAuthExpiredCallback: () => void = () => {
  };

  static getInstance(): GraphqlClient {
    return GraphqlClient.instance;
  }

  setOnAuthExpired(callback: () => void): void {
    this.onAuthExpiredCallback = callback;
  }

  async request(
    operationName: string,
    variables: Object,
    query: string,
    requireAuth: boolean,
    options?: GraphqlRequestOptions
  ): Promise<GraphqlResult> {
    const overrideCookie = options !== undefined ? options.overrideCookie : undefined;
    const hasOverride = overrideCookie !== undefined && overrideCookie.length > 0;
    if (requireAuth && !hasOverride && !CookieStore.getInstance().hasCookie()) {
      throw new ApiError(ErrorKind.AUTH, '请先登录。');
    }

    const cookieBefore = hasOverride ? '' : CookieStore.getInstance().getCookie();
    const requestBody: GraphqlRequestBody = {
      operationName: operationName,
      variables: variables,
      query: query
    };
    const payload = JSON.stringify(requestBody);

    const postOptions: HttpPostOptions = {
      skipAuthCookie: options !== undefined ? options.skipAuthCookie : false,
      overrideCookie: overrideCookie,
      shouldContinue: options !== undefined ? options.shouldContinue : undefined
    };
    const response: HttpJsonResponse = await HttpClient.getInstance().postJson(
      AppConfig.API_URL,
      payload,
      postOptions
    );

    // 响应头若返回了刷新后的 EGG_SESS（非登录且非临时探测请求滑动续期），校验发送前会话快照防换号串号
    const skipCookie = options !== undefined && options.skipAuthCookie === true;
    if (!skipCookie && !hasOverride && response.cookies.length > 0 && cookieBefore.length > 0) {
      const refreshedEgg = extractEggSession(response.cookies);
      const currentCookie = CookieStore.getInstance().getCookie();
      if (refreshedEgg.length > 0 && currentCookie === cookieBefore && refreshedEgg !== currentCookie) {
        CookieStore.getInstance().setCookie(refreshedEgg).catch(() => {
        });
      }
    }

    let parsed: Record<string, Object> = {};
    try {
      const rawParsed = JSON.parse(response.body) as Object;
      parsed = asRecord(rawParsed);
      if (rawParsed === null || rawParsed === undefined || typeof rawParsed !== 'object' || Array.isArray(rawParsed)) {
        throw new Error('non-object json');
      }
    } catch (error) {
      if (response.statusCode === 401) {
        if (!skipCookie && !hasOverride) {
          this.onAuthExpiredCallback();
        }
        throw new ApiError(ErrorKind.AUTH, '登录态已失效，请重新登录。', response.statusCode);
      }
      if (response.statusCode !== 200) {
        throw new ApiError(
          ErrorKind.HTTP,
          `接口返回 HTTP ${response.statusCode}`,
          response.statusCode
        );
      }
      throw new ApiError(ErrorKind.PARSE, '接口返回数据无法解析。', response.statusCode);
    }

    const errors = asArray(parsed['errors']);
    if (errors.length > 0) {
      const first = asRecord(errors[0]);
      const message = pickString(first, ['message']);
      if (isAuthRequiredError(message, skipCookie)) {
        if (!skipCookie && !hasOverride) {
          this.onAuthExpiredCallback();
        }
        throw new ApiError(
          ErrorKind.AUTH,
          message.length > 0 ? message : '登录态无效，请重新登录。',
          response.statusCode
        );
      }
      throw new ApiError(
        ErrorKind.HTTP,
        message.length > 0 ? message : '接口返回错误。',
        response.statusCode
      );
    }

    const data = parsed['data'];
    if (data === undefined || data === null) {
      throw new ApiError(ErrorKind.PARSE, '接口返回数据为空。', response.statusCode);
    }

    const result: GraphqlResult = {
      data: data,
      cookies: response.cookies
    };
    return result;
  }
}

/**
 * 精准识别需要登录/会话失效的错误，避免将“无权限编辑他人帖子”“账号禁言中”等业务报错误踢到登录页。
 */
function isAuthRequiredError(message: string, isLoginRequest: boolean): boolean {
  const normalized = message.toLowerCase();
  if (
    message.includes('需要登录') ||
    message.includes('请先登录') ||
    message.includes('未登录') ||
    message.includes('重新登录') ||
    message.includes('登录态') ||
    normalized.includes('not login') ||
    normalized.includes('unauthenticated') ||
    normalized.includes('unauthorized')
  ) {
    return true;
  }
  if (isLoginRequest && (message.includes('账号') || message.includes('密码') || message.includes('登录'))) {
    return true;
  }
  return false;
}
