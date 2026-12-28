# SubsTracker iOS 原生重构验收记录

> 严格遵循交接单 `05-acceptance.md`：无截图的视觉验收、无真机的系统行为均不得标记 PASS。

## 运行环境

- 本地工作站：Windows（生成源码、Fixture、确定性 Xcode 工程与证据裁切审阅）
- macOS CI：`.github/workflows/ios-native-ci.yml`（`macos-26-intel`，Xcode 26.6，iOS 26.5 Simulator，无生产 secrets，`contents: read`）
- 目标模拟器：`iPhone 17 Pro`（iOS 26.5）、`iPad (A16)`（iOS 26.5）
- 验证运行：[iOS Native CI #52261394896](https://github.com/Squarelan/SubsTracker-App/actions/runs/52261394896)（提交 `2683e6a`，3/3 并行 Job 全绿）

## 阶段验收摘要（P0–P2）

### P0 工程与契约冻结 — DONE（无签名静态校验）
- 白名单范围检查：`verify-scope.sh origin/main` → `SCOPE_OK`（`ios/**`、`lib/**`、`android/**`、`pubspec.*`、`test/**`、`tools/**`、原 CI/Release workflow 零改动）。
- 单元测试：`ProjectSmokeTests` **5/5 PASSED**。
- 无签名真机构建与 Bundle 校验（Preview 配置）：
  - `BUNDLE_ID=dev.sqdevs.substracker.native.preview`
  - `VERSION=1.1.0 (2002)`
  - `MIN_OS=15.0`
  - `APP_GROUP=group.dev.sqdevs.substracker.native.preview`
  - `URL_SCHEME=substracker-preview`
  - `BGTASK=dev.sqdevs.substracker.native.preview.refresh`
  - `ICON_NAME=AppIcon`
  - `FLUTTER_CHECK=CLEAN`
  - `EXTENSION_COUNT=1`（`SubsTrackerNativeWidget.appex`，`WIDGET_MIN_OS=16.0`，App Group 一致）
  - `SIGNING_STATUS=UNSIGNED (static Info.plist configuration checked; signed entitlements UNVERIFIED)`
  - `BUNDLE_VERIFY=OK`

### P1 启动、导航与身份 — DONE（模拟器验证）
- 单元测试：`SessionIsolationTests` **6/6 PASSED**（切服使旧 Stamp 失效、10 并发 Single-Flight 刷新仅触发一次、轮换前旧 401 不登出、登出远端失败仍清本地凭证、DeepLink 单次解码与 Scheme 校验、锁定期间 PendingIntent 暂存与单次消费）。
- UI 测试：`LaunchHarness/testColdLaunchShowsNativeShell` **1/1 PASSED**。
- 跨实例数据隔离：`testPhoneBrowseSearchFilterDetailAndServerIsolation` + 1fps 帧审计确认从实例 A 切换到实例 B（共享同一 `sub-shared-1`）期间先显示「活跃 0 / 正在加载订阅…」，随后仅显示 B 的 2 条数据，**无 A 数据闪现**。

### P2 订阅读取竖切片 — DONE（模拟器验证，等待用户交互评审）
- 单元测试：`SubscriptionBrowseTests` **6/6 PASSED**（时区日差与币种格式、多币种禁用金额排序并回退到期日升序、单币种金额降序无价置底、快捷计数与多字段搜索、1000 条未变输入缓存命中、详情 404 与过期响应忽略）。
- iPhone UI 测试（`iPhone 17 Pro`，iOS 26.5）：**3/3 PASSED**（总计 479.3s）
  - `LaunchHarness/testColdLaunchShowsNativeShell`（53.1s）
  - `SubscriptionJourney/testPhoneBrowseSearchFilterDetailAndServerIsolation`（333.0s）：浅色列表、`.searchable` 输入 `"GitHub"` 过滤 → 详情 → 侧滑返回保留查询 → 经 iOS 26 `"关闭"` 按钮恢复完整列表与工具栏 → `筛选与排序` Sheet（多币种禁排提示、无重复 Picker 标题）→ 详情页与侧滑返回 → Overflow 菜单打开 `切换实例` → 切至实例 B 隔离验证。
  - `SubscriptionJourney/testPhoneDarkModeAppearance`（93.2s）：深色模式列表与详情。
- iPad UI 测试（`iPad (A16)`，iOS 26.5）：**1/1 PASSED**（183.8s）
  - `AdaptiveJourney/testPadSplitViewAndRotationKeepSelection`：横屏 `NavigationSplitView` 并排展示、点选 `A-iCloud+ 家庭` → 切换 `A-GitHub Pro` → 旋转竖屏 → 恢复横屏后选中项完整保留。
- 审阅发现（如实记录）：
  - `p2-iphone-02-scrolled-collapsed.png` 单次 `swipeUp()` 后列表未越过大标题折叠阈值，截图仍呈大标题展开态，后续阶段补测真实滚动折叠帧。
  - `iPhone Simulator UI Tests & Recording` 首次运行曾因 Intel 模拟器冷启动 `XCTDaemonErrorDomain Code=18 ("Timed out waiting for AX loaded notification")` 失败，单独重跑一次后 3/3 全绿（非代码缺陷）。

## 尚未验证 / 后续待办

- **P3–P7 业务功能**：写操作/克隆/编辑/算式键盘/双历/续订/支付、提醒模板/确认/排程/本地通知/Widget 实数据同步、仪表盘、日志、设置与 11 通知渠道、备份恢复与迁移。
- **签名与真机能力（UNVERIFIED）**：已签名 `.entitlements`、真机 Face ID/Touch ID 生物锁、Keychain 实机持久化、App Group Widget 进程间共享、BGAppRefresh 真实系统调度、通知权限与真实推送。
- **低版本运行时（UNVERIFIED）**：iOS 15.x 实际模拟器/真机运行时兼容性（当前 CI 仅在 iOS 26.5 Simulator 验证，编译部署目标保持 `15.0`）。
- **登录表单独立截图**：P1/P2 UI 夹具直入已登录会话，登录表单视觉截图待后续阶段补齐。
