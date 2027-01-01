# Preview 4 整改记录（versionCode 3004）

基线：`005f4190baa718daf608d2c38893a11d45a97038`（Preview 3）。代码提交：见 `git log -1`（Preview 4 功能提交）。范围仍仅 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml`；未修改 iOS、Web、旧 Flutter。

## 1. P4-A 品牌与启动首帧

- `BrandMark` 统一按边长 23.5% 圆角裁切；design 模块新增显式 `brand_mark_light` / `brand_mark_dark`，`BrandAssets.markRes(AppTheme.isDark)` 依据**应用实际主题**选择，不依赖系统 night 限定符。
- 登录/新增/编辑实例：去掉占位 `Text("S")`，使用正式应用图标居中；正常 76dp、矮屏（`maxHeight < 600dp`）48dp。`BoxWithConstraints` 让 Compose 测试的强制尺寸与真机横屏都生效。
- 启动、锁屏、设置、后台隐私遮罩共用 `BrandMark` 资源与裁切；`MainActivity` 后台遮罩通过 `AppThemeRuntime.currentDark` 选择同套浅/深资源，保留原生圆角裁切。
- 启动连续性与防跳变：接入 `androidx.core:core-splashscreen`，Activity 主题使用 `Theme.SubsTracker.Splash`（浅/深窗口背景、圆角透明 `brand_splash` 图标、`postSplashScreenTheme`）；`installSplashScreen().setKeepOnScreenCondition { !AppStartupGate.contentReady }` 保持系统启动画面直到迁移/首帧 Compose 完成，`lockBootShield` 不会与系统 Splash 叠出第二个启动页。`StartupThemeCache` 同步缓存应用实际主题模式，首个 Compose 帧（启动品牌/锁屏）在强制主题与系统相反时仍使用应用主题资源。
- 录屏核对（API35 模拟器）：`evidence/recording/preview4-splash-api35.mp4`；首帧为圆角透明图标 + 品牌背景，无方角闪现、无重复 Splash；过渡帧 `preview4/splash-f010-system.png`、`preview4/splash-f030-transition.png`。真机系统首帧与 ROM 启动动画仍需真机复验。
- 自动化：`BrandAndLoginLayoutTest` 6 条覆盖圆角裁切、强制深/浅主题资源、360×640dp 2× 字号、横屏 640×360dp 2× 字号、平板 1280×800dp 2× 字号、模拟 IME 600dp inset 下登录按钮真实滚动可点击、锁屏/启动图标一致性；`LoginRefreshContractTest` 见第 4 节。

## 2. P4-B 液态玻璃

- 几何修复：`buildGlassEffect` 不再用折射带宽覆盖镜片高度，`lensSize.y = heightPx`、`refractionHeight = bandPx` 独立；`GlassSurface` remember 键补 `useOptical`、`density.density`、`samplingEpoch`；`rememberGlassBackdropSource` 在窗口尺寸/方向/密度/字体/主题切换与回前台时递增 `samplingEpoch`，`ScreenScaffold`/`LiquidDock` 在预设、材质、尺寸、拖动状态变化时同样触发重采样，`FrostedHeader`/`GlassSurface` 的绘制读取该 epoch 触发失效。
- AGSL 边缘连续性：`LENS_SHADER` 的 profile 改为 `1 - smoothstep(0, 1, edge / band)`，外缘最大、内边界精确归零；Kotlin 镜像 `GlassLensMath` 在 `GlassGeometryTest` 验证 64dp/18dp/420dpi 下镜片高 168px、带宽 47.25px、边缘位移单调衰减且内边界连续归零，四边及圆角均有向内采样方向（不只有上沿折射）。
- `GlassLabScreen`：四个诊断项使用实际导航图标（订阅/仪表盘/日志/设置）；增加独立“切换顶部 A/B”“切换底纹 C/D”按钮；顶部为非对称高对比三段色块，底部为棋盘/斜纹高对比纹理；四档（真实底栏/零折射/单层折射/无材质）`GlassLabPresets` 产生不同 resolved spec，状态栏显示模式/顶部/底纹/实际环境/采样重算次数。提示文字改为“只切换顶部，底栏保持不变；只切换底纹，底栏应跟随”。
- `GlassRenderingTest` 新增 `glassLabUsesRealNavIconsAndIndependentTopBottomBackgrounds`：断言真实图标、四档状态；`captureToImage` ROI 断言顶部切换只改顶部 ROI、不改镜片/底栏 ROI；底纹切换只改镜片/底栏 ROI、不改顶部 ROI；区域阈值使用高对比图而非均匀纯色；本地 API35 模拟器通过（5/5）。
- 可读性/清透度：保留局部 RenderEffect 模糊 + 染色 + 高光 + 可读性遮罩策略；深色真实 MainActivity 截图 `preview4/captures-main/dark.png`、`login-dark.png`；深色可读性真机仍需复验。
- 真实 MainActivity 路径：新增 `MainActivityGlassCaptureTest`，用 MockWebServer 隔离数据启动真实 `MainActivity`，切换浅/深主题分别采集并采集登录浅/深；写 `metadata.json`：API35、`Google sdk_gphone64_x86_64`、`tier=BASIC`、降级原因 `模拟器 SwiftShader…`、`agslPassed=false`。自动采集仍保留确定性基线；模拟器降级不记为 AGSL 通过；真机 AGSL/RenderEffect 与系统栏由下一台真机复验。
- 六处深色超差排查：handoff `device/rounds.json` 中 6 处（A01/A02/S05/S07/S08/S09 深色 MAE>3，其中 5 处 >5）发生在真机 AutoCapture 采集期间，伴随系统通知/浮层遮挡（设备报告第 4 点）。未调宽 `check_frames.py` 阈值；`AutoCaptureTest` 新增双重稳定帧等待、应用包所有权断言与 `blocked/` 原帧保存后自动复采（不改系统通知/免打扰/隐私设置），并写 `capture-quality.json`。本地 API35 30 检查点 × light/dark ×3 轮重新采集：最大轮间 MAE `0.027`，0 blocked、0 重复、0 报错；真机六个深色点需在复测机按同一脚本重采确认。
- 登录刷新异常：按 `expiresAt` 格式（Z / +08:00 / 仅 expiresInSeconds）与 HTTP 连接复用（默认 / `Connection: close`）单变量交叉测试（`LoginRefreshContractTest` 6 条）；未复现首次登录后重复 refresh，未修改会话逻辑。

## 3. 顶部导航栏规范

- `ScreenScaffold` 新增独立 `navigationIcon`（由 `onBack` 自动生成左上角返回 `GlassAction(ArrowBack, "返回")`）与结构化 `List<TopBarAction>`；`FrostedHeader` 左侧 48dp 导航区 + 8dp 间距，右侧动作区固定 `spacedBy(8.dp)`。
- 16 处 `GlassAction(ArrowBack)` 全部移至 `onBack`，不再出现在右侧 actions；一级页面（订阅/仪表盘/日志/设置）不显示返回；二级页面左侧返回、右侧业务操作；编辑页左侧返回、右侧“保存订阅”；AppDialog/AppSheet 仍使用取消/确认或固定底栏完成。
- 返回按钮与系统返回手势共用 `ScreenScaffold` 的 `BackHandler(enabled = onBack != null) { onBack() }`；表单未保存确认、外观/渠道草稿确认、主从 `nav.pop()` 均经同一 `onBack` 回调。
- 尺寸/视觉：`GlassAction` 视觉直径 40–44dp（默认 44dp），触摸区至少 48dp，图标 23dp，按压 0.94 缩放反馈；新增/保存/保存时区按钮 `accent=true` 使用强调色；`AppearanceScreen` 恢复默认由垃圾桶改为 `RestartAlt` 重置箭头。
- 窄屏/大字收纳：`FrostedHeader` 在宽度 < 420dp 或 fontScale ≥ 1.5 时仅保留第一主操作，其余进入 `更多操作` 玻璃按钮及“更多操作”选择表；不压缩按钮间距。`TopBarLayoutTest` 3 条覆盖全部 17 个页面顶栏位置/触摸尺寸/8–12dp 间距/首屏无返回、滚动折叠时返回与保存位置稳定、360×640dp 2× 字号下次要操作收纳并可打开。
- 重新采集：AutoCapture 30 检查点 light/dark ×3 轮更新为 Preview4 顶栏/品牌后的截图；`evidence/auto/` 已刷新（34/107 映射）。

## 4. 一次性订阅自动删除 deleteConfirmed 协议（Web `refactor/icon-sync-v1` f9b8b05 / iOS 1243185）

- 领域规则 `evaluateOnceDeleteConfirmation` / `needsExpiredOnceReactivationConfirm` 对齐 iOS `SubscriptionDraft.onceAutoDeleteConfirmation` 与 `needsExpiredOnceReactivationConfirm`：
  - 新建/复制 `once + delete` 必须确认；
  - 编辑时切为 `once`、策略切为 `delete`、到期日提前（新截止日 < 原截止日）、已过期且由停用改启用必须重新确认；
  - 未改变风险条件的编辑不发送 `deleteConfirmed`；
  - 已过期 `once(delete)` 重新启用（toggle-status）必须确认。
- `SubscriptionFormScreen`：真实 `AppDialog` 风险窗口（“到期后移入回收站？”含原因/时区/保留天数/已过期提示），取消不发送；确认后本次 payload 才 `put("deleteConfirmed", true)`；修改到期日、到期策略、启用状态或模式时重置确认状态并重新计算；不再无条件发送 true，也不发送 false。
- `MainShell` toggle 回调：命中 `needsExpiredOnceReactivationConfirm` 时弹真实 `AppDialog`“重新启用已过期订阅？”，确认后 `toggleStatus(..., deleteConfirmed=true)`，取消不发请求。
- `HttpApi`：`toggleStatus` 新增 `deleteConfirmed` 参数，仅 true 时写入字段；422 映射为 `ApiResult.Invalid(message=服务端消息)`。
- 测试：
  - 领域 `OnceDeleteConfirmationTest` 5 条（创建/切换/提前到期/重新启用/时区边界）；
  - 数据 `OnceDeleteProtocolTest` 4 条：隔离 MockWebServer 对缺少或 false 的 deleteConfirmed 返回 422，确认后成功；覆盖 create/update/toggle 与完整 422→确认→成功流程；
  - UI `DeleteConfirmJourneyTest` 2 条：真实点击+真实风险窗口，取消零请求、确认才带 deleteConfirmed=true；编辑未变风险不弹窗且不发送字段，提前到期重新弹窗并发送 true；
  - `LoginRefreshContractTest` 6 条单变量刷新契约。
- 联调：MockWebServer 隔离服务端运行在测试进程内，不连接生产；真机/真实服务端联调待复验。

## 5. 构建、签名与交付

- JVM：domain 39、data 34、logs 2、app 14，共 89 tests PASS；lint PASS；`assembleQa`、`assembleQaAndroidTest`、`assembleRelease` 成功。
- instrumentation：35 条（新增 BrandAndLoginLayoutTest 6、TopBarLayoutTest 3、DeleteConfirmJourneyTest 2、MainActivityGlassCaptureTest 1、GlassRenderingTest 扩至 5 等）；CI API35 全量 35 + 紧凑/常规 2× 字号 SubscriptionSheetsTest 3+3 = 41；tablet 全量 35；API24 Auth 2。CI 在最终代码 SHA 上验证（见 verification.md / ci.md）。
- Preview4 QA APK：`preview/SubsTracker-2.0.0-native.preview.4-qa.apk`（SHA-256 `1b6a7be1dbc8154ac4844122ea6196d52623c043db0cec84d5337b4bb2426516`，29,034,937 字节，versionCode 3004，versionName 2.0.0-native.preview.4-qa，固定测试证书 SHA-256 `f7333023…`）。
- 配套 androidTest APK：`preview/SubsTracker-2.0.0-native.preview.4-qa-androidTest.apk`（SHA-256 `87641f24f1b106b5aa1d5a1637d5297a7ad77320f16b092f66bf6018100f1a6b`），与 QA APK 同一提交构建。
- Release：`app-release-unsigned.apk`（versionCode 3004，无 preview 证书；不发布）。
- 覆盖安装：Preview3(3003) 保存 DataStore（含 `subs_theme_mode=dark`）→ `adb install -r` Preview4(3004) 成功；`firstInstallTime` 保持 `2027-01-02 02:27:16`，DataStore SHA-256 不变（`c2678e9a…`），签名一致；启动后深色登录帧 `preview4/preview3-overlay-to-preview4-dark-login.png`。详见 `preview4/overlay-preview3-to-preview4.txt`。
- 录屏：`evidence/recording/preview4-splash-api35.mp4`（启动首帧）与 `preview4-main-light-dark-login-api35.mp4`（真实 MainActivity 浅/深列表与登录切换），H.264 540×1200。
- 剩余真机复验：AGSL/RenderEffect 真实折射、HyperOS/系统栏、真机启动动画与生物识别、真实通知/Widget/旧正式签名升级、107 检查点剩余 62 自动 + 11 真机与 107×3 全量；本交付不将待真机项记为通过。
