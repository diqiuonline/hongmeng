import { HighlightSegment } from '../model/Models';

const USER_AVATAR_BASE = 'https://image.lkong.com/avatar/';
const FORUM_AVATAR_BASE = 'https://image.lkong.com/forumavatar/';

/**
 * 构建龙空用户头像与版块头像 URL，并处理 HTML 实体与搜索结果 <em> 高亮标签。
 */

export function buildUserAvatarUrl(uid: number, avatar: string): string {
  const trimmed = avatar.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('http://')) {
    if (trimmed.toLowerCase().startsWith('http://image.lkong.com/') ||
      trimmed.toLowerCase().startsWith('http://images.lkong.com/')) {
      return 'https://' + trimmed.substring(7);
    }
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return `https:${trimmed}`;
  }
  if (uid <= 0) {
    return '';
  }
  return `${USER_AVATAR_BASE}${uid}/${trimmed}`;
}

export function buildForumAvatarUrl(fid: number, avatar: string): string {
  const trimmed = avatar.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('http://')) {
    if (trimmed.toLowerCase().startsWith('http://image.lkong.com/') ||
      trimmed.toLowerCase().startsWith('http://images.lkong.com/')) {
      return 'https://' + trimmed.substring(7);
    }
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return `https:${trimmed}`;
  }
  if (fid <= 0) {
    return '';
  }
  return `${FORUM_AVATAR_BASE}${fid}/${trimmed}`;
}

export function buildBookCoverUrl(rawCover: string): string {
  const trimmed = rawCover.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('http://')) {
    if (trimmed.toLowerCase().startsWith('http://image.lkong.com/') ||
      trimmed.toLowerCase().startsWith('http://images.lkong.com/')) {
      return 'https://' + trimmed.substring(7);
    }
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return `https:${trimmed}`;
  }
  return '';
}

/**
 * 使用码点遍历提取首字符，避免把 UTF-16 代理对（Emoji / 生僻汉字）截成乱码。
 */
export function safeAvatarInitial(name: string): string {
  const trimmed = name.trim();
  if (trimmed.length === 0) {
    return '龙';
  }
  const chars = Array.from(trimmed);
  return chars.length > 0 ? chars[0] : '龙';
}

export function decodeHtmlEntities(text: string): string {
  if (text.length === 0 || !text.includes('&')) {
    return text;
  }
  let result = text;
  result = result.replace(/&nbsp;/gi, ' ');
  result = result.replace(/&lt;/gi, '<');
  result = result.replace(/&gt;/gi, '>');
  result = result.replace(/&quot;/gi, '"');
  result = result.replace(/&apos;/gi, "'");
  result = result.replace(/&#0*39;/g, "'");
  result = result.replace(/&#x([0-9a-fA-F]{1,6});/g, (_match: string, hex: string) => {
    const code = parseInt(hex, 16);
    if (isNaN(code) || code <= 0 || code > 0x10FFFF) {
      return _match;
    }
    try {
      return String.fromCodePoint(code);
    } catch (e) {
      return _match;
    }
  });
  result = result.replace(/&#(\d{1,7});/g, (_match: string, dec: string) => {
    const code = parseInt(dec, 10);
    if (isNaN(code) || code <= 0 || code > 0x10FFFF) {
      return _match;
    }
    try {
      return String.fromCodePoint(code);
    } catch (e) {
      return _match;
    }
  });
  result = result.replace(/&amp;/gi, '&');
  return result;
}

/**
 * 仅剥离常见 HTML 标签，保留用户正文/标题里合法的 `<书名>` 等中文尖括号写法。
 */
export function stripKnownHtmlTags(text: string): string {
  if (text.length === 0 || !text.includes('<')) {
    return text;
  }
  return text.replace(
    /<\/?(?:a|b|strong|i|em|u|s|del|strike|span|div|p|br|hr|img|blockquote|pre|code|ul|ol|li|h[1-6]|font|table|tr|td|th|tbody|thead|mark|sup|sub|small|center|script|style)(?:\s[^>]*)?\/?>/gi,
    ''
  );
}

export function splitHighlightText(raw: string): HighlightSegment[] {
  const segments: HighlightSegment[] = [];
  if (raw.length === 0) {
    return segments;
  }

  const regex = /<em>([\s\S]*?)<\/em>/gi;
  let lastIndex = 0;
  let match: RegExpExecArray | null = regex.exec(raw);

  while (match !== null) {
    if (match.index > lastIndex) {
      const normalText = decodeHtmlEntities(stripKnownHtmlTags(raw.slice(lastIndex, match.index)));
      if (normalText.length > 0) {
        segments.push({ text: normalText, highlight: false });
      }
    }
    const emText = decodeHtmlEntities(stripKnownHtmlTags(match[1]));
    if (emText.length > 0) {
      segments.push({ text: emText, highlight: true });
    }
    lastIndex = match.index + match[0].length;
    match = regex.exec(raw);
  }

  if (lastIndex < raw.length) {
    const tailText = decodeHtmlEntities(stripKnownHtmlTags(raw.slice(lastIndex)));
    if (tailText.length > 0) {
      segments.push({ text: tailText, highlight: false });
    }
  }

  if (segments.length === 0) {
    const plain = stripHighlightTags(raw);
    if (plain.length > 0) {
      segments.push({ text: plain, highlight: false });
    }
  }
  return segments;
}

export function stripHighlightTags(raw: string): string {
  if (raw.length === 0) {
    return '';
  }
  return decodeHtmlEntities(stripKnownHtmlTags(raw.replace(/<\/?em>/gi, ''))).trim();
}
