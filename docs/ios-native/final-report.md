# SubsTracker iOS 原生重构 · 第二轮 P7 复审整改与终验报告（GO / NO-GO）

> **结论**：**GO FOR P8 / INTERNAL PREVIEW（单 SHA `fd7f392` `suite=all` CI 已达成 `11/11 GREEN`、70/70 单元测试零失败、`BUNDLE_VERIFY=OK`；因签名真机与 iOS 15 运行时仍 `BLOCKED`，暂不切换生产构建）**
> 严格遵守约束：**未合并 `main`、未打 Tag、未发布 Release、Android / 旧 Flutter / 旧 `ios/` 工程零改动、`OUTSIDE_WHITELIST=0`**。

## 1. 第二轮复审（`SubsTracker-iOS-P7-Recheck-2.md`）整改清单

| 优先级 | 原缺陷 | 改动文件（相对 `ios-native/`） | 修复与验证结果 |
| --- | --- | --- | --- |
| **P1-1（严重）** | 前台/后台请求序号冲突：后台传 Unix 秒时间戳（~1.79B）且忽略 `commitBootstrap` 返回值，前台用局部 `1,2,3` 被永久拒收且 `isRefreshing` 卡死 | `Core/Network/SessionCoordinator.swift`, `Core/Data/BootstrapStore.swift`, `Core/Data/DashboardStore.swift`, `App/Dependencies.swift` | 新增按 `(SessionStamp, resource)` 单调递增的票据分配器 `issueBootstrapTicket(for:)` / `issueDashboardTicket(for:)`（从 `1` 开始，彻底禁用时间戳）；所有前台/后台/多 Scene Store 在发请求前统一取票；提交被拒时前台**必结束 `isRefreshing = false` 并回读最新已提交快照**，后台严禁以过期响应覆盖 Widget/提醒。新增 3 组回归单测（前后台连续刷新无重登、慢后台不覆盖前台 Widget/提醒、同秒多 Scene `AsyncGate` 确定性并发 + `DashboardStore` + 切服/登出隔离）全绿 |
| **P2-1（R4 加固）** | 续订回读将任意新付款或到期日变化误判为成功；编辑回读仅校验 7 字段（遗漏 `notes`/`isActive`/`autoRenew`/`reminderRules` 等）；单次回读未变即提示「可安全重试」自动解锁；新建/克隆关重开丢失阻断 | `Core/Domain/WriteSubmissionGuard.swift`, `App/Features/Subscriptions/{SubscriptionEditor,EditLoader,SubscriptionList,SubscriptionDetail,RenewSheet}.swift` | 新增 `UnknownVerificationStatus` / `SubmittedRenewIntent` / `PendingRenewEntry` / `PendingSaveEntry`；续订仅在唯一新付款匹配日期/金额/备注且到期日变化时才判 `.committed`（外部修改/异额付款维持 `.ambiguousExternalChange`）；编辑改为**全 16 字段归一化比对**；全面移除「可安全重试」自动解锁（单次未变保持 `.notObservedYet` 阻断，必须显式确认重复风险后方可解锁）；`PendingUnknownWriteTracker` 扩展至新建（按归一化签名）/克隆（按 `cloneSourceID`）/编辑并接入全部入口。新增 3 组回归单测全绿 |
| **P3（CI 加固）** | 缺少 runner 架构/OS/Xcode/SDK 日志、`simctl boot`/`xcodebuild` 无墙钟超时导致挂死、重型 P3/P5 合并执行易受 Intel 抖动影响 | `.github/workflows/ios-native-ci.yml`, `App/Dependencies.swift`（拆分嵌套字典以兼容 Xcode 16.4 Swift 类型检查） | 每 job 打印 `RUNNER_ARCH`、`sw_vers`、`xcodebuild -version` 及匹配 SDK 主版本的模拟器；`simctl boot`（90s）/ `bootstatus`（360s）/ `shutdown`（45s）+ `CoreSimulatorService` 重置；Python 1200s 墙钟超时包装 `xcodebuild test-without-building`（超时优雅 `SIGINT→SIGTERM→SIGKILL` 并保留产物）；`P3` 与 `P5` 拆分为 4 个独立单方法 job（保留完整 I10 链路且零删减断言），总计 11 个独立 job |

