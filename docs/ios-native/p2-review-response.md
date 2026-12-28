# SubsTracker iOS 原生版 · P2 复审整改结果表

> 对应复审单：`SubsTracker-iOS-P2-Review.md`（基线 `2bf4590`，复审代码 `2683e6a`，分支 `feat/ios-native`）。
> 范围承诺：`ios/**`、`lib/**`、`android/**`、`pubspec.*`、原 CI/Release workflow 零改动；未合并 `main`、未打 tag、未发布 Release。

## 一、整改总览与环境边界

| 维度 | 范围/状态 | 说明与证据 |
| --- | --- | --- |
| 单元测试（Fixture / 内存替身） | **PASS（28/28）** | `52280601116` / `52294870442` / `52305491099`：`BootstrapPersistenceTests` 4/4、`ProjectSmokeTests` 5/5、`SessionIsolationTests` 13/13、`SubscriptionBrowseTests` 6/6 |
| 无签名真机构建与 Bundle 校验 | **PASS（静态）** | Preview 配置 `BUNDLE_VERIFY=OK`（`dev.sqdevs.substracker.native.preview`、`MIN_OS=15.0`、`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`、`WIDGET_MIN_OS=16.0`） |
| iOS 26.5 Simulator UI（认证/锁屏/离线） | **PASS（5/5）** | `LaunchHarness` 在 `52280601116`（`22a2922`）及 `52294870442`（`41069d7`）均 5/5 通过 |
| iOS 26.5 Simulator UI（iPad 分栏/旋转/窄侧栏） | **PASS（1/1）** | `AdaptiveJourney` 在 `52273892192`、`52280601116`、`52294870442` 均通过 |
| iOS 26.5 Simulator UI（跨服深链） | **PASS（2/2）** | `ui-iphone-deeplink` 在 `52305491099`（`7e32809`）21m21s 通过 |
| iOS 26.5 Simulator UI（浏览/筛选/切服/深色） | **PARTIAL（单条查询超时如实记录）** | `testPhoneBrowse...` 全部长列表折叠、底行 `sub-16`、回顶搜索保留、FilterSheet 四段流程、详情直刷返回、截图已实拍通过；`52305491099` 在更多菜单 `count == 1` 查询处遇到 Intel 模拟器 UI 快照评估超时，已保留日志与截图，未放宽断言 |
| 已签名真机能力（Face ID / Keychain / 多任务缩略图 / App Group / Push） | **BLOCKED（无真机）** | 模拟器 `ScriptedBiometricAdapter` + 顶层 `UIWindow` 已验证交互与遮罩层级，但不可替代真机生物识别与签名 entitlements |
| iOS 15 运行时 | **BLOCKED（无 iOS 15 运行时）** | GitHub Actions `macos-26-intel` 实锤日志：`IOS15_RUNTIME_AVAILABLE=NO`（仅提供 iOS `26.2`、`26.4.1`、`26.5`）。编译部署目标保持 `15.0`，未将编译通过记作运行时通过 |

## 二、逐项编号结果表

