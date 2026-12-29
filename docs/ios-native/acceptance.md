# SubsTracker iOS 原生重构验收记录（P7 复审整改后 · 五层证据矩阵）

> 严格执行 `SubsTracker-iOS-P7-Review.md` 口径：将证据明确拆分为**纯函数 / 仓储 / 应用装配 / 模拟器 UI / 真机**五层。无真机或无低版本运行时的项目诚实标为 **`BLOCKED` / `PARTIAL`**；`0da86b9` 单 SHA `suite=all` CI 为 **`7/9 SUCCESS + 2/9 CANCELLED（Intel AX/模拟器卡死，零断言失败）`**，**不宣称 9/9 全绿**。

## 1. 单 SHA 全量 CI 结果（`suite=all` · Run `52532422621` · SHA `0da86b9`）

- 链接：[52532422621](https://github.com/Squarelan/SubsTracker-App/actions/runs/52532422621) · Runner：`macos-26-intel`（Xcode 26.6，iOS 26.5 Simulator） · `skipped=0`（全部 9 个 Job 均已调度）
- 代码一致性：`0da86b9` 较 `df0c0a1` 仅调整 `.github/workflows/ios-native-ci.yml` 超时参数，Swift 源码 100% 相同。

| Job | 最终结论 | 耗时 / 尝试 | 说明（含重试记录） |
| --- | --- | --- | --- |
| `Scope, Unit Tests & Preview Bundle` | **SUCCESS** | 21m27s（A1） | **64/64** 单元测试零失败（14.14s，含 `AppWiringRemediationTests` 7/7）、`SCOPE_OK`、`BUNDLE_VERIFY=OK`、`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1` |
| `iPhone UI Tests (Auth, Offline & Lock)` | **SUCCESS** | 26m17s（A1） | 一次通过 |
| `iPhone UI Tests (Browse, Filter & Switch)` | **SUCCESS** | 22m52s（A1） | 一次通过 |
| `iPhone UI Tests (Cross-Server DeepLink)` | **SUCCESS** | 21m44s（A2） | A1 遇 `Timed out while evaluating UI query`；A2 通过 |
| `iPhone UI Tests (P4 Reminders, Notifications & Widget)` | **SUCCESS** | 11m53s（A1） | 一次通过 |
| `iPhone UI Tests (P6 Settings & Tools)` | **SUCCESS** | 24m43s（A1） | 505.26s 0 失败；全部 7 张截图（含 `p6-04` 绿色成功与 `p6-04b` 红色失败）+ 录屏 769.3s |
| `iPad Simulator SplitView UI Tests & Recording` | **SUCCESS** | 26m54s（A1） | 一次通过 |
| `iPhone UI Tests (P3 Write, Clone, Renew & Payments)` | **CANCELLED** | A1 失败 / A2–A4 超时 | A1 `XCTFuture Code=1000`（零用例）；A2/A3/A4 均在 Intel 模拟器内遇 AX/动画卡死（`App animations complete notification not received` / `Timed out while evaluating UI query`），未见业务断言失败；前序 `52398573257`（`7b5c154`）2/2 通过 |
| `iPhone UI Tests (P5 Dashboard & Logs)` | **CANCELLED** | A1–A4 均环境失败 | A1 模拟器瞬时丢失；A2 `XCTDaemonErrorDomain Code=18`（零用例）；A3 未进 `test-without-building`；A4 卡在模拟运行超 46m 后主动取消。**同 Swift 源码 `df0c0a1`（`52517810549`）中新增 I10 连续链路一次 274.85s 0 失败通过** |

### 分阶段历史证据保留

- `52517810549`（`df0c0a1`，与 `0da86b9` Swift 源码完全一致）：64/64 单测、`iPad` 187.8s 通过、`Browse` iter2 通过、**I10 连续链路 274.85s 0 失败通过**（`p5-07..09.png`）、I17 成败横幅实拍通过（后因旧 40m/600s 限时取消）。
- `52509577814`（`4fd8df6`）：57/57 单测、`BUNDLE_VERIFY=OK`（仅 unit）。
- `52505024967`（`38a7cb6`）：51/51 单测、`P6` iter2 357.6s 通过。
- `52411799688`（`badc48f`）：44/44 单测、`P5` 原旅程通过。
- `52398573257`（`7b5c154`）：44/44 单测、`P3` 2/2 通过、`P4` 1/1 通过。

## 2. 单元测试汇总（64/64 PASSED，0 Failures，CI `52532422621`）

| 测试套件 | 数量 | 覆盖范围 |
| --- | --- | --- |
| `ProjectSmokeTests` | 5 | 工程结构、身份隔离、契约目录 |
| `BootstrapPersistenceTests` | 4 | 慢 1/快 2 串行落盘、注销清缓存、移除重登、A→B→A 同 ID |
| `SessionIsolationTests` | 13 | 单飞续签、旧 401 忽略、登录竞态、Keychain 回滚、锁屏 5s 规则 |
| `SubscriptionBrowseTests` | 6 | 列表投影、筛选/排序、混币保护 |
| `SubscriptionWriteTests` | 4 | `ExprParser`、`LunarCalendar`、`SubscriptionDraft`、9 个写接口 |
| `ReminderSchedulerTests` | 7 | 排程器 1:1 语义、60 条上限、对账器、Widget 快照 |
| `DashboardLogsTests` | 5 | Dashboard 解码、游标分页去重、`LogRedactor` 脱敏 |
| `SettingsToolsTests` | 7 | 11 渠道 32 字段 14 密钥（`MCP_API_TOKEN`）、5 MiB 预检、DST、`.ipa` 更新、导航锁定、配置轮换/恢复 |
| `LegacyMigrationTests` | 6 | 全新安装、同签名幂等迁移、异签名重登、Keychain 暂锁延后、中断重启幂等、损坏缓存丢弃与撤销防复活 |
| `AppWiringRemediationTests` | 7 | **R1** `AppDependencies.makeConfigured` 启动迁移/正式键回读/原生优先/Preview 隔离/暂锁延后/登出撤销（2）；**R2** `AppDelegate` 启动注册/无头周期/错误/取消/过期（1）；**R3** 真实 `reconcile` 台账 `once`/`every_hour`/内容变更/延迟切服回滚（2）；**R4** 续订/新建未知结果禁重发/关重开保留/读回核对/歧义阻止（2） |

## 3. 五层证据 27 项验收矩阵（`I01`–`I27`）

状态说明：`PASS` = 适用层均已验证且无缺口；`PARTIAL` = 核心层已测通，但仍缺独立 UI 复跑、性能实测或真机/iOS 15 项；`BLOCKED` = 当前环境不具备条件。

| 编号 | 验收主题 | 总状态 | 纯函数 | 仓储 | 应用装配 | 模拟器 UI | 真机 | 证据与阻塞 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| I01 | 首装离线、非法地址、错密、成功登录 | PASS（不含真机） | PASS | PASS | PASS | PASS（`0da86b9`） | BLOCKED | `Auth` UI SUCCESS；`p2-login-01..04.png` |
| I02 | 并发临期请求单飞续签、改密/退出 | PARTIAL | PASS | PASS | PASS | NOT RUN | BLOCKED | `SessionIsolationTests` 13/13；真机 Keychain 待验 |
| I03 | A/B 同 ID 慢回包切服隔离 | PASS（不含真机） | PASS | PASS | PASS | PASS（`0da86b9`） | BLOCKED | `BootstrapPersistenceTests` 4/4；`p2-iphone-server-switch.mp4` 10fps 30 帧 |
| I04 | 锁屏深链取消/重试/确认跨服 | PARTIAL | PASS | N/A | PASS | PASS（`0da86b9`） | BLOCKED | `DeepLink` UI SUCCESS（A2）；真机 Face ID BLOCKED |
| I05 | 搜索/筛选/排序/返回状态恢复 | PASS（不含真机） | PASS | PASS | PASS | PASS（`0da86b9`） | BLOCKED | `Browse` UI SUCCESS；`p2-iphone-03/03b.png` |
| I06 | 1,000 条滚动性能、跨日重算、时区切换 | PARTIAL | PASS | PASS | N/A | PARTIAL | BLOCKED | 投影缓存单测通过；1,000 条 Instruments 未执行 |
| I07 | 新建/编辑/克隆、脏表单保护 | PARTIAL | PASS | PASS | PASS | 前序 PASS | BLOCKED | 前序 `52398573257` 2/2 通过；R4 后 `0da86b9` P3 UI 遇 Intel AX 卡死 |
| I08 | 算式、空/0/负数、除零、多币种 | PASS（不含真机） | PASS | PASS | PASS | 前序 PASS | BLOCKED | `SubscriptionWriteTests` 4/4；`p3-01/05/08.png` |
| I09 | 月末/闰年/农历 1900–2100/UTC 边界 | PASS（纯函数） | PASS | N/A | N/A | N/A | N/A | `SubscriptionWriteTests`（`LunarCalendar` 对照） |
| I10 | 仪表盘钻取 → 续订 → 改付 → 删付 → 返回 | PASS（同源码 `df0c0a1`） | N/A | PASS | PASS | PASS（`52517810549`） | BLOCKED | `testDashboardDrilldownRenewEditDeletePaymentAndReturn` 274.85s 0 失败；`p5-07..09.png` + `p5-i10-chained-journey.mp4` |
| I11 | 续订/新建未知结果禁重发与读回核对（R4） | **PARTIAL** | PASS | PASS | PASS | PARTIAL | BLOCKED | `AppWiringRemediationTests` R4 2/2（单次 POST/关重开/读回/歧义阻断）；真实弱网断连与 `0da86b9` P3 UI 待验 |
| I12 | 提醒规则 `once`/`every_hour`/台账去重（R3） | **PARTIAL** | PASS | N/A | PASS | PASS（`0da86b9`） | BLOCKED | `P4` UI SUCCESS + R3 真实 `reconcile` 台账单测通过；真机系统送达回执不可观测（时间推定） |
| I13 | 夏令时跳过/回拨、长周期、60 条上限 | PASS（不含真机） | PASS | N/A | PASS | PASS（`0da86b9`） | BLOCKED | `ReminderSchedulerTests` 7/7 + `SettingsToolsTests` DST |
| I14 | 本地通知启停、后台续排入口（R2） | **PARTIAL** | PASS | PASS | PASS | PASS（`0da86b9`） | BLOCKED | R2 `AppDelegate` 启动注册/无头周期/取消/过期单测通过 + `P4` UI SUCCESS；真机 BGAppRefresh 实际唤醒/权限弹窗/送达 BLOCKED |
| I15 | 仪表盘图表、缺汇率降级、iOS 15 回退 | PARTIAL | PASS | PASS | PASS | PARTIAL | BLOCKED | `DashboardLogsTests` 5/5；`p5-01..03.png`；iOS 15 无 Charts 运行时 BLOCKED |
| I16 | 日志分页/筛选取消旧页/复制脱敏 | PARTIAL | PASS | PASS | PASS | 前序 PASS | BLOCKED | `DashboardLogsTests` 5/5 + 前序 `52411799688`；`0da86b9` P5 UI 卡死待复跑 |
| I17 | 11 渠道 32 字段 14 密钥、试发成败反馈 | PASS（不含真机外发） | PASS | PASS | PASS | PASS（`0da86b9`） | BLOCKED（禁群发） | `P6` UI SUCCESS（505.26s，0 失败）；`p6-03/04/04b.png`（绿色成功无转圈 + 红色失败未改配置） |
| I18 | 改密轮换、MCP 示例/复制确认、第三方 API | PASS（单测） | PASS | PASS | PASS | NOT RUN | BLOCKED | `SettingsToolsTests`（`MCP_API_TOKEN`、`streamable-http`）+ 改密撤销接线 |
| I19 | 导入 5 MiB 边界、UTF-8/JSON、切服作废 | PASS（单测） | PASS | PASS | PASS | NOT RUN | BLOCKED | `SettingsToolsTests`（`5 MiB + 1` 解码前阻断）；真机文件选择器待验 |
| I20 | 导出默认无密钥、恢复计数与失败项 | PASS（单测） | PASS | PASS | PASS | NOT RUN | BLOCKED | `SettingsToolsTests` |
| I21 | 导航重排/改名/隐藏、核心锁定、脏退出 | PASS（不含真机） | PASS | N/A | PASS | PASS（`0da86b9`） | BLOCKED | `P6` UI SUCCESS；`p6-05-navigation-editor.png` |
| I22 | 检查更新无网络重试、仅 iOS `.ipa` | PASS（不含真机） | PASS | PASS | PASS | PASS（`0da86b9`） | BLOCKED | `P6` UI SUCCESS；`p6-06-about-update.png`（零 `.apk`） |
| I23 | 旧版迁移、键名对齐、撤销防复活（R1） | **PARTIAL** | PASS | PASS | PASS | N/A（隔离） | BLOCKED | `AppWiringRemediationTests` R1 2/2 + `LegacyMigrationTests` 6/6（经 `AppDependencies.makeConfigured` + `performStartupSequence`）；真实覆盖升级/异团队重签 BLOCKED |
| I24 | Widget 无共享组/损坏快照/锁屏/登出清空 | PARTIAL | PASS | N/A | PASS | PARTIAL | BLOCKED | `ReminderSchedulerTests` + `EXTENSION_COUNT=1`；真机 App Group 跨进程共享 BLOCKED |
| I25 | iPad 单栏→双栏→旋转、单详情保持 | PARTIAL | N/A | N/A | PASS | PASS（`0da86b9`） | BLOCKED | `iPad` SplitView SUCCESS（26m54s）；真机多窗口待验 |
| I26 | 浅深色、动态字号、减少动态/透明、VoiceOver | PARTIAL | N/A | N/A | PASS | PARTIAL | BLOCKED | 浅深色截图与系统导航栏已核验；完整 VoiceOver/辅助大字/外接键盘待真机 |
| I27 | 无签名解包、白名单零越界、无旧引擎 | PASS（静态） | N/A | N/A | N/A | N/A | BLOCKED（待签名） | `SCOPE_OK`、`BUNDLE_VERIFY=OK`、`FLUTTER_CHECK=CLEAN`；已签名 `.entitlements` 待真机 |

## 4. 明确 `BLOCKED` / 未验证环境项

1. **iOS 15 运行时**：GitHub Actions `macos-26-intel` 仅提供 iOS `26.2`、`26.4.1`、`26.5`（`IOS15_RUNTIME_AVAILABLE=NO`）。
2. **签名真机能力**：已签名 `.entitlements`、真机 Face ID/Touch ID、App Switcher 隐私缩略图、App Group Widget 进程间共享、真实旧版 IPA 覆盖升级与异团队重签、BGAppRefresh 真实唤醒、系统通知真实送达与回执、真机 VoiceOver/辅助大字/外接键盘、真实弱网断连验证。
3. **CI 遗留环境问题**：`0da86b9` 单 SHA `suite=all` 中 `P3` 与 `P5` 因 Intel 模拟器 AX/动画卡死未收绿（无业务断言失败），建议后续在 Apple Silicon runner 或拆分单用例 + 短超时后补跑。
4. **性能基准**：1,000 条订阅 Instruments 滚动帧率采样尚未执行。
