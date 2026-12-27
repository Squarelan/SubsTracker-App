# SubsTracker App — V3 液态玻璃按钮、可调底栏、批次 E 与批次 F 交付验收报告

- **重构分支**：`refactor/miuix-full-app`（基于 `e442269`，先整合批次 D 补丁 `53fa20e`，再应用 V3 复核 `preview-fix.patch` `d2adb95` 并推进批次 F）
- **候选版本**：`1.1.0+2002`（`pubspec.yaml`，基线 `tools/release_baseline.json` 最高已发编号 `2001`）
- **设计参考**：BiliPai（主参考：可调底栏管理、实时预览、玻璃材质分层、独立搜索过渡）、Box（双层透镜/内阴影/触点高光）、InstallerX-Revived（拖动取消/边缘防护/文字测量）；保留现有 Flutter 架构、业务逻辑、服务端 API 与深链
- **发布约束**：仅本地提交候选变更；**未合并 `main`、未 `git push`、未打 Tag、未发布 GitHub Release、未触碰生产服务器**

---

## 零、批次 F（预览一致性、Profile GPU 优化、真双进程重启恢复与 iOS 26 原生适配）

### 0.1 提交清单（批次 F）

| 提交 | 任务 | 说明 |
| --- | --- | --- |
| `d2adb95` | 复核补丁 | `fix(preview): apply V3 review preview-fix patch for gap, hidden hit-test, width and compact height` |
| `377df16` | GPU 优化 | `perf(glass): optimize Android shader taps, cache FragmentShader and remove redundant scroll BackdropFilters` |
| `7d187e7` | iOS 26 适配 | `feat(ios): add iOS 26 native UIButton and UIMenu liquid glass adapters with capability gating` |
| `b5c88d7` | 压测与回归 | `test(batch-f): add preview consistency, Profile V12 driver, real process-restart and real-control journeys` |
| *(本提交)* | 实机取证与 QA | 修复真机回归脚本 `ensureVisible`/预览内底距断言与 `V05_PHASE` `--dart-define` 分段开关，记录批次 F 实机 Profile 对比、双进程 V05 与 3 段裁剪录屏 |

### 0.2 预览一致性修复与验证

- 应用 `preview-fix.patch`（`dock_preview.dart`、`navigation_settings_screen.dart`、`main_shell.dart`、`floating_liquid_bottom_bar.dart`、`test/features/shell/v3_preview_review_test.dart`）。
- 新增 7 项矩阵单测（`test/features/shell/v3_preview_consistency_test.dart`），覆盖 `320`/`390` 宽度、`390w 94% 76dp gap36`、矮横屏 `844×390`、`1.5×` 字号、`disableAnimations` 与隐藏→展开命中测试；全套测试 **`229/229`** 通过、`flutter analyze` 零问题。
- 真机 `34e2490d` 实测 `batch_f_rec1_preview_consistency` 通过（`REC1_EXIT=0`）：
  - `自动隐藏` → `已隐藏`（不可点击）→ `展开态`（恢复可点击）全部通过；
  - `底栏高度` `64 → 76 dp`、开启 `自定义百分比宽度`（`94%`）、`底距（安全区外）` `10 → 36 dp`；
  - 预览框内部底距实测：`REC1_GAP_BEFORE=11.0` → `REC1_GAP_AFTER=37.0`（**`DELTA=26.0 dp`**，精确匹配 `10 → 36 dp` + `1 dp` 边框）。

### 0.3 Profile 模式 V12 滚动性能前后对比（真机 `34e2490d`，锁定 60 Hz）

- **测试条件**：小米 `22021211RC`（Android 13 API 33，`1080×2400`），通过 `system` + `secure`（`miui_refresh_rate=60` / `user_refresh_rate=60`）实测锁定 `mActiveModeId=1` / `60.000004 Hz`（帧预算 `16.67 ms`）；`flutter drive --no-pub --profile` 驱动，`100 / 1000 / 5000` 条各 3 轮 ON/OFF 交替，含预热轮（丢弃），`shaderLoaded: true`。测后已恢复 120 Hz（`mActiveModeId=2`）。
- **核心优化（`d2adb95` → `b5c88d7`）**：
  - `shaders/liquid_glass.frag`：模糊采样 `9 → 5` tap 菱形核；色散采样 `7×9=63 → 3` 通道偏移；
  - `lib/core/widgets/liquid_glass.dart`：缓存 `FragmentShader`、`FilterQuality.low`、新增 `GlassOpaqueBackdropScope`；
  - `lib/core/widgets/collapsing_header.dart` & `glass_action.dart` & `floating_liquid_bottom_bar.dart`：不透明顶栏内零 `BackdropFilter`、静态底栏指示器零 `BackdropFilter`（仅拖动/按压激活折射）。

| 数据量 | 模式 | 峰值 `BackdropFilter` | 平均滚动 px | `rasterP50` (ms) | `rasterP95` (ms) | `raster` 超预算 % | `buildP50` (ms) | `total` 超预算 % |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100 | 优化前 (`d2adb95`) `glassOn` | 6 | 12153.05 | 9.66 | 12.42 | 0.48% | 14.58 | 61.00% |
| 100 | **优化后 (`b5c88d7`) `glassOn`** | **2** | 12037.47 | **7.56 (-21.7%)** | **9.97 (-19.7%)** | **0.00%** | 14.29 | 59.71% |
| 100 | 优化后 (`b5c88d7`) `glassOff` | 0 | 12099.38 | 6.27 | 7.28 | 0.00% | 14.56 | 59.88% |
| 1000 | 优化前 (`d2adb95`) `glassOn` | 6 | 13513.53 | 9.70 | 12.26 | 0.21% | 32.25 | 60.72% |
| 1000 | **优化后 (`b5c88d7`) `glassOn`** | **2** | 13353.64 | **7.70 (-20.6%)** | **8.63 (-29.6%)** | **0.07%** | 30.18 | 59.82% |
| 1000 | 优化后 (`b5c88d7`) `glassOff` | 0 | 13428.26 | 6.40 | 7.30 | 0.07% | 31.70 | 60.00% |
| 5000 | 优化前 (`d2adb95`) `glassOn` | 6 | 15238.27 | 9.56 | 19.15 | 10.11% | 81.17 | 74.10% |
| 5000 | **优化后 (`b5c88d7`) `glassOn`** | **2** | 15242.87 | **7.59 (-20.6%)** | **12.76 (-33.4%)** | **0.35% (-9.76pp)** | 80.00 | **60.93%** |
| 5000 | 优化后 (`b5c88d7`) `glassOff` | 0 | 15243.20 | 6.25 | 9.01 | 0.14% | 81.73 | 60.02% |

- **实时进程内存（各 38 次 `dumpsys meminfo` 采样，全程单 PID 无重启）**：
  - 优化前（`PID 13692`）：`TOTAL PSS` min `231,707` / avg **`247,408`** / max `254,570 KB`；`TOTAL RSS` avg `378,104 KB`；`Graphics` avg `73,228 KB`。
  - 优化后（`PID 4809`）：`TOTAL PSS` min `218,114` / avg **`236,734`**（**-10.4 MB**）/ max `239,635 KB`；`TOTAL RSS` avg `365,154 KB`（**-12.6 MB**）；`Graphics` avg `72,728 KB`。
- **透明结论**：液态玻璃本身的增量 GPU 栅格耗时已从 **`+3.31~3.32 ms`** 降至 **`+1.29~1.34 ms`**（降幅 >60%），`5000` 条 `rasterOverBudget` 从 `10.11%` 降至 `0.35%`；但 `1000 / 5000` 条下 `buildP50Ms`（`30~32 ms` / `80~82 ms`）在 `glassOn` 与 `glassOff` 完全一致，说明大规模列表帧预算瓶颈位于 UI 线程列表构建/重排而非液态玻璃着色器（后续可独立专项优化）。

### 0.4 真双进程强杀重启持久化（V05）

- **Phase 1**（`flutter drive --no-pub --keep-app-running --dart-define=V05_PHASE=1`，**`V05_PHASE1_PID=11442`**，`V05_P1_EXIT=0`）：
  - 真实长按拖拽 `dock_item_logs` 至首位 → 重命名为「动态」→ 隐藏「仪表盘」→ 点击「应用」。
  - `run-as dev.sqdevs.substracker cat shared_prefs/FlutterSharedPreferences.xml` 实测落盘包含 `order:["logs","subscriptions","dashboard","settings"]`、`hidden":["dashboard"]`、`labelsById:{"logs":"动态"}`、`search:"detached"`、`scroll:"compact"`。
- **真实 OS 强杀**（不卸载、不清数据）：`am force-stop dev.sqdevs.substracker` → **`PID_AFTER_FORCE_STOP=`**（空）。
- **Phase 2**（`flutter drive --no-pub --keep-app-running --dart-define=V05_PHASE=2`，全新进程 **`V05_PHASE2_PID=14798`**，`11442 ≠ 14798`，`V05_P2_EXIT=0`）：
  - `V05_PHASE2_RESTORED` 与 Phase 1 字节级一致；底栏首位显示「动态」并可跳转日志页（「测试通知」），隐藏的「仪表盘」可从右上角 `⋯` 菜单打开，更新红点严格附着于「设置」。
- **实机兼容性备注**：MIUI 上 `flutter test` 运行 `batch_f_persistence_test.dart` 会因 `handleRelaunchActivity` 中断连接造成白屏，而 `flutter drive --keep-app-running` 在 `34e2490d` 上 4/4（两次 Profile 基准 + V05 双阶段）零白屏稳定通过。

### 0.5 iOS 26 原生液态玻璃 `UIButton` / `UIMenu` 适配专项

- 新增 `ios/Runner/NativeLiquidGlassControls.swift`（注册于 `AppDelegate.swift` 与 `ios/Runner.xcodeproj/project.pbxproj`）及 Dart 桥接 `lib/core/widgets/ios_native_glass_controls.dart`，按 `#if compiler(>=6.2)` + `#available(iOS 26.0, *)` 与运行时 `getNativeGlassCapabilities` 双重门控，接入 `glass_action.dart` / `glass_action_menu.dart`（严格排除 `GlassActionTone.subtleRow`、关闭玻璃或减少动态效果场景）。
- 新增 5 项单测 `test/core/widgets/ios_native_glass_controls_test.dart`（符号映射、Xcode/Swift 注册、`UiKitView` 数量与 `subtleRow` 排除、降级回退、通道解析）全部通过。
- **待办声明（诚实披露）**：当前 Windows 环境无 Xcode 26 / iOS 26 真机，iOS 26 原生玻璃编译、视觉折射与 VoiceOver 真机验证仍待 macOS CI / 实机阶段完成。

### 0.6 批次 F 产物与证据（仓库外独立归档）

