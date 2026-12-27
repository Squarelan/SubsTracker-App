<div align="center">

# SubsTracker App

**简体中文** | [English](README_EN.md)

**在手机和平板上管理 SubsTracker 订阅**

查看即将到期的服务、记录续费、对比每月支出。连接自己的 SubsTracker 服务端后，还可以设置本机提醒和桌面小组件。

[![CI](https://github.com/Squarelan/SubsTracker-App/actions/workflows/ci.yml/badge.svg)](https://github.com/Squarelan/SubsTracker-App/actions/workflows/ci.yml)
[![最新版本](https://img.shields.io/github/v/release/Squarelan/SubsTracker-App)](https://github.com/Squarelan/SubsTracker-App/releases/latest)
[![累计下载](https://img.shields.io/github/downloads/Squarelan/SubsTracker-App/total)](https://github.com/Squarelan/SubsTracker-App/releases)
![Flutter](https://img.shields.io/badge/Flutter-3.50%2B-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14%2B-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android%207.0%2B%20%7C%20iOS%2015.0%2B-22C55E)
![License](https://img.shields.io/badge/License-MIT-blue.svg)

**[下载最新版](https://github.com/Squarelan/SubsTracker-App/releases/latest) · [部署服务端](https://github.com/Squarelan/SubsTracker) · [更新日志](CHANGELOG.md) · [反馈问题](https://github.com/Squarelan/SubsTracker-App/issues)**

</div>

## 界面预览

| 浅色 · 订阅 | 深色 · 订阅 | 底栏与液态玻璃 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/subscriptions.png" width="260" alt="浅色 · 订阅"> | <img src="docs/screenshots/dark.png" width="260" alt="深色 · 订阅"> | <img src="docs/screenshots/navigation.png" width="260" alt="底栏与液态玻璃"> |

![平板 · 订阅列表与详情](docs/screenshots/tablet.png)

截图使用 v1.1.0 的 Flutter 页面和示例数据，在测试环境中渲染。真机字体、系统栏和 iOS 原生玻璃效果可能不同。

---

## 目录

1. [项目定位与后端要求](#项目定位与后端要求)
2. [核心功能一览](#核心功能一览)
3. [安装与快速上手](#安装与快速上手)
4. [自定义 CI/CD 与 Fork 构建](#自定义-cicd-与-fork-构建)
5. [深链协议（Deep Link）](#深链协议deep-link)
6. [本地开发与项目结构](#本地开发与项目结构)
7. [安全与隐私](#安全与隐私)
8. [开源协议与致谢](#开源协议与致谢)

---

## 项目定位与后端要求

客户端使用 **Flutter、Riverpod 和 GoRouter**，通过移动端 API 连接自托管服务端。

- **完整替代 Web 管理台**：订阅增删改查、数据仪表盘、通知与调度日志、全部 **11 种远程通知渠道**（含 14 个脱敏密钥字段）、分钟级发送时段、MCP / 第三方 API 令牌、管理员改密与 JSON 备份恢复全部原生化。
- **原生移动端体验**：离线快照缓存、滑动续费/管理手势、震动反馈、算式金额键盘、农历日期选择器、Face ID / 指纹应用锁、本机定时提醒、桌面/锁屏小组件与深链直达。
- **零推送基础设施依赖**：本地精准提醒直接依托 iOS / Android 系统调度，无需 APNs `.p8` 或 Firebase FCM；远程推送继续复用后端 11 种渠道（并可选 Bark 深链直达）。

### 后端前置要求

请先部署最新版本的 **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)**（Cloudflare Workers + KV + Durable Objects），确认包含以下移动端 API 增强（对原有 Web Cookie 与 `/mcp` 认证完全向后兼容）：

- `POST /api/login` 支持 `X-Auth-Mode: bearer`（返回 JWT 与过期时间）
- `POST /api/auth/refresh` 支持无感续签 Bearer JWT（客户端在剩余 TTL `< 15` 天时单飞自动刷新）
- `POST /api/config` 在修改账号密码时自动轮换并返回新的 Bearer JWT
- `GET /api/mobile/bootstrap` 一次性下发版本、时区、脱敏配置、分类与订阅列表
- 可选配置项 `BARK_DEEPLINK_ENABLED`（启用后 Bark 推送携带 `substracker://` 直达链接）

---

## 核心功能一览

### 1. 订阅全生命周期管理
- **高效检索与筛选**：支持关键字实时搜索、紧急度（逾期 / 临期 / 正常）与分类多维过滤，列表可切换显示农历日期。
- **原生手势交互**：右滑快速续费，左滑编辑 / 克隆 / 启停 / 删除，点击右上角 **＋** 新建订阅。
- **详尽详情页**：到期倒计时环、快捷操作、多条提醒规则独立启停与逾期已读确认（acknowledge）、扣费记录编辑与删除回滚。
- **录入增强**：
  - 内置 **四则运算金额键盘**（支持全角符号归一化、实时预览并保留两位小数）。
  - 内置 **1900–2100 年农历选择器**（含闰月往返换算与农历周期推进）。
  - 对齐后端 **9 种货币**（`CNY` / `USD` / `HKD` / `TWD` / `JPY` / `EUR` / `GBP` / `KRW` / `TRY`）。
  - 支持 `cycle`（固定周期）与 `reset`（重置周期）模式、月末对齐（`endOfMonth`）、多规则提醒（`before_expiry` / `on_expiry` / `after_expiry`）与规则模板。

### 2. 双口径数据仪表盘
- **Cron 调度健康条**：直观查看最近一次云端调度执行状态。
- **双口径 Bento 指标卡**：月均周期折算（Recurring）与本月/本年实际扣费（Paid）同屏对比。
- **汇率与图表**：实时汇率来源徽章、基于 `fl_chart` 的交互式分类饼图与类型柱状图。
- **近期动态**：未来 7 天待续费与最近扣费时间线（含外币 `≈ ¥` 参考换算）。

### 3. 日志排查中心
- 双标签页切换：**通知历史** 与 **调度器日志**。
- 支持状态/关键词筛选、游标分页加载与详情抽屉，快速定位消息发送或跳过原因。

### 4. 系统设置（100% Web 控制台对齐）
- **11 种远程通知渠道**：完整表单与测试发送，保护 **14 个脱敏密钥字段**（留空保持不变，支持显式勾选清空），Bark 渠道额外支持 `BARK_DEEPLINK_ENABLED` 开关。
- **时区与分钟级发送时段**：IANA 时区选择、多个 `HH:mm` 发送时间点维护与下一次触发时间预览。
- **账号与安全**：修改管理员用户名/密码后自动无感续签本地 Bearer 会话。
- **MCP 与第三方 API**：一键开关 MCP、生成高熵随机十六进制令牌。
- **备份与恢复**：导出/导入 JSON 备份（内置格式与 5MB 大小校验，支持合并或覆盖模式），调用系统分享或文件选择器。

### 5. 原生移动端增强
| 能力 | Android | iOS |
| --- | --- | --- |
| **本地精准提醒** | `exactAllowWhileIdle` 精确闹钟（上限 120 条）+ 开机自动恢复（`BOOT_COMPLETED`） | 60 条滚动窗口预排 + `BGAppRefreshTask`（每 6 小时请求后台刷新） |
| **权限与保活自检** | 通知权限、精确闹钟、忽略电池优化三项状态检查 + 一键跳转系统设置 | 通知权限状态检查 + 一键跳转系统设置 |
| **桌面 / 锁屏小组件** | `2×2` 概览与 `4×2` 即将到期（`AppWidgetProvider`，点击直达详情/仪表盘） | `systemSmall`、`systemMedium` 与 iOS 16+ 锁屏 `accessoryRectangular`（WidgetKit，预生成 7 天零点 Timeline，iOS 17+ 锁屏透明背景） |
| **多实例与安全锁** | 多服务器配置切换、安全存储 Token、指纹解锁（默认关闭，后台超 5 秒重锁） | 多服务器配置切换、Keychain 存储 Token、Face ID 解锁（默认关闭，后台超 5 秒重锁） |
| **主题与按钮** | 5 套主题，支持浅色、深色和跟随系统。新增、保存和更多操作可使用液态玻璃或实色按钮 | 支持的 iOS 26 设备上可用原生玻璃按钮和菜单。选择实色时关闭原生玻璃 |
| **平板与宽屏** | 窗口宽度至少 720 dp 且高度至少 600 dp 时切换侧栏。空间充足时并排显示订阅列表和详情 | iPad 根据分屏后的可用空间切换布局 |
| **会话隔离与安全** | 多实例 `SessionStamp` 严格隔离（防迟到响应/旧 401 串服）、日志敏感信息脱敏、备份 5MB 字节前置预检与目标实例绑定、更新包流式 SHA-256 与签名校验 | 同左 + 锁屏小组件隐私脱敏与动态跨日倒计时 |
| **验收与质量门禁** | 全页面重构验收记录与 97 项 QA 状态矩阵见 [`docs/ui-acceptance.md`](docs/ui-acceptance.md)，CI 集成 `flutter analyze`、`flutter test` 与 `tools/check_release_artifacts.dart --check-project` | 同左 |

### 自定义底栏

打开 **设置 → 底栏与液态玻璃**，在顶部预览调整效果，点 **应用设置** 保存。

- **布局与行为** 可切换悬浮胶囊和贴底导航，调整高度、图标与文字、搜索位置和滚动时的行为。
- **项目管理** 支持拖动排序、改名和隐藏非核心入口。隐藏后可从右上角 **⋯** 进入。
- **玻璃与按钮** 可调整材质。常用配置可以保存为组合，方便切换。


---

## 安装与快速上手

### 第一步：准备服务端
确保已部署 **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)**，例如 `https://sub.example.com`。

### 第二步：安装客户端

从 **[最新正式版](https://github.com/Squarelan/SubsTracker-App/releases/latest)** 的 Assets 下载。可将下载文件的 SHA-256 与同一版本的 `SHA256SUMS.txt` 对照。Actions 产物主要用于构建验证。

#### Android（APK）
> **从 v1.0.0 或预览版升级**
> v1.1.0 起使用固定发布证书。请先确认数据已同步，备份必要数据并记下实例地址和本机提醒设置。若提示签名冲突，再卸载旧版并安装新版。重新登录后检查提醒权限和小组件。

1. Android 7.0 及以上按设备选择安装包。
   - `SubsTracker-<tag>-arm64-v8a.apk`：主流 64 位 Android 手机推荐（体积更小）。
   - `SubsTracker-<tag>-universal.apk`：兼容 `arm64-v8a` 与 `armeabi-v7a` 设备。
2. 安装并打开 App，填写服务端地址（如 `https://sub.example.com`）、用户名与密码登录。
3. 如需启用本机精准提醒，进入 **设置 → 本地通知与小组件**：
   - 打开「启用本机精准到期提醒」。
   - 根据「设备权限与保活自检」提示，逐项放行 **系统通知权限**、**精确闹钟权限** 与 **忽略电池优化**。
   - 点击「发送本地测试通知」确认可正常弹出并点击跳转至日志中心。

#### iOS（IPA）
iOS 15 及以上请下载 `SubsTracker-<tag>-unsigned.ipa`。v1.1.0 提供的是**未签名包**，普通设备需要先使用自己的证书签名才能安装。

小组件需要 iOS 16 及以上。重签时请保留 Widget 扩展，为主应用和扩展分别配置匹配的描述文件，并确保两者使用同一个 App Group，否则小组件可能无法读取订阅数据。自行构建可参考下方签名配置。

### 第三步：可选启用 Bark 深链
在 App 内进入 **设置 → 通知渠道 → Bark**，开启 **`BARK_DEEPLINK_ENABLED`** 并保存。此后远程 Bark 推送点击即可直接拉起 App 并定位到对应订阅详情、仪表盘或日志页面。

---

## 自定义 CI/CD 与 Fork 构建

仓库内置两个 GitHub Actions 工作流：
- **[`.github/workflows/ci.yml`](.github/workflows/ci.yml)**：向 main 或 master 推送、提交 PR 或手动触发时运行 `flutter analyze` 与 `flutter test`，并检查发布工程元数据。
- **[`.github/workflows/release.yml`](.github/workflows/release.yml)**：推送 `v*` 标签或手动触发 `workflow_dispatch` 时，并行构建 Android APK（`arm64-v8a` + `universal`）与 iOS IPA（自动通过 [`ios/scripts/setup_widget_extension.rb`](ios/scripts/setup_widget_extension.rb) 注入 `SubsTrackerWidgetExtension` 并校验 `.appex` 产物）；打标签发布时自动生成 `SHA256SUMS.txt` 与 GitHub Release。

### 签名配置

手动预览构建未配置签名时，Android 的两个 APK 共用本次任务生成的临时调试证书，不保证跨任务覆盖升级。iOS 输出 `unsigned.ipa`。正式标签构建必须配置下列四项 Android 签名凭据和可信证书指纹 `ANDROID_RELEASE_CERT_SHA256`（仓库变量或 Secret）。构建编号必须高于上次发布的最高编号。

| Secret 名称 | 平台 | 说明 |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Android | 发布密钥库（`.jks` 或 `.p12`）的 Base64 编码 |
| `ANDROID_KEYSTORE_PASSWORD` | Android | Keystore 密码 |
| `ANDROID_KEY_ALIAS` | Android | Key 别名 |
| `ANDROID_KEY_PASSWORD` | Android | Key 密码 |
| `IOS_P12_BASE64` | iOS | `.p12` 开发者证书的 Base64 编码 |
| `IOS_P12_PASSWORD` | iOS | `.p12` 证书导出密码 |
| `IOS_PROFILE_APP_BASE64` | iOS | 主 App（`<IOS_BUNDLE_ID>`）的 `.mobileprovision` Base64 |
| `IOS_PROFILE_WIDGET_BASE64` | iOS | Widget 扩展（`<IOS_BUNDLE_ID>.widget`）的 `.mobileprovision` Base64（可选） |

### 可选 Variables / 手动触发参数

| 名称 | 默认值 | 说明 |
| --- | --- | --- |
| `IOS_BUNDLE_ID` / `ios_bundle_id` | `dev.sqdevs.substracker` | 自定义 iOS 主应用 Bundle ID（扩展自动使用 `.widget` 后缀） |
| `IOS_APP_GROUP` / `ios_app_group` | `group.dev.sqdevs.substracker` | 自定义 iOS App Group（同时写入 Entitlements、Widget Swift 与 `--dart-define`） |
| `ANDROID_LAST_RELEASE_VERSION_CODE` | 2002 （本仓库 v1.1.0） | 上次发布的 Android 构建编号。Fork 请按自己的发行记录配置。 |
| `ios_runner`（仅手动触发） | `macos-26-intel` | 可选 `macos-26-intel` / `macos-26` / `macos-15-intel` / `macos-latest` / `macos-15`（默认 Xcode 26 / iOS 26 SDK 以启用原生 `UIGlassEffect`，可用仓库变量 `IOS_RUNNER` 覆盖） |
| `tag_name`（仅手动触发） | `dev` | 产物文件名中的版本标识 |

### 发布新版本（Tag 触发）

先在 `pubspec.yaml` 中更新版本。标签必须与 `+` 前的版本一致，构建编号必须递增。例如本仓库已发布 `1.1.0+2002`，下一次构建至少使用 `2003`。请先确认 CI 和手动预览构建通过，再推送新标签。

```bash
version=$(awk '/^version:/ {print $2}' pubspec.yaml)
tag="v${version%%+*}"
git tag -a "$tag" -m "SubsTracker App $tag" && git push origin "refs/tags/$tag"
```

发布成功后，将仓库变量 `ANDROID_LAST_RELEASE_VERSION_CODE` 更新为本次构建编号。配置有变量写入权限的 `RELEASE_VARS_TOKEN` 后，工作流可自动更新。

---

## 深链协议（Deep Link）

客户端同时注册了 Android `intent-filter` 与 iOS `CFBundleURLSchemes`（`substracker://`），支持外部唤醒、桌面小组件与本地通知点击跳转。若当前未登录，客户端会暂存目标路由并在登录成功后自动放行。

| 深链 URI | 目标页面 |
| --- | --- |
| `substracker://sub/<id>` | 对应订阅详情页（单次 URL 解码/编码，防止双重转义） |
| `substracker://dashboard` | 数据仪表盘 |
| `substracker://logs` | 日志排查中心 |
| `substracker://settings` | 设置首页 |
| `substracker://settings/local-notify` | 本地通知与小组件设置页 |
| 其他 `substracker://...` | 回退至订阅列表页 |

---

## 本地开发与项目结构

### 环境要求
- **Flutter** `3.50+` / **Dart** `3.14+`（本仓库使用 `package:material_ui/material_ui.dart`）
- **Android**：Java 17、Android SDK `37`（含 `coreLibraryDesugaring`）
- **iOS**：macOS + Xcode 16+、Ruby（含 `xcodeproj` gem，用于注入 WidgetKit 扩展）

### 常用命令

```bash
# 获取依赖
flutter pub get

# 静态代码检查
flutter analyze

# 运行全部单元测试与 Widget 测试
flutter test

# 构建 Android Release APK（arm64）
flutter build apk --release --split-per-abi --target-platform=android-arm64

# 注入 iOS WidgetKit 扩展并构建未签名 IPA（仅 macOS）
ruby ios/scripts/setup_widget_extension.rb dev.sqdevs.substracker group.dev.sqdevs.substracker
flutter build ios --release --no-codesign --dart-define=IOS_APP_GROUP=group.dev.sqdevs.substracker
```

### 目录结构

```text
SubsTracker-App/
├── .github/workflows/
│   ├── ci.yml                         # 自动 analyze + test
│   └── release.yml                    # 双端 APK / IPA（含 WidgetKit 校验）构建与发布
├── android/
│   └── app/src/main/
│       ├── kotlin/dev/sqdevs/substracker_app/
│       │   ├── MainActivity.kt                    # MethodChannel (权限自检 / 跳转设置)
│       │   ├── WidgetSnapshotHelper.kt            # 共享快照解析与深链 PendingIntent
│       │   ├── SubsTrackerSmallWidgetProvider.kt  # 2×2 桌面小组件
│       │   └── SubsTrackerMediumWidgetProvider.kt # 4×2 桌面小组件
│       └── res/                                   # 小组件布局、背景 drawable 与 metadata
├── ios/
│   ├── Runner/
│   │   ├── AppDelegate.swift          # BGAppRefreshTask + UNUserNotificationCenter + MethodChannel
│   │   ├── Info.plist                 # URL Scheme / Face ID / 后台刷新标识
│   │   └── Runner.entitlements        # App Group 权限
│   ├── SubsTrackerWidget/             # WidgetKit 扩展（小/中/锁屏 + 7 天零点 Timeline）
│   └── scripts/
│       └── setup_widget_extension.rb  # 幂等配置 Bundle ID / App Group / 扩展目标与嵌入顺序
├── lib/
│   ├── core/
│   │   ├── domain/                    # 纯 Dart：算式解析、农历、汇率格式化、时区、本地调度、小组件快照
│   │   ├── network/                   # Dio 客户端（Bearer 注入 + 单飞续签 + 401 处理）
│   │   ├── routing/                   # GoRouter 路由表、深链解析与控制器
│   │   ├── storage/                   # 安全凭证存储与离线快照缓存
│   │   └── theme/                     # 5 套对齐 Web 的主题预设与毛玻璃控制器
│   ├── data/
│   │   ├── models/                    # 订阅、规则、付款记录、配置、统计与日志模型
│   │   └── repositories/              # API 仓储层
│   └── features/
│       ├── auth/                      # 登录、多实例管理与生物识别锁门禁
│       ├── dashboard/                 # 双口径仪表盘与图表
│       ├── logs/                      # 通知历史与调度日志
│       ├── notifications/             # 本地通知调度服务与健康检查
│       ├── settings/                  # 11 渠道、时段、改密、MCP、备份恢复与本地通知页
│       ├── shell/                     # 4-Tab 底部导航壳
│       ├── subscriptions/             # 订阅列表、详情、表单、续费、算式键盘、农历选择
│       └── widgets/                   # 跨平台小组件快照同步服务
└── test/                              # 单元与 Widget 测试（含平板自适应测试）
```

---

## 安全与隐私

- **纯本地直连**：客户端仅与你自行填写的 SubsTracker 实例通信，不包含任何遥测、统计 SDK 或第三方云推送。
- **凭证安全**：Bearer JWT 存储在系统级安全容器（Android EncryptedSharedPreferences / iOS Keychain）中，支持多实例独立隔离。
- **密钥脱敏**：设置页中所有 14 个敏感字段仅展示配置状态，留空保存不会覆盖服务端原值，清空操作需显式触发。
- **构建安全**：仓库不包含任何 `.jks`、`.p12`、`.mobileprovision`、真实服务器地址或个人令牌。

---

## 开源协议与致谢

- 本项目基于 **[MIT License](LICENSE)** 开源。
- 配套服务端基于 **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)**（源自上游 [wangwangit/SubsTracker](https://github.com/wangwangit/SubsTracker)）。
- 界面配色、业务语义与数据模型与服务端保持一致，感谢所有开源依赖作者（Flutter、Riverpod、GoRouter、Dio、fl_chart、flutter_local_notifications、home_widget、app_links、local_auth 等）。
