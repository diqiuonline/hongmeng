# 更新日志（Changelog）

本文档记录 `lkong-harmony`（龙空 HarmonyOS 客户端）各版本的变更历史及后续功能排期，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

---

## 版本变更记录

### [1.7.1] - 2026-12-31

#### 修复（Fixed）
- **版块详情页头部统计被右侧按钮遮挡（`ForumPage.ets`）**：
  - 重构版块头信息区为「左侧 `42×42` 头像 + 右侧两行（上行 `官方` 徽标与 `置顶常用`/`已关注` 按钮，下行 `Flex` 自动换行展示 `关注 / 主题 / 今日` 统计）+ 下方通栏版块简介（最多 2 行省略）」，彻底消除窄屏及大数字下「今日」计数被按钮遮挡与版块简介过度截断的问题。
- **私信页面收发出现原始 JSON 字符（`MessageChatPage.ets` / `ContentUtils.ets` / `NotificationsPage.ets`）**：
  - 修复 `v1.7.0` 误将文本私信通过 `buildPostContentJson()` 编码为 Slate JSON 发送的问题，恢复向 `sendMessage` 接口发送纯文本内容。
  - 在 `ContentUtils.ets` 中新增严格 Slate 块数组识别与历史私信兼容解包（覆盖服务端 HTML 转义/包裹及二次封装形态）及私信文本 `[emN]` 表情展开，并新增 `renderPmSummary()` 供通知中心私信会话列表统一使用，使已发出的历史 JSON 私信在本机聊天页与会话列表均能还原为正常文本。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.7.1`（`versionCode: 1007001`），同步更新 `AppConfig.APP_VERSION` 为 `'1.7.1'`、`lkong-harmony/README.md`、`lkong-harmony/CHANGELOG.md` 与仓库根 `README.md`。

---

### [1.7.0] - 2026-12-03

#### 新增与优化（Added & Improved）
- **书库、书单与书评体验完善（`BookHubPage.ets` / `BookDetailPage.ets` / `BookListDetailPage.ets` / `BookReviewDetailPage.ets`）**：
  - `BookHubPage` 对齐官网 `BookCatalog` 枚举参数（`HOT` / `NEWEST` 排序与 `GTE_2000K`「200万字以上」档位），书评列表统一展示星级评分与 `#F5600E` `龙粮`徽章，并新增 `KEY_SESSION_EPOCH` 与 `KEY_BOOK_DATA_DIRTY` 跨页自动同步。
  - `BookDetailPage` 新增 5★→1★ 评分分布进度条与锁定/封禁状态提示，支持标签多行折行（`Flex`）、评分/发文联动刷新聚合分与分布统计。
  - `BookListDetailPage` 新增头部封面展示与「默认收录 / 按评分排序」（`ADDED_DESC` / `RATING_DESC`）切换；`BookReviewDetailPage` 新增精确回复页数/末页判定、`PostCard` 头像与黑名单折叠支持、引用点击直达原楼层及 `龙粮`徽章展示。
- **个人主页扩展「TA 的书单」Tab 与全站联动（`UserProfilePage.ets` / `UserRelationPage.ets` / `FavoritesPage.ets` / `FavoriteDetailPage.ets` / `SearchPage.ets`）**：
  - `UserProfilePage` 扩展第 5 个「书单」Tab，支持分页浏览用户创建或收藏的书单并直达书单详情；接入关注关系、收藏夹与个人资产变更的全局脏标记联动。
  - 统一 `UserRelationPage` 关注/粉丝双向本地状态同步与 `Scroller` 回顶；`FavoritesPage` 与 `FavoriteDetailPage` 新增 `KEY_FAVORITES_DIRTY` 跨页刷新、点击版块名直达版块与非末页删条自动补齐；`SearchPage` 隐藏对自身的关注按钮并补齐屏蔽过滤与空状态提示。
- **消息通知、私信与设置能力增强（`NotificationsPage.ets` / `MessageChatPage.ets` / `SettingsPage.ets`）**：
  - `NotificationsPage` 在 `@我` 卡片补充书籍元信息与引用摘要展示，优化 2 人回复拼接文案并确保版务通知原因完整可读；`MessageChatPage` 下拉刷新无损保留历史聊天记录，支持近底自动滚屏跟踪，并将发送正文编码为官网 Slate JSON 结构。
  - `SettingsPage` 支持递归清理应用沙箱与 `applicationContext` 双缓存目录并报告跳过计数，云端黑名单弹窗新增分页加载，5 项本地清理与重置操作统一接入二次确认弹窗。

#### 修复（Fixed）
- **状态响应式与跨账号隔离（`Index.ets` / `ForumPage.ets` / `ThreadPage.ets` / `UserProfilePage.ets` / `UserRelationPage.ets` / `store/*` / `network/*`）**：
  - 修复 `Index`「我的」Tab、`UserProfilePage` 统计格与 `UserRelationPage` 因 `@Builder` 值传递 `@State` 导致的局部界面不随异步数据刷新的 P0 问题。
  - 修复换号/退出或后台请求未完成引起的旧数据回写与竞态问题：补齐多 Tab 请求序号、游标防重复死循环检查、登录状态冷启动错峰拉取与全站页面 `KEY_SESSION_EPOCH` / `ErrorKind.AUTH` 统一鉴权跳转。
  - 修复 `BookDetailPage` 与 `BookReviewDetailPage` 点击「踩」取消已有点赞时点赞数未扣减 1 的问题；统一区分书籍均分（`formatBookAvgScore` `÷ 10`）与书评星级（`formatReviewStarScore` `1~5 星`）。
