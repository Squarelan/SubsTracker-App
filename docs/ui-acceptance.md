# SubsTracker App — 独立复核修复与全量验收报告

- **重构分支**：`refactor/miuix-full-app`（基于 `a65e05c`）
- **候选版本**：`1.1.0+2002`（`pubspec.yaml`）
- **设计参考**：EhViewer-Miuix / HyperOS 分组卡片、高对比度浅/深语义配色、统一胶囊主操作与自适应平板主从工作区
- **发布约束**：仅本地提交候选变更；**未合并 `main`、未 `git push`、未打 Tag、未发布 GitHub Release、未触碰生产服务器**

---

## 一、提交清单

### 初始重构（17 提交）

| 提交 | 作业卡 | 说明 |
| --- | --- | --- |
| `d4dd0a5` | A | `refactor(ui): unify adaptive navigation and grouped surfaces` |
| `673ad48` | C | `fix(reminders): reconcile recurring schedules per session` |
| `6c15e98` | B | `fix(auth): isolate server sessions and guard late responses` |
| `3c1a429` | D | `fix(update): verify artifacts and isolate download generations` |
| `3edee6d` | N | `fix(widgets): reconcile dates and clear private snapshots` |
| `1b67668` | G | `feat(detail): share subscription actions and reconcile payments` |
| `3dbdb5c` | E | `feat(subscriptions): group items and simplify filtering` |
| `1bba9dc` | E | `chore(subscriptions): use null-aware element syntax` |
| `ef1926d` | I | `feat(logs): isolate filters and redact diagnostic details` |
| `3d7d5e7` | F | `feat(forms): preserve draft identity and validate subscription inputs` |
| `f5fab51` | J | `feat(settings): organize account and appearance preferences` |
| `245c77c` | K | `feat(settings): align schedule previews with device permissions` |
| `d167694` | L | `feat(channels): preserve descriptor contracts across grouped controls` |
| `4bde10c` | M | `feat(integrations): validate restore targets and separate token actions` |
| `015cae9` | H | `feat(dashboard): distinguish cash flow and recurring costs` |
| `2ce6210` | S | `feat(shell): integrate session-scoped navigation and adaptive detail` |
| `0e1b8df` | Q | `test(release): enforce regression and artifact checks` |

### 独立复核修复（本轮）

| 提交 | 说明 |
| --- | --- |
| `b37387f` | `fix(release): enforce real apk/ipa metadata, signing and monotonic versionCode` |
| `8494901` | `fix(reminders): persist daily once delivery ledger across refreshes` |
| `0b5370d` | `feat(workspace): unify adaptive master-detail routing, deep links and state restoration` |
| `4c6d4de` | `test(e2e): add 11-channel widget round-trips and chained mock journeys` |
| `90ddbc8` | `fix(workspace): hide redundant back arrow in wide master-detail list pane` |
| `02c77e5` | `test(workspace): assert scroll restoration and selected-item deletion` |
| *(本提交)* | `fix(release): inspect APK ABIs via ZIP central directory` + `docs(qa): record strict 5-tier 97-row matrix, build checks and full screenshots` |

---

## 二、复核缺陷修复与真实证据

### 1. 发布校验脚本、单调 `versionCode` 与双版本签名 APK 实测

- **修复内容**：
  - `tools/check_release_artifacts.dart`：未知参数直接报错退出（exit 2）；缺失 `aapt2`/`apksigner` 强失败（exit 1）；校验包名、`versionName`、`versionCode`/`minVersionCode`/`expectVersionCode`、证书 SHA-256 一致性与 `--expect-cert-sha256`、`--disallow-debug-signing`；纯 Dart 解析 IPA ZIP 与 XML plist（校验主应用与 `SubsTrackerWidgetExtension.appex`）；严格校验 `SHA256SUMS.txt`。
  - `.github/workflows/release.yml`：移除 `--split-per-abi`（避免 Flutter 附加 `+2000` ABI 偏移，统一 `arm64-v8a` 与 `universal` 的 `versionCode = BUILD_NUMBER`）；移除 `|| true` 吞错；元数据校验与 `SHA256SUMS.txt` 校验分离至对应 job；移除重复禁用的 `Setup Java 17` 步骤。
  - `.github/workflows/ci.yml`：新增 `workflow_dispatch:` 触发器。
