# SubsTracker iOS 原生重构验收记录（终版 · 27 项矩阵）

> 严格遵循交接单 `05-acceptance.md` 与 `SubsTracker-iOS-P2-Review.md`：无截图的视觉验收、无真机的系统行为、无低版本运行时的兼容性均**诚实标注 `BLOCKED` / `PARTIAL`**，不继承旧 Flutter 测试结论。

## 运行环境与最终 CI 证据

- 本地工作站：Windows（源码、Fixture、确定性 Xcode 工程生成与 FFmpeg 证据裁切审阅）
- macOS CI：`.github/workflows/ios-native-ci.yml`（`macos-26-intel`，Xcode 26.6，iOS 26.5 Simulator，无生产 secrets，`contents: read`）
- 基线提交：`2bf45903dea9079f26da4a9072c0ce46b7979684`（`main`） · 独立分支：`feat/ios-native`（代码 HEAD `4fd8df6`）
- 关键 CI 运行：
  - P0–P2 & P2 复审：[52305491099](https://github.com/Squarelan/SubsTracker-App/actions/runs/52305491099) / [52379117028](https://github.com/Squarelan/SubsTracker-App/actions/runs/52379117028) / [52387978898](https://github.com/Squarelan/SubsTracker-App/actions/runs/52387978898)
  - P3 + P4：[52398573257](https://github.com/Squarelan/SubsTracker-App/actions/runs/52398573257)（`7b5c154`，`ui-iphone-p3-write` 2/2、`ui-iphone-p4-reminders` 1/1）
  - P5：[52411799688](https://github.com/Squarelan/SubsTracker-App/actions/runs/52411799688)（`badc48f`，`ui-iphone-p5-dashboard-logs` 1/1）
  - P6：[52505024967](https://github.com/Squarelan/SubsTracker-App/actions/runs/52505024967)（`38a7cb6`，51/51 单测、`ui-iphone-p6-settings` 通过，iter2 357.6s；iter1 为启动等待瞬时波动）
  - P7 终验单测与无签名包：[52509577814](https://github.com/Squarelan/SubsTracker-App/actions/runs/52509577814)（`4fd8df6`，**57/57** 单测、`BUNDLE_VERIFY=OK`、`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`、`MIN_OS=15.0`、`WIDGET_MIN_OS=16.0`）

## 单元测试汇总（57/57 PASSED，0 Failures，CI `52509577814`）

| 测试套件 | 数量 | 覆盖重点 |
| --- | --- | --- |
| `ProjectSmokeTests` | 5 | 工程结构、身份隔离、契约目录 |
| `BootstrapPersistenceTests` | 4 | 慢 1/快 2 串行落盘、注销清缓存、移除重登、A→B→A 同 ID |
| `SessionIsolationTests` | 13 | 单飞续签、旧 401 忽略、登录竞态、Keychain 回滚、锁屏 5s 规则 |
| `SubscriptionBrowseTests` | 6 | 列表投影、筛选/排序、混币保护 |
| `SubscriptionWriteTests` | 4 | `ExprParser`、`LunarCalendar`、`SubscriptionDraft`、9 个写接口 |
| `ReminderSchedulerTests` | 7 | 排程器 1:1 语义、60 条上限、对账器、Widget 快照 |
| `DashboardLogsTests` | 5 | Dashboard 解码、游标分页去重、`LogRedactor` 脱敏 |
| `SettingsToolsTests` | 7 | 11 渠道 32 字段 14 密钥（含 `MCP_API_TOKEN`）、5 MiB 预检、时区/DST、iOS 专属 `.ipa` 更新、导航锁定、配置轮换/恢复 |
| `LegacyMigrationTests` | 6 | 全新安装、同签名幂等迁移（锁优先/源只读）、异签名重登、Keychain 暂锁延后、中断重启幂等、损坏缓存丢弃与登出撤销防回滚复活 |

## 27 项验收矩阵（`I01`–`I27`）

| 编号 | 验收主题 | 状态 | 验证证据 | 备注 / 阻塞 |
| --- | --- | --- | --- | --- |
| I01 | 首装离线、非法地址、错密、成功登录 | PASS（模拟器/单测） | `LaunchHarness` 5/5；`p2-login-01..04.png`、`p2-startup-restore-error.png` | 无 |
| I02 | 并发临期请求单飞续签、改密/退出 | PASS（单测） | `SessionIsolationTests` 13/13；`SettingsToolsTests` 轮换测试 | 真机 Keychain 待验 |
| I03 | A/B 同 ID 慢回包切服隔离 | PASS（模拟器/单测） | `BootstrapPersistenceTests` 4/4；`p2-iphone-server-switch.mp4` 10fps 30 帧零闪现 | 无 |
| I04 | 锁屏深链取消/重试/确认跨服 | PASS（模拟器/单测） | `ui-iphone-deeplink` 2/2；`p2-lock-over-sheet.png`、`p2-iphone-deeplink.mp4` | 真机 Face ID BLOCKED |
| I05 | 搜索/筛选/排序/返回状态恢复 | PASS（模拟器/单测） | `SubscriptionBrowseTests` 6/6；`ui-iphone-browse` 2/2；`p2-iphone-03/03b.png` | 无 |
| I06 | 长列表性能、跨日重算、时区切换 | PARTIAL（模拟器/单测） | `SubscriptionBrowseTests` + `p2-iphone-02b/02c.png` 实拍 | 1,000 条 Instruments 实测未执行 |
| I07 | 新建/编辑/克隆、脏表单保护 | PASS（模拟器/单测） | `ui-iphone-p3-write` 2/2（`52398573257`）；`p3-01..04/08.png` | 无 |
| I08 | 算式、空/0/负数、除零、多币种 | PASS（单测/模拟器） | `SubscriptionWriteTests` 4/4；`p3-01/05/08.png` | 无 |
| I09 | 月末/闰年/农历 1900–2100/UTC 边界 | PASS（单测） | `SubscriptionWriteTests`（`LunarCalendar` 对照） | 无 |
| I10 | 仪表盘钻取 → 续订 → 支付 → 回仪表盘 | PASS（模拟器/单测） | `ui-iphone-p3-write` 2/2 + `ui-iphone-p5-dashboard-logs` 1/1；`p3-05..10.png`、`p5-01..03.png` | 无 |
| I11 | 续订超时未知结果不盲目重放 | PASS（代码/单测） | `SubscriptionWriteTests` + `DirtyFormGuard` 状态机 | 真实弱网真机待验 |
| I12 | 提醒规则 `once`/`every_hour`/逾期确认/停用 | PASS（模拟器/单测） | `ui-iphone-p4-reminders` 1/1（`52398573257`）；`p4-01..04.png` | 无 |
| I13 | 夏令时跳过/回拨、长周期、60 条上限 | PASS（单测） | `ReminderSchedulerTests` 7/7；`SettingsToolsTests` DST 用例 | 无 |
| I14 | 本地通知授权/跳过/部分失败/登出清空 | PARTIAL（模拟器/单测） | `ReminderSchedulerTests`；`p4-05/06.png`（`✓ 已排程 16 条本地提醒`） | 真机授权弹窗/BGAppRefresh/送达 BLOCKED |
| I15 | 仪表盘图表、无汇率降级、iOS 15 回退 | PARTIAL（模拟器/单测） | `DashboardLogsTests` 5/5；`p5-01..03.png`（Swift Charts） | iOS 15 无 Charts 运行时 BLOCKED |
| I16 | 日志分页/筛选取消旧页/复制脱敏 | PASS（模拟器/单测） | `ui-iphone-p5-dashboard-logs` 1/1；`p5-04..06.png`（零明文泄露） | 无 |
| I17 | 11 渠道 32 字段 14 密钥、试发无清除 | PASS（模拟器/单测） | `SettingsToolsTests` + `ui-iphone-p6-settings`；`p6-03/04.png` | 真实通道外发未执行（遵循 stub 禁群发） |
| I18 | 改密轮换、MCP 示例/复制确认、第三方 API | PASS（单测/代码） | `SettingsToolsTests`（`MCP_API_TOKEN`、`streamable-http`、`localOnly` 剪贴板） | 无 |
| I19 | 导入 5 MiB 边界、UTF-8/JSON、切服作废 | PASS（单测/代码） | `SettingsToolsTests`（`maxImportBytes + 1` 解码前阻断、`isValid(for:)`） | 真机文件选择器待签名包验 |
| I20 | 导出默认无密钥、恢复计数与失败项 | PASS（单测/代码） | `SettingsToolsTests`（`includeSecrets=0`、`RestoreResult.failedItems`） | 无 |
| I21 | 导航重排/改名/隐藏、核心锁定、脏退出 | PASS（模拟器/单测） | `SettingsToolsTests` + `ui-iphone-p6-settings`；`p6-05-navigation-editor.png` | 无 |
| I22 | 检查更新无网络重试、仅 iOS `.ipa` | PASS（模拟器/单测） | `SettingsToolsTests` + `ui-iphone-p6-settings`；`p6-06-about-update.png`（零 `.apk`） | 无 |
| I23 | 覆盖升级、异团队重签、中断幂等、撤销防复活 | PARTIAL（单测） | `LegacyMigrationTests` 6/6（`52509577814`） | 真机覆盖升级/签名团队对照 BLOCKED |
| I24 | Widget 无共享组/损坏快照/锁屏/登出清空 | PARTIAL（单测/静态） | `ReminderSchedulerTests` + `BUNDLE_VERIFY=OK`（`EXTENSION_COUNT=1`） | 真机 App Group 跨进程共享 BLOCKED |
| I25 | iPad 单栏→双栏→旋转、单详情保持 | PASS（模拟器） | `AdaptiveJourney` 1/1（`52387978898`）；`p2-ipad-01..05.png`、`p2-ipad-split.mp4` | 真机多窗口待验 |
| I26 | 浅深色、动态字号、减少动态/透明、VoiceOver | PARTIAL（模拟器） | 浅深色截图与系统导航栏已核验；`p2-iphone-07.png`、`p6-05.png` | 完整 VoiceOver/辅助大字/外接键盘待真机 |
| I27 | 无签名解包检查、白名单零越界、无旧引擎 | PASS（静态 CI） | `verify-scope.sh` `SCOPE_OK`；`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`） | 签名 entitlements 待真机 |

## 明确 BLOCKED 项（诚实声明，不得宣称通过）

1. **iOS 15 运行时**：`IOS15_RUNTIME_AVAILABLE=NO`（GitHub Actions `macos-26-intel` 仅提供 iOS `26.2`、`26.4.1`、`26.5`）。
2. **签名真机能力**：已签名 `.entitlements`、真机 Face ID/Touch ID、App Switcher 隐私缩略图、Keychain 实机持久化与跨版本迁移、App Group Widget 进程间共享、BGAppRefresh 真实唤醒、系统通知真实触达、真机 VoiceOver/外接键盘。