- **编辑器、看图、弹窗与输入安全修复（`ComposePage.ets` / `MessageChatPage.ets` / `ImageViewerOverlay.ets` / `AccountSecurityPage.ets` / `LoginPage.ets`）**：
  - 修复 `ComposePage` 移除或调序附件后正文图片占位符未重映射、`backspaceAtCaret` 在光标首位误删末尾字符及草稿防抖离开未即时落盘的问题，接入 `16ms` `syncCaretLater` 延时定位、`@提及` 头像展示与 `canIUse` 软键盘安全收起守卫。
  - 修复 `MessageChatPage` 同 URL 多图查看定位漂移、宽图在气泡内无约束溢出的问题，并在删除消息时递增 `loadGen` 避免轮询回填已删记录。
  - 修复 `ImageViewerOverlay` 单图异常时重加载计数器全局共享导致的误判，改为按图独立计数重试；为全站多处交互弹窗统一补充 `Scroll` 滚动容器以防小屏与横屏内容截断。
  - 修复 `AccountSecurityPage` 切换账号/验证方式未清理定时器与倒计时、修改密码非鉴权失败误清空输入及未校验邮箱/手机号格式的问题；`LoginPage` 改为仅在密码鉴权错误时清空密码，其余网络/限流失败保留输入方便重试，并在离开/切输入时清理 2FA 临时态。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.7.0`（`versionCode: 1007000`），同步更新 `AppConfig.APP_VERSION` 为 `'1.7.0'`、`lkong-harmony/README.md`、`lkong-harmony/CHANGELOG.md` 与仓库根 `README.md`。

---

### [1.6.2] - 2026-12-02

#### 修复（Fixed）
- **个人主页「龙币 / 龙晶」换算与隐私展示（`UserProfilePage.ets` / `GraphqlParser.ets` / `UiUtils.ets`）**：
  - 修复 `userCount.gems` 未按官网规则换算的问题：官方接口返回 `gems` 为 `0.01` 龙晶单位（如 `700` 对应 `7.0` 龙晶），统一通过 `formatGems()` 按 `÷ 100` 保留 1 位小数展示。
  - 修复查看他人主页时把服务端因隐私返回的 `money: null` 误解析为 `0` 的问题：在 `JsonUtils.ets` 新增 `hasNumericField()` 区分 `null` 与 `0`，本人主页（`hasMoney === true`，并保留 `myPhone.money` 静默兜底）显示「龙币 / 龙晶」，他人主页（`hasMoney === false`）与官网保持一致仅显示「龙晶」。

#### 新增（Added）
- **首页「我的」Tab 资产展示（`Index.ets` / `LkongApi.ets`）**：
  - 新增 `GET_USER_ASSETS_QUERY`（`GetUserAssets`）及 `LkongApi.getMyAssets()`，在不改动未登录白名单查询 `GetMe` 的前提下，在「我的」Tab 顶部个人卡片展示当前登录用户的「龙币」与「龙晶」徽章，并在启动、切换账号、返回首页、下拉刷新、切换至「我的」Tab 及每日签到成功后同步更新，登出时即时清空。
- **帖子与书评楼层龙晶奖励展示（`PostCard.ets` / `ThreadPage.ets` / `BookReviewDetailPage.ets`）**：
  - 在 `POST_LIST_FRAGMENT` 补齐 `longjing` 字段并在楼层正文下方、评分块上方新增「本帖获得 龙晶 ×N / 本帖扣除 龙晶 ×N」提示条（官方 `post.longjing` 为直接龙晶单位），同时更新 `LazyForEach` / `ForEach` 渲染缓存键。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.6.2`（`versionCode: 1006002`），同步更新 `AppConfig.APP_VERSION` 为 `'1.6.2'`、`lkong-harmony/README.md`、`lkong-harmony/CHANGELOG.md` 与仓库根 `README.md`。

---

### [1.6.1] - 2026-12-01

#### 修复（Fixed）
- **楼层投票卡片权限与结果显示逻辑（`PollCard.ets`）**：
  - 对齐龙空官网前端逻辑：`poll.permission` 在官方接口中代表“未投票前是否可提前查看票数/进度条”，而非“是否有投票资格”；移除 `canVoteNow()` 中对 `this.poll.permission` 的错误限制，修复已登录账号在手机端提示「当前账号暂无此投票权限或需要先登录」而无法投票的问题。
  - 修复未投票且 `permission` 为 `false` 时提前泄露票数和进度条的问题，改为仅在已投票、已截止或 `permission === true` 时展示票数统计，并补充 `pending`（审核中）与 `removed`（已删除）状态提示。
