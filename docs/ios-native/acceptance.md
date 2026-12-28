# SubsTracker iOS 原生重构验收记录

> 严格遵循交接单 `05-acceptance.md` 与 `SubsTracker-iOS-P2-Review.md`：无截图的视觉验收、无真机的系统行为、无低版本运行时的兼容性均不得标记 PASS。

## 运行环境

- 本地工作站：Windows（源码、Fixture、确定性 Xcode 工程生成与 FFmpeg 证据裁切审阅）
- macOS CI：`.github/workflows/ios-native-ci.yml`（`macos-26-intel`，Xcode 26.6，iOS 26.5 Simulator，无生产 secrets，`contents: read`）
- 最新 CI 运行：[52280601116](https://github.com/Squarelan/SubsTracker-App/actions/runs/52280601116)（`22a2922`）、[52294870442](https://github.com/Squarelan/SubsTracker-App/actions/runs/52294870442)（`41069d7`）、[52305491099](https://github.com/Squarelan/SubsTracker-App/actions/runs/52305491099)（`7e32809`）
- 复审整改详表：[p2-review-response.md](p2-review-response.md)

## 分层验证结果（截至 P2 复审整改）

1. **单元测试（Fixture / 内存替身）**：**28/28 PASSED**
   - `BootstrapPersistenceTests` 4/4（慢 1 vs 快 2 离线不覆盖、注销清缓存拦迟到响应、移除重登拦旧请求、A→B→A 同 ID 拦旧 epoch）
   - `ProjectSmokeTests` 5/5
   - `SessionIsolationTests` 13/13（含单飞刷新、旧 401 忽略、晚到登录 B vs C、Keychain 写入失败回滚、切服中登出、跨服深链确认/取消、应用锁 5s 规则与注销维持遮罩）
   - `SubscriptionBrowseTests` 6/6
2. **无签名 Preview 真机构建**：`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`、`WIDGET_MIN_OS=16.0`、`MIN_OS=15.0`、`SIGNING_STATUS=UNSIGNED`）
3. **iOS 26.5 Simulator UI 测试**：
   - `LaunchHarness`（`iPhone 17 Pro`）：**5/5 PASSED**（冷启动、空态登录→超时→错密→成功、Keychain 锁定恢复失败兜底、离线快照横幅、UIWindow 锁屏覆盖 FilterSheet）
   - `AdaptiveJourney`（`iPad (A16)`）：**1/1 PASSED**（强制第 2 项、右侧 `detail_pane_sub-2` ID 旋转保持、左侧列表可操作、窄侧栏「已停用」）
   - `ui-iphone-deeplink`（`iPhone 17 Pro`）：**2/2 PASSED**（未知实例仅「关闭」、同 ID 跨服深链 A→B、未登录 B 取消/登录后直达详情）
   - `ui-iphone-browse`：大标题真实折叠、底行 `sub-16`、搜索滑返保留、FilterSheet 四段流程与详情直刷已实拍核验；更多菜单 `count == 1` 断言在 `52305491099` 遇 Intel 模拟器查询超时中断，将在 P3 CI 中一并复跑确认。
   - **10 fps 切服帧审计**：`p2-iphone-server-switch.mp4` 连续 30 帧（3.0s）确认零 Server A 数据闪现。
4. **明确 BLOCKED / 未验证项**：
   - **iOS 15 运行时**：`IOS15_RUNTIME_AVAILABLE=NO`（GitHub Actions `macos-26-intel` 仅提供 iOS `26.2`、`26.4.1`、`26.5`）。
   - **签名真机能力**：已签名 `.entitlements`、真机 Face ID/Touch ID、真实 App Switcher 缩略图、Keychain 实机持久化、App Group Widget 进程间共享、BGAppRefresh 与系统推送权限均待真机阶段验证。
