# SubsTracker Android 原生重构 · Preview 4 交付索引

> 结论：Preview 4（versionCode 3004 / `2.0.0-native.preview.4`）已完成交接包品牌、真机液态玻璃、顶部导航栏规范与一次性自动删除 `deleteConfirmed` 协议整改；独立原生工程已推送分支 `feat/android-native-compose`。本题不合并、不发布、不打 tag、不改 iOS/Web/旧 Flutter。真机 AGSL、生物识别、真实通知/Widget 与剩余截图检查点仍列待复验，不冒充通过。

## 1. 分支、提交与边界

| 项 | 值 |
|---|---|
| 仓库 / 分支 | `Squarelan/SubsTracker-App` / `feat/android-native-compose`（独立分支，已推送） |
| 起点 | `feat/android-r2/ci` @ `75c8c697296b3ecd33840b71e394fbd7404e74b5` |
| Preview 4 基线 | `005f4190baa718daf608d2c38893a11d45a97038`（Preview 3） |
| 关键功能提交 | `287560ef86bbcc5f4aa2da534b36b1809d6f6922`（Preview 4 品牌/玻璃/顶栏/deleteConfirmed/测试）；后续文档/证据提交见 `git log -1` |
| 范围 | 仅 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml` |

## 2. 交付物

- 工程根：`android-native/`（minSdk 24 / compileSdk 37 / targetSdk 36；AGP 9.4.1、Kotlin 2.4.20、Compose BOM 2026.09.00、Miuix 0.9.4）
- Preview 4 QA APK：`preview/SubsTracker-2.0.0-native.preview.4-qa.apk`（versionCode 3004，versionName `2.0.0-native.preview.4-qa`，SHA-256 `1b6a7be1dbc8154ac4844122ea6196d52623c043db0cec84d5337b4bb2426516`，固定测试证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`）
- 配套 androidTest APK：`preview/SubsTracker-2.0.0-native.preview.4-qa-androidTest.apk`（SHA-256 `87641f24f1b106b5aa1d5a1637d5297a7ad77320f16b092f66bf6018100f1a6b`；与 QA APK 同一提交）
- 校验和：`preview/SHA256SUMS.txt`
- Release：`app-release-unsigned.apk`（versionCode 3004，不含 preview 证书；缺正式签名参数保持 unsigned）
- 整改清单：`preview4-remediation.md`；验收表：`preview4-acceptance.csv`（22 行）
- 截图：人工基线 36 张 + 自动采集 `evidence/auto/`（30 检查点浅/深色）+ `evidence/preview4/captures-main/`（真实 MainActivity 浅/深列表与登录）+ `evidence/preview4/splash-*.png`（启动首帧）
- 三轮证据：`evidence/preview4/auto-rounds-report.json`、`evidence/preview4/screenshots-check-report.json`、`evidence/preview4/capture-quality.json`
- 录屏：`evidence/recording/preview4-splash-api35.mp4`、`evidence/recording/preview4-main-light-dark-login-api35.mp4`
- 覆盖安装证据：`evidence/preview4/overlay-preview3-to-preview4.txt` 与 `preview3-overlay-to-preview4-dark-login.png`
- 旧文档：`verification.md`、`audit.md`、`gap-audit.md`、`ci.md`、`progress.csv`、`acceptance.csv`（R2 114 项）

## 3. Preview 4 已实现范围

