# SubsTracker App — UI 重构与发布验收报告

- **重构分支**：`refactor/miuix-full-app`（基于 `a65e05c`）
- **候选版本**：`1.1.0+2002`（`pubspec.yaml`）
- **设计参考**：EhViewer-Miuix / HyperOS 分组卡片、高对比度浅/深语义配色、统一胶囊主操作与自适应平板主从工作区
- **发布约束**：仅本地提交候选变更；**未执行** `git push`、打 Tag 或发布 GitHub Release

---

## 一、提交清单（按作业卡隔离）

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
| *(本提交)* | Q | `test(release): enforce regression and artifact checks`（含 `SubscriptionWorkspace` 深色背景修复） |

---

## 二、5 项基线缺陷回归验证

基线 `a65e05c` 上临时运行 `substracker_regression_test.dart` 稳定复现 **5/5 失败**；当前重构分支已将原测试文件纳入 `test/review/substracker_regression_test.dart`（仅将第 272 行 `(_, __)` 调整为 `(_, _)` 以通过 Dart 3.14 `unnecessary_underscores` 检查，逻辑零改动），结果 **5/5 全部通过**：

1. `once on the expiry date emits one reminder even with two slots` — **PASS**
2. `24h reminders still have a future occurrence two days overdue` — **PASS**
3. `a delayed refresh must not recreate a cleared session` — **PASS**
4. `a late response from A cannot replace the active server B data` — **PASS**
5. `cancel during checksum retrieval must abort the download` — **PASS**

---

## 三、UI 截图清单（Flutter 真实渲染，合成测试数据）

全部 12 张截图由 Flutter `RepaintBoundary.toImage` 在本地渲染生成，覆盖手机浅/深色、矮横屏、平板竖屏与平板横屏主从布局（无真实域名或密钥）。视觉复查过程中捕获并修复了 **`SubscriptionWorkspace` 横屏双栏右侧在深色模式下缺少 `Scaffold` 背景导致白底的问题**，已重新渲染确认修复效果。

- `01_login_phone_light.png`（390×844，浅色）— 登录与实例选择
- `02_subscriptions_phone_light.png`（390×844，浅色）— 订阅首页单栏列表
- `03_subscriptions_phone_dark.png`（390×844，深色）— 订阅首页深色
- `04_subscriptions_short_landscape.png`（844×390，浅色）— 矮横屏紧凑布局
- `05_workspace_tablet_landscape_dark.png`（1280×800，深色）— 平板横屏主从工作区（左列表 + 右详情，已验证 OLED 深色背景与提醒规则加载）
- `06_dashboard_tablet_portrait_light.png`（820×1180，浅色）— 平板竖屏仪表盘（双口径卡、`fl_chart` 饼图、类型条与时间线）
- `07_detail_phone_dark.png`（390×844，深色）— 订阅详情独立页
- `08_logs_phone_light.png`（390×844，浅色）— 日志中心
- `09_settings_tablet_landscape_light.png`（1280×800，浅色）— 平板横屏两列五组设置页（含外观实时预览）
- `10_channels_phone_dark.png`（390×844，深色）— 通知渠道总览（11 项）
- `11_backup_phone_light.png`（390×844，浅色）— 备份与恢复
- `12_local_notify_phone_light.png`（390×844，浅色）— 本地通知与小组件诊断

> 注：无头测试字体加载器未单独映射 Windows `msyhbd.ttc`（粗体），因此截图中的部分粗体中文标题在测试渲染里以占位框显示；所有图标、数字、英文、普通字重中文与实际布局边界均正常。真机 iOS/Android 系统字体无此问题。

---

## 四、工具链、产物校验与本地构建说明