- 证据目录：`C:\Users\70436\.gemini\antigravity\brain\3d1ccf40-9d2a-4c48-8ac9-17e86296fe3e\miuix-v3-batch-f-evidence\`（仓库内 `STRAY_ARTIFACTS=0`）
- **最新干净 Debug APK**（基于 `b5c88d7` `git archive` 构建）：
  - `apks/debug/app-debug.apk`（`182,083,167` B，SHA-256：`ae10d8e6f732ceecc3cd5648867a335ab4713bb05bf764523bca6613d1d5a647`）
- **Profile 报告与日志**：
  - `logs/perf-profile-after-34e2490d.json`、`logs/perf-profile-before-34e2490d.json`、`logs/perf-profile-34e2490d.txt`、`logs/device-batch-f-34e2490d.txt`、`logs/test-and-analyze.txt`、`logs/android-debug-build.txt`
- **连续操作录屏（均经 FFmpeg 裁剪 + 末尾 2s @ 2 FPS 逐帧复核，无 `Test starting`/白屏/黑帧/红屏/桌面残影）**：
  - `recordings/batch_f_1_preview_consistency.mp4`（`13.50s`，`1,020,766` B）
  - `recordings/batch_f_2_real_drag_kill_restart_v05.mp4`（`27.40s`，`1,595,989` B）
  - `recordings/batch_f_3_real_controls_reduced_motion.mp4`（`13.63s`，`959,574` B）

### 0.7 已知未决项（进入 PR / CI 前诚实披露）

- iOS 26 原生 `UIButton` / `UIMenu` 液态玻璃：需 Xcode 26 CI 与 iOS 26 实机编译/截图/交互验收。
- 实体平板横竖屏切换、正式签名 Release APK、真实生产服务端与 OS 定时闹钟端到端送达仍待后续 CI/联调阶段验证。
- `1000 / 5000` 条超大规模列表的 UI 线程 `buildP50Ms`（与玻璃开关无关）可作为后续性能优化专项。

---

## 一、提交清单

### V3 液态玻璃、可调底栏与批次 E（11 提交）

| 提交 | 任务 | 说明 |
| --- | --- | --- |
| `53fa20e` | 补丁 | `fix(subscriptions): apply Batch D lunar wheel key and drilldown feedback cleanup patch` |
| `6ba7d05` | G1 | `feat(theme): add V3 navigation preferences, glass material specs and optical fallback` |
| `716ecf6` | G2 | `feat(ui): add GlassIconButton, GlassCapsuleButton and anchored GlassActionMenu` |
| `c437d97` | G3 | `feat(shell): implement V3 ID-based customizable dock, geometry solver and scroll hysteresis` |
| `a5516b6` | G4 | `feat(settings): add /settings/navigation customizable dock and live glass preview` |
| `48c5e4c` | G5 | `feat(subscriptions): promote V3 glass actions, subtle row menu and cross-tab dock search` |
| `b9db6e5` | G6 / E | `feat(batch-e): promote collapsing headers, AdaptiveSheet and V3 glass controls across dashboard, logs, settings, auth and update` |
| `703c51f` | G7 | `test(v3): add glass action, dock customization, settings tests and real-device journeys` |
| `b4e5009` | 集成 | `test(integration): fix V3 device journey sort order, cold-restart unmount and back-pop target` |
| `e455d03` | 实机缺陷 | `fix(shell): listen to routerDelegate in MainShell so dock restores on nested detail pop` |
| `80a3519` | 实机缺陷 | `fix(settings): own rename dialog TextEditingController lifecycle inside StatefulWidget` |
| `9372055` | QA | `docs(qa): record V3 liquid glass buttons, customizable dock, Batch E rollout and device evidence` |

### 初始重构（17 提交）

| 提交 | 作业卡 | 说明 |
| --- | --- | --- |
| `d4dd0a5` | A | `refactor(ui): unify adaptive navigation and grouped surfaces` |
| `673ad48` | C | `fix(reminders): reconcile recurring schedules per session` |
| `6c15e98` | B | `fix(auth): isolate server sessions and guard late responses` |
| `3c1a429` | D | `fix(update): verify artifacts and isolate download generations` |
| `3edee6d` | N | `fix(widgets): reconcile dates and clear private snapshots` |
| `1b67668` | G | `feat(detail): share subscription actions and reconcile payments` |
| `3dbdb5c` | E | `feat(subscriptions): group items and simplify filtering` |
| `1bba9dc` | E | `chore(subscriptions): use null-aware element syntax` |
| `ef1926d` | I | `feat(logs): isolate filters and redact diagnostic details` |
| `3d7d5e7` | F | `feat(forms): preserve draft identity and validate subscription inputs` |
| `f5fab51` | J | `feat(settings): organize account and appearance preferences` |
| `245c77c` | K | `feat(settings): align schedule previews with device permissions` |
| `d167694` | L | `feat(channels): preserve descriptor contracts across grouped controls` |
| `4bde10c` | M | `feat(integrations): validate restore targets and separate token actions` |
| `015cae9` | H | `feat(dashboard): distinguish cash flow and recurring costs` |
| `2ce6210` | S | `feat(shell): integrate session-scoped navigation and adaptive detail` |
| `0e1b8df` | Q | `test(release): enforce regression and artifact checks` |

### 第一轮复核修复（8 提交）

| 提交 | 说明 |
| --- | --- |
| `b37387f` | `fix(release): enforce real apk/ipa metadata, signing and monotonic versionCode` |
| `8494901` | `fix(reminders): persist daily once delivery ledger across refreshes` |
| `0b5370d` | `feat(workspace): unify adaptive master-detail routing, deep links and state restoration` |
| `4c6d4de` | `test(e2e): add 11-channel widget round-trips and chained mock journeys` |
| `90ddbc8` | `fix(workspace): hide redundant back arrow in wide master-detail list pane` |
| `02c77e5` | `test(workspace): assert scroll restoration and selected-item deletion` |
| `bf9024c` | `fix(release): inspect APK ABIs via ZIP central directory` |
| `a3c0553` | `docs(qa): record strict 5-tier 97-row matrix, build checks and full screenshots` |

### 第二轮复核修复（6 提交）

| 提交 | 说明 |
| --- | --- |
| `4f2958b` | `fix(reminders): persist overdue repeat interval delivery timestamps across refreshes` |
| `f4c192a` | `fix(release): verify real iOS App Group entitlements and distinguish unsigned checks` |
| `ba09bf8` | `fix(release): enforce trusted cert pin and strictly monotonic versionCode` |
| `fdbc47a` | `test(journeys): drive J05, J06 and J10 through real UI controls and forms` |
| `3c82535` | `fix(channels): wrap secret status and clear button at 1.5x text scale` |
| `1a3b823` | `docs(qa): update 97-row matrix, recheck-2 fixes and retained artifact index` |

### 第三轮复核收尾（5 提交）

| 提交 | 说明 |
| --- | --- |
| `fa27bb3` | `fix(reminders): align coincident day-level rule priority with server scheduler` |
| `fb18ddb` | `fix(subscriptions): clean unsynced label and verify short-landscape bottom reachability` |
| `c248e2c` | `fix(release): validate baseline versionCode strictly and automate post-release updates` |
| `eecf4b5` | `test(journeys): add real UI control journey for J07 and X09-A and auto-reload detail rules after edit` |
| `255317d` | `docs(qa): record recheck-3 fixes, coincident rule alignment and J07/X09-A UI evidence` |

### 第四轮复核修复（提醒逻辑专项，4 提交）

| 提交 | 说明 |
| --- | --- |
| `b103188` | `fix(reminders): auto-sync local schedule after detail rule toggle and acknowledge` |
| `dd6f951` | `fix(reminders): align range reminder boundaries and expiry-day matching with web` |
| `8da90de` | `test(journeys): verify automatic schedule reconciliation in J07 and X09-A` |
| `e66c70d` | `docs(qa): record recheck-4 reminder auto-sync and web-aligned range fixes`（另含 `detail_rule_sync_test.dart` `_subs`→`subs` 兼容稳定版 Dart SDK 的 `prefer_initializing_formals` 修复） |

### 第五轮复核修复（3 提交）

| 提交 | 说明 |
| --- | --- |
| `33ba379` | `fix(reminders): decouple post-mutation schedule sync from detail page lifecycle` |
| `2a532af` | `fix(reminders): retain distant fixed-date reminders outside rolling horizon` |
| `75d5dcf` | `docs(qa): record recheck-5 decoupled rule sync, distant exact reminders and debug apk` |

### Miuix 交互重构 V2 · 首轮两段交互路径（批次 A + B + C）

| 提交 | 批次 | 说明 |
| --- | --- | --- |
| `af65e5b` | A | `feat(shell): unify layout metrics, bottom avoidance and collapsing header` |
| `439f99e` | B | `feat(subscriptions): unify collapsing header, search-filter lifecycle and anchor restoration` |
| `b31ca38` | C | `feat(settings): unify collapsing headers, preference rows and Bark unsaved-back guard` |
| `f5cc9a2` | A/B/C | `test(v2): add tablet script-4 test and real-device integration walkthroughs` |
| `d15a28a` | 实机 | `test(integration): pace real-device walkthrough pauses in wall-clock time` |
| `66c1d0c` | QA | `docs(qa): record Miuix V2 milestone-1 slices, tests and Android device recordings` |

### Miuix 交互重构 V2 · 第一阶段复核修复与批次 D

| 提交 | 批次 | 说明 |
| --- | --- | --- |
| `16ec5d4` | 复核 | `fix(v2): unify post-renew feedback, single search exit and detail action hierarchy` |
| `1f7a5bf` | D | `feat(subscriptions): unify Batch D detail/form collapsing headers and AdaptiveSheet modals` |
| `8d233da` | 实机 | `test(integration): add real-control Batch D walkthroughs without router skipping` |
| `e442269` | QA | `docs(qa): record V2 Batch D review fixes, unified modals and trimmed device recordings` |

---

## 二之负一、V3 液态玻璃按钮、可调底栏与批次 E 交付证据

### 1. 真机实测发现并修复的两个真实生产缺陷

- **嵌套详情页系统返回后底栏消失（`e455d03`）**：`MainShell` 原本仅读取静态 `navigationShell.shellRouteContext.routerState.matchedLocation`，未监听 `GoRouter.routerDelegate`；从 `/subscriptions/:id` 按系统返回后 `isRootMainRoute` 滞留为 `false`，导致底栏不再恢复。已改为 `ListenableBuilder(listenable: router.routerDelegate)` 实时读取 `uri.path`，已在真机录屏 `v3_3`（`00:14 → 00:16`）验证底栏即时恢复。
- **底栏重命名弹窗退场动画期间控制器提前释放（`80a3519`）**：`NavigationSettingsScreen._renameItem` 在 `showDialog` 返回后同步调用 `ctrl.dispose()`，触发 `TextEditingController was used after being disposed` 红屏并级联破坏 `Overlay`/`GlobalKey`。已抽离为独立 `_RenameDockItemDialog` `StatefulWidget` 托管控制器生命周期，并补充回归单测与真机 `v3_2` 连续验证。

### 2. V01–V15 专项验收矩阵

| ID | 验收项 | 状态 | 证据 / 说明 |
| --- | --- | --- | --- |
| V01 | 默认升级兼容与浅/深/系统动态切换 | `通过（自动化 + Android 真机）` | `dock_customization_test.dart`、真机 `v3_4` 浅↔深实时切换 |
| V02 | 圆形/保存/更多按钮按住、滑出取消、加载锁宽与连点防护 | `通过（自动化 + Android 真机）` | `glass_action_test.dart`（加载宽度 `93.0 == 93.0`）、真机 `v3_1` |
| V03 | 编辑保存断网保留草稿 / 仅重试同步 | `局部自动化通过` | 既有 `subscription_form` / `chained_journeys` 覆盖；真机断网待真实服务端 |
| V04 | 行内轻量 `⋯` 菜单不冒泡详情、旋转后定位 | `通过（自动化 + Android 真机）` | `glass_action_test.dart`（0 `BackdropFilter`）、真机 `v3_1`；物理横屏待测 |
| V05 | 排序/隐藏/改名持久化与重启恢复、更多菜单进隐藏页 | `通过（自动化 + Android 真机）` | `dock_customization_test.dart`、`navigation_settings_test.dart`、真机 `v3_2`（日志→动态置顶、隐藏仪表盘、`⋯` 进入） |
| V06 | 设置页三态草稿隔离、预览不发请求、放弃确认与保存 | `通过（自动化 + Android 真机）` | `navigation_settings_test.dart`、真机 `v3_2` & `v3_4` |
| V07 | 三种标签/三搜索位置/窄屏/1.5× 字号/矮横屏几何降级 | `通过（自动化）` | `dock_customization_test.dart`（`DockGeometry` ≥48dp 热区不改存储值） |
| V08 | 横拖跨槽松手提交一次、取消回弹、不触发排序、单次触觉 | `通过（自动化 + Android 真机）` | `floating_liquid_bottom_bar_test.dart`（`hapticsDuringDrag == 3` 零重复）、真机 `v3_3` |
| V09 | 滚动收缩/隐藏滞回（28dp/14dp）与边缘展开 | `通过（自动化 + Android 真机）` | `dock_customization_test.dart`、真机 `v3_3` |
| V10 | 独立搜索跨标签往返与取消返回来源分支 | `通过（自动化 + Android 真机）` | `dock_customization_test.dart`、真机 `v3_3`（日志→搜索「云盘」→取消回日志） |
| V11 | 切服保留导航外观并清理业务状态/搜索来源 | `通过（自动化）` | `dock_customization_test.dart` |
| V12 | 1000 项滚动 20s 玻璃开/关性能与模糊层数恒定 | `通过（Android 真机 Debug）` | 见下表；`backdropFilters` 恒定 `6`（开）/ `0`（关）；`flutter test` 不支持 `--profile`，故以 Debug 构建实测并如实标注 |
| V13 | 关闭玻璃、减少动态、shader 降级可读实底回退 | `通过（自动化 + Android 真机）` | `glass_action_test.dart`、`navigation_settings_test.dart`、真机 `v3_4` |
| V14 | 平板侧栏↔手机底栏互换与旋转保留选中 ID/编辑草稿 | `通过（自动化）` | `tablet_adaptive_test.dart`（`PUT` 1 次）；物理平板硬件旋转待测 |
| V15 | 系统返回一次退一层、贴底 20dp 边缘返回保护 | `通过（自动化 + Android 真机）` | `floating_liquid_bottom_bar_test.dart`、真机 `v3_3`（修复 `e455d03` 后验证）；iOS 边缘返回待测 |

### 3. 全量自动化门禁与构建产物（源提交 `80a3519`）

- `flutter analyze --no-pub`：**0 issues**（`ANALYZE=0`）
- `flutter test --no-pub -r expanded`：**212 / 212 全部通过**（`TEST=0`，零警告）
- `dart run tools/check_release_artifacts.dart --check-project`：**PASSED**（`CHECK_PROJ=0`）
- 证据目录（仓库外）：`C:\Users\70436\.gemini\antigravity\brain\3d1ccf40-9d2a-4c48-8ac9-17e86296fe3e\miuix-v3-glass-evidence\`
  - `logs/baseline-d-patch.txt`、`logs/test-and-analyze.txt`、`logs/android-debug-build.txt`、`logs/device-integration-34e2490d.txt`、`logs/perf-benchmark-34e2490d.txt`
  - **Android Debug APK**：`apks/debug/app-debug.apk`（`182,073,339` 字节，`dev.sqdevs.substracker` `1.1.0+2002`，`minSdk=24`/`targetSdk=36`/`compileSdk=37`）
  - **APK SHA-256**：`c13333e5e4285e67e3831f39c39f5cf0f6664c2a7452307123352c1110f98484`（详见 `apks/debug/SHA256SUMS.txt`）

### 4. Android 13 真机 4 段连续录屏（单会话 4/4 `All tests passed!`，FFmpeg 精剪）

- **设备**：`22021211RC`（`34e2490d`，Android 13 / API 33，`1080×2400`，`svc power stayon usb` 已在收尾后恢复为 `0`）
- **脚本**：`integration_test/glass_dock_journey_test.dart`（**零 `router.go` 跳过**，单次 `MainActivity` 会话连续运行 4/4 `EXIT=0`，已逐段 `read_file` 目检无白屏/红屏/黑帧/桌面帧）：
  1. `v3_1_create_save_row_menu_cancel.mp4`（`18.01s`，`1,175,924` 字节）：`+` 按压滑出取消 → 点击 `+` 新建「V3 玻璃测试」置顶保存 → 行内 `⋯` 操作表打开与关闭（不误开详情）。
  2. `v3_2_dock_customize_reorder_hide_restart.mp4`（`30.43s`，`1,864,182` 字节）：进入 `/settings/navigation` → 三种标签模式切换 → 「灵动」预设 → 日志上移首位并重命名为「动态」（零红屏） → 隐藏仪表盘 → 应用 → 顶部 `⋯` 进入隐藏仪表盘 → 卸载容器模拟冷启动重启恢复。
  3. `v3_3_search_detached_scroll_drag_back.mp4`（`19.17s`，`1,723,494` 字节）：日志→底栏独立搜索「云盘」→取消回日志 → 订阅页滚动紧凑收起/展开 → 打开详情系统返回（底栏即时恢复） → 横向拖滑底栏切至仪表盘。
  4. `v3_4_light_dark_complex_low_motion_batch_e.mp4`（`22.96s`，`1,836,087` 字节）：浅色仪表盘/日志 `AdaptiveSheet` → 设置切换深色 → 批次 E「时区与调度」折叠头与玻璃胶囊 → 预览复杂/实色背景切换 → 关闭液态玻璃总开关验证实底降级横幅与保留参数。

### 5. V12 真机 1000 项滚动基准（Debug 构建如实标注）

> 说明：当前 Flutter `3.50.4` 的 `flutter test` 子命令不支持 `--profile` 参数（日志记录 `Could not find an option named "--profile"`），故在同设备 `34e2490d` 以 Debug 构建（Impeller OpenGLES）运行 `integration_test/glass_perf_benchmark_test.dart`（20s/轮，`EXIT=0`）。`buildP95Ms` 峰值包含 Debug JIT 与 `tester.drag` 注入开销，关键指标为模糊层数恒定与同模式相对差异。

| 轮次 | 帧数 | 活跃 `BackdropFilter` | Build P50 / P95 (ms) | Raster P50 / P95 (ms) | Jank (>16.67ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `glass_on_1000` | 346 | **6**（不随 1000 项增长） | `1.06` / `194.21` | `12.91` / `18.87` | `231` (`66.76%`) |
| `glass_off_1000` | 335 | **0** | `1.21` / `197.22` | `6.41` / `8.04` | `71` (`21.19%`) |

- **内存参考**（同机运行期间采样 `dumpsys meminfo dev.sqdevs.substracker`）：活跃态 `305,117 KB PSS / 326,864 KB RSS`，后台空闲态 `189,630 KB PSS / 303,912 KB RSS`。

### 6. 未覆盖缺口（如实保留）

- **iOS 真机/模拟器**：原生 `UIGlassEffect` / `UIVisualEffectView` 层级、深浅模式实时切换与边缘侧滑返回未做真机录屏验证。
- **物理平板硬件旋转**：已通过 Widget 级断点与草稿保留测试（V14），尚未在物理平板实机录制。
- **V12 Profile / Release AOT 帧时**：`flutter test --profile` 当前不受支持，需后续接入 `flutter drive --profile` 或真机 DevTools Profile 复测绝对帧率。
- **生产后端与系统闹钟回执**：全部真机录屏均使用受控内存替身仓库，未连接真实生产服务器或检验 OS 级后台闹钟真实送达。

---

## 二之零、Miuix 交互重构 V2 · 批次 D 与复核修复交付证据

### 1. 第一阶段复核条件闭环（`16ec5d4`）

- **合并续订反馈，消除重叠**：`showRenewSheet` 新增 `showSuccessSnackBar`（默认 `true`）；详情页统一接管提示，续订离开临期时合并为单条 `「名称」已续订至 YYYY-MM-DD，已移出临期列表`，非临期仅提示 `续订成功，新到期日：YYYY-MM-DD`。返回列表前主动 `hideCurrentSnackBar()`，避免顶部横幅与底部 `SnackBar` 叠加。
- **详情动作层级与搜索单退出**：移除详情页独立 `OutlinedButton('删除')` 与冗余 `_deleteSub`，仅保留 `续订`（主操作）、`编辑`、`更多操作`（内含「删除订阅」二次确认）。订阅搜索栏将 `Key('search_cancel_button')` 移至左侧返回箭头（`tooltip: '取消搜索'`），移除重复的右侧「取消」文字按钮，保留独立 `清空搜索` 按钮。
- **仪表盘「7 天内」真实钻取往返**：`DashboardScreen` 在跳转 `/subscriptions?quick=due7` 前记录 `sourceRoute: '/dashboard'`；订阅列表显示 `来自仪表盘 · 临期钻取（7 天内到期）`，「恢复原筛选」原地恢复，系统返回则退出钻取并回到仪表盘，再次进入「订阅」确认原筛选条件与查询词完好恢复。
- **补测纳入**：应用复核包 `v2-extra-tests.patch`（`test/features/subscriptions/subscriptions_v2_interaction_test.dart` 两项 `V2 ` 补测）全部通过。

### 2. 批次 D 折叠头部与 `AdaptiveSheet` 统一（`1f7a5bf`）

- **折叠头部升级**：`SubscriptionDetailBody` / `SubscriptionDetailScreen`（P05，支持 `showHeader` / `onBack` / ID 变更重置滚动 / `PopScope` 清除 `SnackBar`）、`SubscriptionFormScreen`（P04/P06，保留脏表单退出确认与 `Key('sub_form_save_button')`）改为 `CustomScrollView` + `MiuixCollapsingHeaderSliver`；`SubscriptionEditLoader` 绑定 `ValueKey('edit_form_${id}')` 确保旋转不丢草稿。
- **五个弹层迁移至 `AdaptiveSheet`**：`subscription_actions_sheet.dart`（X04）、`payment_editor_sheet.dart`（X06）、`lunar_date_picker_sheet.dart`（X08）、`math_amount_field.dart`（X07，`MathKeypadSheet` 保留 `Esc`/`Enter` 快捷键）、`reminder_rules_editor.dart`（X09–X10，`_RuleEditorSheet` 与 `_openTemplatesSheet`）。
- **1.5× 大字号溢出修复**：`MathAmountField` 算式预览角标改用 `Flexible` + 省略号防止窄屏挤压；`PaymentEditorSheet` 与 `SubscriptionFormScreen` 的币种与周期下拉框补齐 `isExpanded: true`，并在大字号（`textScaler.scale(14) >= 18`）下将金额与币种改为纵向排列。

### 3. 全量验证与测试统计

- `flutter analyze --no-pub`：**0 issues**（`FINAL_ANALYZE=0`）
- `flutter test --no-pub -r expanded`：**197 / 197 全部通过**（`TEST=0`，新增 `batch_d_detail_form_test.dart` 6 项：单退出/无独立删除/合并反馈、仪表盘 7 天钻取往返、Form/PaymentEditor/MathKeypad/LunarDatePicker 1.5×+300px 键盘无溢出、RuleEditorSheet 1.5×+300px 无溢出、Detail 1.5×+300px 无溢出、平板 `1280×800 → 800×1280 → 390×844 → 1280×800` 旋转保持同一 ID 与编辑草稿；另有 `v2-extra-tests.patch` 2 项）
- `dart run tools/check_release_artifacts.dart --check-project`：**PASSED**（`CHECK=0`）
- 完整日志：`miuix-v2-batch-d-evidence/logs/test-and-analyze.txt`

### 4. Android 13 真机零 `router.go` 连续录屏（FFmpeg 精剪）

- **设备**：`22021211RC`（`34e2490d`，Android 13 / API 33，`1080×2400`）
- **脚本**：`integration_test/miuix_v2_batch_d_test.dart`（**全程零 `router.go` 跳过**，仅在 `MainActivity` 启动后开始录屏，已通过 FFmpeg 裁剪去除白屏启动与手机桌面，日志 `miuix-v2-batch-d-evidence/logs/device-integration-34e2490d.txt`）：
  1. `path1_search_filter_detail_renew_edit`（**PASSED，`EXIT=0`，44s**）：`miuix-v2-batch-d-evidence/recordings/batch_d_search_filter_renew_edit.mp4`（`39.87s`，`2,237,199` 字节）。已逐帧核验：折叠头 → 搜索单退出箭头 + 真实软键盘输入「云盘」 → 筛选 `AdaptiveSheet` 选「云服务」 → 键盘提交 → 打开详情（无独立删除按钮） → 续订弹层确认（单条 `续订成功，新到期日：2027-01-31`） → 编辑 → `MathKeypadSheet` 算式 `20+5=¥25.00` → `LunarDatePickerSheet` 切换农历/公历 → 保存返回详情（`¥25.00`） → 返回原搜索结果且底栏恢复。
  2. `path2_dashboard_due7_renew_back`（**PASSED，`EXIT=0`，21s**）：`miuix-v2-batch-d-evidence/recordings/batch_d_dashboard_due7_renew_back.mp4`（`16.53s`，`1,282,079` 字节）。已逐帧核验：点击「仪表盘」 → 点击「7 天内到期」 → 显示「来自仪表盘 · 临期钻取（7 天内到期）」 → 打开详情续订（单条 `「云盘节点 3」已续订至 2027-01-31，已移出临期列表`） → 返回清空 `SnackBar`，仅留 1 条合并横幅与 1 条钻取横幅（无叠加） → 系统返回回到仪表盘 → 切换「订阅」确认原筛选恢复。
- **当前版本 Android Debug APK（源提交 `8d233da`）**：
  - `miuix-v2-batch-d-evidence/apks/debug/app-debug.apk`（`181,932,615` 字节）
  - SHA-256：`d05b33bdd1a0eaa1390f9c20060ccdb60f4e86b1f16b95175796b0579f85b9bb`
  - `aapt2`：`dev.sqdevs.substracker`、`1.1.0`（`versionCode=2002`）、`minSdk=24`、`targetSdk=36`、`compileSdk=37`
  - `apksigner`：`Android Debug` 证书（SHA-256 `08afddd10f56ed60350dfb973508f7f430d7a812fb3c411ccdfb2c64fb49949b`）
  - 校验清单与构建日志：`miuix-v2-batch-d-evidence/apks/debug/SHA256SUMS.txt`、`logs/android-debug-build.txt`

### 5. 当前已知缺口（评审通过后再推进 E、F）

- 批次 **E**（仪表盘、日志、设置其余子页、登录/应用锁、更新弹层推广统一规范）与 **F**（全量跨端连续验收与收尾）尚未启动。
- **iOS 边缘返回手势与真机/模拟器录屏**、**物理平板旋转录屏**、**真机 1.5× 系统字体录屏** 以及 **连接真实生产服务端/系统闹钟回执验证** 仍列为待测（当前 `1.5×` 与平板旋转已通过自动化 Widget 测试，真机录屏仍使用内存替身数据）。

---

## 二、Miuix 交互重构 V2 · 首轮交付与实机证据（批次 A + B + C，摘要保留）

### 1. 前后交互差异摘要

- **统一壳层与底部避让（`af65e5b`）**：新增 `ShellLayoutScope`、`ShellChromeController`、`AdaptivePageScaffold` 与 `MiuixCollapsingHeaderSliver`；由 `MainShell` 统一输出底栏可见性（根页面且非搜索、非键盘弹出）与 `contentBottomPadding`，移除订阅页与设置页各自硬编码的 `160` / `92` / `78` 补偿。重复点按当前根标签仅通知回顶展开，不触发额外刷新。
- **订阅折叠头部与搜索/筛选/续订返回（`439f99e`）**：
  - 浏览态大标题 `30sp` 随上滑连续收为紧凑 `20sp` + 数量徽章 + 紧凑搜索图标，隐藏控件同步退出点击区与读屏顺序；矮横屏直接紧凑形态。
  - 新建入口从悬浮 FAB 移至右上角 `+`（保留 `Key('add_subscription_fab')` 与「新建订阅」语义标签），不再遮挡末行内容。
  - 区分搜索草稿（`searchDraft`）、已提交查询（`searchQuery`）、筛选草稿与进入前锚点快照；进入搜索自动隐藏主导航并弹出键盘，输入即时本地预览不发请求；筛选面板采用统一三分结构 `AdaptiveSheet`（实时命中条数、重置仅改草稿、取消保留搜索词）；取消搜索按锚点恢复（误差 ≤ 4 逻辑像素）。
  - 临期钻取进入时暂存原条件并清空当前搜索词以免误过滤；续订离开临期返回列表时展示绿色「已移出临期列表」反馈；宽屏过滤隐藏选中项显示「当前订阅不在筛选结果中」并提供「清除筛选」操作。
- **设置、通知渠道与 Bark 未保存返回（`b31ca38`）**：
  - 新增 `PreferenceNavigationRow` / `PreferenceSwitchRow` / `PreferenceOptionRow` / `PreferenceDangerRow` 统一四类交互语义。
  - 设置首页与通知渠道列表升级为 `MiuixCollapsingHeaderSliver`，返回子页保持滚动位置；渠道摘要区分「已启用」与「已配置」计数。
  - Bark 等渠道详情页建立基线快照与 `PopScope` 未保存确认（「继续编辑」保留输入 / 「放弃」返回列表）；工具栏返回与系统返回共用同一保护；保存成功后清空脏状态；底部操作栏随软键盘上抬。渠道开关保存失败仅原地回滚开关，不跳页。

### 2. 自动化测试与校验结果

- 基线确认（`41c0ae1`）：`179 / 179` 通过（日志 `miuix-v2-slice1-evidence/logs/baseline-179.txt`）。
- 批次 A+B+C 完成后（`f5cc9a2`）：
  - `flutter analyze --no-pub`：**0 issues**（`ANALYZE_EXIT=0`）
  - `flutter test --no-pub -r expanded`：**189 / 189 全部通过**（`TEST_EXIT=0`，新增 10 项 shell/折叠头/Script 1–6 行为与几何测试）
  - `dart run tools/check_release_artifacts.dart --check-project`：**PASSED**（`PROJECT_CHECK_EXIT=0`）
  - 完整日志：`miuix-v2-slice1-evidence/logs/test-and-analyze.txt`

### 3. Android 13 真机集成验证与连续录屏

- **设备**：`22021211RC`（`34e2490d`，Android 13 / API 33，`1080×2400`）
- **运行脚本**：`integration_test/miuix_v2_slices_test.dart`（日志 `miuix-v2-slice1-evidence/logs/device-integration-34e2490d.txt`）
  - `slice1_subscriptions_flow`：**PASSED（`SLICE1_EXIT=0`）** — 录屏 `miuix-v2-slice1-evidence/recordings/phone_subscriptions_search_filter_renew.mp4`（`4,530,244` 字节）。已抽帧核验：折叠头 `订阅 40 项` → 搜索态隐藏底栏 + 中文键盘输入「云」→ 筛选草稿面板取消保留查询 → 取消搜索回锚点 → 临期钻取 → 详情页续订弹层确认续订。
  - `slice2_settings_bark_flow`：**PASSED（`SLICE2_EXIT=0`）** — 录屏 `miuix-v2-slice1-evidence/recordings/phone_settings_bark_unsaved_back.mp4`（`10,009,000` 字节）。已抽帧核验：设置页 → 通知渠道（已启用/已配置分列）→ Bark 详情输入密钥 → 返回弹出「放弃未保存的更改？」→ 继续编辑保留输入 → 放弃返回列表 → 开关失败提示「切换失败，已回滚」并原地恢复开关。
- **当前版本 Android Debug APK（源提交 `f5cc9a2`）**：
  - `miuix-v2-slice1-evidence/apks/debug/app-debug.apk`（`181,931,043` 字节）
  - SHA-256：`3064104de851e2421043b54b984a90059e88d9f0bda52e285097bd127cd9a653`
  - 校验清单与构建日志：`SHA256SUMS.txt`、`logs/android-debug-build.txt`

### 4. 当前已知缺口（下一阶段推进）

- 批次 **D**（详情/编辑/续费/双历/算式/支付/规则全面复用统一组件）、**E**（仪表盘、日志、设置其余子页、登录与应用锁、更新弹层推广）、**F**（全量连续操作与几何验收收尾）尚未实施。
- 本轮真机录屏覆盖 Android 手机竖屏两段核心路径；**平板实机旋转**、**iOS 真机/模拟器边缘返回与录屏** 及 **1.5× 真机字体录屏** 待后续批次补齐。
- 集成测试数据源与仓库仍为受控内存替身，不等同连接生产服务端或操作系统真实闹钟回执。

---

## 二之二、第五轮独立复核修复与证据（摘要保留）

### 0. 修复前基线探针复现（3 项预期失败）

从 `SubsTracker-App-Recheck-5.zip` 原样导入 `test/review/rule_leave_detail_test.dart` 与 `test/review/distant_exact_test.dart`，完整输出保留至 `recheck5-evidence/logs/baseline-probes.txt`，精确复现 **3 项预期失败**：
- `rule_leave_detail_test.dart`：关闭详情页开关后立即返回 `/subscriptions`，待请求完成后 `gw.pending` 仍残留 `[1807277302]`。
- `distant_exact_test.dart`：`on_expiry` 与 `before_expiry`（2027-03-10，距 2026-12-10 约 90 天）在 `e66c70d` 上均返回空数组。

### 1. 全局同步从详情页生命周期解耦（`33ba379`）

- 新增容器级动作服务 `lib/features/subscriptions/reminder_rule_actions.dart`（`ReminderRuleActions` / `reminderRuleActionsProvider`）：在发起时捕获 `SessionStamp`，写入成功后仅在容器存活且活动会话代次未变更时调用 `bootstrapControllerProvider.notifier.refresh()`（继而由 `SessionEffects` 触发全量 `ScheduleReconciler.reconcile(...)`），不依赖任何页面的 `mounted` 或 `WidgetRef`。
- `lib/features/subscriptions/subscription_detail_body.dart`：`_toggleRule`、`_acknowledgeRule` 与 `_retryRuleSyncOnly` 改为委托 `ReminderRuleActions`；以计数 `_selfRefreshCount` 替代单一布尔 `_selfRefreshing`；`mounted` 与 `widget.subscriptionId` 仅用于局部 UI、提示与 `_loadReminders()`，绝不阻塞返回或跳过会话级同步。
- 扩展 `test/features/notifications/detail_rule_sync_test.dart`（新增逾期确认后立即返回、平板主从 `sub-1`→`sub-2` 途中切换、写入途中退出登录 3 项场景；原有 5 项完整保留）。
- 验证：`rule_leave_detail_test.dart`、`detail_toggle_schedule_test.dart`、`detail_rule_sync_test.dart`、`subscription_detail_test.dart` 与 `chained_journeys_test.dart`，**15/15 全部通过**。

### 2. 恢复远期固定日期提醒排程能力（`2a532af`）

- `lib/core/domain/local_reminder_scheduler.dart`：移除日级固定单日规则（`on_expiry` 及非 `range` 的日级 `before_expiry`）上的 `horizonEndDay` 截断，保留所有将来候选并按时间与其他计划合并、去重后再受 `maxSlots` 上限约束；`before_expiry` `range` 与 `after_expiry` 仍受 `horizonDays` 约束以限制重复区间枚举成本。
- 补充 `test/core/domain/local_reminder_scheduler_test.dart`：覆盖第 60/61 天边界（`range` 仍截断在 60 天）、年付 365 天、非 UTC 时区（`Asia/Shanghai` / `America/New_York` 跨夏令时）、远期同日冲突去重（平局按 `rule.id` 稳定打破）、`maxSlots` 容量已满让位给更近提醒。
- 验证：上述 8 个调度与回归测试文件共 **39/39 全部通过**。

### 3. 当前版本 Android Debug APK 构建产物（源提交：`2a532af`）

自干净 `git archive 2a532af900b60811b8416323b675f29ccdeea51d`（解压至 `C:\` 避开跨盘 Kotlin 增量缓存问题）构建并保留至仓库外证据目录：
- 路径：`recheck5-evidence/apks/debug/app-debug.apk`
- 字节数：`181,882,231`
- SHA-256：`db43ce94a71e40a9657790a174d31c79684f717578c89f0ad2d7fdc7a26f447f`
- `aapt2 dump badging`：`dev.sqdevs.substracker`、`versionName='1.1.0'`、`versionCode='2002'`、`compileSdkVersion='37'`、`targetSdkVersion='36'`、`minSdkVersion='24'`（`AAPT2_EXIT=0`）
- `apksigner verify --print-certs`：`C=US, O=Android, CN=Android Debug`，SHA-256 `08afddd10f56ed60350dfb973508f7f430d7a812fb3c411ccdfb2c64fb49949b`（`APKSIGNER_EXIT=0`）
- 另附：`recheck5-evidence/apks/debug/SHA256SUMS.txt` 与 `recheck5-evidence/logs/android-debug-build.txt`

---

## 二之三、第四轮独立复核修复与证据（摘要保留）

### 0. 修复前基线探针与 Web 语义对照

- 从 `SubsTracker-App-Recheck-4.zip` 原样导入 `test/review/detail_toggle_schedule_test.dart` 与 `test/review/range_boundary_test.dart`，完整输出保留至 `recheck4-evidence/logs/baseline-probes.txt`，精确复现 **4 项预期失败**：
  - `detail_toggle_schedule_test.dart`：关闭详情页唯一规则后仍残留 `[1807277302]`（未自动撤销）。
  - `range_boundary_test.dart`：`3 days / 0d`、`45 days / 40d`、`24 hours / 20h` 均漏掉首个可触发时段（分别为 `null`、`12-20 09:00`、`12-10 17:00`）。
- 在 `E:\Tools\SubsTracker` 执行 `web-reference.mjs`，输出保留至 `recheck4-evidence/logs/web-parity.txt`：`days 3`、`days 45`、`hours 24` 全部返回 `{ fire: true }`。

### 1. 详情页规则开关与确认后自动重排本地通知（`b103188`）

- `lib/features/subscriptions/subscription_detail_body.dart`：新增 `_ruleSyncFailed`、`_syncAfterRuleMutation(targetSubId, stamp, successMessage)` 与只读 `_retryRuleSyncOnly()`。
- `_toggleRule` 与 `_acknowledgeRule` 在写入前捕获 `(targetSubId, stamp)`，忽略切服或切换订阅后的迟到响应；写入成功后触发 `_loadReminders()` 与完整 `bootstrapControllerProvider.notifier.refresh()`（通过真实 `SessionEffects` 自动触发全量 `ScheduleReconciler.reconcile(...)`，而非单订阅局部重排）。
- 若远端写入成功但本地重排/刷新失败，展示 `PageStatusBanner.warning` 与 `SnackBarAction`（「`已保存，提醒同步失败`」/「`重试同步`」），重试仅执行只读同步，不重复写入。
- 验证：`test/review/detail_toggle_schedule_test.dart`（原样回归）、`test/features/notifications/detail_rule_sync_test.dart`（5 场景：开→关→开、写入失败、同步失败与只读重试、A→B 切换迟到响应丢弃、保留其他订阅待发通知）与 `test/features/subscriptions/subscription_detail_test.dart`，**8/8 全部通过**。

### 2. 提前区间规则边界与到期日语义对齐 Web（`dd6f951`）

- `lib/core/domain/local_reminder_scheduler.dart`：
  - 新增 `_hasExplicitSlots(List<String> rawHours)` 区分显式配置时段与空/通配符时段。
  - **日级 `before_expiry` `range`**：移除 30 天硬编码上限与 `d >= 1` 遗漏，改为 `[expiryDay - value, expiryDay]`（含到期日 `d == 0`，标题 `'今日到期提醒'` / 文案 `' 今天到期'`）与 `[nowDay, nowDay + safeHorizon]` 求交集；同日同时命中 `on_expiry`（rank `0`）与 `range`（rank `value * 24`）时自动仅保留 `on_expiry` 一次。
  - **日级 `exact` / `on_expiry`**：仅在 `[nowDay, horizonEndDay]` 窗口内写入 `dayNonOverdueMatches`。
  - **小时级 `before_expiry` `range`**：移除 12 小时硬编码上限，改为 `[expiryUtc - value*h, expiryUtc]` 与 `(nowUtc, horizonEndUtc]` 求交集；显式时段按当地日遍历配置 `slots`，空/通配符时段通过整数除法快速跳过过去时刻并按小时步进（受 `maxSlots` 约束）。
- 同步更新受到期日语义修正影响的测试预期：`test/review/coincident_rules_test.dart`（保留正反序同日去重并显式断言次日 `12-11` 到期日保留）与 `test/features/notifications/schedule_reconciler_test.dart`（3 项同日规则对齐测试），并在 `test/core/domain/local_reminder_scheduler_test.dart` 补充到期日、`on_expiry` 优先级、`value: 3650` 边界与 `48h` 显式/通配时段测试。
- 验证：上述 7 个测试文件共 **34/34 全部通过**（`test/review/range_boundary_test.dart` 原样保留未修改）。

### 3. J07 / X09-A 升级为真实业务自动触发排程验证（`8da90de`）

- `test/features/journeys/chained_journeys_test.dart`：移除手写 `reconcileFor` 与假 `BootstrapController`，接入真实 `BootstrapController`、`buildSessionEffectsHandler`、`appScheduleReconcilerProvider` 与 `_LiveBootstrapRepo` / `_NoopWidgetSync`；清理夹具默认注入的 `sub-1` 后仅通过只读 `pendingFor(subId)` 断言结果。
- 覆盖完整 UI 动作自动联动：初始为空 → 添加 `on_expiry once`（自动 `[12-10 09:00]`）→ 改为 `every_hour`（自动 `[12-10 09:00, 12-10 18:00]`）→ 为 `sub-overdue` 添加 `after_expiry 24h`（自动 ≥2 条且间隔 24h，`sub-due-today` 不受影响）→ 点击「确认逾期不再催促」（`sub-overdue` 自动清空，`sub-due-today` 保留）→ 跳转 `sub-due-today` 详情关闭规则开关（`sub-due-today` 自动清空）。
- 验证：`chained_journeys_test.dart` **3/3 全部通过**。

### 4. 范围说明与下一阶段准入

- **构建产物说明**：`recheck2-evidence/` 中保留的 5 个 APK 构建自 `3c82535`，**未**针对第四轮提醒修复重新打包；本地代码已满足提交草稿 PR 并进入双平台 CI 验证的条件。
- **发布基准提醒**：在 `pubspec.yaml` 尚未递增 `buildNumber`（当前仍为 `2002`）前，**禁止**单独执行 `--update-baseline`，否则 `--check-project` 会因 `buildNumber <= lastPublishedMaxVersionCode` 失败。
- **待真机/CI 项保持诚实**：数据源与通知网关仍为自动化测试替身，不等同物理真机系统闹钟送达回执或 macOS Xcode 签名 IPA 校验。

---

## 二之四、第三轮复核修复与证据（摘要保留）

### 0. 修复前基线探针复现（2 项预期失败）

从 `SubsTracker-App-Recheck-3.zip` 原样导入 `test/review/coincident_rules_test.dart`，完整输出保留至 `recheck3-evidence/logs/baseline-coincident-probe.txt`：
- 正序（`反序=false`）与反序（`反序=true`）均在首次排程错误产出 `[09:00, 18:00]`，且在上午触发后 10:00 刷新仍保留 `[18:00]`。

### 1. 多条日级提前规则同日命中对齐服务端优先级（`fa27bb3`）

- 对齐配套服务端 `src/services/scheduler.js#L328-L355`：`lib/core/domain/local_reminder_scheduler.dart` 对同一订阅、同一当地日的日级非逾期规则（`on_expiry` / `before_expiry` 且非小时级）先汇总排序（`on_expiry` rank `0` < `before_expiry` rank `value * 24`；同 rank 下 `exact` 优先于 `range`；再按 `rule.id` 稳定打破平局），仅按**最紧的一条规则**及其窗口策略生成计划与 `onceKey`。
- **不全局按天压制**小时级规则与独立 `after_expiry` 逾期规则（6h / 48h / 720h 回归全部保持通过）。
- **语义说明**：台账中的 `consumed` 仍明确定义为基于 `scheduledAtUtc <= nowUtc` 的推定消费，不宣称已取得操作系统真实送达回执。
- 验证：`coincident_rules_test.dart`（正反序）、`schedule_reconciler_test.dart`（禁用回退、更紧 `every_hour` vs 更宽 `once` 及反向、小时级与独立逾期不被压制、续费换 `expiryDate`、重启），共 **28/28** 通过。