## 2. 单 SHA 全量 CI（`suite=all`）最终结果 — **11/11 GREEN**

- Run：[52600949590](https://github.com/Squarelan/SubsTracker-App/actions/runs/52600949590) · SHA：`fd7f392d1e9ec6860e68db3ccae4b0607e640617`
- Runner：`macos-26-intel`（`RUNNER_ARCH=x86_64`，macOS `26.7.3`，Xcode `26.6`，Simulator `iPhone 17 Pro / iOS 26.5` 及 iPad Simulator） · `skipped=0`
- 本地核验产物目录：`ios-native-round2-all/`（**58 张 PNG 截图 + 10 段有效 H.264 `.mp4` 录屏 + 全套日志**）

| # | Job | 结论 | 尝试 / 耗时 | 测试输出与核验 |
| --- | --- | --- | --- | --- |
| 1 | `Scope, Unit Tests & Preview Bundle` | **SUCCESS** | A1 / 14m22s | **70/70** 单测 0 失败（32.500s）、`TEST SUCCEEDED`、`BUILD SUCCEEDED`、`BUNDLE_VERIFY=OK` |
| 2 | `iPhone UI Tests (Auth, Offline & Lock)` | **SUCCESS** | A2 / 12m01s | 5/5 0 失败（273.470s）；8 PNG + `iphone-auth-lock.mp4`（360.7s） |
| 3 | `iPhone UI Tests (Browse, Filter & Switch)` | **SUCCESS** | A2 / 15m26s | 2/2 0 失败（279.717s）；11 PNG + `iphone-journey.mp4`（374.8s） |
| 4 | `iPhone UI Tests (Cross-Server DeepLink)` | **SUCCESS** | A1 / 24m06s | 3 tests, 1 fail on iter1 -> iter2 pass（517.559s，`TEST EXECUTE SUCCEEDED`）；3 PNG + `iphone-deeplink.mp4`（798.2s） |
| 5 | `iPhone UI Tests (P3a Create, Edit & Dirty Guard)` | **SUCCESS** | A1 / 27m21s | 1/1 0 失败（459.113s）；4 PNG + `iphone-p3a-create-edit.mp4`（668.3s） |
| 6 | `iPhone UI Tests (P3b Clone, Renew, Payment & Delete)` | **SUCCESS** | A2 / 21m18s | 1/1 0 失败（278.178s）；5 PNG + `iphone-p3b-clone-renew.mp4`（501.0s） |
| 7 | `iPhone UI Tests (P4 Reminders, Notifications & Widget)` | **SUCCESS** | A1 / 24m46s | 1/1 0 失败（256.757s）；6 PNG + `iphone-p4-reminders.mp4`（434.5s） |
| 8 | `iPhone UI Tests (P5a Dashboard Charts & Logs)` | **SUCCESS** | A3 / 21m59s | 1/1 0 失败（165.294s）；6 PNG + `iphone-p5a-dashboard-logs.mp4`（380.8s） |
| 9 | `iPhone UI Tests (P5b I10 Drilldown Renew-Edit-Delete-Return)` | **SUCCESS** | A1 / 19m57s | 1/1 0 失败（304.615s）；3 PNG + `iphone-p5b-i10-chained.mp4`（550.1s） |
| 10 | `iPhone UI Tests (P6 Settings & Tools)` | **SUCCESS** | A2 / 15m31s | 1/1 0 失败（198.501s）；7 PNG（含 `p6-04b`）+ `iphone-p6-settings.mp4`（378.0s） |
| 11 | `iPad Simulator SplitView UI Tests & Recording` | **SUCCESS** | A1 / 15m14s | 1/1 0 失败（102.231s）；5 PNG + `ipad-split.mp4`（343.7s） |

## 3. Apple Silicon（`arm64`）探测记录（透明披露）

按复审要求优先测试了 Apple Silicon runner，均遇到 GitHub 托管容量约束：
- `52586033097`（`2cde3d5`，`macos-26` `suite=unit`）：排队 >7 分钟未分配 runner，主动取消。
- `52587455039`（`2cde3d5`，`macos-15` `suite=unit`）：<5 秒分配成功，确认 `RUNNER_ARCH=arm64` / macOS `15.8.3` / Xcode `16.4`（预装 iOS 18.5/18.6/26.0/26.1/26.2）；暴露新增单测 `XCTAssert` 自动闭包内 `await`（已于 `02678ec` 修复）。
- `52588126866`（`02678ec`，`macos-15` `suite=unit`）：`SubsTrackerCore` arm64 全量编译通过；暴露 `Dependencies.swift:1064` 嵌套字典字面量在 Xcode 16.4 类型检查超时（已于 `004fdb6` 拆解修复，同时新增 SDK 主版本匹配模拟器逻辑）。
- `52588851347` / `52592302356`（`004fdb6`，`macos-15` `suite=unit`）：排队满 15 分钟被 GitHub 自动取消，官方注释：`Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.` / `The job was not acquired by Runner of type hosted even after multiple attempts`。
- `52593109871`（`01a59bb`，`macos-26-intel` `suite=unit`）：68/70 通过，定位 2 处新测试桩（缺 JSON 外壳与 sleep 抖动）。
- `52596956957`（`0d8fc5e`，`macos-26-intel` `suite=all`）：69/70 通过，定位 `StubURLProtocol` 同步阻塞线程与 180s `bootstatus` 对 Intel 冷启动过紧（均已于 `fd7f392` 修复，并达成 `52600949590` **11/11 全绿**）。

## 4. 仍需真机 / 后续环境补齐项（`BLOCKED`）

1. **iOS 15 运行时**：GitHub Actions `macos-26-intel` 无 iOS 15 运行时（`IOS15_RUNTIME_AVAILABLE=NO`）。
2. **签名真机验证**：已签名 `.entitlements`、Face ID/Touch ID、App Switcher 隐私缩略图、App Group Widget 跨进程共享、真实旧版 IPA 覆盖升级与异团队重签、BGAppRefresh 实际唤醒、系统通知真实送达与回执、真实弱网断连、完整 VoiceOver/动态字号/外接键盘。
3. **性能采样**：1,000 条订阅 Instruments 滚动帧率采样。

## 5. 下一阶段：P8 iPadOS 全页面专项优化（已就绪）

- 当前 `iPad` 通过的 `AdaptiveJourney`（`p2-ipad-01..05.png`）**仅覆盖基线 SplitView / 旋转 / 窄栏筛选**，不代表 P8 完成。
- 后续 **P8** 可基于当前干净的全绿基线 `fd7f392` 展开全页面 iPadOS 优化（订阅列表/详情/编辑、仪表盘多列图表、日志分栏、设置双栏、工具弹窗表单、键盘快捷键、多窗口与横竖屏自适应），并继续严格遵守白名单与零触碰 Android/旧工程原则。

## 6. 隔离与发布门禁核查

- `git diff --name-only origin/main...HEAD`：仅涉及 `ios-native/**`、`docs/ios-native/**`、`.github/workflows/ios-native-ci.yml`（`OUTSIDE_WHITELIST=0`）。
- 预览包身份：`dev.sqdevs.substracker.native.preview` / `group.dev.sqdevs.substracker.native.preview` / `substracker-preview`。
- 分支状态：`feat/ios-native` 保持独立，**未合并 `main`、未打 Tag、未发布 Release**。