- **Flutter / Dart**：Flutter `3.50.4` / Dart `3.14.4`
- **静态分析**：`flutter analyze` — **0 issues**
- **单元/Widget/回归测试**：`flutter test` — **118 / 118 全部通过**（含 `test/review/substracker_regression_test.dart` **5/5**）
- **隐私与泄漏扫描**：`sub.sqdevs` 匹配数 — **0**
- **空白/补丁检查**：`git diff --check` — **clean（exit 0）**
- **发布工程校验**：`dart run tools/check_release_artifacts.dart --check-project` — **PASS**（验证 `pubspec.yaml` `1.1.0+2002`、Android 签名门禁与 `versionCodeOverride`、CI `apksigner` / `setup_widget_extension.rb` / `SHA256SUMS.txt`、iOS `dev.sqdevs.substracker.refresh` / `substracker://` / `group.dev.sqdevs.substracker`）
- **本地 Android 构建观察**：已执行 `flutter build apk --debug --no-pub`（未降级 `compileSdk 37`）。Gradle 自动接受许可并成功安装 `Android SDK Platform 37.0 (revision 2)` 至 `D:\dev\Android\Sdk\platforms\android-37.0`；最终退出码为 `1`，失败点位于第三方插件 `:android_file_picker:compileDebugKotlin` 的 Kotlin 增量缓存关闭异常（`Could not close incremental caches ... class-fq-name-to-source.tab, source-to-classes.tab, internal-name-to-source.tab`），非本项目业务代码编译错误。另注 Flutter 提示 `home_widget` 仍应用 KGP 插件（未来版本需关注插件升级）。
- **旧版 APK 签名迁移提示**：若设备当前安装的是早期无固定 Release Keystore / Debug 签名的 `1.0.x` APK，升级至使用正式 Release Keystore 签名的 `1.1.0+2002` 时 Android 系统会提示签名不一致，需先备份服务端数据后卸载旧包重新安装一次。此后所有使用同一 Keystore 与单调递增 `versionCode`（`arm64 = base+1` / `universal = base`）的候选包均可平滑覆盖升级。

---

## 五、97 项 QA 验收状态矩阵（对齐 `05-QA.csv`）

状态说明：
- **自动化通过**：已由单元 / Widget / 回归测试或静态检查验证（非真机）。
- **待真机/CI 验证**：依赖真实 Android/iOS 硬件、系统权限、WidgetKit、后台刷新、生物识别、系统安装器、CI 签名构建或无障碍读屏实测，本机无真机环境，如实单列为未验证。

