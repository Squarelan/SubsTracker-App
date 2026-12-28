# SubsTracker iOS 原生重构验收记录

> 严格遵循交接单 `05-acceptance.md` 与 `SubsTracker-iOS-P2-Review.md`：无截图的视觉验收、无真机的系统行为、无低版本运行时的兼容性均不得标记 PASS。

## 运行环境

- 本地工作站：Windows（源码、Fixture、确定性 Xcode 工程生成与 FFmpeg 证据裁切审阅）
- macOS CI：`.github/workflows/ios-native-ci.yml`（`macos-26-intel`，Xcode 26.6，iOS 26.5 Simulator，无生产 secrets，`contents: read`）
- 最新 CI 运行：[52330550043](https://github.com/Squarelan/SubsTracker-App/actions/runs/52330550043)（`f5ea2df`）、[52349005395](https://github.com/Squarelan/SubsTracker-App/actions/runs/52349005395)（`a311150`）、[52360228865](https://github.com/Squarelan/SubsTracker-App/actions/runs/52360228865)（`fc32f0d`）
- 复审整改详表：[p2-review-response.md](p2-review-response.md)

## 分层验证结果（截至 P3 写入与支付闭环）

1. **单元测试（Fixture / 内存替身）**：**32/32 PASSED**（`52360228865`）
   - `BootstrapPersistenceTests` 4/4（慢 1 vs 快 2 离线不覆盖、注销清缓存拦迟到响应、移除重登拦旧请求、A→B→A 同 ID 拦旧 epoch）
   - `ProjectSmokeTests` 5/5
   - `SessionIsolationTests` 13/13（含单飞刷新、旧 401 忽略、晚到登录 B vs C、Keychain 写入失败回滚、切服中登出、跨服深链确认/取消、应用锁 5s 规则与注销维持遮罩）
   - `SubscriptionBrowseTests` 6/6
   - `SubscriptionWriteTests` 4/4（`ExprParser` 算式与除零、`LunarCalendar` 1900–2100 与闰月、`SubscriptionDraft` 克隆规则重排与农历互斥、9 个写入接口契约）
2. **无签名 Preview 真机构建**：`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`、`WIDGET_MIN_OS=16.0`、`MIN_OS=15.0`、`SIGNING_STATUS=UNSIGNED`）
3. **iOS 26.5 Simulator UI 测试**：
   - `LaunchHarness`（`iPhone 17 Pro`）：**5/5 PASSED**（`52360228865`、`52280601116`、`52294870442`）
   - `AdaptiveJourney`（`iPad (A16)`）：**1/1 PASSED**（`52330550043`、`52349005395`）
   - `ui-iphone-deeplink`（`iPhone 17 Pro`）：**2/2 PASSED**（`52330550043`、`52349005395`）
   - `ui-iphone-browse`（`iPhone 17 Pro`）：**2/2 PASSED**（`52330550043`，含更多菜单无重复项检查、P3 详情工具栏与深色模式）
   - `ui-iphone-p3-write`（`iPhone 17 Pro`，`52360228865`）：
     - `testCreateSaveLocateEditAndCancelGuard`：**PASSED**（355.8s；`p3-01-create-form.png`、`p3-02-created-in-list.png`、`p3-03-dirty-cancel-guard.png`、`p3-04-edited-detail.png`）
     - `testCloneRenewPaymentEditAndDelete`：全部业务断言与弹窗截图均已执行通过（`p3-05-renew-sheet.png`、`p3-06-after-renew.png`、`p3-07-payment-editor.png`、`p3-08-clone-form.png`、`p3-09-delete-confirm.png`、`p3-10-after-delete-list.png`，列表确认 `活跃 16`、`2027-01-30`、`剩余 33 天`），因 Intel 模拟器耗时 406s 触碰 360s 限时且 `tearDown` `terminate()` 报错导致 Job exit 65；将于 P4 CI 将限时放宽至 600s 并防护 `tearDown`。
     - 录屏：`p3-write-journey.mp4`（340.1s，680.8 KB，FFmpeg 裁切压缩验证）。
   - **10 fps 切服帧审计**：`p2-iphone-server-switch.mp4` 连续 30 帧（3.0s）确认零 Server A 数据闪现。
4. **明确 BLOCKED / 未验证项**：
   - **iOS 15 运行时**：`IOS15_RUNTIME_AVAILABLE=NO`（GitHub Actions `macos-26-intel` 仅提供 iOS `26.2`、`26.4.1`、`26.5`）。
   - **签名真机能力**：已签名 `.entitlements`、真机 Face ID/Touch ID、真实 App Switcher 缩略图、Keychain 实机持久化、App Group Widget 进程间共享、BGAppRefresh 与系统推送权限均待真机阶段验证。