### 2. 「同步于 未同步」文案修复与矮横屏滚动可达性（`fb18ddb`）

- `lib/features/subscriptions/subscriptions_screen.dart`：新增 `_formatSyncStatus`，无时间戳时副标题显示「`自建示例 · 未同步`」、离线横幅显示「`离线 · 未同步`」；有时间戳时才加「`同步于 HH:MM`」/「`上次同步 HH:MM`」。
- 非侧栏模式下 `bottomPad` 由 `148.0` 调增至 `160.0`。
- `test/features/subscriptions/subscriptions_ui_test.dart` 新增两项测试：验证同步状态文案及 `844×390` 矮横屏滚到底后末行卡片底边严格高于 `FloatingLiquidBottomBar` 顶边，并成功点击末行「更多操作」弹出含「续订 / 编辑 / 克隆订阅 / 删除订阅」的操作表（**3/3** 通过）。
- 刷新保留两张高清截图至 `recheck3-evidence/screenshots/`：`P03_subscriptions_short_landscape.png` 与 `P03_subscriptions_short_landscape_scrolled.png`。

### 3. 发布版本基准严格校验与发版后维护机制（`c248e2c`）

- `tools/check_release_artifacts.dart` 新增纯函数与 CLI 模式：
  - `resolvePreviousVersionCode` / `--resolve-previous-vc`（严格正整数正则 `^[1-9][0-9]*$`，非整数/负数/空白均强失败，零静默回退）。
  - `updateReleaseBaselineFile` / `--update-baseline <int> --baseline-tag <tag>`（严格递增才写入 `tools/release_baseline.json`）。
