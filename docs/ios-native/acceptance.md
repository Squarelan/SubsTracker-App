# SubsTracker iOS 原生重构验收记录

> 严格遵循交接单 `05-acceptance.md` 与 `SubsTracker-iOS-P2-Review.md`：无截图的视觉验收、无真机的系统行为、无低版本运行时的兼容性均不得标记 PASS。

## 运行环境

- 本地工作站：Windows（源码、Fixture、确定性 Xcode 工程生成与 FFmpeg 证据裁切审阅）
- macOS CI：`.github/workflows/ios-native-ci.yml`（`macos-26-intel`，Xcode 26.6，iOS 26.5 Simulator，无生产 secrets，`contents: read`）
- 最新 CI 运行：[52398573257](https://github.com/Squarelan/SubsTracker-App/actions/runs/52398573257)（`7b5c154`，P3+P4 全绿）、[52411799688](https://github.com/Squarelan/SubsTracker-App/actions/runs/52411799688)（`badc48f`，P5 全绿）
- 复审整改详表：[p2-review-response.md](p2-review-response.md)

## 分层验证结果（截至 P5 仪表盘与日志中心）

1. **单元测试（Fixture / 内存替身）**：**44/44 PASSED**（`52398573257` & `52411799688`）
   - `BootstrapPersistenceTests` 4/4（慢 1 vs 快 2 离线不覆盖、注销清缓存拦迟到响应、移除重登拦旧请求、A→B→A 同 ID 拦旧 epoch）
   - `ProjectSmokeTests` 5/5
   - `SessionIsolationTests` 13/13（含单飞刷新、旧 401 忽略、晚到登录 B vs C、Keychain 写入失败回滚、切服中登出、跨服深链确认/取消、应用锁 5s 规则与注销维持遮罩）
   - `SubscriptionBrowseTests` 6/6
   - `SubscriptionWriteTests` 4/4（`ExprParser` 算式与除零、`LunarCalendar` 1900–2100 与闰月、`SubscriptionDraft` 克隆规则重排与农历互斥、9 个写入接口契约）
   - `ReminderSchedulerTests` 7/7（静音/已确认/停用跳过、同日优先级与 `rule.id` 字典序、远期固定提醒不被 60 天截断、60 条上限与逾期小时间隔、`LocalNotificationReconciler` 跳过/部分失败/登出清空、`WidgetSnapshotBuilder` Top5 与锁屏脱敏、5 个提醒写接口与模板保存）
   - `DashboardLogsTests` 5/5（Dashboard 模型解码/趋势/离线快照回退、日志游标翻页去重与末页保护、切换筛选取消旧页、`LogRedactor` URL query / Bearer / JSON / Bot Token 脱敏）
2. **无签名 Preview 真机构建**：`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`、`WIDGET_MIN_OS=16.0`、`MIN_OS=15.0`、`SIGNING_STATUS=UNSIGNED`）
3. **iOS 26.5 Simulator UI 测试**：
   - `LaunchHarness`（`iPhone 17 Pro`）：**5/5 PASSED**（`52379117028`）
   - `AdaptiveJourney`（`iPad (A16)`）：**1/1 PASSED**（`52387978898`）
   - `ui-iphone-deeplink`（`iPhone 17 Pro`）：**2/2 PASSED**（`52387978898`）
   - `ui-iphone-browse`（`iPhone 17 Pro`）：**2/2 PASSED**（`52387978898`）
   - `ui-iphone-p3-write`（`iPhone 17 Pro`）：**2/2 PASSED**（`52398573257`，20m22s；`p3-01..10.png`、`p3-write-journey.mp4` 340.1s / 680.8 KB）
   - `ui-iphone-p4-reminders`（`iPhone 17 Pro`）：**1/1 PASSED**（`52398573257`；`p4-01..06.png` 含 `p4-06-local-notify-on-preview.png`「✓ 已排程 16 条本地提醒」、`p4-reminders-journey.mp4` 250.3s / 517 KB）
   - `ui-iphone-p5-dashboard-logs`（`iPhone 17 Pro`）：**1/1 PASSED**（`52411799688`；`p5-01..06.png` 验证 Swift Charts、7 天到期下钻、`token=***&key=***`、`{"token":"***","status":502}` 零泄露、筛选失败态与调度日志；`p5-dashboard-logs-journey.mp4` 460.0s / 675.9 KB）
   - **10 fps 切服帧审计**：`p2-iphone-server-switch.mp4` 连续 30 帧（3.0s）确认零 Server A 数据闪现。
4. **明确 BLOCKED / 未验证项**：
   - **iOS 15 运行时**：`IOS15_RUNTIME_AVAILABLE=NO`（GitHub Actions `macos-26-intel` 仅提供 iOS `26.2`、`26.4.1`、`26.5`）。
   - **签名真机能力**：已签名 `.entitlements`、真机 Face ID/Touch ID、真实 App Switcher 缩略图、Keychain 实机持久化、App Group Widget 进程间共享、BGAppRefresh 与系统推送权限均待真机阶段验证。