- **账号安全页邮箱验证码输入类型（`AccountSecurityPage.ets`）**：
  - 修复第 1 步「输入身份验证码」与第 2 步「输入新目标收到的验证码」硬编码 `InputType.Number` 导致邮箱字母数字混合验证码无法输入字母的问题，改为仅手机渠道使用 `InputType.Number`、邮箱渠道使用 `InputType.Normal`（第 2 步目标输入同步区分 `InputType.Email` / `InputType.PhoneNumber`，切换验证渠道时自动清空旧输入）。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.6.1`（`versionCode: 1006001`），同步更新 `AppConfig.APP_VERSION` 为 `'1.6.1'`、`lkong-harmony/README.md`、`lkong-harmony/CHANGELOG.md` 与仓库根 `README.md`。

---

### [1.6.0] - 2026-11-30

#### 新增（Added）
- **书评广场 · 书单广场 · 龙空书库全套模块**：
  - 新增 `pages/BookHubPage.ets`（3 Tab 左右滑动切换：书评广场「推荐/最新」、书单广场「综合/最多收藏/最新 + 我收藏的书单」、龙空书库「动态分类 + 排序/连载状态/字数多维筛选」）。
  - 新增 `pages/BookDetailPage.ets`（书籍详情、1～5 星 `RateBook` 官方打分、写书评 `CreateBookReview`、书评点赞/踩与原站链接操作）、`pages/BookListDetailPage.ets`（书单详情与云端收藏/取消收藏 `FavoriteBookList`）及 `pages/BookReviewDetailPage.ets`（书评详情楼层阅读、点赞/踩与回复联动）。
  - `SearchPage.ets` 新增第 4 个「书籍」搜索 Tab（接入 `SearchBooks`），支持直达 `BookDetailPage`。
- **账号安全与资料管理（`AccountSecurityPage`）**：
  - 新增 `pages/AccountSecurityPage.ets`，接入 `GetMyAccountBindInfo`、`ChangeGender`、`SendIdentityVerifyCode`、`VerifyIdentityCode`、`ChangePassword`、`SendNewEmailCode`、`ChangeUserEmail`、`SendNewPhoneCode`、`ChangeUserPhone`，完整支持性别修改、两步身份验证改密码与换绑邮箱/手机号（含 60s 倒计时与原密码校验）。
- **社交互动与内容治理补齐**：
  - 新增 `pages/UserRelationPage.ets`（关注 / 粉丝 / TA 的版块 3 Tab 分页列表与快捷关注/取关），打通 `UserProfilePage` 顶部统计直达。
  - 新增 `components/PollCard.ets` 并在 `ThreadPage.ets` 接入 `VotePoll`，原生支持单选/多选/限时投票展示与提交。
  - 新增 `store/BlocklistPrefs.ets`，接入官方云端黑名单（`UserBlacklist` / `BlockUser` / `DelBlacklistUser`）与本机关键词屏蔽，覆盖热帖、版块、帖子楼层（折叠可临时展开查看）及搜索结果；帖子楼层「更多」菜单与个人主页新增官方举报（`CreateReportPost` / `CreateReportUser`）。
  - `ForumPage.ets` 接入版块头部信息与官方关注版块（`FollowForum`）、本机「置顶常用」快捷切换及可折叠置顶帖区。
- **帖子阅读、编辑与系统级增强**：
  - 新增 `store/ReadingHistoryPrefs.ets`，自动记录阅读进度并在进帖时展示「上次读到第 N 页」一键续读条；`ThreadPage` 新增倒序看帖、跳页/跳楼层号、点击引用跳转原楼层、版块直达、楼层文本与直链复制及只看指定楼层作者。
  - `ComposePage.ets` 新增光标处插入表情与 `@提及`（接入 `QuickSearchUsers` 联想）、离开未保存确认弹窗、附件缩略图预览/调序、编辑超长历史标题保护及富文本非纯文本节点无损编辑警告。
  - `LoginPage.ets` 新增「Cookie 导入登录」折叠面板；`SettingsPage.ets` 新增「屏蔽与黑名单管理」及「本地数据与缓存」管理（沙箱缓存大小统计/清理与草稿/搜索历史/阅读进度/版块排序清理）。
  - 新增 `utils/WindowHelper.ets` 与系统级适配：深色/浅色及全屏看图状态栏图标联动、`KeyboardAvoidMode.RESIZE` 输入法避让、平板适配（`deviceTypes: ["phone", "tablet"]`）以及 `https://www.lkong.com` / `m.lkong.com` / `lkong.com` 外部深链唤起（`onCreate` + `onNewWant`）。

#### 修复与加固（Fixed & Security）
- **会话凭据与备份安全加固**：
  - `CookieStore.ets` 升级为优先使用系统关键资产存储（`@kit.AssetStoreKit` / HUKS）加密保存 `EGG_SESS`，旧版明文 `Preferences` 自动迁移并清空；`backup_config.json` 将 `allowToBackupRestore` 设为 `false`，禁止登录态进入系统云备份。
  - 统一 `logoutAndClearSession` 登出与会话失效清理链路，引入 `KEY_SESSION_EPOCH` 全局刷新信号，避免换号/过期时各页面残留上一账号数据与内存缓存；`DraftPrefs.ets` 按 UID 隔离并增加 30 条 / 30 天上限与写入串行化。
- **网络、解析与图片处理修复**：
  - `HttpClient.ets` 补充 `401/403` 自动清理过期会话、登录/刷新路径与普通请求分离、4xx/5xx 分类错误提示及上传 `AUTH` 失效感知；新增 `ImageFormatUtils.ets` 校验图片魔数与真实扩展名，修复 `ImageSaveUtils.ets`、`ImageUploadUtils.ets`（含临时文件泄漏修复与透明 PNG/WebP 编码安全）及 `PostImage.ets` 重试加载链路。
  - `GraphqlParser.ets`、`ContentUtils.ets` 与 `TimeUtils.ets` 全面修复数组容错、`em0` 表情解析、HTML 实体与多标签解析、内联链接点击穿透、相对时间与毫秒/秒时间戳兼容；`LkongLinkUtils.ets` 扩展兼容书籍/书单/书评/版块/用户全站路径并提供完整链接外链确认弹窗（`LinkActionDialog.ets`）。
