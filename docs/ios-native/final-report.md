# SubsTracker iOS 原生重构 · P7 复审整改与终验报告（GO / NO-GO）

> **结论**：**CONDITIONAL / NOT READY FOR PRODUCTION（可继续内部预览与真机自签验收；R1–R4 代码与单测闭环已全部完成，但因 `0da86b9` 单 SHA `suite=all` 中 `P3`/`P5` 遇 Intel AX 卡死及真机/iOS 15 项 `BLOCKED`，暂不切换生产构建）**
> 严格遵守约束：**未合并 `main`、未打 Tag、未发布 Release、Android / 旧 Flutter / 旧 `ios/` 工程零改动、`OUTSIDE_WHITELIST=0`**。

## 1. R1–R4 复审逐项整改清单

| 编号 | 原缺陷 | 改动文件（相对 `ios-native/`） | 修复与验证结果 | 提交 / 证据 |
| --- | --- | --- | --- | --- |
| **R1**（I23） | `runIfNeeded` 未接入启动；`makeLive` 未传 `legacyRevoker`；迁移键名与 `LocalNotificationReconciler`/`NavigationPreferences` 不一致 | `Core/Storage/LegacyMigrationCoordinator.swift`, `Core/Network/SessionCoordinator.swift`, `App/Dependencies.swift`, `App/AppRoot.swift`, `App/Features/Settings/AccountView.swift`, `Tests/AppWiringRemediationTests.swift` | 键名对齐为 `<ns>.local_notifications_enabled` 与 `subs_native_nav_prefs_v1`；旧主题/导航/预设直转为真实 `NavigationPreferences` 且**原生优先不覆盖**；`makeLive` 仅正式包 ID 启用（Preview 严格隔离）；`performStartupSequence` 在恢复会话前先迁生物锁并处理暂锁延后；同一协调器作为 `legacyRevoker` 传入登出/删服/改密 | `ca8eecd` / `df0c0a1`；`AppWiringRemediationTests` R1 **2/2** + `LegacyMigrationTests` **6/6**（`52532422621`） |
| **R2**（I14） | `BackgroundRefreshManager` 未从 `AppDelegate` 启动入口注册，无错误/取消可测注入 | `Core/Services/BackgroundRefreshManager.swift`, `App/AppDelegate.swift`, `App/SubsTrackerNativeApp.swift`, `App/Dependencies.swift`, `App/AppRoot.swift`, `App/Features/Settings/LocalReminderView.swift`, `Tests/AppWiringRemediationTests.swift` | 抽象 `BackgroundTaskScheduling`/`BackgroundRefreshTaskHandle`；`AppDelegate` 启动通过 `AppDependencies.sharedLive` 注册一次；新增无界面 `performBackgroundRefreshCycle()`（检查开启/会话→拉取或快照回退→对账→续排）；区分「系统已接受请求」与实际唤醒；记录注册/提交错误，过期取消单次完成 | `ca8eecd` / `df0c0a1`；`testR2BackgroundRefreshRegistrationErrorsHeadlessCycleAndExpiration` **PASS**（`52532422621`） |
| **R3**（I12–I14） | `LocalNotificationReconciler` 调 `buildPlan` 时传空 `consumedOnceKeys`/`lastEmittedByIntervalKey`，同 ID 内容变更不更新，缺延迟切服回滚 | `Core/Services/LocalNotificationReconciler.swift`, `Core/Network/SessionCoordinator.swift`, `App/Dependencies.swift`, `App/Features/Settings/LocalReminderView.swift`, `Tests/AppWiringRemediationTests.swift` | 落地持久化台账 `reminder_ledger_v1`（严格区分 `scheduled`/`consumed`/`cancelled`/`failed`，仅过去时刻晋升 `consumed`）；真实 `reconcile` 传入历史去重；按 `contentHash` 刷新同 ID 通知；Actor 内 FIFO 串行 + 代次失效 + `await` 后回滚过期写入 | `ca8eecd` / `df0c0a1`；`testR3...` **2/2 PASS**（`52532422621`，未手动注入历史） |
| **R4**（I11） | `RenewSheet`/`SubscriptionEditor` 进入 `unknown` 后仍可重复点确认，关闭重开丢失未知警示 | `Core/Domain/WriteSubmissionGuard.swift`, `App/Features/Subscriptions/{RenewSheet,SubscriptionEditor,SubscriptionWorkspace,SubscriptionDetail,SubscriptionList,PaymentEditor}.swift`, `Tests/AppWiringRemediationTests.swift` | 新增 `RenewSubmissionGuard`/`SubscriptionSaveGuard`/`PendingUnknownWriteTracker`；未知结果时 UI 禁用确认且函数内部拒绝提交；保留草稿并提供「刷新核对」（续订核对付款 ID/到期日，新建仅比对新增 ID 与字段精确匹配，歧义持续锁定需显式弹窗解锁）；关重开延续锁定 | `ca8eecd` / `df0c0a1`；`testR4...` **2/2 PASS**（`52532422621`） |
| **I10** | 缺同导航栈连续链路测试 | `App/Features/Dashboard/DashboardView.swift`, `App/Dependencies.swift`, `UITests/DashboardLogsJourney.swift` | 动态计算 fixture 统计并在 `dataVersion` 变更时刷新 Dashboard；新增 `testDashboardDrilldownRenewEditDeletePaymentAndReturn`（钻取→续订→改付→删付→移出横幅→回仪表盘 `16/2→16/1`） | `df0c0a1` `52517810549` **274.85s 0 失败**；`p5-07..09.png` + `p5-i10-chained-journey.mp4` |
| **I17** | `p6-04` 截帧为加载菊花，缺失败态证据 | `App/Features/Settings/ChannelEditor.swift`, `App/Dependencies.swift`, `UITests/SettingsJourney.swift` | 新增 `channel_feedback_banner`/`channel_error_banner`；等待真实完成结果再截图；增加未配置 Webhook 试发失败检查并确认不改配置 | `0da86b9` `52532422621` **505.26s 0 失败**；`p6-04`（绿色成功）+ `p6-04b`（红色失败） |