- `.github/workflows/release.yml`：移除 `2>/dev/null` 静默比较，改用 `--resolve-previous-vc`；在 `release` job 的 `Create Release` 成功后新增 `Maintain release versionCode baseline` 步骤（配置 `RELEASE_VARS_TOKEN` 时自动更新仓库变量 `ANDROID_LAST_RELEASE_VERSION_CODE`，否则在 `GITHUB_STEP_SUMMARY` 输出明确更新命令）。
- CLI 实测日志保留至 `recheck3-evidence/logs/release-baseline-checks.txt`（`DEFAULT_BASELINE=2001 exit 0`、`VALID_ENV_2005=2005 exit 0`、`INVALID_ENV_ABC exit 1`、`PROJECT_CHECK exit 0`）。

### 4. J07 / X09-A 真实控件操作旅程与详情页自动重载修复（`eecf4b5`）

- 编写测试期间捕获并修复一个真实缺陷：`SubscriptionFormScreen` 编辑保存刷新 `bootstrapControllerProvider` 并返回已挂载的 `SubscriptionDetailScreen` 时，`SubscriptionDetailBody` 未监听外部数据变化导致继续显示陈旧规则；已在 `lib/features/subscriptions/subscription_detail_body.dart` 增加 `_selfRefreshing` 防重入与 `ref.listen(bootstrapControllerProvider, ...)` 自动重载详情与规则。
- 在 `test/features/journeys/chained_journeys_test.dart` 新增 `J07 + X09-A UI-driven` 完整控件链路（编辑 `on_expiry` 每天仅一次 → 对账 1 条 `09:00` → 改每个允许时段 → 对账 2 条 `09:00`/`18:00` → 新增逾期 24h「直到确认」规则 → 对账存在未来 24h 间隔计划 → 跳转详情点击真实「确认逾期不再催促」按钮 → 再次对账归零）。注：数据源与通知执行器仍为测试替身，非系统真实闹钟回执。
- 验证：`chained_journeys_test.dart`、`subscription_detail_test.dart` 与 `subscription_workspace_test.dart` **8/8** 通过。