- **核心交互页稳定性与性能重构**：
  - 拆分通用组件 `BasicDataSource.ets`、`PaginationBar.ets`、`HotThreadCard.ets`、`UserPostCard.ets`，将 `ForumPage`、`ThreadPage`、`MessageChatPage` 列表升级为 `LazyForEach` 虚拟化复用。
  - 修复 `MessageChatPage` 历史加载锚点漂移、15s 可见态轮询与多行输入/表情面板；修复 `NotificationsPage` 重复拉取未读计数、竞态覆盖、触底自动翻页与系统通知详情查看；修复 `SearchPage` 搜索竞态、高亮键冲突与单条历史删除；修复 `FavoritesPage` / `FavoriteDetailPage` 写操作返回值校验、删空末页自动回退与孤儿条目移除；修复 `UserProfilePage` 异步身份判断与 Tab 同步。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.6.0`（`versionCode: 1006000`、`vendor: "nihaoa"`），同步更新 `AppConfig.APP_VERSION` 为 `'1.6.0'` 与 `string.json` 模块描述；清理工程中残留的 `testTag` 日志标签。
- 优化 `scripts/build_low_cpu.py` 与 `scripts/rebuild_and_sign.py`：支持通过 `DEVECO_STUDIO_HOME` / 常见安装路径自动探测 DevEco Studio 目录，消除硬编码路径重复并为签名脚本补充 `--stop-daemon` 选项。
- 同步更新 `lkong-harmony/README.md`、`lkong-harmony/CHANGELOG.md` 与仓库根 `README.md`。

---

### [1.5.0] - 2026-11-28

#### 新增（Added）
- **全站多 Tab 原生左右滑动切换**：
  - 首页 `Index.ets`（`版块 ↔ 热帖 ↔ 常用 ↔ 我的`）、版块页 `ForumPage.ets`（`全部 ↔ 热门 ↔ 最新 ↔ 精华`）、个人主页 `UserProfilePage.ets`（`主题 ↔ 帖子 ↔ 精华 ↔ 收藏夹`）与消息通知页 `NotificationsPage.ets`（`通知 ↔ @我 ↔ 评分 ↔ 粉丝 ↔ 私信`）全部接入原生 `Tabs` + `TabsController` 手势滑动切换，并保留原有导航与未读角标外观。
  - 首页处于版块「排序编辑模式」时自动锁定横向滑动（`.scrollable(!this.forumEditMode)`），防止拖拽点按时误切页面。
- **版块页新增「热门」Tab（今日热门）**：
  - 新增 `ViewForumHotThreads` 查询（`threadsFragment(fid: $fid, type: "hot")`）与 `LkongApi.getForumHotThreads(fid)`。
  - `ForumPage.ets` 扩展并调整为「全部 / 热门 / 最新 / 精华」4 个独立缓存状态 Tab，支持首次切入懒加载、下拉刷新、排名高亮与作者/帖子直达。
- **每日自动签到（`PunchPrefs`）**：
  - 新增 `store/PunchPrefs.ets` 持久化开关（默认开启）、最近签到日期、UID 与执行记录，配合 `EntryAbility.onForeground` 前台事件序号实现冷启动与隔夜切回前台自动检查并签到，含单日防重与换号重置机制。
  - `SettingsPage.ets` 新增「每日自动签到」开关与最近记录展示；`Index.ets` 签到卡片新增「自动」快捷徽标，清除登录态时自动清理签到运行记录。
- **个人主页新增「帖子」与「精华」Tab 及帖子详情展开**：
  - 新增 `UserPostItem` 模型、`MIX_POST_COMPONENT_FRAGMENT`、`ViewUserContentsPage`（`userReplies` + `isDigest`）与 `parseUserPosts`，完整覆盖 `MajorPost` / `MajorReply` / `MinorPost` / `MajorBookReview` / `MajorBookReviewReply`。
  - `UserProfilePage.ets` 新增 `帖子` 与 `精华` 分页列表，支持点击顶部统计数字（`主题` / `回复` / `精华`）快捷切 Tab、嵌套吸顶滑动、卡片内一键「展开详情 / 收起详情」（直接复用 `PostCard` 渲染富文本、表情、自适应图片与引用块，支持 `ImageViewerOverlay` 看大图与内链跳转），以及点击直达原帖精准高亮定位目标楼层 `pid`。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.5.0`（`versionCode: 1005000`），同步更新 `AppConfig.APP_VERSION` 为 `'1.5.0'`，同步更新 `Index.ets`「个人主页与帖子」入口文案、`README.md` 与 `CHANGELOG.md`。

---

### [1.4.0] - 2026-11-24

#### 新增（Added）
- **全屏多图看图器与免权限保存相册（`ImageViewerOverlay` & `ImageSaveUtils`）**：
  - 新增 `components/ImageViewerOverlay.ets`、`utils/ImageSaveUtils.ets` 与 `HttpClient.downloadImage`（严格限制 `images.lkong.com` / `image.lkong.com` 白名单且不携带 Cookie）。
  - 帖子详情页与编辑预览点击图片可按楼层顺序定位进入全屏 `Swiper` 左右滑切图，支持双指捏合缩放（`1x ~ 4x`）、双击放大/复位、放大拖移及系统安全控件 `SaveButton` 免存储写权限保存原图与 GIF 动图到相册。
- **站内私信（PM）会话与聊天页（`MessageChatPage`）**：
  - `NotificationsPage` 新增第 5 个「私信」Tab（`ViewLastUsersMessages` / `DelUserMessage`），并把 `pmCount` 计入首页「我的」Tab 与顶栏未读角标汇总。
  - 新增 `pages/MessageChatPage.ets`，接入 `ViewUserMessages`、`SendMessage`、`SendImageMessage` 与 `DelMessage`，支持历史消息上拉加载、收发文本/图片私信及单条消息删除。
- **编辑自己的帖子/回复、版块筛选与用户关注**：
  - `PostCard` 为本人未锁帖楼层展示「编辑」入口，`ComposePage` 新增 `mode='edit'`（接入 `BasePost` 与 `EditPost`），自动将 Slate JSON/HTML 还原为可编辑正文、`[em{id}]` 表情与附件图片并支持保存更新。
  - `ForumPage` 新增「全部 / 精选 / 最新」筛选（透传 `ViewForumPage` `$action`），`UserProfilePage` 与 `NotificationsPage` 粉丝列表接入 `FollowUser` 关注/回关及私信入口。
- **二次验证（`twoWay`）登录与阅读/网络体验优化**：
  - 修正 `LoginResult.twoWay` 为字符串 token，接入 `TwoWayLogin`（`twoWaylogin`）动态验证码输入与会话提取。
  - 新增 `utils/LkongLinkUtils.ets`，帖子内 `lkong.com` 帖子/版块/用户链接弹窗支持「应用内打开」直达；`Index`、`ForumPage`、`ThreadPage`、`NotificationsPage` 补充原生 `Refresh` 下拉刷新，`ThreadPage` 补充悬浮「顶部」按钮。
  - `HttpClient.waitForSlot()` 升级为 Promise 链式串行排队锁，彻底消除并发调用越过 800ms 间隔的竞态。

#### 变更（Changed）
- **全面迁移至 `Navigation + NavPathStack` 与 `UIContext`（API 26 零废弃告警）**：
  - 新增 `utils/AppRouter.ets` 与 `utils/UiUtils.ets`，`Index.ets` 升级为 `Navigation` 根容器，其余子页面全部转为 `NavDestination` 组件，`main_pages.json` 收敛为仅保留 `pages/Index`。
  - 全部页面迁移至 `this.getUIContext().getPromptAction()` 与 `this.getUIContext().getHostContext()`，清零工程内所有 `router`、`promptAction` 与 `getContext` 废弃 API 调用。