## 2. 单 SHA 全量 CI（`suite=all`）汇总

- 目标 Run：[52532422621](https://github.com/Squarelan/SubsTracker-App/actions/runs/52532422621) · SHA：`0da86b9`（较 `df0c0a1` 仅修改 CI 超时参数，Swift 源码零差异） · `skipped=0`
- **通过 7/9**：
  - `Scope, Unit Tests & Preview Bundle`（**64/64 单测**，`BUNDLE_VERIFY=OK`，`FLUTTER_CHECK=CLEAN`，`EXTENSION_COUNT=1`）
  - `Auth, Offline & Lock`（26m17s）
  - `Browse, Filter & Switch`（22m52s）
  - `Cross-Server DeepLink`（21m44s，Attempt 2 通过）
  - `P4 Reminders, Notifications & Widget`（11m53s）
  - `P6 Settings & Tools`（24m43s，0 失败）
  - `iPad Simulator SplitView`（26m54s）
- **未收绿 2/9（诚实标注，非业务断言失败）**：
  - `P3 Write, Clone, Renew & Payments`：A1 遇 `XCTFuture Code=1000`；A2–A4 遇 Intel 模拟器 AX/动画卡死（`App animations complete notification not received`）。
  - `P5 Dashboard & Logs`：A1 模拟器瞬时丢失；A2 `XCTDaemonErrorDomain Code=18`；A3 未进 `test-without-building`；A4 卡死取消。**同源码 `df0c0a1`（`52517810549`）I10 连续链路已 274.85s 0 失败通过**。
- 完整 27 项五层矩阵见 [acceptance.md](acceptance.md)，进度表见 [progress.csv](progress.csv)。

## 3. 仍需后续环境补齐项（BLOCKED / 待办）

1. **CI 环境复跑**：在 Apple Silicon runner 或拆分为单用例短超时步骤后，补齐 `P3` 与 `P5` 在同一 SHA 上的终绿记录。
2. **iOS 15 运行时**：`IOS15_RUNTIME_AVAILABLE=NO`（低版本导航/表单/无 Charts 降级待验）。
3. **签名真机**：`.entitlements`、Face ID/Touch ID、App Switcher 隐私缩略图、App Group Widget 进程间共享、真实旧版覆盖升级与异团队重签、BGAppRefresh 实际唤醒、系统通知触达、弱网断连与 VoiceOver/外接键盘。
4. **性能采样**：1,000 条订阅 Instruments 滚动帧率采样。

## 4. 隔离与发布门禁核查

- `git diff --name-only origin/main...HEAD`：仅涉及 `ios-native/**`、`docs/ios-native/**`、`.github/workflows/ios-native-ci.yml`（`OUTSIDE_WHITELIST=0`）。
- 预览包身份：`dev.sqdevs.substracker.native.preview` / `group.dev.sqdevs.substracker.native.preview` / `substracker-preview`（未混入正式身份）。
- 回退策略保持不变：保留旧发布线，严禁回滚服务端交易；正式发版前需完成上述真机与 iOS 15 补验。
