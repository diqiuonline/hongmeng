# HarmonyOS NEXT 原生客户端合集

本仓库（`diqiuonline/hongmeng`）收录基于 **HarmonyOS NEXT（API 26 / Stage 模型 / ArkTS）** 开发的个人原生第三方客户端项目，采用 **GNU General Public License v3.0 (GPL-3.0)** 协议开源。

---

## 1. 项目一览

| 项目 | 目录 | 包名 | 版本 | 文档 |
|---|---|---|---|---|
| **龙空 HarmonyOS 客户端** | [`lkong-harmony/`](./lkong-harmony/) | `com.nihaoa.lkong` | `1.7.1` | [README](./lkong-harmony/README.md) · [更新日志](./lkong-harmony/CHANGELOG.md) |

### 龙空 HarmonyOS 客户端
龙的天空论坛非官方原生客户端（API 26 / ArkTS，支持手机与平板），基于官方 GraphQL API 实现：全站多 Tab 左右滑动与外部深链直达、版块关注/置顶与今日热门、每日自动签到、书评/书单/龙空书库、综合搜索（含书籍）、云端收藏夹、富文本/投票/动态表情/看图保存、发帖/回帖/无损编辑提醒/`@提及`/传图、龙币评分、举报与云端黑名单 + 关键词屏蔽、关注/粉丝列表、站内私信及账号安全与绑定管理。详细说明与完整截图见 [lkong-harmony/README.md](./lkong-harmony/README.md) 与 [更新日志](./lkong-harmony/CHANGELOG.md)。

| 首页版块 | 版块详情 | 今日热帖 | 个人主页 |
| :---: | :---: | :---: | :---: |
| <img src="./lkong-harmony/docs/screenshots/01-home-forums.jpg" width="180" alt="首页版块" /> | <img src="./lkong-harmony/docs/screenshots/02-forum-detail.jpg" width="180" alt="版块详情" /> | <img src="./lkong-harmony/docs/screenshots/03-hot-threads.jpg" width="180" alt="今日热帖" /> | <img src="./lkong-harmony/docs/screenshots/05-user-profile.jpg" width="180" alt="个人主页" /> |

---

## 2. 目录结构

```text
hongmeng/
├─ lkong-harmony/     # 龙空 HarmonyOS 客户端（com.nihaoa.lkong）
├─ AGENTS.md          # 工作区低 CPU 限核构建规范
├─ LICENSE            # GNU General Public License v3.0
└─ README.md
```

---

## 3. 安装部署与构建指南

### 3.1 快速部署到自己的设备（未签名包 + 社区自签名工具，推荐）

如不希望安装完整的 DevEco Studio，可直接从 [Releases](https://github.com/diqiuonline/hongmeng/releases) 下载未签名包（如 `lkong-harmony-default-unsigned.app`；若工具仅支持 `.hap`，可将 `.app` 改为 `.zip` 解压获取其中的 `.hap`），配合社区开源自签名工具安装到自己的 HarmonyOS NEXT 设备：

1. **开启开发者模式**：在手机打开 **设置 → 关于本机**，连续点击 **软件版本** 多次激活开发者模式；返回 **设置 → 系统 → 开发者选项** 开启 **USB 调试**，用数据线连接电脑并点击 **信任此设备**。
2. **推荐社区自签名/装机工具**（使用本人实名华为开发者账号自动签名并直装）：
   - **[auto-installer（小白调试助手）](https://github.com/likuai2010/auto-installer)**：跨平台图形化工具，拖入 `.app` / `.hap` 即可自动申请调试签名并推送安装。
   - **[HoKit](https://github.com/yabi-zzh/HoKit)**：一站式 HarmonyOS NEXT 桌面工具，支持应用一键重签名安装与设备管理。
   - **[HapSign](https://github.com/guantw/HapSign)**：轻量级自动调试签名与 `hdc` 安装工具。
   - **[hpack](https://github.com/iHongRen/hpack)**：命令行签名工具（`pip install harmony-hpack`），适合终端签名。

### 3.2 源码编译基础环境

- **DevEco Studio**（HarmonyOS NEXT API 26 SDK）
- **OHPM**（OpenHarmony Package Manager）
- **Node.js**（可使用 DevEco Studio 自带版本）
- **Python 3**（用于执行低占用构建与签名脚本）

### 3.3 低优先级限核构建

为避免编译期间占满全部 CPU 核心，本工作区默认采用 **低优先级 + 4 核心限制** 的构建方式（详见 [AGENTS.md](./AGENTS.md)）：

#### 龙空 HarmonyOS 客户端（`lkong-harmony/`）

```powershell
cd lkong-harmony
# Debug 构建（默认 4 核、低优先级）
python scripts/build_low_cpu.py --mode debug --cores 4

# Release 构建并发布签名
python scripts/rebuild_and_sign.py --cores 4
```

> [!NOTE]
> 本仓库不包含任何个人签名材料。普通体验推荐使用 [Releases](https://github.com/diqiuonline/hongmeng/releases) 中的未签名包配合上述社区工具开启开发者模式直接安装；源码调试可直接配合 DevEco Studio 与 `hdc install` 安装；若需免开发者模式安装，也可自行签名后通过 AppGallery Connect 内部测试（AppTest）通道安装。

---

## 4. 免责与合规声明

- 本仓库中的所有应用均为**非官方第三方客户端**，与龙的天空（`lkong.com`）官方没有任何隶属、授权或合作关系，亦不主张任何第三方商标权。
- 本仓库仅分享源码及未签名构建产物供 HarmonyOS NEXT / ArkTS 技术学习与个人自签名体验，**不提供已签名的可分发成品安装包**。
- 登录凭证（如 `Cookie`、`EGG_SESS`）仅保存在本地系统安全存储（`AssetStoreKit` / HUKS）或本地应用沙箱 `Preferences` 中（禁用云备份）；客户端不实现任何验证码破解、人机验证绕过或批量抓取功能。
- 任何人获取、编译或运行本仓库代码时，须自行遵守目标服务平台的使用条款及相关法律法规，并自行承担使用风险。

---

## 5. 开源协议

Copyright (C) 2026 diqiuonline

本项目整体采用 **GNU General Public License v3.0 (GPL-3.0)** 协议开源，完整协议文本见 [LICENSE](./LICENSE)：

- 你可以自由地使用、学习、修改和再分发本项目的源代码或衍生作品；
- 如果你分发经过修改的版本或基于本项目构建的衍生程序，**必须同样以 GPL-3.0 协议开源并公开对应源码**，且保留原作者版权与协议声明；
- 本软件按“现状（AS IS）”提供，不附带任何明示或暗示的担保，作者不对使用过程中产生的任何直接或间接损失承担责任。