- **品牌/启动**：23.5% 圆角统一；显式浅/深 `brand_mark_light/dark` 按 `AppTheme.isDark` 选择；登录/实例编辑居中正式图标 76dp/48dp；`core-splashscreen` 兼容启动主题 + 圆角透明 `brand_splash` + keep-on-screen 直到首帧；`StartupThemeCache` 消除强制主题与系统相反的首帧错图；启动/锁屏/设置/后台遮罩统一资源。
- **液态玻璃**：镜片高度与折射带宽独立；AGSL 边缘 `1-smoothstep` 内边界连续归零、四边/圆角折射；`useOptical/density/samplingEpoch` 失效与前后台/旋转/预设/拖动重采样；`GlassLabScreen` 实际四导航图标、独立顶部 A/B 与底纹 C/D、高对比背景、四档真实渲染诊断；真实 `MainActivity` 浅/深玻璃与登录采集；模拟器明确记录 `BASIC` 降级，不记 AGSL 通过。
- **顶部导航栏**：`ScreenScaffold` 独立 `navigationIcon` 左区与 `onBack`；`FrostedHeader` 结构化 `TopBarAction`、8dp 间距、40–44dp 视觉/≥48dp 触摸、23dp 图标、按压反馈；新增/保存 accent；恢复默认 `RestartAlt`；16 处返回全部移至左侧；`BackHandler` 共用；窄屏/大字次要操作收纳“更多操作”；全页面 `TopBarLayoutTest` 断言。
- **deleteConfirmed**：`evaluateOnceDeleteConfirmation` / `needsExpiredOnceReactivationConfirm`；表单新建/编辑/提前到期/切换策略/已过期重新启用真实风险 `AppDialog`，取消不发送、确认才 `deleteConfirmed=true`，风险字段变化重置；toggle 重新启用真实确认；422 映射 `Invalid`；隔离 MockWebServer 422 回归与 UI 真实触摸旅程。
- **自动采集稳定化**：双重稳定帧 + 应用包所有权断言 + `blocked/` 原帧保存复采；本地 30 检查点 × light/dark ×3 轮，最大轮间 MAE 0.027，无重复/空白/漂移；未调宽阈值，未改系统通知/免打扰。
- **登录刷新契约**：`expiresAt` 格式与 HTTP 连接单变量 6 条回归，未复现重复 refresh，未改会话逻辑。

## 4. 验证结果（本地）

| 范围 | 结果 | 说明 |
|---|---|---|
| JVM 单测 | PASS | 89 tests：domain 39、data 34、logs 2、app 14 |
| Lint | PASS | `:app:lintDebug` 0 errors |
| 构建 | PASS | assembleDebug/Qa/QaAndroidTest/Release（R8；release unsigned） |
| QA/androidTest 签名 | PASS | 两包均为 `dev.sqdevs.substracker.native.qa` 系列；证书 SHA-256 `f7333023…`；Release 无此证书 |
| Preview3→4 覆盖 | PASS | firstInstallTime 保持 2027-01-02 02:27:16；DataStore SHA-256 不变；版本 3003→3004；签名一致 |
| API35 模拟器 instrumentation | PASS | 本地单类/全量：35 tests；另紧凑 720×1280@320dpi 2× 字号与 1080×1920@420dpi 2× 字号 `SubscriptionSheetsTest` 各 3/3 |
| 自动采集 | PASS（30 检查点） | 30 × light/dark × 3 轮 = 180 张，集合/MAE/重复/深浅差校验通过；映射 34/107 |
| 真实 MainActivity 采集 | PASS（模拟器降级） | 浅/深列表 + 浅/深登录 4 张；metadata 记录 API35/机型/BASIC/降级原因/agslPassed=false |
| 启动首帧录像 | PASS（模拟器） | 圆角透明启动图标 + 同色背景，无方角/双 Splash |
| GitHub Actions | PASS | run `53181335082`（`287560e`）9/9：build（JVM 89 + lint + release 签名检查 + QA APK）、frames、capture（AutoCapture 30×3 + MainActivity 4 张）、smoke API24（2）、smoke API35（41）、glass API31/33/36（各 5）、tablet API35（35） |

## 5. 待真机复验 / 未完成

1. 真机 AGSL RuntimeShader + RenderEffect 折射/模糊、HyperOS/两种 GPU、系统栏真机 ROM、真实主屏 Widget 与通知权限/重启。
2. 真机启动动画/系统 Splash 与生物识别、最近任务隐私。
3. 旧正式签名 v1.1.0 原位升级；真实 HTTPS 服务端/更新安装。
4. 107 检查点剩余 62 自动 + 11 真机；完整 107×3 三轮；真机六处深色点按新稳定采集脚本复采。
5. TalkBack 全流程、实体折叠屏旋转/分屏/IME、多窗口、性能基准。

## 6. 交付方式

- 最新 QA APK 与配套 androidTest APK：`docs/android-native/preview/` 或对应 GitHub Actions artifact `native-build-<sha>-<attempt>`；Windows 复测可直接取 `deliverables/SubsTracker-Android-Native-Preview4-<sha>.zip` 或 Actions 页面产物。
- 复测步骤：先装 `SubsTracker-2.0.0-native.preview.4-qa.apk`，再装 `...-qa-androidTest.apk`；真机验证命令与剩余项见 `preview4-remediation.md` 第 5 节及 `verification.md`。