---

## 二之五、第二轮复核缺陷修复与证据（摘要保留）

### 0. 修复前基线探针复现（3 项预期失败）

从 `SubsTracker-App-Recheck-2.zip` 原样导入两份探针并保存完整输出至 `recheck2-evidence/logs/baseline-probes.txt`：
- `overdue_interval_refresh_test.dart`（6h）：投递 `12-10 09:00` 后，刷新前下一条为 `18:00`，刷新后变成 `11:00`（实际间隔 **2h < 6h**）。
- `overdue_interval_refresh_test.dart`（48h）：刷新前下一条为 `12-12 09:00`，刷新后变成 `12-11 09:00`（实际间隔 **24h < 48h**）。
- `app_group_evidence_test.dart`：缺失 App Group 权限证据时错误列表为 `[]`（假通过）。

### 1. 逾期重复间隔跨刷新持久化（`4f2958b`）

- `lib/core/domain/local_reminder_scheduler.dart`：新增 `ScheduledLocalReminder.intervalKey` 与 `buildLocalReminderPlan(..., lastEmittedByIntervalKey)`，统一首轮规划与重排逻辑（键为 `serverId|subId|ruleId|expiryDate`），纯小时分支与时段窗口分支均遵守已持久化最近有效时刻。
- `lib/features/notifications/schedule_reconciler.dart`：`ReminderLedgerEntry` 持久化 `intervalKey`；明确说明 `consumed` 为**基于 `scheduledAtUtc <= nowUtc` 的推定消费**（应用被系统终止时无法观测操作系统级真实送达回执），而 `failed`、`cancelled` 与未来 `scheduled` 绝不视作已投递。
- **720h 长间隔保留策略**：常规记录保留未来计划与近 7 天历史；同时为每个非空 `intervalKey` 额外保留**单条最近** `consumed` 记录最长 **45 天**（覆盖最长 720h = 30 天间隔），避免台账无限膨胀且不被 7 天清理误删。
- **验证**：`overdue_interval_refresh_test.dart`（6h/48h）、`once_refresh_test.dart`、`substracker_regression_test.dart`（5/5）及 `schedule_reconciler_test.dart`（重启、720h 第 20/30 天刷新、失败/撤销/未到期不计入、切服隔离、改间隔 48h↔6h、续费换 `expiryDate`）全部通过。

