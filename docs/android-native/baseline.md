# P00 · 基线冻结（2027-01-01）

## 仓库与分支

- 仓库：`https://github.com/Squarelan/SubsTracker-App.git`
- 起点分支：`feat/android-r2/ci`
- 起点 SHA：`75c8c697296b3ecd33840b71e394fbd7404e74b5`（远端最新，握手包记录为基线）
- 交接快照 SHA：`f09d431744dc0cd925e20baf3afc746d7e03d564`（远端已不可 fetch，包内 reference/r2 为筛选快照）
- 开发分支：`feat/android-native-compose`（从 75c8c69 创建，已推送独立分支，未合并、未发布）
- 旧 Flutter 工程保持可构建；原生工程只写入 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml`。

## 工具链与环境

| 项 | 值 |
|---|---|
| 主机 | Linux x86_64（Ubuntu 26.04，12 vCPU，27 GiB RAM，KVM=可用） |
| JDK | OpenJDK 17.0.21（源码/字节码 target 17） |
| Gradle Wrapper | 9.7.1（`gradle-wrapper.properties` 固定，wrapper jar 校验见交付） |
| AGP | 9.4.1（内置 Kotlin，不叠加 kotlin-android 插件） |
| Kotlin / Compose compiler | 2.4.20 |
| Compose BOM | 2026.09.00（foundation/ui 1.12.1，material3 1.4.0） |
| Miuix | 0.9.4（miuix-ui / miuix-preference / miuix-squircle / miuix-shader / miuix-icons） |
| Android SDK | Platform `android-37.0`, Build-Tools 37.0.0, Platform-Tools |
| minSdk / compileSdk / targetSdk | 24 / 37 / 36 |
| Python / Node | 3.14.4 / v26.15.1 |
| 设备 | Android 15（API 35）`sdk_gphone64_x86_64` 模拟器 1080×2400@420dpi；无实体机 |

## Miuix / 玻璃依赖决策

Miuix 0.9.4 的 `miuix-blur` AAR 声明 minSdk 33，与 R2 的 minSdk 24 冲突。按 02 的降级规则，保留 Miuix 核心（主题、列表、偏好、弹窗、图标），**不引入 miuix-blur**，由 `:design` 独立实现背景采样、RenderEffect 模糊、AGSL RuntimeShader 圆角矩形折射、前景可读性与渐进顶栏。Miuix 0.9.4 的 `OverlayDialog`/`OverlayBottomSheet` 依赖 Miuix `Scaffold` 的 root overlay host，根界面已用 `Scaffold(contentWindowInsets=0)` 包裹，保证弹层覆盖全屏并处于隐私遮罩之下。

## 交接自检

- `python3 tools/verify_bundle.py` → PASS（307 files/Tables/source links）
- `node tools/check_modes.mjs` → PASS（24 状态向量、6 正常请求、10 异常请求）
- `tools/compare_source.py .` → 报告 239 个快照覆盖路径为 DIFF/ABSENT，原因是参考快照来自更早的 f09d431，而仓库当前 HEAD 为 75c8c69；不把它当作源码相同证明。本阶段以当前仓库最新可验证 R2 行为（75c8c69 的提交记录与代码）为基线，并在 `delta.md` 记录对旧实验的处理。
- 旧 `android/` 只读，未被 Native 工程引用；复制入 `android-native/` 的仅有 R2 品牌图、启动背景、widget 布局/背景/信息 XML（见 01/06/08 允许项）。

## R2 范围盘点（实际代码核对）

- 入口与路由：19 条（splash/login/订阅列表/新增/编辑/详情/归档/回收站/仪表盘/日志/设置及 T02–T10 子页）。
- 页面/交互：34 条 pages 矩阵（A01–A03、S01–S09、R01–R02、D01、L01、T01–T10、N01–N02、I01–I02、W01–W02、H01–H02）。
- 通知渠道：11 种渠道、32 个字段（`matrix/channels.csv`；已固化为 `domain/logic/ChannelCatalog.kt` 与单测）。
- 订阅图标：36 个语义符号、10 色（含 legacyIndex 0）、12 条自动匹配规则；以 `fixtures/icon-cases.json` 24 个向量逐条校验。
- 接口：34 条（`matrix/api.csv`），全部按 05 注入 `Authorization: Bearer` 与 `X-SubsTracker-Modes: 1`；登录带 `X-Auth-Mode: bearer` 与 `returnToken=true`。
- 迁移逻辑键：14 条（`matrix/migration.csv`），旧 SharedPreferences 只读读取；flutter_secure_storage 凭据不绕过 Keystore，要求重新登录。
- 旧实验：`reference/immersive-header.diff.txt` 的 edge-to-edge/透明系统栏策略已重新实现；`reference/graphics-experiment.diff.txt` 的未验证玻璃方案未应用，改为纯内容层单源录制 + 独立 overlay 架构（避免宿主自采样造成的镜像/重影）。

## 测试服务能力与边界

- 本机以独立合成 Mock SubsTracker 服务（临时端口）完成隔离联调，不连接任何生产/真实用户服务，不保存真实抓包与凭据。
- 真实服务端能力：`capabilities.subscriptionModes`（v1、modes/actions/retentionDays/automationReady/serverNow/timezone）已按字段解析；服务端未声明时 UI 只提供 cycle/reset，一次性/永久禁用（见 `api-differences.md`）。
- iOS / Web 仓库未克隆、未修改；不部署生产、不合并、不发行、不打 tag。