- 升级 `AppScope/app.json5` 至 `1.4.0`（`versionCode: 1004000`），同步更新 `AppConfig.APP_VERSION` 为 `'1.4.0'`，同步更新 `SettingsPage.ets`、`README.md` 与 `CHANGELOG.md`。

---

### [1.3.0] - 2026-11-24（已实装）

#### 新增（Added）
- **统一发帖 / 回帖 / 引用回复页（`ComposePage`）与仅本机草稿**：
  - 新增 `pages/ComposePage.ets`，由 `ForumPage` 顶部「发帖」、`ThreadPage` 底部「回复」及 `PostCard` 楼层「回复」统一进入，支持发布新主题（`NewThread` / `postThread`，标题限制 26 字并实时计数）、回复主题与引用回复楼层（`Reply` / `replyThread`）。
  - 支持在编辑页一键切换「预览」模式，直接复用 `PostCard` 渲染真实发布后的表情、段落与图片效果；支持锁帖（`thread.lock`）状态识别与禁用提示。
  - 新增 `store/DraftPrefs.ets`，按版块/主题/引用楼层在本地 `Preferences` 自动防抖暂存未发布内容与已上传图片元数据，发送成功后自动清理，不占用串行请求队列。
- **龙空官方表情面板与相册传图**：
  - 新增 `utils/PostComposerUtils.ets` 与 `components/EmotionPicker.ets`，完整收录龙空官网 4 大表情分组（悠嘻猴、悠嘻猴2、洋葱头、洋葱头2，共 154 个 `em{id}.gif` 动图表情），支持点选插入 `[em{id}]` 与整段退格删除，发布时自动序列化为龙空官方 Slate JSON 块数组。
  - 新增 `utils/ImageUploadUtils.ets`、`components/ImageAttachmentBar.ets` 与 `HttpClient.uploadImage`：通过系统安全选图器（`@kit.MediaLibraryKit` `PhotoViewPicker`，无需额外申请存储权限）选图，超大图自动等比压缩为 JPEG（GIF 保持原文件直传以防丢帧），以 `multipart/form-data` 直传 `https://images.lkong.com/upload`，支持单次最多 9 张、上传进度与失败重试。
- **楼层龙币评分（展示 + 评分提交）**：
  - `POST_LIST_FRAGMENT` 补充查询 `rate { id pid num reason dateline user { uid name avatar } }`，`PostCard.ets` 展示楼层评分汇总（总条数、总龙币与展开/收起明细列表）。
  - `LkongApi` 接入 `Rate` mutation，`ThreadPage.ets` 新增楼层评分弹窗（快捷档位 `+1/+5/+10/+50/+100`、自定义整数龙币与理由），提交成功后实时刷新对应楼层评分记录。
- **站内消息通知中心与首页未读角标**：
  - 新增 `pages/NotificationsPage.ets`，接入 `ViewNotices`（回复通知、`modifyThread/modifyPost` 19 种版务操作与 `note` 系统公告）、`ViewAtMe`、`ViewRateNotice`、`ViewFansNotice` 与 `GetNoticeCount`，支持分类未读角标与 `nextDate` 游标加载更多。
  - `Index.ets` 接入未读通知统计，在底部「我的」Tab 显示未读红点角标，并在首页顶部与「我的」页面新增「消息通知」入口。