| 用例 | 责任卡 | 页面或路径 | 场景 | 状态 | 证据 / 未验证原因 |
| --- | --- | --- | --- | --- | --- |
| P01-A | B | 启动与会话恢复 | 主流程 | 自动化通过 | `StartupScreen` + `app_lock_gate_test.dart` (`6c15e98`) |
| P01-B | B | 启动与会话恢复 | 边界与失败 | 自动化通过 | `deep_link_controller.dart` 冷启动去重 + `route_matrix_test.dart` |
| P02-A | B | 登录与实例选择 | 主流程 | 自动化通过 | `login_screen.dart` + `session_isolation_test.dart` + 截图 `01` |
| P02-B | B | 登录与实例选择 | 边界与失败 | 自动化通过 | `api_client_test.dart` + 429/断网错误不新增无效实例 |
| P03-A | E | 订阅首页 | 主流程 | 自动化通过 | `subscription_list_model_test.dart` + `subscriptions_ui_test.dart` |
| P03-B | E | 订阅首页 | 边界与失败 | 自动化通过 | `subscription_workspace_test.dart` + `activeSessionStampProvider` 重置 |
| P04-A | F | 新建与克隆 | 主流程 | 自动化通过 | `subscription_form_test.dart` (`3d7d5e7`) |
| P04-B | F | 新建与克隆 | 边界与失败 | 自动化通过 | `subscription_draft.dart` + `math_amount_field_test.dart` |
| P05-A | G | 订阅详情 | 主流程 | 自动化通过 | `subscription_detail_test.dart` (`1b67668`) + 截图 `05`/`07` |
| P05-B | G | 订阅详情 | 边界与失败 | 自动化通过 | `(subscriptionId, SessionStamp, _loadSeq)` 保护 |
| P06-A | F | 编辑订阅 | 主流程 | 自动化通过 | `SubscriptionEditLoader` 无 extra 走 `getById` + PUT 零 POST |
| P06-B | F | 编辑订阅 | 边界与失败 | 自动化通过 | `subscription_form_test.dart` 失败不退回新建 |
| P07-A | H | 仪表盘 | 主流程 | 自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart` (`210.50` / `188.20`) |
| P07-B | H | 仪表盘 | 边界与失败 | 自动化通过 | 缺失值「暂无数据」、过期汇率徽章、截图 `06` |
| P08-A | I | 日志中心 | 主流程 | 自动化通过 | `logs_screen_test.dart` + 截图 `08` |
| P08-B | I | 日志中心 | 边界与失败 | 自动化通过 | `log_redactor_test.dart` 切服清空分页与错误 (`ef1926d`) |
| P09-A | J | 设置首页 | 主流程 | 自动化通过 | `settings_home_test.dart`（5 组、红点仅未忽略更新）+ 截图 `09` |
| P09-B | J | 设置首页 | 边界与失败 | 自动化通过 | 配置未加载禁用农历写操作；离线可改本地主题 |
| P10-A | J | 账号与密码 | 主流程 | 自动化通过 | `account_security_test.dart`（留空省略 `ADMIN_PASSWORD`） |
| P10-B | J | 账号与密码 | 边界与失败 | 自动化通过 | `substracker_regression_test.dart` + `SessionStamp` 防旧 401 覆盖 |
| P11-A | K | 时区与调度 | 主流程 | 自动化通过 | `schedule_settings_test.dart`（`09:05`、`18:30` 去重排序） |
| P11-B | K | 时区与调度 | 边界与失败 | 自动化通过 | 阻止 `9` 与 `1001`、拒绝无效 IANA 时区 |
| P12-A | L | 通知渠道总览 | 主流程 | 自动化通过 | `channels_settings_test.dart` + 截图 `10` |
| P12-B | L | 通知渠道总览 | 边界与失败 | 自动化通过 | 串行切换队列保留未知 ID (`channel_payload_test.dart`) |
| P13-A | L | 渠道详情 | 主流程 | 自动化通过 | `channel_payload_test.dart`（11 渠道 32 字段） |
| P13-B | L | 渠道详情 | 边界与失败 | 自动化通过 | 三态密钥与测试省略 `CLEAR_SECRET_FIELDS` |
| P14-A | M | MCP 与第三方 API | 主流程 | 自动化通过 | `mcp_api_test.dart`（子路径 `/mcp` JSON 合法） |
| P14-B | M | MCP 与第三方 API | 边界与失败 | 自动化通过 | 独立清除/保存与失败回滚 (`4bde10c`) |
| P15-A | M | 备份与恢复 | 主流程 | 自动化通过 | `backup_restore_test.dart` + 截图 `11` |
| P15-B | M | 备份与恢复 | 边界与失败 | 自动化通过 | `>5MB` / 坏 JSON / 切服失效 / 覆盖确认 |
| P16-A | K | 本地通知与小组件 | 主流程 | 自动化通过 | `local_notify_settings_test.dart` + `schedule_reconciler_test.dart`（Android 120 / iOS 60 上限） |
| P16-B | K | 本地通知与小组件 | 边界与失败 | 自动化通过 | 关闭禁重排、未知健康态提示；真机撤权待实测 |
| X01-A | B | 应用锁与隐私遮罩 | 主流程 | 自动化通过 | `app_lock_gate_test.dart`（4s/5s 边界与模拟时钟） |
| X01-B | B | 应用锁与隐私遮罩 | 边界与失败 | 自动化通过 | `Offstage` + `ExcludeSemantics` 隐私遮罩；真机 Face ID 待实测 |
| X02-A | A | 导航壳与深链 | 主流程 | 自动化通过 | `layout_policy_test.dart` + `tablet_adaptive_test.dart` |
| X02-B | A | 导航壳与深链 | 边界与失败 | 自动化通过 | 短横屏底栏、减少动态效果回退、深链去重 |
| X03-A | E | 搜索、筛选和排序 | 主流程 | 自动化通过 | `subscription_list_model_test.dart` + 草稿应用/取消 |
| X03-B | E | 搜索、筛选和排序 | 边界与失败 | 自动化通过 | 无效日期与未定价置后、跨币种禁金额排序 |
| X04-A | G | 单项操作与危险确认 | 主流程 | 自动化通过 | `subscription_actions_sheet.dart` 共用菜单 |
| X04-B | G | 单项操作与危险确认 | 边界与失败 | 自动化通过 | 取消删除默认聚焦零写入 |
| X05-A | G | 续费确认 | 主流程 | 自动化通过 | `renew_sheet_test.dart`（3 倍与指定日期） |
| X05-B | G | 续费确认 | 边界与失败 | 自动化通过 | 单飞防重与同步失败仅重试读取 |
| X06-A | G | 支付记录编辑和删除 | 主流程 | 自动化通过 | `payment_editor_sheet.dart` diff 编辑 |
| X06-B | G | 支付记录编辑和删除 | 边界与失败 | 自动化通过 | 取消无请求、刷新统计 |
| X07-A | F | 金额算式键盘 | 主流程 | 自动化通过 | `math_amount_field_test.dart` + `expr_parser_test.dart` |
| X07-B | F | 金额算式键盘 | 边界与失败 | 自动化通过 | 除零拦截且不污染原金额 |
| X08-A | F | 公历与农历日期选择 | 主流程 | 自动化通过 | `lunar_test.dart` 闰月/月末往返换算 |
| X08-B | F | 公历与农历日期选择 | 边界与失败 | 自动化通过 | `lunar_date_picker_sheet.dart` 范围提示与取消 |
| X09-A | F | 提醒规则编辑 | 主流程 | 自动化通过 | `local_reminder_scheduler_test.dart`（once=1 / every_hour=2） |
| X09-B | F | 提醒规则编辑 | 边界与失败 | 自动化通过 | `substracker_regression_test.dart` 逾期 2 天仍有未来 24h 提醒 |
| X10-A | F | 模板、预设与确认 | 主流程 | 自动化通过 | `reminder_rules_editor_test.dart` 深拷贝新 ID + `acknowledgedAt: null` |
| X10-B | F | 模板、预设与确认 | 边界与失败 | 自动化通过 | 替换确认取消保持原规则、严格 `0–3650` / `1–720h` 校验 |
| X11-A | H | 图表与近期动态 | 主流程 | 自动化通过 | `dashboard_drilldown_test.dart` 图例高亮与恢复 |
| X11-B | H | 图表与近期动态 | 边界与失败 | 自动化通过 | `safePercentageLabel` 零总额无 NaN |
| X12-A | I | 日志筛选与详情 | 主流程 | 自动化通过 | `logs_screen_test.dart` + 复制脱敏摘要 |
| X12-B | I | 日志筛选与详情 | 边界与失败 | 自动化通过 | `log_redactor_test.dart` 嵌套 Authorization / URL token 脱敏 |
| X13-A | J | 服务器管理与移除 | 主流程 | 自动化通过 | `server_picker.dart` 确认移除与 `busy` 防重 |
| X13-B | J | 服务器管理与移除 | 边界与失败 | 自动化通过 | `session_isolation_test.dart` A 慢 B 快不串服 |
| X14-A | J | 外观与无障碍 | 主流程 | 自动化通过 | 3 模式 + 5 预设 + 玻璃开关持久化；重启真机待复核 |
| X14-B | J | 外观与无障碍 | 边界与失败 | 自动化通过 | 实底回退；1.5x 系统字号真机滚动待实测 |
| X15-A | D | 关于与更新提示 | 主流程 | 自动化通过 | `settings_home_test.dart`（忽略无红点、未忽略显示） |
| X15-B | D | 关于与更新提示 | 边界与失败 | 自动化通过 | `update_service_test.dart` 单飞与发布页回退 |
| X16-A | D | 下载、校验、安装与分享 | 主流程 | 自动化通过 | `update_download_controller_test.dart`；真机系统安装器待实测 |
| X16-B | D | 下载、校验、安装与分享 | 边界与失败 | 自动化通过 | `substracker_regression_test.dart` 校验阶段取消中止下载 |
| X17-A | K | 时区与时段选择 | 主流程 | 自动化通过 | `schedule_settings_test.dart` 分钟精度保真 |
| X17-B | K | 时区与时段选择 | 边界与失败 | 自动化通过 | 自定义 `Pacific/Auckland` 原样保留 |
| X18-A | M | 覆盖恢复与敏感导出确认 | 主流程 | 自动化通过 | `backup_restore_test.dart` 合并/覆盖参数与预检 |
| X18-B | M | 覆盖恢复与敏感导出确认 | 边界与失败 | 自动化通过 | `isValidFor` 切服失效 + 默认聚焦取消 + 敏感导出禁无提示复制 |
| X19-A | N | Android 桌面组件 | 主流程 | 待真机验证 | 代码与 `WidgetSnapshotHelper.kt` 已更新；无 Android 真机未实测 Launcher 渲染 |
| X19-B | N | Android 桌面组件 | 边界与失败 | 自动化通过 | `widget_privacy_test.dart` 隐私脱敏与 `clear()` 清空；真机待复核 |
| X20-A | N | iOS 桌面与锁屏组件 | 主流程 | 待真机验证 | `SubsTrackerWidget.swift` 动态倒计时已更新；无 macOS/iOS 真机未实测 WidgetKit |
| X20-B | N | iOS 桌面与锁屏组件 | 边界与失败 | 自动化通过 | `widget_privacy_test.dart` 无数据不回退演示数据；真机时区待复核 |
| C01 | L | NotifyX | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C02 | L | Telegram | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C03 | L | Bark（iOS） | 渠道 | 自动化通过 | `channels_settings_test.dart` + `channel_payload_test.dart` |
| C04 | L | 邮件（Resend） | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C05 | L | 企业微信机器人 | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C06 | L | ntfy | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C07 | L | WPUSH | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C08 | L | Gotify | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C09 | L | Server酱 | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C10 | L | PushPlus | 渠道 | 自动化通过 | `channel_payload_test.dart` |
| C11 | L | 自定义 Webhook | 渠道 | 自动化通过 | `channel_payload_test.dart`（JSON 报错不回显密钥） |
| J01 | Q | 冷启动深链 → 登录 → 解锁 → 详情 | 端到端 | 待真机验证 | 路由/锁/深链已单测；真机系统唤起待实测 |
| J02 | Q | A 慢 → B 完成 → A 返回 → 再切 A | 端到端 | 自动化通过 | `session_isolation_test.dart` + `substracker_regression_test.dart` |
| J03 | Q | 刷新中退出 → 响应返回 → 冷启动 | 端到端 | 自动化通过 | `substracker_regression_test.dart` |
| J04 | Q | 新建农历/规则 → 克隆 → 编辑 → 停用 | 端到端 | 自动化通过 | `subscription_form_test.dart` + `reminder_rules_editor_test.dart` |
| J05 | Q | 临期筛选 → 续费 → 编辑/删除支付 → 仪表盘 | 端到端 | 自动化通过 | `renew_sheet_test.dart` + `dashboard_drilldown_test.dart` |
| J06 | Q | 7 天内 → 同名跨币种 → 横竖切换 → 返回 | 端到端 | 自动化通过 | `subscription_workspace_test.dart` + `subscription_list_model_test.dart` |
| J07 | Q | 每天一次/每时段 → 逾期 24h → 确认 → 重排 | 端到端 | 自动化通过 | `local_reminder_scheduler_test.dart` + `substracker_regression_test.dart` |
| J08 | Q | 拒权 → 设置授权 → 并发关闭 → 重启 | 端到端 | 待真机验证 | 并发关闭零待发已由 `schedule_reconciler_test.dart` 验证；真机授权页往返待实测 |
| J09 | Q | 11 模拟渠道 → 测试 → 清密钥 → 重进 | 端到端 | 自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart` |
| J10 | Q | MCP 模板复制 → 无敏感导出 → 预检 → 合并 | 端到端 | 自动化通过 | `mcp_api_test.dart` + `backup_restore_test.dart` |
| J11 | Q | 下载/超时/取消/错签/错摘要/授权 | 端到端 | 待真机验证 | 取消/摘要/ABI 逻辑已单测；真机安装器与错签包待实测 |
| J12 | Q | APK 元数据比较 / iOS 打包扩展校验 | 端到端 | 待 CI/真机验证 | `check_release_artifacts.dart --check-project` 已通过；需带签名的 CI 产出包实测 |
| J13 | Q | 锁屏跨日 / 异时区 / 同快照刷新 | 端到端 | 待真机验证 | `widget_privacy_test.dart` 已通过；需 iOS/Android 真机跨日实测 |
| J14 | Q | 大字号 / 读屏 / 返回 / 键盘 / 减少动态效果 | 端到端 | 待真机验证 | 代码已补齐语义与回退；TalkBack/VoiceOver 真机待实测 |

---

## 六、未验证项（需真机或 CI 环境补齐）

1. **Android 真机**：精确闹钟权限撤销/恢复、开机自启 `BOOT_COMPLETED`、`AppWidgetProvider` 桌面渲染与冷启动点击、指纹应用锁、系统 APK 安装器唤起与签名不一致错误提示、100/1000/5000 条 Profile 帧率压测。
2. **iOS 真机 & macOS CI**：Xcode 构建 `SubsTrackerWidget` 扩展、TrollStore/签名 IPA、`BGAppRefreshTask` 后台续排、WidgetKit 桌面与锁屏跨日倒计时及异时区对齐、Face ID、原生 `UIGlassEffect` 材质表现。
3. **无障碍真机**：TalkBack / VoiceOver 完整遍历、1.5x 系统字号与键盘弹出交互实测。
4. **远端发布**：本分支未推送、未打 Tag；正式发版前需在 GitHub Secrets 配置固定 Android Release Keystore 并验证 `--apk-dir` / `--ipa` 产物校验。
