# SubsTracker iOS 原生重构验收记录（第二轮 P7 复审整改后 · 五层证据矩阵）

> 严格执行 `SubsTracker-iOS-P7-Recheck-2.md` 口径：将证据明确拆分为**纯函数 / 仓储 / 应用装配 / 模拟器 UI / 真机**五层。无真机或无低版本运行时的项目诚实标为 **`BLOCKED` / `PARTIAL`**；**`fd7f392` 单 SHA `suite=all` CI（Run `52600949590`）已达成 `11/11 SUCCESS`**（含重跑记录透明披露，见下表）。

## 1. 单 SHA 全量 CI 结果（`suite=all` · Run `52600949590` · SHA `fd7f392`）

- 链接：[52600949590](https://github.com/Squarelan/SubsTracker-App/actions/runs/52600949590) · Commit：`fd7f392d1e9ec6860e68db3ccae4b0607e640617`
- Runner：`macos-26-intel`（`RUNNER_ARCH=x86_64`，macOS `26.7.3`，Xcode `26.6`，Simulator `iPhone 17 Pro / iOS 26.5` 及 iPad Simulator） · `skipped=0`（全部 11 个 Job 均通过）
- 注：已按复审建议尝试 `macos-26` 与 `macos-15` Apple Silicon（`arm64`）runner，因 GitHub 托管 arm64 容量受限（15 分钟超时未分配，见 [final-report.md](final-report.md) 第 3 节），故拆分 `P3`/`P5` 单方法用例并配齐 `simctl`/测试超时包装后在 `macos-26-intel` 完成同 SHA **11/11 全绿**。

| Job | 结论 | 尝试 / 耗时 | 实测日志 | 产物（本地已下载核验） |
| --- | --- | --- | --- | --- |
| `Scope, Unit Tests & Preview Bundle` | **SUCCESS** | A1 / 14m22s | **70/70** 单元测试零失败（32.500s）、`SCOPE_OK`、`BUNDLE_VERIFY=OK`、`BUILD SUCCEEDED` | `ios-native-unit-and-bundle` |
| `iPhone UI Tests (Auth, Offline & Lock)` | **SUCCESS** | A2 / 12m01s | `Executed 5 tests, 0 failures`（273.470s）；A1 为 `XCTDaemonErrorDomain Code=18` | `ios-native-ui-iphone-auth`（8 PNG + `iphone-auth-lock.mp4` 360.7s） |
| `iPhone UI Tests (Browse, Filter & Switch)` | **SUCCESS** | A2 / 15m26s | `Executed 2 tests, 0 failures`（279.717s）；A1 为 60m job 超时 | `ios-native-ui-iphone-browse`（11 PNG + `iphone-journey.mp4` 374.8s） |
| `iPhone UI Tests (Cross-Server DeepLink)` | **SUCCESS** | A1 / 24m06s | `Executed 3 tests, 1 failure (iter1), TEST EXECUTE SUCCEEDED`（517.559s，重试后通过） | `ios-native-ui-iphone-deeplink`（3 PNG + `iphone-deeplink.mp4` 798.2s） |
| `iPhone UI Tests (P3a Create, Edit & Dirty Guard)` | **SUCCESS** | A1 / 27m21s | `Executed 1 test, 0 failures`（459.113s） | `ios-native-ui-iphone-p3-create-edit`（4 PNG + `iphone-p3a-create-edit.mp4` 668.3s） |
| `iPhone UI Tests (P3b Clone, Renew, Payment & Delete)` | **SUCCESS** | A2 / 21m18s | `Executed 1 test, 0 failures`（278.178s）；A1 iter1 UI 查询超时 + iter2 1200s 包装器中断 | `ios-native-ui-iphone-p3-clone-renew`（5 PNG + `iphone-p3b-clone-renew.mp4` 501.0s） |
| `iPhone UI Tests (P4 Reminders, Notifications & Widget)` | **SUCCESS** | A1 / 24m46s | `Executed 1 test, 0 failures`（256.757s） | `ios-native-ui-iphone-p4-reminders`（6 PNG + `iphone-p4-reminders.mp4` 434.5s） |
| `iPhone UI Tests (P5a Dashboard Charts & Logs)` | **SUCCESS** | A3 / 21m59s | `Executed 1 test, 0 failures`（165.294s）；A1/A2 均为 `XCTDaemonErrorDomain Code=18` | `ios-native-ui-iphone-p5-dashboard-logs`（6 PNG + `iphone-p5a-dashboard-logs.mp4` 380.8s） |
| `iPhone UI Tests (P5b I10 Drilldown Renew-Edit-Delete-Return)` | **SUCCESS** | A1 / 19m57s | `Executed 1 test, 0 failures`（304.615s） | `ios-native-ui-iphone-p5-i10-chained`（3 PNG + `iphone-p5b-i10-chained.mp4` 550.1s） |
| `iPhone UI Tests (P6 Settings & Tools)` | **SUCCESS** | A2 / 15m31s | `Executed 1 test, 0 failures`（198.501s）；A1 iter2 已 PASS 后收尾写 xcresult 触发 1200s 中断 | `ios-native-ui-iphone-p6-settings`（7 PNG 含 `p6-04b` + `iphone-p6-settings.mp4` 378.0s） |
| `iPad Simulator SplitView UI Tests & Recording` | **SUCCESS** | A1 / 15m14s | `Executed 1 test, 0 failures`（102.231s） | `ios-native-ui-ipad`（5 PNG + `ipad-split.mp4` 343.7s） |

## 2. 单元测试汇总（70/70 PASSED，0 Failures，CI `52600949590`）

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
| `AppWiringRemediationTests` | 13 | R1（2）、R2（1）、R3（2）、R4 基础（2）+ **第二轮新增 6 组回归**：前后台连续刷新（无重登）、慢后台不覆盖前台 Widget/提醒、同秒多 Scene 并发 + `DashboardStore` + 切服/登出隔离（`AsyncGate` 确定性时序）、续订外部修改/不同付款拒认与延迟确认、部分字段（`notes`/`isActive`/`autoRenew`/`reminderRules`）编辑防误判、新建/克隆关重开追踪隔离 |

## 3. 五层证据 27 项验收矩阵（`I01`–`I27`）

状态说明：`PASS` = 适用层均已验证且无缺口；`PARTIAL` = 核心层已测通，但仍缺性能实测或真机/iOS 15 项；`BLOCKED` = 当前环境不具备条件。

| 编号 | 验收主题 | 总状态 | 纯函数 | 仓储 | 应用装配 | 模拟器 UI | 真机 | 证据与阻塞 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| I01 | 首装离线、非法地址、错密、成功登录 | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392` A2） | BLOCKED | `Auth` UI SUCCESS（5/5）；`p2-login-01..04.png` |
| I02 | 并发临期请求单飞续签、改密/退出 | PARTIAL | PASS | PASS | PASS | NOT RUN | BLOCKED | `SessionIsolationTests` 13/13；真机 Keychain 待验 |
| I03 | A/B 同 ID 慢回包切服隔离、前后台单调票据 | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392`） | BLOCKED | `BootstrapPersistenceTests` 4/4 + 第二轮单调票据回归 3/3；`Browse` & `DeepLink` UI |
| I04 | 锁屏深链取消/重试/确认跨服 | PARTIAL | PASS | N/A | PASS | PASS（`fd7f392` A1 iter2） | BLOCKED | `DeepLink` UI SUCCESS；真机 Face ID BLOCKED |
| I05 | 搜索/筛选/排序/返回状态恢复 | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392` A2） | BLOCKED | `Browse` UI SUCCESS（2/2）；`p2-iphone-03/03b.png` |
| I06 | 1,000 条滚动性能、跨日重算、时区切换 | PARTIAL | PASS | PASS | N/A | PARTIAL | BLOCKED | 投影缓存单测通过；1,000 条 Instruments 未执行 |
| I07 | 新建/编辑/克隆、脏表单保护 | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392` P3a/P3b） | BLOCKED | `P3a` A1（459.1s）+ `P3b` A2（278.2s）0 失败；`p3-01..09.png` |
| I08 | 算式、空/0/负数、除零、多币种 | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392`） | BLOCKED | `SubscriptionWriteTests` 4/4；`p3-01/05/08.png` |
| I09 | 月末/闰年/农历 1900–2100/UTC 边界 | PASS（纯函数） | PASS | N/A | N/A | N/A | N/A | `SubscriptionWriteTests`（`LunarCalendar` 对照） |
| I10 | 仪表盘钻取 → 续订 → 改付 → 删付 → 返回 | PASS（不含真机） | N/A | PASS | PASS | PASS（`fd7f392` A1） | BLOCKED | `P5b` `testDashboardDrilldownRenewEditDeletePaymentAndReturn` 304.615s 0 失败；`p5-07..09.png` + `iphone-p5b-i10-chained.mp4` |
| I11 | 续订/新建/克隆/编辑未知结果禁重发与读回核对（R4 加固） | **PARTIAL** | PASS | PASS | PASS | PASS（正常路径 `fd7f392`） | BLOCKED | 第二轮 R4 全套单测（外部修改拒认/16 字段归一化/禁单次未变自动解锁/新建克隆关重开阻断）全绿；真实弱网断连待真机验 |
| I12 | 提醒规则 `once`/`every_hour`/台账去重（R3） | **PARTIAL** | PASS | N/A | PASS | PASS（`fd7f392` A1） | BLOCKED | `P4` UI SUCCESS（256.8s）+ R3 真实 `reconcile` 台账单测；真机系统送达回执不可观测 |
| I13 | 夏令时跳过/回拨、长周期、60 条上限 | PASS（不含真机） | PASS | N/A | PASS | PASS（`fd7f392` A1） | BLOCKED | `ReminderSchedulerTests` 7/7 + `SettingsToolsTests` DST |
| I14 | 本地通知启停、后台续排入口（R2） | **PARTIAL** | PASS | N/A | PASS | PASS（`fd7f392` A1） | BLOCKED | R2 `AppDelegate` 启动注册/无头周期/取消/过期 + 慢后台不覆盖前台回归单测通过；真机 BGAppRefresh/权限弹窗/送达 BLOCKED |
| I15 | 仪表盘图表、缺汇率降级、iOS 15 回退 | PARTIAL | PASS | PASS | PASS | PASS（`fd7f392` A3） | BLOCKED | `P5a` UI SUCCESS（165.3s）+ `DashboardLogsTests` 5/5；iOS 15 无 Charts 运行时 BLOCKED |
| I16 | 日志分页/筛选取消旧页/复制脱敏 | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392` A3） | BLOCKED | `P5a` UI SUCCESS（165.3s，0 失败）；`p5-04..06.png` |
| I17 | 11 渠道 32 字段 14 密钥、试发成败反馈 | PASS（不含真机外发） | PASS | PASS | PASS | PASS（`fd7f392` A2） | BLOCKED（禁群发） | `P6` UI SUCCESS（198.5s，0 失败）；`p6-03/04/04b.png` |
| I18 | 改密轮换、MCP 示例/复制确认、第三方 API | PASS（单测） | PASS | PASS | PASS | NOT RUN | BLOCKED | `SettingsToolsTests`（`MCP_API_TOKEN`、`streamable-http`）+ 改密撤销接线 |
| I19 | 导入 5 MiB 边界、UTF-8/JSON、切服作废 | PASS（单测） | PASS | PASS | PASS | NOT RUN | BLOCKED | `SettingsToolsTests`（`5 MiB + 1` 解码前阻断）；真机文件选择器待验 |
| I20 | 导出默认无密钥、恢复计数与失败项 | PASS（单测） | PASS | PASS | PASS | NOT RUN | BLOCKED | `SettingsToolsTests` |
| I21 | 导航重排/改名/隐藏、核心锁定、脏退出 | PASS（不含真机） | PASS | N/A | PASS | PASS（`fd7f392` A2） | BLOCKED | `P6` UI SUCCESS（198.5s）；`p6-05-navigation-editor.png` |
| I22 | 检查更新无网络重试、仅 iOS `.ipa` | PASS（不含真机） | PASS | PASS | PASS | PASS（`fd7f392` A2） | BLOCKED | `P6` UI SUCCESS（198.5s）；`p6-06-about-update.png`（零 `.apk`） |
| I23 | 旧版迁移、键名对齐、撤销防复活（R1） | **PARTIAL** | PASS | PASS | PASS | N/A（隔离） | BLOCKED | `AppWiringRemediationTests` R1 2/2 + `LegacyMigrationTests` 6/6；真实覆盖升级/异团队重签 BLOCKED |
| I24 | Widget 无共享组/损坏快照/锁屏/登出清空 | PARTIAL | PASS | N/A | PASS | PARTIAL | BLOCKED | `ReminderSchedulerTests` + `EXTENSION_COUNT=1`；真机 App Group 跨进程共享 BLOCKED |
| I25 | iPad 基线单栏→双栏→旋转、单详情保持 | PARTIAL | N/A | N/A | PASS | PASS（`fd7f392` A1） | BLOCKED | `iPad` SplitView SUCCESS（102.2s）；**仅基线适配，不等同 P8 iPadOS 全页面优化** |
| I26 | 浅深色、动态字号、减少动态/透明、VoiceOver | PARTIAL | N/A | N/A | PASS | PARTIAL | BLOCKED | 浅深色截图与系统导航栏已核验；完整 VoiceOver/辅助大字/外接键盘待真机 |
| I27 | 无签名解包、白名单零越界、无旧引擎 | PASS（静态） | N/A | N/A | N/A | N/A | BLOCKED（待签名） | `SCOPE_OK`、`BUNDLE_VERIFY=OK`、`FLUTTER_CHECK=CLEAN`；已签名 `.entitlements` 待真机 |

## 4. 明确 `BLOCKED` / 未验证环境项

1. **iOS 15 运行时**：GitHub Actions `macos-26-intel` 仅提供 iOS 26.x（`IOS15_RUNTIME_AVAILABLE=NO`）。
2. **签名真机能力**：已签名 `.entitlements`、真机 Face ID/Touch ID、App Switcher 隐私缩略图、App Group Widget 进程间共享、真实旧版 IPA 覆盖升级与异团队重签、BGAppRefresh 真实唤醒、系统通知真实送达与回执、真机 VoiceOver/辅助大字/外接键盘、真实弱网断连验证。
3. **性能基准**：1,000 条订阅 Instruments 滚动帧率采样尚未执行。
4. **后续独立阶段**：**P8 iPadOS 全页面专项优化**（当前 `iPad` 通过仅代表基线 `AdaptiveJourney`）。