- **本轮真实 APK 构建中捕获并修复的两个脚本/构建问题**：
  1. `flutter build apk --debug` 后紧跟 `flutter build apk --release --no-pub` 会沿用含 `integration_test` 的 `GeneratedPluginRegistrant.java`，导致 `compileReleaseJavaWithJavac` 找不到 `dev.flutter.plugins.integration_test.IntegrationTestPlugin`。在干净 Release 流程（先不带 `--no-pub` 构建，匹配 `release.yml`）中，`GEN_HAS_INTEGRATION_TEST=False`，全部 4 个签名 Release APK 构建成功。
  2. `aapt2` 不支持 `list` 子命令（报 `error: unknown subcommand 'list'`），已改为纯 Dart 读取 APK ZIP 中央目录（`listZipEntryNames`，零解压开销）。同时实测发现 `--target-platform=android-arm64` 产出的 APK 中 `libapp.so`/`libflutter.so` 仅含 `arm64-v8a`，但传递依赖 AAR（`jni` / `androidx.datastore`）仍带有 `armeabi-v7a` 与 `x86_64` 的小型辅助 `.so`；已将 ABI 校验收敛为检查 Flutter 运行时库所在 ABI（`effectiveAbis`），并补齐对应回归单测。
- **隔离目录 `C:\` 真实 Android 构建结果**（测试自签证书 SHA-256：`d90508964e602bda62a4fee99eae76ef32bd72200e6e94fbda737542618f587d`，构建与校验完成后临时目录已清理）：
  - Debug APK：`flutter build apk --debug --no-pub` — **成功**（`DEBUG_APK_EXIT=0`，`package='dev.sqdevs.substracker' versionCode='2002' versionName='1.1.0' compileSdkVersion='37'`）。
  - 签名 Release APK（4 个，均由 `aapt2 dump badging` 与 `apksigner verify --print-certs` 验证通过）：
    - `SubsTracker-v1.1.0-arm64-v8a.apk`（22,832,600 bytes）：`versionCode='2002' versionName='1.1.0'`，Flutter 运行时 ABI=`arm64-v8a`（另含传递 AAR `libdartjni.so`/`libdatastore_shared_counter.so`）。
    - `SubsTracker-v1.1.0-universal.apk`（40,314,474 bytes）：`versionCode='2002' versionName='1.1.0'`，Flutter 运行时 ABI=`arm64-v8a`, `armeabi-v7a`。
    - `SubsTracker-v1.1.1-arm64-v8a.apk`（22,832,600 bytes）：`versionCode='2003' versionName='1.1.1'`，Flutter 运行时 ABI=`arm64-v8a`。
    - `SubsTracker-v1.1.1-universal.apk`（40,314,474 bytes）：`versionCode='2003' versionName='1.1.1'`，Flutter 运行时 ABI=`arm64-v8a`, `armeabi-v7a`。
  - `tools/check_release_artifacts.dart` 正负例实测输出：
    - 正例 `v1.1.0+2002`：**`EXIT_V110=0`** (`Release artifact check PASSED.`)
    - 正例 `v1.1.1+2003`：**`EXIT_V111=0`** (`Release artifact check PASSED.`)
    - 正例 `v1.1.1+2003` + `SHA256SUMS.txt`：**`EXIT_V111_SUMS=0`** (`Release artifact check PASSED.`)
    - 负例 1（`v1.1.0` 对 `--min-version-code 2003`）：**`EXIT_NEG1_MIN_VC=1`**（拒绝 `2002 < min 2003`）
    - 负例 2（错误 `--expect-cert-sha256`）：**`EXIT_NEG2_WRONG_CERT=1`**（拒绝证书指纹不匹配）
    - 负例 3（混装 `v1.1.0` 与 `v1.1.1`）：**`EXIT_NEG3_MIXED=1`**（拒绝 `versionName` 与 `versionCode` 不一致）
- **Windows 跨盘构建说明**：在 `E:\Tools\SubsTracker-App` 直接执行 Gradle 构建时，因 pub 缓存位于 `C:\` 而 `build/` 位于 `E:\`，Kotlin 增量编译器会报 6 个插件的 `Could not close incremental caches ... class-fq-name-to-source.tab` 错误；导出至同盘 `C:\`（或 Linux CI）后 `compileSdk 37` 原样通过，无需降级。另 Flutter 提示 `home_widget` 仍应用 KGP 插件，后续需关注上游升级。
- **CI 触发提示**：`ci.yml` 监听 `main`/`master` 的 push、`pull_request` 及 `workflow_dispatch`；后续仅推送 `refactor/miuix-full-app` 不会自动触发 push CI，需开 draft PR 至 `main` 或手动触发 `workflow_dispatch`。
- **旧版 APK 签名迁移提示**：早期无固定 Release Keystore / Debug 签名的 `1.0.x` APK 无法直接覆盖升级至正式 Release 签名的 `1.1.0+2002`，需先备份服务端数据后卸载旧包重装一次；此后同 Keystore + 单调递增 `versionCode`（`2002` → `2003` → …）可平滑覆盖升级。

### 2. 「每天一次」跨刷新重复提醒修复（`once_refresh_test.dart`）

- **基线复现**：原样纳入 `test/review/once_refresh_test.dart`，修复前稳定失败（`Expected: empty, Actual: [TZDateTime:2026-12-10 18:00:00.000Z]`）。
- **修复实现**：
  - `lib/core/domain/local_reminder_scheduler.dart`：新增 `ScheduledLocalReminder.onceKey` 与 `buildLocalReminderPlan(..., consumedOnceKeys)`，键包含 `serverId|subId|ruleId|expiryDate|tzName|localDay|ruleType:value:unit:matchMode:windowMode`。
  - `lib/features/notifications/schedule_reconciler.dart`：新增按服务器隔离的持久化投递账本（`kReminderLedgerPrefix = 'subs_reminder_ledger_v1_'`），区分 `scheduled` / `consumed` / `cancelled` / `failed` 四态，仅将 `scheduledAtUtc <= nowUtc` 的 `scheduled` 项推进为 `consumed`，取消与失败项不会误抑制同日后续时段，过期 7 天自动清理。
- **回归验证**：`once_refresh_test.dart` + `schedule_reconciler_test.dart`（覆盖首时段后首次同步、失败重试、触发前取消、重启抑制、切换 `every_hour`/改到期日/换时区不误抑制、跨日）+ `substracker_regression_test.dart`（5/5）全部通过。

### 3. 单一活路由树主从布局、深链与状态恢复

- `subscriptionWorkspaceControllerProvider` 统一管理会话内 `filter`、`searchQuery`、`scrollOffset`、`isQuickDrilldown`、`savedFilterBeforeQuick`、`savedQueryBeforeQuick`、`lastSelectedId`。
- `/subscriptions/:id` 留在 `/subscriptions` 分支内，通过 `SubscriptionWorkspace(routeSelectedId: ..., isDetailRoute: true)` 在同一活 `GoRouter` 树上渲染。
- 窄屏详情隐藏底部栏，宽屏保留左侧 `FloatingLiquidSideRail`；宽屏双栏左列表关闭多余返回箭头（`90ddbc8`）。
- 精确 `outOfFilterHint` 基于筛选后列表对比选中 ID；删除选中项自动清空详情并回到 `/subscriptions`；切服/登出自动重置查询、滚动与选中状态。
- `test/features/subscriptions/subscription_workspace_test.dart`（2/2 通过）已验证上述全部行为。

---

## 三、UI 截图清单（50 张，无头真实渲染）

- 存放目录：`C:\Users\70436\.gemini\antigravity\brain\3d1ccf40-9d2a-4c48-8ac9-17e86296fe3e\screenshots\`
- 字体修复：在无头测试封装中为 `textTheme`、`primaryTextTheme` 及 `appBarTheme`/`filledButtonTheme`/`outlinedButtonTheme`/`textButtonTheme`/`elevatedButtonTheme`/`snackBarTheme` 加载 `MaterialIcons-Regular.otf` + `C:\Windows\Fonts\NotoSansSC-VF.ttf`，已消除全部中文缺字方块。
- 包含真实 `MainShell` 导航栏（手机 `FloatingLiquidBottomBar`、平板 `FloatingLiquidSideRail`），已人工抽查 6 张 PNG（`P03_subscriptions_phone_light`、`P07_dashboard_phone_dark`、`P05_detail_tablet_wide`、`P09_settings_tablet_wide`、`a11y_P04_form_large_text_1.5x`、`a11y_P04_form_with_keyboard`），均无方块乱码、无多余返回箭头、无布局溢出。
- **范围声明**：以下截图均为无头 Flutter 测试渲染（合成数据），**不等同于真机验收**。

| 页面 / 场景 | `phone_light` (390×844) | `phone_dark` (390×844) | `tablet_wide` (1280×800) |
| --- | --- | --- | --- |
| P01 启动与锁 | `P01_splash_phone_light.png` | `P01_splash_phone_dark.png` | `P01_splash_tablet_wide.png` |
| P02 登录 | `P02_login_phone_light.png` | `P02_login_phone_dark.png` | `P02_login_tablet_wide.png` |
| P03 订阅首页 | `P03_subscriptions_phone_light.png` | `P03_subscriptions_phone_dark.png` | `P03_subscriptions_tablet_wide.png` |
| P04 新建订阅 | `P04_new_phone_light.png` | `P04_new_phone_dark.png` | `P04_new_tablet_wide.png` |
| P05 订阅详情 | `P05_detail_phone_light.png` | `P05_detail_phone_dark.png` | `P05_detail_tablet_wide.png` |
| P06 编辑订阅 | `P06_edit_phone_light.png` | `P06_edit_phone_dark.png` | `P06_edit_tablet_wide.png` |
| P07 仪表盘 | `P07_dashboard_phone_light.png` | `P07_dashboard_phone_dark.png` | `P07_dashboard_tablet_wide.png` |
| P08 日志中心 | `P08_logs_phone_light.png` | `P08_logs_phone_dark.png` | `P08_logs_tablet_wide.png` |
| P09 设置首页 | `P09_settings_phone_light.png` | `P09_settings_phone_dark.png` | `P09_settings_tablet_wide.png` |
| P10 账号与密码 | `P10_account_phone_light.png` | `P10_account_phone_dark.png` | `P10_account_tablet_wide.png` |
| P11 时区与调度 | `P11_schedule_phone_light.png` | `P11_schedule_phone_dark.png` | `P11_schedule_tablet_wide.png` |
| P12 通知渠道总览 | `P12_channels_phone_light.png` | `P12_channels_phone_dark.png` | `P12_channels_tablet_wide.png` |
| P13 渠道详情（Bark） | `P13_channel_bark_phone_light.png` | `P13_channel_bark_phone_dark.png` | `P13_channel_bark_tablet_wide.png` |
| P14 MCP 与第三方 API | `P14_mcp_phone_light.png` | `P14_mcp_phone_dark.png` | `P14_mcp_tablet_wide.png` |
| P15 备份与恢复 | `P15_backup_phone_light.png` | `P15_backup_phone_dark.png` | `P15_backup_tablet_wide.png` |
| P16 本地通知与小组件 | `P16_local_notify_phone_light.png` | `P16_local_notify_phone_dark.png` | `P16_local_notify_tablet_wide.png` |

无障碍与键盘专项（2 张）：
- `a11y_P04_form_large_text_1.5x.png`
- `a11y_P04_form_with_keyboard.png`

---

## 四、自动化检查汇总

- **Flutter / Dart**：Flutter `3.50.4` / Dart `3.14.4`
- **静态分析**：`flutter analyze --no-pub` — **0 issues**
- **全量测试**：`flutter test --no-pub` — **129 / 129 全部通过**（含 `substracker_regression_test.dart` 5/5、`once_refresh_test.dart` 1/1、`check_release_artifacts_test.dart` 6/6、`subscription_workspace_test.dart` 2/2、`chained_journeys_test.dart` 2/2、11 渠道 Widget 往返测试）
- **发布工程校验**：`dart run tools/check_release_artifacts.dart --check-project` — **PASSED**
- **真实签名 APK 校验**：`v1.1.0+2002`、`v1.1.1+2003`、`SHA256SUMS.txt` 正例全部 exit 0；3 类负例全部 exit 1
- **私有域名泄漏扫描**：**0 处匹配**
- **补丁空白检查**：`git diff --check` — **clean（exit 0）**

---

## 五、97 项 QA 验收五级状态矩阵（严格对齐 `SubsTracker-App-QA.csv`）

分级口径（严禁将静态检查或局部单测标记为端到端通过，严禁将未执行真机项标为通过）：

| 状态分级 | 数量 | 说明 |
| --- | --- | --- |
| `完整链路自动化通过` | **11** | 在单一活 `GoRouter` / 串联状态机上完成的跨页面或跨步骤模拟链路验证（非真机） |
| `局部自动化通过` | **75** | 由单元、仓库、Widget 或回归测试覆盖单一模块/接口契约（未串联真实后端或全壳真机） |
| `静态核对` | **0** | 工程配置静态检查已于第四节单列，不计入行为用例通过数 |
| `真机验证通过` | **0** | 本机无 Android/iOS 物理真机环境 |
| `待实机/CI 验证` | **11** | 依赖真实硬件、系统权限、WidgetKit、后台任务、生物识别、安装器、macOS CI 或读屏 |
| **合计** | **97** | 与 `SubsTracker-App-QA.csv` 逐行对齐 |

| 用例 | 责任卡 | 页面或路径 | 场景 | 状态分级 | 证据 / 未验证原因 |
| --- | --- | --- | --- | --- | --- |
| P01-A | B | 启动与会话恢复 | 主流程 | 局部自动化通过 | `app_lock_gate_test.dart` + `route_matrix_test.dart`；截图 `P01_splash_*` |
| P01-B | B | 启动与会话恢复 | 边界与失败 | 局部自动化通过 | `deep_link_parser_test.dart` + `route_matrix_test.dart`（冷启动去重） |
| P02-A | B | 登录与实例选择 | 主流程 | 局部自动化通过 | `session_isolation_test.dart` + `app_smoke_test.dart`；截图 `P02_login_*` |
| P02-B | B | 登录与实例选择 | 边界与失败 | 局部自动化通过 | `api_client_test.dart`（429/断网不新增无效实例） |
| P03-A | E | 订阅首页 | 主流程 | 完整链路自动化通过 | `subscription_workspace_test.dart` 单活路由树筛选/搜索/滚动恢复；截图 `P03_subscriptions_*` |
| P03-B | E | 订阅首页 | 边界与失败 | 完整链路自动化通过 | `subscription_workspace_test.dart` + `session_isolation_test.dart` + `substracker_regression_test.dart` |
| P04-A | F | 新建与克隆 | 主流程 | 局部自动化通过 | `subscription_form_test.dart`；截图 `P04_new_*` |
| P04-B | F | 新建与克隆 | 边界与失败 | 局部自动化通过 | `subscription_form_test.dart` + `math_amount_field_test.dart` + `reminder_rules_editor_test.dart` |
| P05-A | G | 订阅详情 | 主流程 | 完整链路自动化通过 | `subscription_workspace_test.dart` + `subscription_detail_test.dart`；截图 `P05_detail_*` |
| P05-B | G | 订阅详情 | 边界与失败 | 完整链路自动化通过 | `subscription_workspace_test.dart`（删除选中清空详情并复位路由）+ `subscription_detail_test.dart` |
| P06-A | F | 编辑订阅 | 主流程 | 局部自动化通过 | `subscription_form_test.dart`（无 extra 加载与 PUT）；截图 `P06_edit_*` |
| P06-B | F | 编辑订阅 | 边界与失败 | 局部自动化通过 | `subscription_form_test.dart`（失败保留草稿） |
| P07-A | H | 仪表盘 | 主流程 | 局部自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart`（`210.50` / `188.20`）；截图 `P07_dashboard_*` |
| P07-B | H | 仪表盘 | 边界与失败 | 局部自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart`（空态/过期汇率/部分失败） |
| P08-A | I | 日志中心 | 主流程 | 局部自动化通过 | `logs_screen_test.dart`；截图 `P08_logs_*` |
| P08-B | I | 日志中心 | 边界与失败 | 局部自动化通过 | `logs_screen_test.dart` + `log_redactor_test.dart`（切服清分页与错误） |
| P09-A | J | 设置首页 | 主流程 | 局部自动化通过 | `settings_home_test.dart`（5 组与红点）；截图 `P09_settings_*` |
| P09-B | J | 设置首页 | 边界与失败 | 局部自动化通过 | `settings_home_test.dart`（离线本地主题与禁服务端写） |
| P10-A | J | 账号与密码 | 主流程 | 局部自动化通过 | `account_security_test.dart`（留空省密码字段）；截图 `P10_account_*` |
| P10-B | J | 账号与密码 | 边界与失败 | 局部自动化通过 | `account_security_test.dart` + `substracker_regression_test.dart`（防旧 401 覆盖） |
| P11-A | K | 时区与调度 | 主流程 | 局部自动化通过 | `schedule_settings_test.dart`（`09:05`/`18:30` 去重排序）；截图 `P11_schedule_*` |
| P11-B | K | 时区与调度 | 边界与失败 | 局部自动化通过 | `schedule_settings_test.dart` + `local_reminder_scheduler_test.dart`（阻止 `9`/`1001`） |
| P12-A | L | 通知渠道总览 | 主流程 | 局部自动化通过 | `channels_settings_test.dart`（11 项打开与开关分离）；截图 `P12_channels_*` |
| P12-B | L | 通知渠道总览 | 边界与失败 | 局部自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart`（串行队列保留未知 ID） |
| P13-A | L | 渠道详情 | 主流程 | 局部自动化通过 | `channel_payload_test.dart`（11 渠道 32 字段 Widget 模拟往返，未连真实 HTTP 服务）；截图 `P13_channel_bark_*` |
| P13-B | L | 渠道详情 | 边界与失败 | 局部自动化通过 | `channel_payload_test.dart`（三态密钥与测试省略 `CLEAR_SECRET_FIELDS`） |
| P14-A | M | MCP 与第三方 API | 主流程 | 局部自动化通过 | `mcp_api_test.dart`（子路径 `/mcp` JSON 合法）；截图 `P14_mcp_*` |
| P14-B | M | MCP 与第三方 API | 边界与失败 | 局部自动化通过 | `mcp_api_test.dart`（清除独立与失败回滚） |
| P15-A | M | 备份与恢复 | 主流程 | 局部自动化通过 | `backup_restore_test.dart`（预检数量与单次恢复）；截图 `P15_backup_*` |
| P15-B | M | 备份与恢复 | 边界与失败 | 局部自动化通过 | `backup_restore_test.dart`（`>5MB`/坏 JSON/取消覆盖/切服失效） |
| P16-A | K | 本地通知与小组件 | 主流程 | 局部自动化通过 | `local_notify_settings_test.dart` + `schedule_reconciler_test.dart`（120/60 上限）；截图 `P16_local_notify_*` |
| P16-B | K | 本地通知与小组件 | 边界与失败 | 待实机/CI 验证 | 并发关闭零待发已单测；系统权限拒绝与设置页恢复需真机实测 |
| X01-A | B | 应用锁与隐私遮罩 | 主流程 | 局部自动化通过 | `app_lock_gate_test.dart`（4s/5s 边界与模拟时钟） |
| X01-B | B | 应用锁与隐私遮罩 | 边界与失败 | 待实机/CI 验证 | 隐私遮罩已单测；真机慢退出与生物识别回调竞态需真机实测 |
| X02-A | A | 导航壳与深链 | 主流程 | 完整链路自动化通过 | `subscription_workspace_test.dart`（宽窄屏实时切换保持分支/筛选/滚动）+ `layout_policy_test.dart` + `tablet_adaptive_test.dart` |
| X02-B | A | 导航壳与深链 | 边界与失败 | 局部自动化通过 | `deep_link_parser_test.dart` + `route_matrix_test.dart` + 无头截图 `a11y_P04_form_*` |
| X03-A | E | 搜索、筛选和排序 | 主流程 | 局部自动化通过 | `subscription_list_model_test.dart` + `subscriptions_ui_test.dart` |
| X03-B | E | 搜索、筛选和排序 | 边界与失败 | 局部自动化通过 | `subscription_list_model_test.dart`（无效日期/未定价置后） |
| X04-A | G | 单项操作与危险确认 | 主流程 | 局部自动化通过 | `subscription_detail_test.dart` |
| X04-B | G | 单项操作与危险确认 | 边界与失败 | 局部自动化通过 | `subscription_detail_test.dart`（取消零写入） |
| X05-A | G | 续费确认 | 主流程 | 局部自动化通过 | `renew_sheet_test.dart`（3 倍与指定日期） |
| X05-B | G | 续费确认 | 边界与失败 | 局部自动化通过 | `renew_sheet_test.dart` + `currency_date_test.dart` + `lunar_test.dart` |
| X06-A | G | 支付记录编辑和删除 | 主流程 | 完整链路自动化通过 | `chained_journeys_test.dart` J05（续费→改支付→删支付→仪表盘统计同步） |
| X06-B | G | 支付记录编辑和删除 | 边界与失败 | 局部自动化通过 | `subscription_detail_test.dart`（取消无请求） |
| X07-A | F | 金额算式键盘 | 主流程 | 局部自动化通过 | `math_amount_field_test.dart` + `expr_parser_test.dart` |
| X07-B | F | 金额算式键盘 | 边界与失败 | 局部自动化通过 | `math_amount_field_test.dart` + `expr_parser_test.dart`（除零保护） |
| X08-A | F | 公历与农历日期选择 | 主流程 | 局部自动化通过 | `lunar_test.dart`（闰月与月末往返） |
| X08-B | F | 公历与农历日期选择 | 边界与失败 | 局部自动化通过 | `lunar_test.dart`（跨时区与取消不改值） |
| X09-A | F | 提醒规则编辑 | 主流程 | 完整链路自动化通过 | `once_refresh_test.dart` + `schedule_reconciler_test.dart`（7 场景账本）+ `local_reminder_scheduler_test.dart` |
| X09-B | F | 提醒规则编辑 | 边界与失败 | 局部自动化通过 | `substracker_regression_test.dart`（逾期 2 天仍有未来 24h） |
| X10-A | F | 模板、预设与确认 | 主流程 | 局部自动化通过 | `reminder_rules_editor_test.dart`（深拷贝与重置确认时间） |
| X10-B | F | 模板、预设与确认 | 边界与失败 | 局部自动化通过 | `reminder_rules_editor_test.dart`（取消保持与严格范围校验） |
| X11-A | H | 图表与近期动态 | 主流程 | 局部自动化通过 | `dashboard_drilldown_test.dart`（图例高亮与返回） |
| X11-B | H | 图表与近期动态 | 边界与失败 | 局部自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart`（零总额无 NaN） |
| X12-A | I | 日志筛选与详情 | 主流程 | 局部自动化通过 | `logs_screen_test.dart`（脱敏摘要复制） |
| X12-B | I | 日志筛选与详情 | 边界与失败 | 局部自动化通过 | `log_redactor_test.dart`（嵌套 Authorization 与 URL 令牌脱敏） |
| X13-A | J | 服务器管理与移除 | 主流程 | 局部自动化通过 | `session_isolation_test.dart` + `settings_home_test.dart` |
| X13-B | J | 服务器管理与移除 | 边界与失败 | 局部自动化通过 | `session_isolation_test.dart` + `substracker_regression_test.dart` |
| X14-A | J | 外观与无障碍 | 主流程 | 局部自动化通过 | `liquid_glass_test.dart` + `settings_home_test.dart` |
| X14-B | J | 外观与无障碍 | 边界与失败 | 局部自动化通过 | 实底回退单测 + `a11y_P04_form_large_text_1.5x.png`；真机滚帧待测 |
| X15-A | D | 关于与更新提示 | 主流程 | 局部自动化通过 | `settings_home_test.dart` + `update_service_test.dart` |
| X15-B | D | 关于与更新提示 | 边界与失败 | 局部自动化通过 | `update_service_test.dart`（单飞与发布页回退） |
| X16-A | D | 下载、校验、安装与分享 | 主流程 | 待实机/CI 验证 | `update_download_controller_test.dart` 仅覆盖控制器；系统安装器与分享面板需真机实测 |
| X16-B | D | 下载、校验、安装与分享 | 边界与失败 | 局部自动化通过 | `substracker_regression_test.dart` + `update_download_controller_test.dart` |
| X17-A | K | 时区与时段选择 | 主流程 | 局部自动化通过 | `schedule_settings_test.dart`（分钟精度保真） |
| X17-B | K | 时区与时段选择 | 边界与失败 | 局部自动化通过 | `schedule_settings_test.dart`（自定义时区保留） |
| X18-A | M | 覆盖恢复与敏感导出确认 | 主流程 | 局部自动化通过 | `backup_restore_test.dart` + `chained_journeys_test.dart` J10 |
| X18-B | M | 覆盖恢复与敏感导出确认 | 边界与失败 | 局部自动化通过 | `backup_restore_test.dart`（切服/换文件确认失效） |
| X19-A | N | Android 桌面组件 | 主流程 | 待实机/CI 验证 | 代码已更新；Android Launcher 渲染与冷启动点击需真机实测 |
| X19-B | N | Android 桌面组件 | 边界与失败 | 局部自动化通过 | `widget_privacy_test.dart`（脱敏与 `clear()` 清空） |
| X20-A | N | iOS 桌面与锁屏组件 | 主流程 | 待实机/CI 验证 | Swift 代码已更新；需 macOS Xcode 打包与 iOS WidgetKit 实测 |
| X20-B | N | iOS 桌面与锁屏组件 | 边界与失败 | 局部自动化通过 | `widget_privacy_test.dart`（无数据不显示演示订阅） |
| C01 | L | NotifyX | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C02 | L | Telegram | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C03 | L | Bark（iOS） | 渠道 | 局部自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart` |
| C04 | L | 邮件（Resend） | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C05 | L | 企业微信机器人 | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C06 | L | ntfy | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C07 | L | WPUSH | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C08 | L | Gotify | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C09 | L | Server酱 | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C10 | L | PushPlus | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C11 | L | 自定义 Webhook | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返 + 错误不回显密钥 |
| J01 | Q | 冷启动带深链 → 登录 → 解锁 → 详情 → 返回 | 端到端 | 待实机/CI 验证 | 各子环节已单测；OS 冷启动唤起与生物识别串联需真机实测 |
| J02 | Q | A 首屏慢 → 切 B → B 完成 → A 回来 → 再切 A | 端到端 | 局部自动化通过 | `session_isolation_test.dart` + `substracker_regression_test.dart`；未在真机全壳+组件并发实测 |
| J03 | Q | 凭据即将过期 → 刷新中退出 → 原响应返回 → 冷启动 | 端到端 | 局部自动化通过 | `substracker_regression_test.dart`；真机冷启动+小组件清除待实测 |
| J04 | Q | 新建带农历、备注与规则 → 克隆 → 编辑副本 → 停用 | 端到端 | 局部自动化通过 | `subscription_form_test.dart` + `reminder_rules_editor_test.dart`（分模块覆盖） |
| J05 | Q | 临期筛选 → 续费 → 编辑支付 → 删除支付 → 仪表盘 | 端到端 | 完整链路自动化通过 | `chained_journeys_test.dart`（单一活 `GoRouter`：¥50 → ¥100 → ¥130 → ¥50） |
| J06 | Q | 7 天内 → 同名跨币种 → 横竖切换 → 修改选中项 → 返回 | 端到端 | 完整链路自动化通过 | `subscription_workspace_test.dart`（宽窄屏/筛选/滚动/删除/切服全链路） |
| J07 | Q | 每天一次 → 每时段 → 逾期 24 小时 → 确认 → 重排 | 端到端 | 完整链路自动化通过 | `once_refresh_test.dart` + `schedule_reconciler_test.dart` + `substracker_regression_test.dart` |
| J08 | Q | 拒绝权限 → 去设置授权 → 重排期间关闭 → 重启 | 端到端 | 待实机/CI 验证 | 并发关闭零待发已单测；系统权限页往返需真机实测 |
| J09 | Q | 配置 11 个模拟渠道 → 测试 → 清除单个密钥 → 重进 | 端到端 | 局部自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart`（未连真实 HTTP 后端） |
| J10 | Q | MCP 模板复制 → 导出无敏感备份 → 预检 → 取消覆盖 → 模拟合并 | 端到端 | 完整链路自动化通过 | `chained_journeys_test.dart`（模板占位符→预检→取消 X18 零写入→合并恢复 5 项统计） |
| J11 | Q | 正常下载、超时、取消、错误签名、错误摘要、授权返回 | 端到端 | 待实机/CI 验证 | 取消/摘要/错签逻辑已测；真机安装器与授权往返需实测 |
| J12 | Q | 新旧 APK 元数据比较 → 两次候选包升级 → iOS 打包与扩展校验 | 端到端 | 待实机/CI 验证 | 已在 `C:\` 实测双版本签名 APK 构建与校验正负例；**真机覆盖升级**与 **macOS CI 签名 IPA/WidgetKit 扩展**待实测 |
| J13 | Q | 锁屏跨日 → 设备与服务器时区不同 → 刷新同一快照 | 端到端 | 待实机/CI 验证 | `widget_privacy_test.dart` 仅覆盖快照模型；真机锁屏跨日刷新待实测 |
| J14 | Q | 大字号、读屏、系统返回、键盘、减少动态效果 | 端到端 | 待实机/CI 验证 | 已补 `1.5x` 大字号与键盘无头截图；TalkBack/VoiceOver 真机待实测 |

---

## 六、待真机或 CI 环境补齐项

1. **Android 真机**：精确闹钟权限撤销/恢复、开机自启 `BOOT_COMPLETED`、`AppWidgetProvider` 桌面渲染与冷启动点击、指纹应用锁、系统 APK 安装器唤起及从 `v1.1.0+2002` 到 `v1.1.1+2003` 的实际覆盖升级、100/1000/5000 条 Profile 帧率压测。
2. **iOS 真机 & macOS CI**：Xcode 构建 `SubsTrackerWidgetExtension.appex` 与签名 IPA、运行 `--ipa` 真实产物校验、`BGAppRefreshTask` 后台续排、WidgetKit 桌面与锁屏跨日倒计时及异时区对齐、Face ID、原生 `UIGlassEffect` 材质。
3. **无障碍真机**：TalkBack / VoiceOver 完整遍历、系统返回手势、1.5x 系统字号与键盘弹出交互、减少动态效果。
4. **远端发布**：本分支未推送、未打 Tag；后续获授权后需先配置 GitHub Secrets（固定 Android Release Keystore）并通过 draft PR 或 `workflow_dispatch` 跑通 CI。
