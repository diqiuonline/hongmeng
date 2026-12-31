# 龙空 HarmonyOS 客户端

龙的天空论坛（`https://www.lkong.com/`）的 **HarmonyOS NEXT 原生第三方客户端**，基于 **ArkTS / Stage 模型 / API 26** 开发（支持手机与平板），全程通过官方 GraphQL API 交互，以 **GPL-3.0** 协议开源。项目全量代码均由 AI 协作生成（零手写代码）。

---

## 界面预览

| 首页版块与签到 | 版块详情与置顶 | 今日热帖排行 | 我的与资产概览 |
| :---: | :---: | :---: | :---: |
| <img src="./docs/screenshots/01-home-forums.jpg" width="200" alt="首页版块与签到" /> | <img src="./docs/screenshots/02-forum-detail.jpg" width="200" alt="版块详情与置顶" /> | <img src="./docs/screenshots/03-hot-threads.jpg" width="200" alt="今日热帖排行" /> | <img src="./docs/screenshots/04-mine.jpg" width="200" alt="我的与资产概览" /> |

| 个人主页与多 Tab | 站内消息通知 | 龙币评分记录 |
| :---: | :---: | :---: |
| <img src="./docs/screenshots/05-user-profile.jpg" width="200" alt="个人主页与多 Tab" /> | <img src="./docs/screenshots/06-notifications.jpg" width="200" alt="站内消息通知" /> | <img src="./docs/screenshots/07-rate-notices.jpg" width="200" alt="龙币评分记录" /> |

---

## 1. 功能特性

### 首页与导航交互
- **底部 4 Tab 原生左右滑动**：支持「版块 / 热帖 / 常用 / 我的」手势滑动切换、双击当前 Tab 快速回顶、返回键优先回到首页「版块」Tab；排序编辑模式下自动锁定横向滑动防止误触，「我的」Tab 顶部卡片同步展示登录用户龙币与龙晶资产。
- **版块管理**：未登录即可浏览版块导航，支持常用版块置顶、置首、上移、下移与恢复默认顺序（本地 `Preferences` 持久化）。
- **全站热帖与消息角标**：支持查看全站今日热门帖子排行（自动应用黑名单与关键词屏蔽）；顶部与「我的」Tab 实时汇总未读通知与私信数量角标。
- **外部深链直达**：声明 `https://www.lkong.com`、`m.lkong.com`、`lkong.com` App Linking / Deep Linking，外部点击龙空帖子、版块、用户、书籍、书单或书评链接可直接唤起应用内页面。

### 版块浏览与帖子阅读
- **版块多分类滑动切换**：版块页展示版块头部简介、官方云端「关注版块」与本机「置顶常用」开关、可折叠置顶帖区，以及「全部 / 热门（今日热门）/ 最新 / 精华」4 个 Tab 左右滑动切换、`LazyForEach` 虚拟列表、跳页弹窗与发新帖。
- **原生图文混排**：支持 Slate / TipTap JSON 与旧帖 HTML 中的标题、加粗/斜体/下划线/删除线、代码块、引用块、分割线、列表、视频卡片、投票卡片、龙空动态表情与自适应图片；楼层正文支持原生文本选中复制。
- **帖子详情增强**：支持引用楼层折叠/展开与点击直达原楼层、官方投票查看与单选/多选投票提交、楼层龙晶奖励/扣除与龙币评分展示及提交、`pid` 楼层精准定位高亮、倒序看帖、只看作者/只看指定楼层作者、快速跳页与跳楼层号、上次阅读进度自动续读、复制楼层正文/直链、官方举报与一键拉黑作者，以及识别 `lkong.com` 站内链接直接应用内打开。
- **多图看图与免权限保存**：全屏多图看图器支持 `Swiper` 左右切换、双指捏合缩放、双击放大/复位与单指拖移，自动切换深色状态栏图标，并通过系统安全控件 `SaveButton` 免存储写权限按魔数准确保存原图（JPG/PNG/GIF/WebP）至系统相册。