### 2. iOS App Group 权限校验修复（`f4c192a`）

- 移除 `validateIpaPlists` 中依赖自定义 `Info.plist['AppGroup']` 字段的假检查（未向 `Info.plist` 添加任何伪字段）。
- 区分签名与未签名：
  - **已签名（`--ipa-signing-mode signed`）**：在 macOS 上解压 `.app` 与 `SubsTrackerWidgetExtension.appex`，通过 `codesign -d --entitlements :-` 校验双方 `com.apple.security.application-groups` 非空、一致且包含期望 App Group；在非 macOS 主机上**强失败**（不静默放行）。
  - **未签名（`--ipa-signing-mode unsigned`）**：严格解析 `ios/Runner/Runner.entitlements`、`ios/SubsTrackerWidget/SubsTrackerWidget.entitlements` 与 `SubsTrackerWidget.swift` 中 `kAppGroupId`，并显式输出 `code-signed entitlements UNVERIFIED`。
- `test/tools/app_group_evidence_test.dart`（6/6 通过）：覆盖缺失、宿主/扩展不一致、错误期望、正确匹配、未签名拒错期望及非 macOS 签名模式强失败。
- `.github/workflows/release.yml` 已按 `*-unsigned.ipa` / `*-signed.ipa` 传递对应 `--ipa-signing-mode` 与 `--ios-project-root .`。

### 3. Android 正式发布门槛补强（`ba09bf8`）

- 新增 `tools/release_baseline.json`（记录 `v1.0.0` 最高已发 `versionCode = 2001`）。
- `tools/check_release_artifacts.dart` 新增 `--require-cert-pin`（无 `--expect-cert-sha256` 即失败）与 `--previous-version-code <int>`（严格要求 `versionCode > previous`，拒绝重复与回退），并输出结构化 `APK_VERIFIED` 摘要（文件名、字节数、SHA-256、包名、版本、编号、`flutterAbis`、证书 SHA-256 与 DN）。
- `.github/workflows/release.yml` 在正式 Tag 发版时强制校验全部 4 个 Keystore Secret 与可信证书指纹 `ANDROID_RELEASE_CERT_SHA256`，构建前先用 `keytool -list -v` 核对指纹，并校验 `BUILD_NUMBER > max(baseline, ANDROID_LAST_RELEASE_VERSION_CODE)`。
- **旧调试签名迁移说明**：安装过 `v1.0.0`（`arm64: 2001` / `universal: 1`，签名不一致）的设备无法直接覆盖升级至正式 Release Keystore 签名的 `v1.1.0+2002`，需先备份服务端数据后卸载旧包重装一次；此后同 Keystore + 严格递增编号可平滑覆盖升级。

### 4. J05 / X06-A / J06 / J10 升级为真实控件驱动（`fdbc47a`）

- `lib/features/settings/backup_restore_screen.dart` 仅新增两个最小 Riverpod 注入点（`backupFilePickerProvider` / `backupFileSharerProvider`），默认仍调用真实 `FilePicker` 与 `SharePlus`。
- `test/features/journeys/chained_journeys_test.dart`：
  - **J05 + X06-A**：零手动调用仓库或 `refresh()`，全程点击仪表盘临期胶囊 → 打开详情 → 弹真实续订表确认续订 → 验证离开临期钻取后点「恢复原筛选」→ 弹真实编辑支付表改 ¥50→¥80 → 删除支付先取消（0 写入）再确认 → 每次返回仪表盘自动验证 ¥50 → ¥100 → ¥130 → ¥50。
  - **J10**：真实点击「复制占位模板」并拦截平台剪贴板校验 JSON（无明文令牌）→ 默认关闭敏感开关点击「导出文件」→ 点击选文件执行真实 `preflightBackupFile` → 切覆盖导入并取消 X18 弹窗（0 写入）→ 切合并导入提交并在 `restore_result_card` 验证全部 5 项统计。
- `test/features/subscriptions/subscription_workspace_test.dart`：
  - **J06**：使用同名跨币种夹具（`Cloud Drive` CNY 100 / USD 20，`due7`）→ 打开筛选面板确认「金额高到低」按钮禁用及提示文案 → 打开 USD 条目 → 窄切宽保留 `sub-usd` → 点击「编辑」进入真实 `SubscriptionFormScreen` 修改备注并保存（`PUT` 1 次、`POST` 0 次）→ 宽切窄返回保留「临期钻取」横幅 → 点击「恢复原筛选」。

### 5. 补充 12 张无障碍 / 矮横屏 / 键盘专项截图并修复真实溢出（`3c82535`）

- 在捕获 `P13_channel_bark_1.5x.png` 时捕获并修复了 `lib/features/settings/widgets/channel_field.dart` 中「已保存（留空保持不变）」标签与「清除此密钥」按钮在 1.5× 大字号下的 **2.6 px 水平 `RenderFlex` 溢出**（`Row` 改为 `SizedBox(width: double.infinity, child: Wrap(...))`）。
- 重截 `P13_channel_bark_1.5x.png` 通过（exit 0，零溢出）并人工视觉复查确认换行正常、无缺字方块。

---

## 三、保留构建产物与独立复核证据目录