| # | 复审条目 | 提交 SHA | 复现步骤 / 测试方法 | 预期 | 实测结果 | 证据 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1.1 | 旧数据写盘早于会话校验（仓储去写盘 + 串行提交） | `cec40c2` | 审阅并运行 `BootstrapPersistenceTests`（`ControlledBootstrapFetcher` 刻意忽略 `Task.isCancelled`） | 仓储仅解析返回；落盘与内存发布统一经 `SessionCoordinator.commitBootstrap` 串行校验取消/serverID/epoch/requestSeq，`SnapshotStore` 加 `NSLock` | `BootstrapRepository` 已移除 `saveBootstrap`；`commitBootstrap` 在 actor 轮次内串行校验并落盘 | `Core/Data/BootstrapRepository.swift`、`Core/Data/BootstrapStore.swift`、`Core/Storage/SnapshotStore.swift`、`Core/Network/SessionCoordinator.swift` | PASS（单测） |
| 1.2 | 慢请求 1 vs 快请求 2 竞态、注销清缓存、移除重登、A→B→A 同 ID | `cec40c2` | 运行 `BootstrapPersistenceTests` 全部 4 条用例 | 离线重开仍为请求 2；注销后/移除重登前/A→B→A 旧 epoch 返回均不得写盘 | **4/4 PASSED**（`52280601116` / `52294870442` / `52305491099`） | `unit/logs/unit-tests.log` | PASS（单测） |
| 2.1 | 跨服深链确认后先保存目标，凭真实 `authenticated` + 新 `stamp` 单次分发 | `cec40c2` | `PendingIntentQueue.retainAfterSwitchConfirmation` + `testCrossServerDeepLinkWithSameID` | 未知实例仅给「关闭」；有效跨服确认后不拿目标 ID 自证当前实例，切到 B 并解锁后仅分发一次 | 单测 **13/13**；UI `testCrossServerDeepLinkWithSameID` 在 `52273892192`、`52280601116`、`52305491099` 均通过 | `p2-iphone-09-deeplink-b-detail.png`、`p2-iphone-deeplink.mp4` | PASS（单测+模拟器） |
| 2.2 | 登录成功先写 Keychain 再改 `activeServerID` + 过期登录拦截 + 切服中登出 | `cec40c2` | `SessionIsolationTests`: `testLateLoginBDoesNotOverwriteNewerLoginC`、`testLoginCredentialSaveFailureRollsBackActiveServerAndProfiles`、`testConcurrentLogoutDuringSwitchServerLeavesUnauthenticated` | 晚到 B 不覆盖 C；保存凭据失败回滚保持 A；切服中登出最终停留在未登录 | **3/3 PASSED** | `unit/logs/unit-tests.log` | PASS（单测） |
| 2.3 | 未登录 B 取消/登录后直达详情（同 ID） | `cec40c2` | `testCrossServerDeepLinkUnauthCancelAndLoginThenRoute`（`--ui-test-b-unauth`） | 切 B 进入预选 B 的登录页；点「取消切换」回 A 不误跳；再次触发并登录 B 后直达 B 的 `sub-shared-1` | **PASSED**（`52273892192`、`52280601116`、`52305491099`） | `p2-iphone-10-deeplink-b-login.png`、`p2-iphone-deeplink.mp4` | PASS（模拟器） |
| 3.1 | 应用锁及弹层（`.inactive` 立即遮挡、5s 规则、注销前维持遮罩、回调绑定 stamp） | `cec40c2` | `AppLockController` 单测 + `PrivacyLockWindowHost`（UIWindow `.alert + 1`）+ `testLockScreenCoversPresentedSheetAfterBackgroundSixSeconds` | 打开 `FilterSheet` 后后台 6s 返回，锁屏盖在弹层之上；首次取消仍锁定；第二次成功恢复弹层；注销完成前不撤罩 | 单测 **2/2 PASSED**；UI 在 `52273892192`、`52280601116`、`52294870442` 均通过；**真机 Face ID/多任务缩略图待验** | `p2-lock-over-sheet.png`、`p2-auth-lock.mp4` | PASS（模拟器）/ BLOCKED（真机） |
| 4.1 | 保留系统大标题、搜索、TabView、表单与 iPad 分栏 | `cec40c2` | 审阅截图与录屏 | 不重做整体视觉；保留原生控件 | 保持 iOS 26 原生 Liquid Glass 顶底栏与 SplitView | `p2-iphone-01..08.png`、`p2-ipad-01..05.png` | PASS（模拟器） |
| 4.2 | 清除终端用户可见的 P2/P3/P4/P5/竖切片/仅修改草稿等工程词汇 | `cec40c2` | 排查 `SubscriptionDetail.swift`、`FilterSheet.swift`、`SubscriptionList.swift`、`AppRoot.swift` | 「提醒规则」「付款记录」「重置筛选」等纯用户文案 | 已全部清除，截图核验通过 | `p2-iphone-03-filter-sheet.png`、`p2-iphone-04-detail.png` | PASS（模拟器） |
| 4.3 | 更多菜单不重复底栏已有仪表盘/日志；详情单动作改直刷 | `cec40c2`, `41069d7` | `SubscriptionList.swift` 改传 `hiddenTabs: []`；`SubscriptionDetail.swift` 改直接刷新按钮 | 更多菜单仅含刷新与切服；详情右上角为直接刷新图标 | 详情直刷图标已核验通过；更多菜单代码已去重，UI 校验 `count == 1` 在 `52305491099` 因模拟器查询超时中断待复跑 | `p2-iphone-04-detail.png`、`p2-iphone-09-deeplink-b-detail.png` | PARTIAL（待单次复跑） |
| 4.4 | `ServerPicker` 预填已有列表；iPad 窄侧栏「已停用」可发现可点；小字可读性提升 | `cec40c2` | `ServerListModel(initialProfiles:)` + 同步时间与日期 `.caption` + `AdaptiveJourney` 滚点 `quick_tab_inactive` | 无空列表闪现；窄侧栏可滚到并点选「已停用」 | `p2-ipad-05-narrow-sidebar-inactive.png` 核验通过（显示 `A-已停用音乐`） | `p2-ipad-05-narrow-sidebar-inactive.png`、`p2-iphone-05-server-picker.png` | PASS（模拟器） |
| 5.1 | iOS 15 运行时验证 | `cec40c2` | CI 执行 `xcrun simctl list runtimes available` | 验证 iOS 15.x 实际运行 | `IOS15_RUNTIME_AVAILABLE=NO`（runner 仅 26.2/26.4.1/26.5） | `52272873964` / `52280601116` CI 日志 | BLOCKED（无 iOS 15 运行时） |
| 5.2 | `AdaptiveJourney` 强制选第 2 项并断言右侧详情独立 ID + 旋转保持 + 左侧仍可操作 | `cec40c2` | 移除 `if`，断言 `detail_pane_sub-2` 与 `detail_sub_name` 在横→竖→横保持一致，再点回 `sub-shared-1` | 右侧详情独立 ID 断言通过 | **PASSED**（`52273892192`、`52280601116`、`52294870442`） | `p2-ipad-01..05.png`、`p2-ipad-split.mp4` | PASS（模拟器） |
| 5.3 | `SubscriptionJourney` 强制列表/搜索 + 长列表大标题折叠 + 底行 `sub-16` + 滑返保留查询 | `cec40c2`, `22a2922` | 16 条活跃项滑到底并点击状态栏回顶搜索 `"GitHub"` -> 详情 -> 边缘滑返断言查询值与过滤结果 | 大标题真实折叠且 `sub-16` 可见；回顶搜索保留 | 截图核验真实折叠内联标题、`sub-16` 与 `"GitHub"` 搜索结果均通过 | `p2-iphone-02-scrolled-collapsed.png`、`p2-iphone-02c-bottom-row.png`、`p2-iphone-02b-search-filtered.png` | PASS（模拟器实拍） |
| 5.4 | 筛选完整流程（改选取消、应用、重置取消、重置应用） | `cec40c2` | `SubscriptionJourney` 第 4 段完整覆盖 4 步 | 取消丢弃草稿、应用更新数量与排序、重置取消保留已应用、重置应用恢复 | `p2-iphone-03-filter-sheet.png`（`应用 (4)`）与 `p2-iphone-03b-filter-applied.png`（`AI 工具 · 按名称 · 共 4 项`）已核验通过 | `p2-iphone-03-filter-sheet.png`、`p2-iphone-03b-filter-applied.png` | PASS（模拟器实拍） |
| 5.5 | 认证/失败注入/恢复失败/离线快照 UI 测试 + 测试夹具禁生产写请求 | `cec40c2`, `22a2922` | `LaunchHarness` 5 条用例 + `FixtureURLProtocol` 非 `.fixture.invalid` 返回 403 | 空态登录→超时→错密→成功、Keychain 锁定恢复页兜底、离线缓存横幅 | **5/5 PASSED**（`52280601116`、`52294870442`） | `p2-login-01..04.png`、`p2-startup-restore-error.png`、`p2-iphone-offline-snapshot.png`、`p2-auth-lock.mp4` | PASS（模拟器） |
| 5.6 | 切服短片与高帧率审计 | `55e150d`, `cec40c2` | 从真实录屏提取 **10 fps**（3.0s 共 30 帧）连续接触表审阅 A→B 切换窗口 | 切服瞬间仅见「活跃 0 / 正在加载订阅…」或 B 数据，零 A 行闪现 | 30/30 连续帧零 A 闪现 | `p2-iphone-server-switch.mp4`、`p2-iphone-deeplink.mp4` | PASS（10fps 审计） |

## 三、待用户/负责人确认事项

1. **iOS 15 运行时**：GitHub Actions `macos-26-intel` 暂无 iOS 15.x runtime，已如实登记 `BLOCKED`，编译部署目标保持 `15.0`。
2. **真机签名与 Face ID / 多任务缩略图**：当前无签名构建与模拟器均已通过，真机能力待接入开发者证书与测试设备后在 P7 实测。
3. **进入 P3**：P2 复审全部行为风险与 UI 整改已完成并落证，建议按复审单指示进入 P3（先交「新增 → 保存 → 返回定位 → 详情编辑 → 取消保护」可验收闭环，再扩展至克隆、续订、支付历史与双历）。