- **楼层 `pid` 精确定位与高亮**：
  - `LkongApi.getThreadDetail` 与 `ThreadPage.ets` 支持传入目标 `pid`，由服务端定位所在页码并自动滚动居中及高亮目标楼层边框；打通 `NotificationsPage`、`FavoriteDetailPage` 与回复成功后返回原帖的楼层直达体验。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.3.0`（`versionCode: 1003000`），同步更新 `AppConfig.APP_VERSION` 为 `'1.3.0'`。
- `ContentUtils.ets` 补充兼容龙空官网实际线协议中的 `heading-one` / `heading-two` / `heading-three` 与 `block-quote` 节点类型。
- 更新 `SettingsPage.ets`、`README.md` 与 `CHANGELOG.md` 的接口、图床上传白名单、工程结构与测试清单说明。

---

### [1.2.0] - 2026-11-23（已实装）

#### 新增（Added）
- **首页底部 4 TabBar 与今日热帖**：
  - 将 `Index.ets` 重构为底部 4 TabBar 结构（`版块` / `热帖` / `常用` / `我的`），完整适配深浅主题。
  - 新增 `ViewHotThreads` 查询（`threadsFragment(fid: 0, type: "hot")`，`ShortThread` 字段集），切换至「热帖」Tab 时懒加载今日热帖排行，支持点击进帖或跳转作者资料页。
  - 「我的」Tab 聚合当前用户资料入口、每日签到卡片、云端收藏夹、个人主页、综合搜索与设置入口。
- **版块常用置顶与自定义排序**：
  - 新增 `store/ForumOrderPrefs.ets`（`Preferences` 持久化 `pinned_fids` 与 `order_fids`），实现「置顶区 + 自定义排序区 + 服务端新增版块自动追加」的稳定合并排序。
  - 扩展 `ForumCard.ets` 与首页排序编辑模式，支持置顶常用/取消置顶、置首、上移、下移与恢复默认顺序，并在「常用」Tab 独立管理已置顶版块。
- **综合搜索**：
  - 新增 `pages/SearchPage.ets` 与 `utils/AvatarUtils.ets`，接入 `SearchThreads`（支持相关度/热度/最新排序、`<em>` 高亮渲染与 `searchAfter` 游标加载更多）、`SearchForums` 与 `SearchUsers`，并保存最近 10 条本地搜索历史。
- **纯云端收藏夹**：
  - 新增 `pages/FavoritesPage.ets`（分组列表及新建/编辑/删除管理）与 `pages/FavoriteDetailPage.ets`（分组明细分页浏览、取消收藏与原帖/作者跳转），全量直连龙空官方云端接口（`userFavoriteGroupList` / `userFavoriteGroup` / `userFavoriteList` / `myFavoriteGroupList` / `favoritePost` / `createFavoriteGroup` / `editFavoriteGroup` / `delFavoriteGroup`）。
  - `ThreadPage.ets` 新增「收藏主题」（利用 `thread.first` 主楼 `pid`）与单楼层「收藏」入口，支持弹窗勾选云端收藏夹及弹窗内直接新建分组并收藏。
- **个人资料页与全站作者联动**：
  - 新增 `pages/UserProfilePage.ets`，首屏通过 `ViewUserProfilePage` 合并拉取用户基础信息、等级徽章、认证信息、统计数据与第 1 页主题，支持「主题」分页浏览与「云端收藏夹」查看。
  - 打通首页热帖、版块帖子列表、帖子主楼与楼层（含引用楼层）、搜索结果与收藏明细中的作者点击跳转资料页入口。
- **引用楼层展示**：
  - `POST_LIST_FRAGMENT` 补充查询 `quote { pid status content author { uid name } }`，`PostCard.ets` 在楼层正文上方展示引用楼层卡片（兼容已删引用提示及超长引用默认 3 行折叠/展开切换）。

#### 变更（Changed）
- 统一版本编码规范为 7 位语义化格式 `M * 1000000 + m * 1000 + p`（`M_mmm_ppp`），将 `AppScope/app.json5` 升级至 `1.2.0`（`versionCode: 1002000`，确保严格大于真机已部署的 `1000002` 并与版本号对齐），同步更新 `AppConfig.APP_VERSION` 为 `'1.2.0'`。
- 在 `SettingsPage.ets` 清除登录态时同步清理 `LkongApi` 内存用户缓存；在 `ThreadRow.ets` 补充可选版块名称展示与作者跳转回调。
- 同步更新 `README.md` 实现范围、GraphQL 接口表、工程目录结构与测试清单。

---

### [1.1.0] - 2026-11-22（已内测发版，真机已部署 versionCode: 1000002）

#### 新增（Added）
- **只看作者与快速跳页**：
  - `LkongApi.getThreadDetail` 支持传入可选 `authorid` 参数筛选作者发言。
  - `ThreadPage.ets` 主楼卡片新增「只看作者 / 查看全部」切换按钮；点击底部页码弹出「快速跳页」弹窗，支持一键跳至首页、末页或输入页码直达（含页码合法性校验）。
- **富文本样式、代码块与链接复制**：
  - `Models.ets` 与 `ContentUtils.ets` 扩展解析 Slate 叶子属性与 TipTap `marks`，支持 `heading`、`code_block` 以及内联 `bold`、`italic`、`underline`、`strike`、`code` 和 `link`（含旧帖 HTML `<a href="...">`）。
  - `PostCard.ets` 为不同标记提供对应样式渲染；点击帖内链接弹出完整地址确认窗并支持通过 `@kit.BasicServicesKit` `pasteboard` 一键复制到剪贴板。
- **深色模式与阅读字号调节**：
  - 新增 `utils/Theme.ets`（集中式浅色/深色 `ThemePalette` 与 4 档字号常量 `13 / 15 / 17 / 19fp`）及 `store/DisplayPrefs.ets`（`Preferences` 持久化并同步至 `AppStorage`）。
  - `EntryAbility.ets` 启动加载主题配置并监听系统 `onConfigurationUpdate` 变化；`resources/dark/element/color.json` 启动底色调整为 `#121212`；全应用 5 个页面及 5 个组件完成深浅主题适配。
  - `SettingsPage.ets` 新增「显示与阅读」卡片（外观模式切换 + 字号档位 + 实时预览）；`ThreadPage.ets` 顶部新增「字号」快捷切换条。

#### 变更（Changed）
- 升级 `AppScope/app.json5` 至 `1.1.0`（`versionCode: 1000002`），同步更新 `AppConfig.APP_VERSION` 为 `'1.1.0'`。
- 为 `LoginPage.ets` 与 `SettingsPage.ets` 的 `promptAction.showToast` 调用统一补充异常捕获处理。
- 同步更新 `README.md` 实现范围、工程结构与测试清单，并按最新需求移除原规划中的本地浏览历史模块。

---

### [1.0.2] - 2026-11-21（已内测发版）

#### 新增（Added）
- **首页每日签到**：新增 `GetUserPunch` 查询与 `Punch` mutation（`GraphqlQueries.ets` / `GraphqlParser.ets` / `LkongApi.ets`），登录后在 `Index.ets` 顶部展示签到卡片，显示“今日已签 / 待签到”状态及连续、累计、最高签到天数，支持一键签到与加载失败重试。
- **楼层原生图文混排与大图预览**：
  - 在 `ContentUtils.ets` 新增 `parsePostBlocks`，支持解析龙空 Slate/TipTap JSON 与旧帖 HTML 中的段落、引用、分割线、有序/无序列表、行内动态表情（`https://image.lkong.com/bq/em{id}.gif`）与正文图片（`https://images.lkong.com/images/{imageKey}.jpg`）。
  - 新增 `PostImage.ets` 组件，支持原图宽高比自适应、小图防拉伸、加载占位、加载失败点击重试。
  - 更新 `PostCard.ets`，通过 `Text` 内 `Span` + `ImageSpan`（配合 `minLineHeight`）实现文字与行内表情混排。
  - 更新 `ThreadPage.ets`，点击正文图片可弹出全屏深色预览浮层，并支持系统返回键关闭预览。

