export const KEY_THREAD_REFRESH_SEQ: string = 'lkong_thread_refresh_seq';
export const KEY_THREAD_REFRESH_TID: string = 'lkong_thread_refresh_tid';
export const KEY_THREAD_REFRESH_PID: string = 'lkong_thread_refresh_pid';
export const KEY_THREAD_REFRESH_LOU: string = 'lkong_thread_refresh_lou';
export const KEY_FORUM_REFRESH_FID: string = 'lkong_forum_refresh_fid';
export const KEY_NOTICE_COUNT_DIRTY: string = 'lkong_notice_count_dirty';
export const KEY_PM_LIST_DIRTY: string = 'lkong_pm_list_dirty';
export const KEY_USER_FOLLOW_SEQ: string = 'lkong_user_follow_seq';
export const KEY_AUTO_PUNCH_ENABLED: string = 'lkong_auto_punch_enabled';
export const KEY_AUTO_PUNCH_LAST_NOTE: string = 'lkong_auto_punch_last_note';
export const KEY_APP_FOREGROUND_SEQ: string = 'lkong_app_foreground_seq';
export const KEY_SESSION_EPOCH: string = 'lkong_session_epoch';
export const KEY_BLOCKLIST_SEQ: string = 'lkong_blocklist_seq';
export const KEY_PENDING_EXTERNAL_URL: string = 'lkong_pending_external_url';
export const KEY_ASSETS_DIRTY: string = 'lkong_assets_dirty';
export const KEY_FAVORITES_DIRTY: string = 'lkong_favorites_dirty';
export const KEY_BOOK_DATA_DIRTY: string = 'lkong_book_data_dirty';

export class AppConfig {
  static readonly APP_NAME: string = '龙空客户端';
  static readonly APP_VERSION: string = '1.7.0';
  static readonly API_URL: string = 'https://api.lkong.com/api';
  static readonly UPLOAD_URL: string = 'https://images.lkong.com/upload';
  static readonly IMAGE_BASE_URL: string = 'https://images.lkong.com/images/';
  static readonly EMOTION_BASE_URL: string = 'https://image.lkong.com/bq/em';
  static readonly DISCLAIMER: string =
    '本应用为龙的天空论坛非官方第三方开源客户端（GPL-3.0），与官方无隶属或授权关系，仅提供源码供技术学习与交流。';
  static readonly COOKIE_NOTICE: string =
    '登录态仅在本机安全存储（不参与云备份），不保存账号密码，请勿将 Cookie 分享给他人。';
}