### 发帖、回帖与编辑
- **统一编辑页**：支持发新帖（标题限 26 字，编辑超长历史标题自动保留原长）、回复主题、引用楼层回复与编辑本人楼层（检测非纯文本块时给出无损编辑警告），提供实时排版预览、离开未保存确认以及按 UID 隔离的仅本机自动暂存草稿（最多 30 条 / 30 天自动清理）。
- **官方表情、`@提及` 与相册传图**：内置 154 个龙空官方动态表情（悠嘻猴、悠嘻猴2、洋葱头、洋葱头2）与 `@提及` 用户联想（光标处精准插入）；通过系统安全选图器 `PhotoViewPicker` 选图并按需压缩上传至官方图床（GIF 原图直传），支持附件预览与调序。

### 书评广场 · 书单广场 · 龙空书库
- **书评广场**：支持「推荐 / 最新」书评浏览与游标翻页，支持书评详情楼层阅读、点赞/踩与回复联动。
- **书单广场**：支持「综合 / 最多收藏 / 最新 / 我收藏的书单」浏览，书单详情支持云端收藏/取消收藏与书籍直达。
- **龙空书库与书籍详情**：支持动态分类、排序、连载状态与字数多维筛选；书籍详情页支持 1～5 星官方打分、写书评与查看最新/热门书评。

### 每日自动签到
- 支持首页一键手动签到与连续/累计/最高签到天数展示。
- **每日自动签到（默认开启）**：已登录状态下启动应用或跨天切回前台时自动检测并完成当日签到，可在「设置」页随时开启或关闭。

### 个人主页、社交关系、收藏夹、搜索与私信
- **个人主页与社交关系**：支持查看本人（含龙币 / 龙晶）与任意坛友（仅展示公开龙晶）资料、积分/等级徽章、复制 UID、关注/取关、拉黑/移出黑名单、举报与发私信；点击顶部「关注 / 粉丝 / TA 的版块」可进入 `UserRelationPage` 分页管理；内置「主题 / 帖子（默认折叠可一键全部展开图文详情）/ 精华 / 收藏夹 / 书单」5 个 Tab 左右滑动切换并支持原帖与书单直达。
- **纯云端收藏夹**：直连龙空云端收藏分组接口，支持分组增改删、帖子主楼与单楼层弹窗收藏/移出、分组明细分页浏览及删空末页自动回退。
- **综合搜索**：支持帖子（相关度/热度/最新排序、关键词高亮与游标翻页）、版块（支持列表内快捷关注）、用户（支持列表内快捷关注）与书籍 4 个 Tab，支持单条删除最近搜索历史并应用黑名单过滤。
- **消息通知与私信**：站内通知（回复/版务/系统公告弹窗详情）、`@我`（含书评与引用展示）、我的评分、新增粉丝（快捷回关）与私信会话 5 个 Tab 左右滑动切换并触底自动加载更多；独立私信聊天页支持 `LazyForEach` 历史锚点无抖动加载、多行输入与官方表情、收发文本/图片私信、15s 可见态自动轮询与删除消息。

### 账号安全、屏蔽管理与个性化
- **登录与账号安全**：支持账号密码登录、`twoWay` 二次动态验证码登录与「Cookie 导入登录」；独立「账号安全与资料」页支持查看邮箱/手机绑定状态、修改性别以及通过两步验证码修改密码、换绑邮箱与换绑手机号。
- **屏蔽与本地数据管理**：设置页支持管理官方云端黑名单（支持分页加载）与本机关键词屏蔽列表，并支持查看/二次确认清理沙箱缓存、草稿、搜索历史、阅读进度与重置版块排序。
- **显示设置**：支持浅色 / 深色 / 跟随系统外观模式（同步切换系统状态栏/导航条图标颜色）与 4 档正文字号（小 / 标准 / 大 / 特大）实时切换。

---