#### 修复（Fixed）
- **帖子详情只显示 1 楼的严重缺陷**：真实接口中 `posts.pid` 为 UUID 字符串而非数字，原 `Models.ets` 与 `GraphqlParser.ets` 将其按数字解析导致所有楼层 `pid` 均变成 `0`，进而触发 ArkUI `ForEach` 键冲突；已将 `PostItem.pid` 改为 `string` 并优化 `ForEach` 唯一键生成策略。
- **部分多页帖子无法点击“下一页”**：龙空后台按固定每页 20 个楼层号区间分页，存在删楼的页返回条数会小于 20 条（例如 19 条），导致原 `posts.length >= 20` 校验误判为末页；已改为结合 `replyCount` 计算总页数 `第 x / y 页` 并正确判定翻页状态。
- **主楼与楼层排版问题**：主楼顶部信息拆分为“作者 + 时间”与“回复/查看/版块”两行，避免长用户名将时间挤出屏幕；修复 `PostCard` 短回复居中问题；修复 `Index.ets` 与 `LoginPage.ets` 中 `.width('100%')` 叠加水平 `margin` 导致的横向溢出。
- **文案与版本号不一致**：清理 `ForumPage.ets`、`ThreadPage.ets`、`SettingsPage.ets` 中残留的早期 WebView 登录和域名描述；将 `AppConfig.APP_VERSION` 对齐为 `1.0.1`。

#### 变更（Changed）
- 精简 `LkongApi.getThreadDetail` 传参（仅传 `{ tid, page }`），避免冗余空变量。
- 同步更新 `README.md` 与 `SettingsPage.ets` 的接口、图片/表情域名及安全约束说明。

---

### [1.0.1] - 2026-11-20

#### 新增（Added）
- **发布签名与打包自动化**：建立 `sign/` 发布证书与 Profile 目录及说明文档（`sign/README.md`），新增 `scripts/rebuild_and_sign.py` 用于一键构建 Release APP 并使用 `hap-sign-tool.jar` 完成发布签名，以适配 AppGallery Connect 内部测试分发流程。

#### 修复（Fixed）
- **登录会话提取兼容性**：在 `HttpClient.ets` 中补充从响应头 `Set-Cookie`（兼容不同大小写键名）兜底提取 `EGG_SESS`，解决部分 HarmonyOS 运行时下 `response.cookies` 为空的问题。

#### 变更（Changed）
- 将 `AppScope/app.json5` 版本升级至 `1.0.1`（`versionCode: 1000001`），用于 AGC 仅测试版本上传。

---

### [1.0.0] - 2026-11-20

#### 新增（Added）
- **工程初始化**：创建基于 ArkTS / Stage 模型（API 26，包名 `com.nihaoa.lkong`）的原生 HarmonyOS 工程骨架。
- **纯 GraphQL 网络与会话存储层**：
  - 实现 `HttpClient.ets`（白名单校验 `https://api.lkong.com/api`、串行 800ms 请求节流）、`GraphqlClient.ets`、`GraphqlQueries.ets`、`GraphqlParser.ets` 与 `LkongApi.ets`。
  - 实现 `CookieStore.ets`（基于 `Preferences` 仅持久化 `EGG_SESS`，不落盘密码）及 `TimeUtils.ets`、`ContentUtils.ets` 基础纯文本渲染。
- **基础浏览与登录页面（5 个页面）**：
  - `Index.ets`（首页版块列表 `GetMe` → `commonNavbars`）、`ForumPage.ets`（版块帖子分页 `ViewForumPage`）、`ThreadPage.ets`（帖子详情基础展示 `ViewThread`）、`LoginPage.ets`（账号密码 `Login` 登录）、`SettingsPage.ets`（登录态查看与一键清除）。

---

## 后续新增功能规划与排期（Roadmap）

> 注：排期按单人业余/集中推进节奏估算，自 **2026-11-22** 起滚动迭代，实际可根据真机体验反馈动态调整优先级。原本地参考代码目录 `lkongdroid` 已于 **2026-11-22** 删除，下文原标注参考 `lkongdroid` 的规划项后续直接以龙空官方 GraphQL 接口与官网行为为准。

### 总览时间表

| 迭代版本 | 计划周期 | 状态 / 核心主题 | 关键交付目标 |
|---|---|---|---|
| **v1.0.2** | 2026-11-21 | 已内测发版 | 首页每日签到、楼层图文混排、UUID `pid` 与删楼翻页修复 |
| **v1.1.0** | 2026-11-22 ~ 2026-11-24 | 已内测发版（已部署真机） | 只看作者、快速跳页、富文本样式与链接复制、深色模式与字号调节 |
| **v1.2.0** | 2026-11-23 | 已实装 | 首页底部 4 TabBar（版块/热帖/常用/我的）、版块置顶与自定义排序、搜索、纯云端收藏夹、个人资料页、引用楼层展示 |
| **v1.3.0** | 2026-11-24 | 已实装（已部署真机） | 统一 `ComposePage` 发新帖/回帖/引用回复、官方表情面板与相册传图、楼层龙币评分（展示+提交）、站内消息通知与未读红点、`pid` 楼层定位高亮 |
| **v1.4.0** | 2026-11-24 | 已实装（已部署真机） | 多图看图缩放与 `SaveButton` 保存相册、私信会话与聊天、楼层编辑、版块筛选、关注与 `twoWay` 二次验证、`Navigation` + `UIContext` 零废弃告警迁移 |
| **v1.5.0** | 2026-11-28 | 已实装 | 多 Tab 左右滑动切换、版块「热帖」今日热门 Tab、每日自动签到、个人主页「帖子」与「精华」详情展开及楼层直达 |
| **v1.6.0** | 2026-11-30 | 已实装 | AssetStore 加密凭据、全站 P0/P1 稳定性与虚拟列表重构、投票/举报/云端黑名单/版块关注/关注粉丝页、书评/书单/书库全套模块、账号安全与绑定管理、平板与深链适配 |
| **v1.6.1** | 2026-12-01 | 已实装（已发布签名） | 修复楼层投票 `permission` 误判导致无法投票问题；修复账号安全页邮箱字母数字验证码无法输入字母问题 |
| **v1.6.2** | 2026-12-02 | 已实装（已发布签名） | 修复个人主页龙晶 `÷ 100` 换算与他人主页隐藏私密龙币；补充首页「我的」Tab 资产徽章与帖子/书评楼层 `post.longjing` 龙晶奖惩展示 |
| **v1.7.0** | 2026-12-03 | 已实装（已发布签名） | 全站响应式与 `@Builder` 刷新修复、个人主页「书单」Tab、书库/评分分布与书单排序、私信 Slate JSON 与全站弹窗滚动加固 |
| **v1.7.1** | 2026-12-31 | 已实装（已发布签名） | 修复版块页头部「今日」统计被右侧按钮遮挡与简介过窄问题；修复私信误发 Slate JSON 字符并兼容历史 JSON 私信与会话摘要展示 |