为方便独立复核，本轮构建的全部 5 个 APK、校验和与日志均**完整保留**在仓库外证据目录：
`C:\Users\70436\.gemini\antigravity\brain\3d1ccf40-9d2a-4c48-8ac9-17e86296fe3e\recheck2-evidence\`
（源提交：`3c82535e7bd1b5f77b0f29af2460a4f768df2d77`；临时私钥 `.jks` 与源码构建目录已删除，仅保留公钥证书信息与产物。）

### 1. 构建产物（测试自签证书 SHA-256：`fdfafb4f87033b63f7f972d42d98bfb9cce3f84bdd293f5204f353997cf834f1`）

| 文件（相对 `recheck2-evidence/`） | 字节数 | 版本 / 编号 | Flutter 运行时 ABI | 文件 SHA-256 |
| --- | --- | --- | --- | --- |
| `apks/v1.1.0+2002/SubsTracker-v1.1.0-arm64-v8a.apk` | 22,832,600 | `1.1.0` / `2002` | `arm64-v8a` | `31cc89ac4a762879bbc95840e9e5fa0f161b0472cc611a193f8796eef01b4f3a` |
| `apks/v1.1.0+2002/SubsTracker-v1.1.0-universal.apk` | 40,314,474 | `1.1.0` / `2002` | `arm64-v8a,armeabi-v7a` | `e8a0671a9f04eb104f25022dbeb84e145eae24bb9b6b78c2be3835c3e98c1672` |
| `apks/v1.1.1+2003/SubsTracker-v1.1.1-arm64-v8a.apk` | 22,832,600 | `1.1.1` / `2003` | `arm64-v8a` | `d560db5e41077691b7dd776551e35a5e58a46acfb4d9b2acde9d108462638ee7` |
| `apks/v1.1.1+2003/SubsTracker-v1.1.1-universal.apk` | 40,314,474 | `1.1.1` / `2003` | `arm64-v8a,armeabi-v7a` | `1646d2c96a4fd56293dca557dacfc06e43a916914f5b4cbd27176c70abc8f1ad` |
| `apks/debug/app-debug.apk` | 181,870,867 | `1.1.0` / `2002` | debug（Android Debug 签名） | `f3273e5fb5f35215980a66213cbd0e4fa9b8cbf4e735a4c89336e000143b0a10` |

另附校验和文件：`apks/v1.1.0+2002/SHA256SUMS.txt`、`apks/v1.1.1+2003/SHA256SUMS.txt`。

### 2. 日志文件（`recheck2-evidence/logs/`）

- `baseline-probes.txt` — 修复前 3 项探针失败原始输出
- `test-signing-cert-info.txt` — 源提交 SHA、本地测试签名公钥指纹与 DN
- `aapt2-apksigner-v110-v111.txt` — 全部 5 个 APK 的 `aapt2 dump badging`、`apksigner verify --print-certs` 与 SHA-256
- `checker-positive-negative.txt` — `POS_V110=0`、`POS_V111=0`、`NEG1_DUP_VC=1`、`NEG2_NO_CERT_PIN=1`、`NEG3_WRONG_CERT=1`、`NEG4_MIXED_VERSIONS=1`、`PROJECT_CHECK=0`
- `test-and-analyze.txt` — 全量 `flutter analyze --no-pub`、`flutter test --no-pub -r expanded` 与 `--check-project`

### 3. 截图资产（共 62 张无头渲染 PNG，不等同真机验收）

- 原 50 张全路由截图：`screenshots/`（`P01–P16` × `phone_light` / `phone_dark` / `tablet_wide` + 2 张 `P04` 专项）
- 本轮新增 12 张关键页专项截图：`recheck2-evidence/screenshots-a11y/`
  - 1.5× 大字号：`P03_subscriptions_1.5x.png`、`P05_detail_1.5x.png`、`P06_edit_1.5x.png`、`P09_settings_1.5x.png`、`P13_channel_bark_1.5x.png`（已修复 2.6px 溢出并重截）、`P15_backup_1.5x.png`
  - 矮横屏（844×390）：`P03_subscriptions_short_landscape.png`、`P05_detail_short_landscape.png`、`P09_settings_short_landscape.png`
  - 软键盘弹出（300px）：`P03_subscriptions_keyboard.png`、`P06_edit_keyboard.png`、`P13_channel_bark_keyboard.png`

---

## 四、自动化检查汇总

- **Flutter / Dart**：Flutter `3.50.4` / Dart `3.14.4`
- **静态分析**：`flutter analyze --no-pub` — **0 issues**（`ANALYZE_EXIT=0`）
- **全量测试**：`flutter test --no-pub -r expanded` — **189 / 189 全部通过**（`TEST_EXIT=0`，`41c0ae1` 基线 179 项 + V2 首轮新增 10 项交互与几何测试）
- **发布工程校验**：`dart run tools/check_release_artifacts.dart --check-project` — **PASSED**（`PROJECT_CHECK_EXIT=0`）
- **Miuix V2 首轮证据目录**：`C:\Users\70436\.gemini\antigravity\brain\3d1ccf40-9d2a-4c48-8ac9-17e86296fe3e\miuix-v2-slice1-evidence\`
  - `logs/baseline-179.txt`、`logs/test-and-analyze.txt`、`logs/android-debug-build.txt`、`logs/device-integration-34e2490d.txt`
  - `recordings/phone_subscriptions_search_filter_renew.mp4`、`recordings/phone_settings_bark_unsaved_back.mp4`
  - `apks/debug/app-debug.apk`、`apks/debug/SHA256SUMS.txt`
- **保留的历史证据目录**（均完整未改动）：
  - `recheck5-evidence/`：源提交 `2a532af` 的 Debug APK、基线 3 项失败探针、`test-and-analyze.txt`（175/175）
  - `recheck4-evidence/`：`logs/baseline-probes.txt`、`logs/web-parity.txt`、`logs/test-and-analyze.txt`（166/166）
  - `recheck3-evidence/`：`logs/baseline-coincident-probe.txt`、`logs/release-baseline-checks.txt`、`logs/test-and-analyze.txt`（154/154）、`screenshots/P03_subscriptions_short_landscape*.png`
  - `recheck2-evidence/`：源提交 `3c82535` 的 5 个 APK、校验清单、日志与 12 张无障碍专项截图
- **Windows 跨盘构建说明**：`E:\` 跨盘仍受 Kotlin 增量缓存问题影响；同盘 `C:\`（或 Linux CI）下 `compileSdk 37` 干净构建 5/5 成功，`home_widget` 仍有 KGP 迁移提示。
- **CI 触发说明**：`ci.yml` 监听 `main`/`master` 的 push、`pull_request` 及 `workflow_dispatch`；获得推送授权后请先开草稿 PR 至 `main` 或手动触发 CI，再验证 Release Build。
- **私有域名泄漏扫描**：**0 处匹配**
- **补丁空白检查**：`git diff --check` — **clean（exit 0）**

---

## 五、97 项 QA 验收五级状态矩阵（严格对齐 `SubsTracker-App-QA.csv`）

| 状态分级 | 数量 | 说明 |
| --- | --- | --- |
| `完整链路自动化通过` | **11** | 在单一活 `GoRouter`（真实控件操作）或完整调度+持久化台账上验证的链路（非真机） |
| `局部自动化通过` | **75** | 由单元、仓库、Widget 或回归测试覆盖单一模块/接口契约（未串联真实后端或全壳真机） |
| `静态核对` | **0** | 工程配置静态检查已单列于第四节，不计入行为用例通过数 |
| `真机验证通过` | **0** | 本机无 Android/iOS 物理真机环境 |
| `待实机/CI 验证` | **11** | 依赖真实硬件、系统权限、WidgetKit、后台任务、生物识别、安装器与覆盖升级、macOS CI 或读屏 |
| **合计** | **97** | 与 `SubsTracker-App-QA.csv` 逐行对齐 |

| 用例 | 责任卡 | 页面或路径 | 场景 | 状态分级 | 证据 / 未验证原因 |
| --- | --- | --- | --- | --- | --- |
| P01-A | B | 启动与会话恢复 | 主流程 | 局部自动化通过 | `app_lock_gate_test.dart` + `route_matrix_test.dart`；截图 `P01_splash_*` |
| P01-B | B | 启动与会话恢复 | 边界与失败 | 局部自动化通过 | `deep_link_parser_test.dart` + `route_matrix_test.dart`（冷启动去重） |
| P02-A | B | 登录与实例选择 | 主流程 | 局部自动化通过 | `session_isolation_test.dart` + `app_smoke_test.dart`；截图 `P02_login_*` |
| P02-B | B | 登录与实例选择 | 边界与失败 | 局部自动化通过 | `api_client_test.dart`（429/断网不新增无效实例） |
| P03-A | E | 订阅首页 | 主流程 | 完整链路自动化通过 | `subscription_workspace_test.dart` 单活路由树筛选/搜索/滚动恢复；专项截图 `P03_subscriptions_*` |
| P03-B | E | 订阅首页 | 边界与失败 | 完整链路自动化通过 | `subscription_workspace_test.dart` + `session_isolation_test.dart` + `substracker_regression_test.dart` |
| P04-A | F | 新建与克隆 | 主流程 | 局部自动化通过 | `subscription_form_test.dart`；截图 `P04_new_*` |
| P04-B | F | 新建与克隆 | 边界与失败 | 局部自动化通过 | `subscription_form_test.dart` + `math_amount_field_test.dart` + `reminder_rules_editor_test.dart` |
| P05-A | G | 订阅详情 | 主流程 | 完整链路自动化通过 | `subscription_workspace_test.dart` + `subscription_detail_test.dart`；专项截图 `P05_detail_*` |
| P05-B | G | 订阅详情 | 边界与失败 | 完整链路自动化通过 | `subscription_workspace_test.dart`（删除选中清空详情并复位路由）+ `subscription_detail_test.dart` |
| P06-A | F | 编辑订阅 | 主流程 | 局部自动化通过 | `subscription_form_test.dart` + J06 真实表单 PUT 验证；专项截图 `P06_edit_*` |
| P06-B | F | 编辑订阅 | 边界与失败 | 局部自动化通过 | `subscription_form_test.dart`（失败保留草稿） |
| P07-A | H | 仪表盘 | 主流程 | 局部自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart`（`210.50` / `188.20`）；截图 `P07_dashboard_*` |
| P07-B | H | 仪表盘 | 边界与失败 | 局部自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart` |
| P08-A | I | 日志中心 | 主流程 | 局部自动化通过 | `logs_screen_test.dart`；截图 `P08_logs_*` |
| P08-B | I | 日志中心 | 边界与失败 | 局部自动化通过 | `logs_screen_test.dart` + `log_redactor_test.dart` |
| P09-A | J | 设置首页 | 主流程 | 局部自动化通过 | `settings_home_test.dart`；专项截图 `P09_settings_*` |
| P09-B | J | 设置首页 | 边界与失败 | 局部自动化通过 | `settings_home_test.dart` |
| P10-A | J | 账号与密码 | 主流程 | 局部自动化通过 | `account_security_test.dart`；截图 `P10_account_*` |
| P10-B | J | 账号与密码 | 边界与失败 | 局部自动化通过 | `account_security_test.dart` + `substracker_regression_test.dart` |
| P11-A | K | 时区与调度 | 主流程 | 局部自动化通过 | `schedule_settings_test.dart`；截图 `P11_schedule_*` |
| P11-B | K | 时区与调度 | 边界与失败 | 局部自动化通过 | `schedule_settings_test.dart` + `local_reminder_scheduler_test.dart` |
| P12-A | L | 通知渠道总览 | 主流程 | 局部自动化通过 | `channels_settings_test.dart`；截图 `P12_channels_*` |
| P12-B | L | 通知渠道总览 | 边界与失败 | 局部自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart` |
| P13-A | L | 渠道详情 | 主流程 | 局部自动化通过 | `channel_payload_test.dart`（11 渠道 32 字段 Widget 模拟往返，未连真实 HTTP）；专项截图 `P13_channel_bark_*` |
| P13-B | L | 渠道详情 | 边界与失败 | 局部自动化通过 | `channel_payload_test.dart`（三态密钥与测试省略 `CLEAR_SECRET_FIELDS`） |
| P14-A | M | MCP 与第三方 API | 主流程 | 局部自动化通过 | `mcp_api_test.dart` + J10 剪贴板占位模板实测；截图 `P14_mcp_*` |
| P14-B | M | MCP 与第三方 API | 边界与失败 | 局部自动化通过 | `mcp_api_test.dart` |
| P15-A | M | 备份与恢复 | 主流程 | 局部自动化通过 | `backup_restore_test.dart` + J10 真实控件导出/选文件/合并；专项截图 `P15_backup_*` |
| P15-B | M | 备份与恢复 | 边界与失败 | 局部自动化通过 | `backup_restore_test.dart` |
| P16-A | K | 本地通知与小组件 | 主流程 | 局部自动化通过 | `local_notify_settings_test.dart` + `schedule_reconciler_test.dart`；截图 `P16_local_notify_*` |
| P16-B | K | 本地通知与小组件 | 边界与失败 | 待实机/CI 验证 | 并发关闭零待发已单测；系统权限拒绝与设置页恢复需真机实测 |
| X01-A | B | 应用锁与隐私遮罩 | 主流程 | 局部自动化通过 | `app_lock_gate_test.dart`（4s/5s 边界与模拟时钟） |
| X01-B | B | 应用锁与隐私遮罩 | 边界与失败 | 待实机/CI 验证 | 隐私遮罩已单测；真机慢退出与生物识别回调竞态需真机实测 |
| X02-A | A | 导航壳与深链 | 主流程 | 完整链路自动化通过 | `subscription_workspace_test.dart`（宽窄屏切换保持分支/筛选/滚动）+ `layout_policy_test.dart` + `tablet_adaptive_test.dart` |
| X02-B | A | 导航壳与深链 | 边界与失败 | 局部自动化通过 | `deep_link_parser_test.dart` + `route_matrix_test.dart` + 12 张专项截图 |
| X03-A | E | 搜索、筛选和排序 | 主流程 | 局部自动化通过 | `subscription_list_model_test.dart` + `subscriptions_ui_test.dart` |
| X03-B | E | 搜索、筛选和排序 | 边界与失败 | 局部自动化通过 | `subscription_list_model_test.dart` + J06 跨币种禁金额排序 UI 断言 |
| X04-A | G | 单项操作与危险确认 | 主流程 | 局部自动化通过 | `subscription_detail_test.dart` |
| X04-B | G | 单项操作与危险确认 | 边界与失败 | 局部自动化通过 | `subscription_detail_test.dart` |
| X05-A | G | 续费确认 | 主流程 | 局部自动化通过 | `renew_sheet_test.dart` + J05 真实续订表 UI 操作 |
| X05-B | G | 续费确认 | 边界与失败 | 局部自动化通过 | `renew_sheet_test.dart` + `currency_date_test.dart` + `lunar_test.dart` |
| X06-A | G | 支付记录编辑和删除 | 主流程 | 完整链路自动化通过 | `chained_journeys_test.dart` J05（真实点击 `PaymentEditorSheet`、删除确认弹窗取消/确认，仪表盘自动更新） |
| X06-B | G | 支付记录编辑和删除 | 边界与失败 | 局部自动化通过 | `subscription_detail_test.dart` + J05 删除取消零写入 |
| X07-A | F | 金额算式键盘 | 主流程 | 局部自动化通过 | `math_amount_field_test.dart` + `expr_parser_test.dart` |
| X07-B | F | 金额算式键盘 | 边界与失败 | 局部自动化通过 | `math_amount_field_test.dart` + `expr_parser_test.dart` |
| X08-A | F | 公历与农历日期选择 | 主流程 | 局部自动化通过 | `lunar_test.dart` |
| X08-B | F | 公历与农历日期选择 | 边界与失败 | 局部自动化通过 | `lunar_test.dart` |
| X09-A | F | 提醒规则编辑 | 主流程 | 完整链路自动化通过 | `chained_journeys_test.dart` J07/X09-A 自动排程（无手调 `reconcile`）+ `rule_leave_detail_test.dart` + `distant_exact_test.dart` + `detail_toggle_schedule_test.dart` + `detail_rule_sync_test.dart` + `range_boundary_test.dart` + `coincident_rules_test.dart` + `once_refresh_test.dart` + `overdue_interval_refresh_test.dart` + `schedule_reconciler_test.dart`（含 720h 保留） |
| X09-B | F | 提醒规则编辑 | 边界与失败 | 局部自动化通过 | `substracker_regression_test.dart`（逾期 2 天仍有未来 24h） |
| X10-A | F | 模板、预设与确认 | 主流程 | 局部自动化通过 | `reminder_rules_editor_test.dart` |
| X10-B | F | 模板、预设与确认 | 边界与失败 | 局部自动化通过 | `reminder_rules_editor_test.dart` |
| X11-A | H | 图表与近期动态 | 主流程 | 局部自动化通过 | `dashboard_drilldown_test.dart` |
| X11-B | H | 图表与近期动态 | 边界与失败 | 局部自动化通过 | `dashboard_ui_test.dart` + `dashboard_drilldown_test.dart` |
| X12-A | I | 日志筛选与详情 | 主流程 | 局部自动化通过 | `logs_screen_test.dart` |
| X12-B | I | 日志筛选与详情 | 边界与失败 | 局部自动化通过 | `log_redactor_test.dart` |
| X13-A | J | 服务器管理与移除 | 主流程 | 局部自动化通过 | `session_isolation_test.dart` + `settings_home_test.dart` |
| X13-B | J | 服务器管理与移除 | 边界与失败 | 局部自动化通过 | `session_isolation_test.dart` + `substracker_regression_test.dart` |
| X14-A | J | 外观与无障碍 | 主流程 | 局部自动化通过 | `liquid_glass_test.dart` + `settings_home_test.dart` |
| X14-B | J | 外观与无障碍 | 边界与失败 | 局部自动化通过 | 实底回退单测 + `3c82535` 修复 P13 1.5x 溢出；真机滚帧待测 |
| X15-A | D | 关于与更新提示 | 主流程 | 局部自动化通过 | `settings_home_test.dart` + `update_service_test.dart` |
| X15-B | D | 关于与更新提示 | 边界与失败 | 局部自动化通过 | `update_service_test.dart` |
| X16-A | D | 下载、校验、安装与分享 | 主流程 | 待实机/CI 验证 | 控制器已测；系统安装器与分享面板需真机实测 |
| X16-B | D | 下载、校验、安装与分享 | 边界与失败 | 局部自动化通过 | `substracker_regression_test.dart` + `update_download_controller_test.dart` |
| X17-A | K | 时区与时段选择 | 主流程 | 局部自动化通过 | `schedule_settings_test.dart` |
| X17-B | K | 时区与时段选择 | 边界与失败 | 局部自动化通过 | `schedule_settings_test.dart` |
| X18-A | M | 覆盖恢复与敏感导出确认 | 主流程 | 局部自动化通过 | `backup_restore_test.dart` + J10 UI 弹窗取消与合并恢复 |
| X18-B | M | 覆盖恢复与敏感导出确认 | 边界与失败 | 局部自动化通过 | `backup_restore_test.dart` |
| X19-A | N | Android 桌面组件 | 主流程 | 待实机/CI 验证 | Android Launcher 渲染与冷启动点击需真机实测 |
| X19-B | N | Android 桌面组件 | 边界与失败 | 局部自动化通过 | `widget_privacy_test.dart` |
| X20-A | N | iOS 桌面与锁屏组件 | 主流程 | 待实机/CI 验证 | 需 macOS Xcode 打包与 iOS WidgetKit 实测 |
| X20-B | N | iOS 桌面与锁屏组件 | 边界与失败 | 局部自动化通过 | `widget_privacy_test.dart` |
| C01 | L | NotifyX | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C02 | L | Telegram | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C03 | L | Bark（iOS） | 渠道 | 局部自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart` |
| C04 | L | 邮件（Resend） | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C05 | L | 企业微信机器人 | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C06 | L | ntfy | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C07 | L | WPUSH | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C08 | L | Gotify | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C09 | L | Server酱 | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C10 | L | PushPlus | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返（未连真实 HTTP） |
| C11 | L | 自定义 Webhook | 渠道 | 局部自动化通过 | `channel_payload_test.dart` Widget 模拟往返 + 错误不回显密钥 |
| J01 | Q | 冷启动带深链 → 登录 → 解锁 → 详情 → 返回 | 端到端 | 待实机/CI 验证 | OS 冷启动唤起与生物识别串联需真机实测 |
| J02 | Q | A 首屏慢 → 切 B → B 完成 → A 回来 → 再切 A | 端到端 | 局部自动化通过 | `session_isolation_test.dart` + `substracker_regression_test.dart` |
| J03 | Q | 凭据即将过期 → 刷新中退出 → 原响应返回 → 冷启动 | 端到端 | 局部自动化通过 | `substracker_regression_test.dart` |
| J04 | Q | 新建带农历、备注与规则 → 克隆 → 编辑副本 → 停用 | 端到端 | 局部自动化通过 | `subscription_form_test.dart` + `reminder_rules_editor_test.dart` |
| J05 | Q | 临期筛选 → 续费 → 编辑支付 → 删除支付 → 仪表盘 | 端到端 | 完整链路自动化通过 | `chained_journeys_test.dart`（100% 真实控件驱动，仪表盘自动更新 ¥50→¥100→¥130→¥50） |
| J06 | Q | 7 天内 → 同名跨币种 → 横竖切换 → 修改选中项 → 返回 | 端到端 | 完整链路自动化通过 | `subscription_workspace_test.dart`（真实禁排断言、宽窄屏、真实表单 PUT、返回恢复 `due7`） |
| J07 | Q | 每天一次 → 每时段 → 逾期 24 小时 → 确认 → 重排 | 端到端 | 完整链路自动化通过 | `chained_journeys_test.dart`（真实控件编辑/保存/确认/关闭开关自动重排，无手调 `reconcile`，数据源与网关为测试替身）+ `rule_leave_detail_test.dart` + `distant_exact_test.dart` + `detail_toggle_schedule_test.dart` + `detail_rule_sync_test.dart` + `range_boundary_test.dart` + `coincident_rules_test.dart` + `once_refresh_test.dart` + `overdue_interval_refresh_test.dart` + `schedule_reconciler_test.dart` |
| J08 | Q | 拒绝权限 → 去设置授权 → 重排期间关闭 → 重启 | 端到端 | 待实机/CI 验证 | 并发关闭零待发已单测；系统权限页往返需真机实测 |
| J09 | Q | 配置 11 个模拟渠道 → 测试 → 清除单个密钥 → 重进 | 端到端 | 局部自动化通过 | `channel_payload_test.dart` + `channels_settings_test.dart`（未连真实 HTTP 后端） |
| J10 | Q | MCP 模板复制 → 导出无敏感备份 → 预检 → 取消覆盖 → 模拟合并 | 端到端 | 完整链路自动化通过 | `chained_journeys_test.dart`（真实剪贴板、导出、选文件预检、取消 X18、合并 5 项 UI 统计） |
| J11 | Q | 正常下载、超时、取消、错误签名、错误摘要、授权返回 | 端到端 | 待实机/CI 验证 | 取消/摘要/错签逻辑已测；真机安装器与授权往返需实测 |
| J12 | Q | 新旧 APK 元数据比较 → 两次候选包升级 → iOS 打包与扩展校验 | 端到端 | 待实机/CI 验证 | 5 个 APK 与正负例日志已保留于 `recheck2-evidence/`；**真机覆盖升级**与 **macOS CI 签名 IPA / `codesign` 权限读取**待实测 |
| J13 | Q | 锁屏跨日 → 设备与服务器时区不同 → 刷新同一快照 | 端到端 | 待实机/CI 验证 | 快照模型已测；真机锁屏跨日刷新待实测 |
| J14 | Q | 大字号、读屏、系统返回、键盘、减少动态效果 | 端到端 | 待实机/CI 验证 | 已补 12 张关键页专项截图并修复 P13 溢出；TalkBack/VoiceOver 真机待实测 |

---

## 六、待真机或 CI 环境补齐项

1. **Android 真机**：精确闹钟权限撤销/恢复、开机自启 `BOOT_COMPLETED`、`AppWidgetProvider` 桌面渲染与冷启动点击、指纹应用锁、系统 APK 安装器唤起及 `v1.1.0+2002` → `v1.1.1+2003` 真机覆盖安装、100/1000/5000 条 Profile 帧率压测。
2. **iOS 真机 & macOS CI**：Xcode 构建 `SubsTrackerWidgetExtension.appex` 与签名 IPA、在 macOS 上实测 `codesign -d --entitlements :-` 权限校验、`BGAppRefreshTask` 后台续排、WidgetKit 桌面与锁屏跨日倒计时及异时区对齐、Face ID、原生 `UIGlassEffect`。
3. **无障碍真机**：TalkBack / VoiceOver 完整遍历、系统返回手势、1.5x 系统字号与键盘弹出交互、减少动态效果。
4. **远端发布**：本分支未推送、未打 Tag；后续获授权后需先配置正式 Android Release Keystore 及 `ANDROID_RELEASE_CERT_SHA256`、开草稿 PR 触发 CI，再验证 Release Build。
