/**
 * 龙空接口中的时间可能是 Unix 秒、毫秒或 ISO/空格分隔字符串。
 * 这里做宽松兼容解析，并对服务器时钟略微超前做平滑兜底。
 */

const MIN_UNIX_SECONDS = 100000000; // 1973-03-03，避免把年份 "2026" 误当 1970 年时间戳
const BEIJING_OFFSET_MS = 8 * 60 * 60 * 1000;

export function parseTimestampMs(value: string): number {
  const trimmed = value.trim();
  if (trimmed.length === 0) {
    return 0;
  }
  const numeric = Number(trimmed);
  if (isFinite(numeric) && numeric >= MIN_UNIX_SECONDS) {
    return numeric > 1000000000000 ? numeric : numeric * 1000;
  }
  let date = new Date(trimmed);
  if (!isNaN(date.getTime())) {
    return date.getTime();
  }
  // 兼容 "YYYY-MM-DD HH:mm:ss" 格式
  if (trimmed.includes(' ') && !trimmed.includes('T')) {
    date = new Date(trimmed.replace(' ', 'T'));
    if (!isNaN(date.getTime())) {
      return date.getTime();
    }
  }
  return 0;
}

export function formatTime(value: string): string {
  const trimmed = value.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const ts = parseTimestampMs(trimmed);
  if (ts > 0) {
    return formatDate(new Date(ts));
  }
  return trimmed;
}

function formatDate(date: Date): string {
  const now = new Date();
  const diff = now.getTime() - date.getTime();

  // 允许服务器时钟比本机快最多 2 分钟，统一显示“刚刚”
  if (diff >= -120 * 1000 && diff < 60 * 1000) {
    return '刚刚';
  }
  if (diff >= 0 && diff < 60 * 60 * 1000) {
    return `${Math.floor(diff / 60000)} 分钟前`;
  }
  if (diff >= 0 && diff < 24 * 60 * 60 * 1000) {
    return `${Math.floor(diff / 3600000)} 小时前`;
  }

  const year = date.getFullYear();
  const month = `${date.getMonth() + 1}`.padStart(2, '0');
  const day = `${date.getDate()}`.padStart(2, '0');
  return `${year}-${month}-${day}`;
}

/**
 * 返回北京时间（UTC+8）日历日期键（YYYY-MM-DD），确保与龙空服务端每日签到零点对齐。
 */
export function getLocalDateKey(date?: Date): string {
  const target = date !== undefined ? date : new Date();
  const bj = new Date(target.getTime() + BEIJING_OFFSET_MS);
  const year = bj.getUTCFullYear();
  const month = `${bj.getUTCMonth() + 1}`.padStart(2, '0');
  const day = `${bj.getUTCDate()}`.padStart(2, '0');
  return `${year}-${month}-${day}`;
}

/**
 * 返回本地时分文本（HH:mm），用于自动签到记录展示。
 */
export function formatClockTime(date?: Date): string {
  const target = date !== undefined ? date : new Date();
  const hour = `${target.getHours()}`.padStart(2, '0');
  const minute = `${target.getMinutes()}`.padStart(2, '0');
  return `${hour}:${minute}`;
}

export function formatWordCount(words: number): string {
  if (words <= 0) {
    return '未知字数';
  }
  if (words >= 10000) {
    return `${(words / 10000).toFixed(1)} 万字`;
  }
  return `${words} 字`;
}