---

### 分阶段详细规划

#### 1. v1.2.0 — 发现与内容聚合（2026-11-23，已实装）
- **首页底部 4 TabBar 聚合**：扩展首页为「版块 / 热帖 / 常用 / 我的」底部四栏结构（热帖对应官网 `threadsFragment(fid: 0, type: "hot")` 懒加载接口）。
- **版块常用置顶与自定义排序**：支持将版块置顶到「常用」区、置首/上移/下移与恢复默认顺序，并持久化到本地 `Preferences`。
- **综合搜索功能**：接入 `SearchThreads` / `SearchForums` / `SearchUsers`，支持帖子排序、关键词高亮、游标加载更多与最近搜索历史。
- **纯云端收藏夹**：全面接入龙空云端收藏分组管理、帖子/楼层弹窗收藏与分组明细分页浏览，不落盘本地假收藏数据。
- **用户资料页**：点击任意作者或本人入口查看基础信息、等级与统计、主题列表与云端收藏分组。
- **引用楼层展示**：在 `postListComponent` 接入 `quote` 字段，并在楼层正文前展示被引用楼层卡片（支持已删提示与长内容展开/收起）。

#### 2. v1.3.0 — 论坛基础互动能力（2026-11-24，已实装）
- **统一编辑页（`ComposePage`）与本地草稿**：发新帖（标题限 26 字）、回复主题与引用回复共用独立编辑页，支持实时预览与仅本机 `Preferences` 自动暂存草稿。
- **龙空官方表情面板**：接入悠嘻猴、悠嘻猴2、洋葱头、洋葱头2 共 154 个官方表情，点击插入 `[em{id}]` 并自动序列化为官网 Slate JSON 格式。
- **系统相册选图与图床上传**：通过 `PhotoViewPicker` 免权限选图并压缩后直传 `https://images.lkong.com/upload`（GIF 原图直传）。
- **楼层龙币评分**：在 `PostCard` 展示已有评分汇总与明细，并通过 `Rate` mutation 提交龙币评分。
- **站内消息通知中心与楼层定位**：新增 `NotificationsPage` 与首页未读红点角标（通知 / `@我` / 评分 / 粉丝），并支持 `pid` 精确定位与高亮目标楼层。

#### 3. v1.4.0 — 看图增强、完整互动与架构清理（2026-11-24，已实装）
- **看图体验升级**：新增 `ImageViewerOverlay` 与 `ImageSaveUtils`，支持同页多图 `Swiper` 左右切换、双指捏合缩放、双击放大/复位及 `SaveButton` 免写权限保存原图与 GIF 至系统相册。
- **私信、楼层编辑、筛选、关注与二次验证**：打通 `MessageChatPage` 站内私信收发/删消息、`ComposePage` 编辑已有楼层、`ForumPage` 全部/精选/最新筛选、`FollowUser` 关注/回关及 `TwoWayLogin` 二次验证。
- **HarmonyOS SDK 废弃 API 清零与体验增强**：全面重构为 `Navigation + NavPathStack` + `UIContext`，消除所有旧版 `router`、`promptAction`、`getContext` 告警；补充站内链接应用内打开、原生下拉刷新、帖子回顶与严格串行请求排队。

#### 4. v1.5.0 — 全站滑动导航、自动签到与个人回帖详情（2026-11-28，已实装）
- **全站多 Tab 左右滑动**：首页、版块页、个人主页与通知中心统一接入原生 `Tabs` 滑动切换；版块页补充「热门（今日热门）」Tab。
- **每日自动签到与个人回帖详情**：新增 `PunchPrefs` 支持冷启动/跨天前台自动签到；个人主页扩展「帖子」「精华」Tab 与富文本详情展开、原帖 `pid` 直达。

#### 5. v1.6.0 — 安全加固、全站能力补全与系统适配（2026-11-30，已实装）
- **安全与稳定性**：`AssetStoreKit` / HUKS 加密保存会话、禁用云备份、`KEY_SESSION_EPOCH` 跨页会话隔离、虚拟化列表（`LazyForEach`）、无损编辑告警与全站竞态/内存清理。
- **社区与内容补全**：版块关注/置顶帖、投票提交、举报与云端黑名单 + 本机关键词屏蔽、关注/粉丝/关注版块页、倒序看帖与阅读进度续读、`@提及` 联想、书评/书单/龙空书库全套模块及账号安全与绑定管理。
- **系统适配**：手机与平板双端声明、深浅/看图状态栏图标协调、键盘 `RESIZE` 避让与 `lkong.com` 外部深链唤起。

#### 6. v1.7.0 — 全站深度修复、响应式与体验加固（2026-12-03，已实装）
- **全站响应式与多账号隔离**：修复首页、个人主页与关系页 `@Builder` 值传递不刷新问题；全站接入 `KEY_SESSION_EPOCH` / `KEY_ASSETS_DIRTY` / `KEY_FAVORITES_DIRTY` / `KEY_BOOK_DATA_DIRTY` / `KEY_USER_FOLLOW_SEQ` / `KEY_NOTICE_COUNT_DIRTY` 脏标记与请求序号防竞态。
- **功能完善与安全加固**：个人主页扩展「书单」Tab，书籍详情补全 5★~1★ 评分分布、书单排序切换、书评引用跳楼与 `龙粮` 徽章；私信改发官网 Slate JSON 与图片宽度约束；全站补充小屏弹窗 `Scroll` 滚动及设置页敏感操作二次确认与双缓存目录递归清理。