## 2. 安装、编译与真机部署

### 方式一：下载未签名包 + 社区自签名工具直接安装（推荐，免装 DevEco Studio）

适合只想快速在自己设备体验的用户：

1. **下载未签名包**：前往仓库 [Releases](https://github.com/diqiuonline/hongmeng/releases) 下载最新版 `lkong-harmony-default-unsigned.app`（如所用工具仅支持 `.hap`，可将 `.app` 后缀改为 `.zip` 解压，取出其中的 `.hap` 文件使用）。
2. **开启手机开发者模式与 USB 调试**：
   - 在 HarmonyOS 手机上打开 **设置 → 关于本机**，连续点击 **软件版本** 多次，直至提示已开启开发者模式。
   - 返回 **设置 → 系统 → 开发者选项**，打开 **USB 调试** 开关。
   - 使用支持数据传输的 USB 线连接电脑，在手机弹窗中点击 **信任此设备 / 允许 USB 调试**。
3. **使用社区开源自签名工具安装**：下载并打开下列任意一款社区开源工具，导入未签名包，按提示登录个人华为开发者账号（需已完成实名认证），工具会自动申请绑定当前设备的个人调试证书并直接安装到手机：
   - **[auto-installer（小白调试助手）](https://github.com/likuai2010/auto-installer)**：跨平台（Windows / macOS / Linux）图形化工具，支持拖入 `.app` / `.hap` 自动完成华为账号调试签名并通过 `hdc` 一键安装到真机。
   - **[HoKit](https://github.com/yabi-zzh/HoKit)**：一站式 HarmonyOS NEXT 桌面辅助工具，集成应用一键重签名安装、设备管理、投屏与安装包解析。
   - **[HapSign](https://github.com/guantw/HapSign)**：轻量级自动调试签名与安装工具，支持唤起浏览器授权华为账号，自动完成本地签名与 `hdc` 安装。
   - **[hpack](https://github.com/iHongRen/hpack)**：命令行签名工具（`pip install harmony-hpack`），适合习惯终端的开发者快速完成 `.app` / `.hap` 签名。

> [!TIP]
> 社区工具本质上是使用**你本人的华为开发者账号**为未签名包签发绑定本机 UDID 的调试签名（不包含他人私钥）；调试证书到期后重新签名覆盖安装即可，本地配置与缓存不会丢失。

### 方式二：拉取源码使用 DevEco Studio 自行编译 + `hdc install`

#### 环境要求

- **DevEco Studio**（HarmonyOS NEXT API 26 SDK）
- **Node.js**（可使用 DevEco Studio 自带版本）
- **Python 3**（可选，用于运行低 CPU 限核构建脚本）

#### 第 1 步：配置调试签名

1. 使用 DevEco Studio 打开 `lkong-harmony/` 工程目录。
2. 如需修改包名，可先编辑 `AppScope/app.json5` 中的 `bundleName`（默认为 `com.nihaoa.lkong`）。
3. 打开菜单 **File → Project Structure → Project → Signing Configs**，登录华为开发者账号并勾选 **Automatically generate signature** 自动生成调试签名配置，点击 **Apply / OK** 保存。

#### 第 2 步：构建并安装到真机（需按方式一第 2 步开启开发者模式与 USB 调试）

- **图形界面直装**：在 DevEco Studio 顶部设备栏选择已连接的真机，点击 **Run** 按钮即可自动编译、签名并安装。
- **命令行构建 + `hdc install`**：

```powershell
cd lkong-harmony

# 1. 低占用限 4 核构建（推荐，支持自动探测 DevEco Studio 或设置 DEVECO_STUDIO_HOME）
python scripts/build_low_cpu.py --mode debug --cores 4

# 2. 确认真机已被 hdc 识别
hdc list targets

# 3. 安装已签名的调试 HAP 包到真机（-r 覆盖安装）
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
```

> 如仅用于 DevEco 本地模拟器调试，可直接安装未签名产物 `entry/build/default/outputs/default/entry-default-unsigned.hap`。

### 方式三：免开发者模式（AGC 内部测试通道）

如不便在手机开启开发者模式，也可自行配置 `sign/` 签名材料后运行 `python scripts/rebuild_and_sign.py --cores 4` 构建并签名 Release APP 包，通过华为 AppGallery Connect 内部测试（AppTest）通道安装到真机。

---

## 3. 工程结构与技术架构

```text
lkong-harmony/
├─ AppScope/
│  ├─ app.json5                       # 应用包名与版本信息（当前 1.7.1 / 1007001）
│  └─ resources/base/element/string.json
├─ docs/screenshots/                  # 应用实机界面预览截图
├─ entry/src/main/
│  ├─ module.json5                    # 权限（仅 INTERNET）、phone+tablet 与 lkong.com 深链声明
│  ├─ resources/base/profile/backup_config.json  # 禁用云备份保护本地登录凭据
│  └─ ets/
│     ├─ entryability/EntryAbility.ets           # 生命周期、深链入口、窗口状态栏与键盘避让
│     ├─ entrybackupability/EntryBackupAbility.ets
│     ├─ pages/
│     │  ├─ Index.ets                 # Navigation 根容器 + 首页 4 Tab 左右滑动 + 自动签到 + 深链分发
│     │  ├─ ForumPage.ets             # 版块页（头部关注/置顶、置顶帖、4 Tab 虚拟列表与跳页）
│     │  ├─ ThreadPage.ets            # 帖子详情（虚拟列表、投票、评分、引用跳楼、倒序、续读、举报拉黑）
│     │  ├─ ComposePage.ets           # 发帖/回帖/引用/无损编辑提醒、表情、@提及、图床与 UID 草稿
│     │  ├─ NotificationsPage.ets     # 站内消息中心（5 Tab 左右滑动与系统公告详情）
│     │  ├─ MessageChatPage.ets       # 私信聊天页（虚拟列表、表情/图片、15s 轮询）
│     │  ├─ SearchPage.ets            # 综合搜索（帖子/版块/用户/书籍 4 Tab）
│     │  ├─ FavoritesPage.ets         # 云端收藏夹分组管理
│     │  ├─ FavoriteDetailPage.ets    # 云端收藏夹明细
│     │  ├─ UserProfilePage.ets       # 个人主页（主题/帖子/精华/收藏夹/书单、拉黑/举报与关系直达）
│     │  ├─ UserRelationPage.ets      # 关注 / 粉丝 / 关注版块分页管理
│     │  ├─ BookHubPage.ets           # 书评广场 / 书单广场 / 龙空书库 3 Tab
│     │  ├─ BookDetailPage.ets        # 书籍详情、1-5 星评分与 5★~1★ 分布、写书评与评价
│     │  ├─ BookListDetailPage.ets    # 书单详情（封面、默认/按评分排序）与云端收藏
│     │  ├─ BookReviewDetailPage.ets  # 书评详情楼层（引用跳楼、龙粮徽章）与回复
│     │  ├─ AccountSecurityPage.ets   # 账号绑定信息、性别修改、改密码与换绑邮箱/手机
│     │  ├─ LoginPage.ets             # 账号密码、二次验证与 Cookie 导入登录
│     │  └─ SettingsPage.ets          # 外观/字号、自动签到、黑名单/关键词屏蔽、缓存清理与账号安全入口
│     ├─ components/                  # 14 个复用组件（PostCard / PollCard / PaginationBar / ImageViewerOverlay / LinkActionDialog / BasicDataSource 等）
│     ├─ model/Models.ets             # 领域模型与错误类型
│     ├─ network/                     # HttpClient / GraphqlClient / GraphqlQueries / GraphqlParser / JsonUtils / LkongApi
│     ├─ store/                       # CookieStore(AssetStore) / DisplayPrefs / DraftPrefs / ForumOrderPrefs / PunchPrefs / ReadingHistoryPrefs / BlocklistPrefs
│     └─ utils/                       # AppConfig / AppRouter / AvatarUtils / ContentUtils / ImageFormatUtils / ImageSaveUtils / ImageUploadUtils / LkongLinkUtils / PostComposerUtils / Theme / TimeUtils / UiUtils / WindowHelper
└─ scripts/                           # 低占用限核构建与 Release 签名脚本（自动探测 DevEco Studio）
```

### 站点 API 与域名边界

```text
GraphQL API:  https://api.lkong.com/api
图片上传接口: POST https://images.lkong.com/upload (multipart/form-data, 字段 file)
静态资源域名: https://images.lkong.com/ 、https://image.lkong.com/
```

客户端完整对接了：
- **账号与认证**：`Login`、`TwoWayLogin`、`GetMe`、`GetUserAssets`、`GetMyAccountBindInfo`、`ChangeGender`、`SendIdentityVerifyCode`、`VerifyIdentityCode`、`ChangePassword`、`SendNewEmailCode`、`ChangeUserEmail`、`SendNewPhoneCode`、`ChangeUserPhone`
- **版块与帖子**：`GetUserPunch`、`Punch`、`ViewHotThreads`、`ViewForum`、`ViewForumHotThreads`、`ViewForumPage`、`FollowForum`、`ViewThread`、`VotePoll`、`BasePost`、`EditPost`、`Reply`、`NewThread`、`Rate`、`CreateReportPost`、`CreateReportUser`
- **社交、通知、私信与屏蔽**：`FollowUser`、`UserFollows`、`UserFans`、`UserForums`、`UserBlacklist`、`BlockUser`、`DelBlacklistUser`、`QuickSearchUsers`、`GetNoticeCount`、`ViewNotices`、`ViewAtMe`、`ViewRateNotice`、`ViewFansNotice`、`ViewLastUsersMessages`、`ViewUserMessages`、`SendMessage`、`SendImageMessage`、`DelMessage`、`DelUserMessage`
- **搜索、用户主页与云端收藏夹**：`SearchThreads`、`SearchForums`、`SearchUsers`、`SearchBooks`、`ViewUserProfilePage`、`ViewUserThreadsPage`、`ViewUserContentsPage` 及云端收藏夹全套操作
- **书评、书单与书库**：`ViewBookReviews`、`ViewBookLists`、`ViewMyFavoriteBookLists`、`ViewBooks`、`ViewBookDetail`、`ViewBookReviewList`、`RateBook`、`CreateBookReview`、`LikeBookReview`、`DislikeBookReview`、`ViewBookListDetail`、`FavoriteBookList`、`ViewBookReviewDetail`

---

## 4. 安全、权限与开源说明

- **最小权限**：仅声明 `ohos.permission.INTERNET` 网络权限；相册选图与图片保存分别调用系统 `PhotoViewPicker` 与 `SaveButton` 安全控件，不申请本地存储读写权限。
- **凭据安全**：不保存账号密码，密码仅进入登录/验证 GraphQL 请求体；会话凭证 `EGG_SESS` 优先使用系统关键资产存储（`@kit.AssetStoreKit` / HUKS）加密保存（不支持环境自动回退至本机沙箱 `Preferences`），且已通过 `backup_config.json` 禁用云备份；支持在设置页一键登出并清空全部会话缓存；浏览与保存官方静态图片不携带登录 Cookie。
- **合规节流**：GraphQL 与上传请求采用 Promise 链式严格串行排队并保持至少 `800ms` 最小间隔，不实现任何验证码破解、人机绕过或批量抓取。
- **免责声明与开源协议**：本应用为龙的天空论坛的非官方第三方开源客户端，与官方无隶属或授权关系，仅提供源码供技术学习与交流；本项目采用 **GNU General Public License v3.0 (GPL-3.0)** 协议开源，版本变更历史见 [CHANGELOG.md](CHANGELOG.md)。
