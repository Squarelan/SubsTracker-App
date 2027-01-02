# 验证与验收记录（截至 2027-01-01）

> 所有 PASS 均绑定本机实际执行结果；未执行、部分通过、BLOCKED 均不冒充通过。提交：`9b244bd16bac17dbd813eb3f03a60912c6851207`（初始原生重构）+ `c5577e9112de161376a75768d8c041f3aeb6b0ba`（WorkManager 图标 outbox）+ `d5ceabc280e31755f9ebe5446892342b6b440f03`（API24 URLEncoder 兼容修复）+ `d7ccdc4f56644168ccff992c0904a4c9fd7f9eb1`（R8 保留规则）+ `874c5dc862c6569d41794ce229bb9451699c77f5`（订阅列表/删除确认 instrumentation）+ `7359aa78c25e84f85abe35bcf2962a2963c8705c`（图标/续订弹层 instrumentation）+ `58a1c556331300e8ec3414ad645c5c687e1efcba`（旧偏好迁移 instrumentation）+ `5791be86c8acbca542bb98b05ca627f29e107673` + `36eeca12280c0d62cbbe3dc16518769db2c72988` + `8994a67312eea9cb040d6dda1c2c6a3852136e43` + `ecffd3afa2993ab478d8fda0dfbc290838ebfa68` + `76e10489cbe313599634b915eef2770f02dd759e` + `56f252075eb83356c96d0c233e918efff32923b8` + `d4485a08900fd84e7e001f3e3a63cbf555d81a6a` + `7b5d4791f2b04ba444f12d6cc4d233dd4316be71` + `57a94ec998101f21dbd8ce40de9f1205bf4ded57` + `005f4190baa718daf608d2c38893a11d45a97038` + `287560ef86bbcc5f4aa2da534b36b1809d6f6922`（Preview4，`feat/android-native-compose`，起点 `75c8c69`）；最新文档提交见 `git log -1`。

## 0. Preview 6 增量验证（2027-01-02）

- 复审报告：`Preview5-Review.zip` Review.md 10 项；代码提交 `6712ba246bb4c38ef6caffaecff1945fab36e599`（分支 `feat/android-native-compose`）；起点 Preview5 `3d2bc6e` / `ee5076b`。
- JVM 99 tests PASS（domain 40、data 34、logs 2、app 23；+ReminderPlanner 1、+ScrollCollapse 2、+DockDragMath velocity 1）。
- Lint PASS；assembleQa/QaAndroidTest/Release PASS；QA/androidTest 证书 SHA-256 `f7333023…`。
- 本地 API35 instrumentation 60 tests PASS（新增/更新 SessionIsolation 3、SystemIntegration 6、GlassReadabilitySampler 1、GlassMaterialPixel 2、DockInteraction 4、Preview5Behavior 9、BrandAndLogin 7 等）；`formDraft` 与平板农历选择单独复验通过。
- AutoCapture 30 检查点×light/dark×3 轮 blocked=0，映射 34/107；CI capture artifact 已保存到 `evidence/preview6/auto/`。
- 录屏：`evidence/preview6/recording/preview6-main-interaction-tour.mp4`、`preview6-launch-login.mp4`（启动首帧安全区抽帧 `splash-f007.png`）。
- Preview5→6 同签覆盖：firstInstallTime 保持 2027-01-02 15:33:26，DataStore SHA-256 不变，深色主题保留，versionName 3006（`evidence/preview6/overlay-preview5-to-preview6.txt`）。
- 复审整改表：`preview6-findings.csv`（R01–R10）、`preview6-acceptance.csv`（26 行，分列实现/组件/端到端）。
- GitHub Actions run `53266403576`（commit `6712ba2`）**9/9 全绿**：build（JVM 99、lint、release 签名隔离、QA APK）、frames、capture（AutoCapture 30×3 + MainActivity 4，blocked=0）、smoke API24 2/2、smoke API35 69 条通过（60 主 + sheets 3+3+3，阈值 ≥66）、glass API31/33/36 各 5/5、tablet API35 60/60。证据 `evidence/logs/github-actions-run-53266403576.json`、`TEST-ci-*-6712ba2.xml`、`capture-ci-*-6712ba2.*`。

## 0. Preview 5 增量验证（2027-01-02）

- 代码提交 `3d2bc6e471107372e4f7f6b74c6d516f2f57b1e2`（分支 `feat/android-native-compose`）；起点 Preview4 `287560e` / `dbed512`。
- JVM 95 tests PASS（domain 39、data 34、logs 2、app 20；新增 DockDragMathTest 3、ReadabilityTest 3）。
- Lint `:app:lintDebug` PASS；assembleQa/QaAndroidTest/Release PASS；QA/androidTest 证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`。
- 本地 API35 instrumentation 主套件 46 tests PASS（DockInteractionTest 3、Preview5BehaviorTest 5、MainActivityInteractionTest 1、SubscriptionListTest 3、SystemIntegrationTest 4 等）；AutoCapture 30×light/dark×3 轮 blocked=0，映射 34/107。
- 真实操作录屏：`evidence/preview5/recording/preview5-main-interaction-tour.mp4`、`preview5-launch-login.mp4`。
- Preview4→5 同签覆盖：`firstInstallTime` 保持 2027-01-02 05:37:31，DataStore SHA-256 不变，`subs_theme_mode=dark` 保留，版本 3005（`evidence/preview5/overlay-preview4-to-preview5.txt`）。
- 逐项状态：`preview5-findings.csv`（A01–A25）、`preview5-parity.csv`（I01–I30）、`preview5-acceptance.csv`（33 行）。
- GitHub Actions run `53245933267`（commit `3d2bc6e`）**9/9 job 全绿**：build（JVM 95、lint、release 签名隔离、QA APK）、frames、capture（AutoCapture 30×3 + MainActivity 4 张，blocked=0）、smoke API24（2/2）、smoke API35（46 主套件 + 3+3+3 双字号 sheets，合计 55 条全部通过，阈值≥52）、glass API31/33/36（各 5/5）、tablet API35（46/46）；证据 `evidence/logs/github-actions-run-53245933267.json`、`TEST-ci-*-3d2bc6e.xml`、`capture-ci-*-3d2bc6e.*`。

## 1. 自动检查（已执行）

| 检查 | 命令/证据 | 结果 |
|---|---|---|
| 交接包校验 | `python3 tools/verify_bundle.py`；`node tools/check_modes.mjs` | PASS（307 files；24 模式向量 + 16 请求） |
| 独立工程编译（无 Flutter） | `./gradlew :app:assembleDebug :app:assembleQa` | PASS |
| 领域单测 | `./gradlew :domain:test` | PASS（39 tests：新增 OnceDeleteConfirmation 5 条；其余模式/生命周期/时区/DST、提醒规划与账本、备份校验、图标 24 向量、解析器、农历、仪表盘日期、版本、渠道字段） |
| 数据层单测 | `./gradlew :data:testDebugUnitTest` | PASS（34 tests：MockWebServer 27（流程契约/故障状态矩阵/端点契约/历史分页恢复/LoginRefresh 6/OnceDeleteProtocol 4）+ 图标 outbox 7） |
| 日志脱敏 | `./gradlew :feature:logs:testDebugUnitTest` | PASS（2 tests） |
| App 边界单测 | `./gradlew :app:testQaUnitTest` | PASS（14 tests：LifecycleGuard 3、FoldLayoutPolicy 4、AppNavigator 3、GlassGeometry 4） |
| Lint | `./gradlew :app:lintDebug` | PASS（0 errors；API 27/29 主题属性分 qualifier 后通过） |
| APK 组装 | `app-qa.apk` / `app-qa-androidTest.apk` | PASS；无 `libflutter.so`/`libapp.so`/`flutter_assets`/keystore 文件（`evidence/logs/qa-apk-*`） |
| Release/Benchmark R8 构建 | `./gradlew :app:assembleRelease :app:assembleBenchmark` | PASS（Preview4 release 3.6MB unsigned / benchmark 18.9MB；release 绝不使用 preview 测试密钥，外部未提供 RELEASE_* 时输出 `app-release-unsigned.apk`；`evidence/logs/release-r8-build.log`、`release-apk-*`） |
| Release/R8 HTTPS 运行 | API31 模拟器 + 本地 HTTPS mock（系统信任测试 CA） | PASS（release 包登录/刷新/10 条列表；login/bootstrap/dashboard 200；`release-https-runtime.txt`、`RELEASE-https-list-api31.png`） |
| 预览 APK 签名 | `apksigner verify --print-certs` | QA 预览包使用隔离测试签名 `C=US,O=Android,CN=Android Debug`，SHA-256 `f7333023…`；release 不挂该签名；sha256 见 `preview/SHA256SUMS.txt` |
| 手机模拟器 instrumentation | `./gradlew :app:connectedQaAndroidTest`（API 35 `st_api35`） | PASS（22 tests：AuthJourney×2、Dashboard、GlassEnvironment、GlassRendering×4、SubscriptionList×2、SubscriptionSheets×3、LegacyMigration、AdaptiveLayout×2、AccessibilitySemantics×2、SystemIntegration×3、AutoCapture；另在紧凑 720×1280@320dpi 2× 字号与 1080×1920 2× 字号各跑 SubscriptionSheetsTest 3/3；CI 证据 `TEST-ci-smoke-api35-57a94ec.xml`、`TEST-ci-sheets-*-57a94ec.xml`） |
| 平板模拟器 instrumentation | 同上（API 35 `st_tablet_api35`，2560×1600@320dpi = 1280×800dp；CI pixel_c） | PASS（22 tests，本地与 CI 均通过；`TEST-ci-tablet-api35-57a94ec.xml`） |
| API 24 手机 instrumentation + 运行时 | 同上（API 24 `st_api24`，Android 7.0；CI smoke API24） | PASS（早期 10 tests；本轮 CI AuthJourneyTest 2/2，`TEST-ci-smoke-api24-57a94ec.xml`；真实登录/刷新/列表截图 `API24-list-light.png`） |
| API 31/33/36 手机 instrumentation | `GlassRenderingTest`（本地与 CI API31/33/36） | 各 PASS（4 tests/台，CI 矩阵验证；API33 另验证真实登录/刷新/列表 `API33-list-light.png`） |

## 2. 模拟器人工/截图/录屏覆盖（已执行）

环境：Android 15（API 35）sdk_gphone64_x86_64，1080×2400 @420dpi，SwiftShader。合成 Mock 服务与合成数据，不含真实账号/生产地址。

- A02 登录与字段校验、HTTP 测试实例登录、实例名显示：截图 `A02-login-light.png`。
- S01 订阅列表：搜索框、全部/活跃/7 天内/已逾期/已停用计数（10/9/5/1/1）、排序到期升序、图标自动匹配、金额/倒计时：`S01-list-light.png`、`S01-list-dark.png`。
- S03 详情：模式/状态/金额/倒数/备注/基本字段、续订主按钮：`S03-detail-light.png`。
- S08 续订弹层：表单校验、实际提交成功，服务端回读后到期日由 2027-01-04 推进到 2027-02-03。
- S04 新建表单：模式四选、日期/周期/月底对齐/农历/自动续订、图标选择、日期选择器双历联动、图标选择器 36 图标/10 色：`S04-form-light.png`、`I01-icon-picker-light.png`（日期弹窗显示 `2027-01-01 · 农历丙午年冬月廿四`）。
- D01 仪表盘：统计卡、环图图例/点击复位（instrumentation 断言）、类型条、汇率口径：`D01-dashboard-light.png`、`D01-dashboard-dark.png`。
- L01 日志：通知/调度分页、筛选、失败行 `Authorization: [REDACTED]` 脱敏：`L01-logs-light.png`。
- T01/T03/T04/T05/T06/T07/T09：设置首页、时区时段预览（今天 09:00）、11 渠道列表、Telegram 详情与真实试发（Mock 返回成功）、MCP/第三方 API、备份导出复制（默认不含密钥；敏感导出确认逻辑）、外观实时预览与八参数：`T01-settings-light.png`、`T03-schedule-light.png`、`T04-channels-light.png`、`T05-telegram-light.png`、`T06-mcp-light.png`、`T07-backup-light.png`、`T09-appearance-light.png`。
- 玻璃：`GlassLab` 在模拟器显示降级为 `BASIC`（实色/渐变），说明模拟器 SwiftShader 不启用 AGSL 折射；真机路径未验收：`GLASS-fallback-light.png`。
- 录屏：`evidence/recording/native-tour-api35.mp4`（H.264 540×1200，ffprobe duration 11.1s，可解码）。
- 设备规格：`evidence/device/emulator-api35-*.txt`。

## 2.1 增量实测（提交 c5577e9，API 35 模拟器 + Mock）

- 图标 outbox：新增 `IconOutboxFlusher` 7 条 JVM 单测（同 mutationId 重试、409 停队列、404/损坏清理、429 可重试、403 终态、未认证停止）。
- 断网排队：飞行模式下修改 Netflix 图标，详情出现「图标待同步」+「已离线排队，恢复网络后自动重试」；截图 `I07-offline-icon-queued-light.png`。
- 回网自动 flush：关闭飞行模式，ConnectivityManager 回调触发共享单飞 flush；服务端 `sub-netflix.iconState` revision 4 / green，outbox 0。
- 杀进程后 WorkManager：再次离线排队 purple，Home + `am kill` 确认进程退出；恢复网络后系统拉起进程，logcat `IconOutboxWorker` `Worker result SUCCESS`；服务端 revision 5 / purple，outbox 0。证据 `icon-outbox-manual-run.txt`、`workmanager-icon-outbox-emulator.log`。
- SAF 备份导入：DocumentsUI 选择 379B 合法备份，预检 1/0/1、摘要匹配，合并恢复显示「恢复完成 · 订阅 1 · 规则 3 · 分类 5 图标 2/1/1/0」；非法 JSON 显示「文件不是合法 JSON」；5MiB+1 文件显示「备份文件超过 5MB 上限（已读取 5242881 字节并拒绝）」。截图 `T10`–`T13`，日志 `backup-saf-import-emulator.txt`。
- 平板：`st_tablet_api35` 2560×1600@320dpi 上 6 条 instrumentation PASS；`TAB01-list-light.png`、`TAB02-dashboard-light.png`。当前为单列铺宽，未实现双栏主从。
- 新增 SubscriptionListTest×2：验证全部/活跃/7 天内/已逾期/已停用计数与快捷筛选、搜索清空、行点击；删除弹层取消零写入、确认恰好一次。6 个 AVD 各 10 tests（合计 60 次执行，0 failures/errors/skipped）。
- 新增 SubscriptionSheetsTest×3：图标选择（图标「阅读」→ book；字符「云」）、续订弹层拒绝倍数 0、合法提交周期 2 与算式金额 12+8=20；并在 API24/平板修正了弹层滚动与断言差异。
- 新增 LegacyMigrationTest：从旧 Flutter SharedPreferences 读取实例/活动实例/主题/Glass/锁标记/导航原文/合法 bootstrap 缓存；跳过坏实例与坏 JSON，`secureCredentialsReadable=false`，旧键保持未修改。
- Release HTTPS：API31 模拟器 + `https://10.0.2.2:18766`（测试 CA 写入系统信任库）运行 release/R8 包，登录/刷新/10 条列表正常，mock 记录 login/bootstrap/dashboard 200；细节 `release-https-runtime.txt`。
- API 24 运行时修复：Android 7.0 登录后复现 `NoSuchMethodError: URLEncoder.encode(String, Charset)`（API 33 才提供）；`WidgetSnapshot`/`ReminderPlanner`/`HttpApi` 改为 `encode(value, "UTF-8")` 后重建，API 24 自动登录、刷新列表 10 条无崩溃，6 条 instrumentation PASS；细节 `api24-runtime-fix.txt`。

## 2.2 复审整改（5791be8 / 36eeca1 / 8994a67）

- CI 初始化：`setup-android@v3` 默认安装已移除的 `tools` 包导致失败；改为 `@v4`（默认 `platform-tools`），显式安装 `platforms;android-37.0`、`build-tools;37.0.0`。全部 Android library 模块启用 core library desugaring 后根任务 `lintDebug` 通过。emulator-runner 的 `script` 改为单行 Gradle 命令（原反斜杠续行导致 `Task '\' not found`）。
- 启动顺序：`runLegacyMigration()` 移到主题/锁偏好读取之前，迁移全程保持 `lockBootShield=true`；迁移后重新读取 theme/glass/nav/lock；有会话且锁开启时在同一次状态更新内置 `isLocked=true` 并立即生成脱敏 Widget；无会话且锁开启时隐藏离线缓存入口。
- 迁移补齐：`LegacyMigrationReader` 解析 `substracker.icon_sync.v1` confirmed/local/pending、bootstrap/dashboard 缓存与时间戳、提醒账本、旧通知 ID、本地通知开关、更新忽略/检查时间、提醒同步摘要、Widget 快照；`AppViewModel` 将 pending 图标按原 mutationId 写入 Room outbox、账本写入 Room、Widget 锁定先脱敏；`migration_v2` 标签确保旧 ACTIVE 迁移重跑新字段。Scheduler 读取 consumed/interval 账本并写入新排程，Receiver 按 ledgerKey 去重记录 firedAt；`MY_PACKAGE_REPLACED` 先清旧 Widget 快照并刷新。
- 玻璃专项：新增 `GlassRenderingTest` 4 条（API35 单机 PASS，日志 `connected-GlassRenderingTest-api35.log`），区分 BASIC/BLUR_ONLY/FULL 能力、模拟器降级、AGSL RuntimeShader 探针与 GlassLab 路径/原因；CI glass/tablet 矩阵改为运行该类，并增加“实际执行通过的测试数”校验步骤。
- 平板与大字：新增 `AdaptiveLayout`/`SideRail`，720×600 启用侧栏、1080 优先 196dp/否则 80dp、可用宽≥880dp 双栏；`MainShell` 订阅列表+详情/编辑双栏并共享 selectedId 高亮；顶栏高度随 fontScale 自适应。API35 平板实测 1280×800dp 侧栏+双栏（`TAB03`/`TAB04`）与 2× 字号（`TAB05`）无崩溃、无标题重叠；`AdaptiveLayoutTest`（API35 单机 PASS）覆盖 390/844/720/840/1080/1280 阈值。
- 迁移测试：`LegacyMigrationTest` 扩展覆盖图标合并/待写队列/账本/Widget/更新偏好/时间戳字段，API35 单机 PASS（`connected-LegacyMigrationTest-api35.log`）。按新优先级，新增测试只在 API35 单机做专项回归，未重跑六台矩阵。

## 2.3 本轮整改（ecffd3a / 56f2520 / d4485a0）

- 预览签名（历史阶段，已由 2.4 隔离整改替代）：`preview-test.jks` 当时用于 debug/qa/benchmark/release；preview.2 起固定证书，preview.3 改为 release 不挂 preview 签名。版本当前为 3003 / `2.0.0-native.preview.3`，preview.2(3002)→preview.3(3003) 覆盖验证通过。
- 宽屏布局：Dashboard ≥900dp 四卡并排 + 分类/类型双列；Logs ≥1080dp 列表+脱敏详情侧栏；Settings 通知渠道列表+详情双栏；四个根页面遵守侧栏 start/end padding；2× 字号顶栏自适应。截图 `TAB03–TAB08`。
- 流程契约单测：HttpApiTest 新增 5 条（四模式创建+续订、历史分页/410 恢复、图标 409 新 revision/mutation 重提、备份 replace/includeSecrets、提醒预设/渠道试发/通知 cursor）；随后扩展至 17 条，JVM 当前合计 70 tests（见 2.4）。
- 截图基线/检查点：`captures.csv` 107 项（96 自动+11 真机）；人工基线 36 张；自动采集后 `capture-status.csv` 更新为 34/107（自动 34/96、真机 0/11）。
- CI：当时扩展为 8 job；随后在 7b5d479/57a94ec 增至 9 job 并跑全量 22 条 instrumentation（见 2.4）。
- acceptance.csv：114 行全部补充实现核对/阻塞类别/后续动作，无裸未执行；PASS 4、部分通过 19（含限定）、未执行分类 69、BLOCKED 22。

## 2.4 本轮整改（7b5d479 / 57a94ec，预览 preview.3）

- 弹层滚动/键盘避让/底部操作区：`AppSheet` 增加可滚动主体（`app-sheet-body`）与可选固定 `actions` 底栏；`RenewSheet` 与 `IconPickerSheet` 使用固定底栏。`SubscriptionSheetsTest` 全部恢复真实 `performClick`，并断言按钮 `assertIsDisplayed` / `assertHasClickAction` / `assertIsEnabled`；本地与 CI 覆盖 1080×1920@420dpi、720×1280@320dpi（360×640dp 窄屏）+ 2× 字号、1080×1920 + 2× 字号。图标网格滚动使用 `icon-grid` 标签 + `performScrollToNode`。
- 签名隔离：`preview-test.jks` 只挂 debug/qa/benchmark；release 仅接受外部 `RELEASE_STORE_FILE/PASSWORD/KEY_ALIAS/KEY_PASSWORD`，且拒绝指向 preview 文件；缺失时输出 `app-release-unsigned.apk`。CI build job 执行 `assembleRelease` 并断言 `apksigner` 输出不含 preview 证书 SHA-256 `f7333023…`；`release-apk-signature.txt` 记录 unsigned。preview.2(3002) → preview.3(3003) `adb install -r` 成功，证书一致。
- 自动采集与三轮对比：新增 `AutoCaptureTest`，设备内渲染 30 个检查点（登录/应用锁/列表/空态/筛选/详情/更多/新建/克隆/编辑/日期/续订/付款/提醒/仪表盘/日志/设置 9 子页/更新/图标选择/冲突），预热后执行 light/dark × r1..r3，`UiDevice.takeScreenshot` 写入内部 `files/capture` 并写 `manifest.json`；CI 新 job `KVM capture` 安装 APK、`am instrument`、`run-as tar` 拉取，运行 `check_frames.py --three-round-root capture-rounds --rounds-manifest ... --require-round-set`。30 检查点三轮无重复、无漂移、深浅色差异明显；`import_frames.py` 导入 r1 浅/深色至 `evidence/auto/`，`capture-status.csv` 更新为 34/107（自动 34/96、真机 0/11）。
- 折叠/窗口：新增 `androidx.window` 依赖与 `FoldLayoutPolicy`，`MainActivity` 订阅 `WindowInfoTracker` 向 CompositionLocal 提供折叠姿态；垂直半折叠铰链时 `MainShell` 以铰链为分隔左右双栏（两侧最小 240dp），水平 tabletop 提供安全高度策略；4 条 `FoldLayoutPolicyTest` PASS。
- TalkBack/键鼠语义：`SideRail` 展开/收起与 `LiquidDock` 提供 Tab 角色、标签、选中态与点击语义；`AccessibilitySemanticsTest` 2 条断言角色/selected/click；`AdaptiveLayoutTest` 增加 ±1dp 阈值边界。
- 通知与 Widget：`WidgetViews` 从 Provider 抽出可注入 RemoteViews；`SystemIntegrationTest` 3 条实测公开/私密 Widget 文本与脱敏、通知渠道与 `sendTestNotification` 通知、`ReminderAlarmReceiver` 通知投递与同一 ledgerKey 去重。
- 领域/数据补充：`SubscriptionModesTest` 7、`ReminderPlannerTest` 7、`BackupValidationTest` 4、`AppNavigatorTest` 3、HttpApi 新增 3 条故障/端点/历史契约；JVM 总计 70 tests。
- acceptance.csv：更新 47 行部分通过/未执行分类，新增领域/契约/折叠/TalkBack/通知/Widget/自动采集证据；原 K05–K08 过度 BLOCKED 改为未执行（真实服务端并发/契约）；统计为 4 PASS、47 部分通过、14 BLOCKED、49 未执行（分类）。

## 2.5 Preview 4 整改（287560e，预览 preview.4）

- 品牌/启动：显式浅/深 `brand_mark_light/dark`、23.5% 圆角、登录居中 76/48dp、`core-splashscreen` + keep-on-screen、`StartupThemeCache`；`BrandAndLoginLayoutTest` 6 条（含 360×640/横屏/平板 2× 字号与 IME 下真实点击登录、锁屏/启动图标）；启动首帧录像 `evidence/recording/preview4-splash-api35.mp4` 核对无方角/双 Splash。
- 液态玻璃：镜片高度与带宽独立；AGSL 边带 `1-smoothstep` 内边界归零；`GlassGeometryTest` 4 条（168px/47.25px、边缘单调/归零、四边折射、四档差异）；`GlassRenderingTest` 新增 GlassLab ROI 断言（顶部/底纹独立、真实导航图标、四档状态）；`MainActivityGlassCaptureTest` 真实 MainActivity 浅/深列表+登录采集（metadata：API35、模拟器 BASIC、agslPassed=false）；`AutoCaptureTest` 双重稳定帧/包所有权/blocked 复采；本地 30 检查点 × light/dark ×3 轮最大 MAE 0.027、0 blocked。
- 顶部导航栏：`ScreenScaffold` 左 `navigationIcon`/`onBack` + `TopBarAction`；16 处返回全部移至左侧；一级页面无返回；`GlassAction` 触摸 ≥48dp、视觉 40–44dp、图标 23dp、按压反馈、accent；恢复默认 `RestartAlt`；窄屏/2× 字号次要操作收纳“更多操作”；`TopBarLayoutTest` 3 条覆盖 17 页面位置/间距/折叠稳定/收纳；`BackHandler` 共用返回。
- deleteConfirmed：`OnceDeleteConfirmationTest` 5 条；`OnceDeleteProtocolTest` 4 条（隔离 MockWebServer 422/确认后成功/完整流程）；`DeleteConfirmJourneyTest` 2 条（真实弹窗、取消零请求、确认才发送、编辑提前到期重新计算）；`toggleStatus` 重新启用真实 `AppDialog` 确认；422 映射 `ApiResult.Invalid`。
- 登录刷新契约：`LoginRefreshContractTest` 6 条（expiresAt 格式 × Connection close 单变量 + 过期 refresh 一次）；未复现重复 refresh，未改会话逻辑。
- 覆盖安装：preview3(3003) 保存 `subs_theme_mode=dark` 的 DataStore → `adb install -r` preview4(3004)：`firstInstallTime` 保持、DataStore SHA-256 `c2678e9a…` 不变、签名 `f7333023…` 一致。证据 `evidence/preview4/overlay-preview3-to-preview4.txt`。
- JVM 合计 89 tests（domain 39、data 34、logs 2、app 14）；instrumentation 35 条（API35 全量 + 2× 专测 = 41，CI 校验）；CI 结果见 3.1。

## 3. 未通过 / 部分通过 / BLOCKED（不得算 PASS）

| 项 | 状态 | 原因 |
|---|---|---|
| 实体设备玻璃 A/B、两台 GPU、HyperOS、真机状态栏/三键导航 | BLOCKED | 环境无实体设备；模拟器强制 BASIC 降级 |
| 应用锁真实生物识别/系统凭据、最近任务缩略图、后台 4999/5001ms 外部观察 | BLOCKED（逻辑单测 PASS） | 模拟器无锁屏凭据/生物识别；需真机 |
| 同签原位升级、旧 SharedPreferences/旧任务/Widget 固定、迁移崩溃注入 | BLOCKED | 旧正式签名密钥不随包；需隔离 AVD 与旧新测试 APK |
| 真实服务端联调（能力差异、旧服务端降级、429/503 抖动） | BLOCKED | 无真实服务 URL/账号；仅有合成 Mock 与 MockWebServer |
| 真实通知送达、精确闹钟、重启、保活、主屏 2×2/4×2 点击深链 | BLOCKED | 需真机与通知权限交互 |
| 真实更新下载/签名校验/安装权限拒绝 | BLOCKED（解析与校验代码/单测已备） | 无真实 Release 样本与可安装实体 |
| 107 张截图 × light/dark × 3 轮、自动截图/录屏 CI 管线、全量矩阵 | 部分通过（30 自动检查点×3轮） | 映射 34/107（自动 34/96、真机 0/11）；30 检查点 light/dark ×3 轮无重复/漂移，CI capture job 通过；剩余 62 自动与 11 真机未采集，且未完成 107 全量三轮 |
| 性能基准 100/1000/5000 条、帧时间/温控/耗电 | BLOCKED | 需实体设备 release-like 变体与同机 R2 对比 |
| WorkManager 图标队列后台刷新 | PASS（模拟器/Mock 局部） | 共享 `IconOutboxFlusher` + ConnectivityManager 回网 + CONNECTED 约束 Worker；断网排队、回网 flush、杀进程后 WorkManager 拉起进程成功已实测；真机/真实 409/503 未测 |
| 备份文件选择器导入端到端 | PASS（局部） | SAF 选择合法文件合并恢复、非法 JSON、5MiB+1 拒绝均实测；替换/含密钥/跨服/冲突未端到端 |
| iOS/Web 读写互通 | 未执行 | 仅合成协议验证；未改 iOS/Web，未连接真实测试实例 |
| Release 真实服务/生产签名 | BLOCKED | release/R8 已在 API31 + 本地 HTTPS mock 通过登录运行；无真实 HTTPS 服务端与生产签名，预览仍用 QA 包 |

## 3.1 GitHub Actions 远端结果

- Preview4 commit `287560ef86bbcc5f4aa2da534b36b1809d6f6922`：GitHub Actions run `53181335082` 9/9 job 全部 success（https://github.com/Squarelan/SubsTracker-App/actions/runs/53181335082）：build（JVM 89、lint、release 签名隔离、QA APK）、frames、KVM capture（AutoCapture 30 检查点 light/dark×3 + MainActivity 浅/深浅/登录 4 张，blocked=0）、smoke API24（2/2）、smoke API35（35 + 紧凑 2× 3 + 常规 2× 3 = 41）、glass API31/33/36（各 5/5）、tablet API35（35/35）。
- 前一轮 `53154728661`（`dac1780`，preview3）9/9 通过：JVM 70、smoke API35 28、tablet 22、capture 30×3、glass API31/33/36。Preview4 增加 build JVM 89 + release 签名检查、capture 增加 MainActivity、smoke API35 41、tablet 35。
- 证据：`evidence/logs/github-actions-run-53181335082.json`、`TEST-ci-smoke-api24/35-287560e.xml`、`TEST-ci-sheets-compact2x/regular2x-287560e.xml`、`TEST-ci-tablet-api35-287560e.xml`、`capture-ci-rounds-report-287560e.json`、`capture-ci-check-report-287560e.json`、`capture-ci-quality-287560e.json`、`capture-ci-main-metadata-287560e.json`。

## 4. 结论

- 可编译、可安装、可运行的独立原生工程已交付，核心 R2 业务流程、契约单测（JVM 89 tests）、API35 手机与平板全量 instrumentation（Preview4 35 条，含品牌/顶栏/删除确认/玻璃几何/真实 MainActivity 采集）、自动截图 30 检查点 × light/dark ×3 轮、真实 MainActivity 浅/深采集、录屏、固定测试签名预览 preview.4 APK 与 GitHub Actions 9-job 矩阵（run 53181335082，预览 3004）均完成；早期六 AVD 各 10 条曾全 PASS。
- 真机玻璃（AGSL/RenderEffect）、应用锁外部观察、同签升级、真实通知/Widget、真实服务端/更新与全量 CI 矩阵保持 BLOCKED/未执行，原因与下一步见 `08-release` 与 `progress.csv`。

## 5. 提交与快照

- 实现提交：`9b244bd16bac17dbd813eb3f03a60912c6851207`（初始原生重构）+ `c5577e9112de161376a75768d8c041f3aeb6b0ba`（WorkManager 图标 outbox 与 7 条单测）+ `d5ceabc280e31755f9ebe5446892342b6b440f03`（API24 URLEncoder 修复）+ `d7ccdc4f56644168ccff992c0904a4c9fd7f9eb1`（R8 保留规则）+ `874c5dc862c6569d41794ce229bb9451699c77f5`（订阅列表/删除测试）+ `7359aa78c25e84f85abe35bcf2962a2963c8705c`（图标/续订弹层测试）+ `58a1c556331300e8ec3414ad645c5c687e1efcba`（旧偏好迁移测试）+ `5791be86c8acbca542bb98b05ca627f29e107673` + `36eeca12280c0d62cbbe3dc16518769db2c72988` + `8994a67312eea9cb040d6dda1c2c6a3852136e43` + `ecffd3afa2993ab478d8fda0dfbc290838ebfa68` + `76e10489cbe313599634b915eef2770f02dd759e` + `56f252075eb83356c96d0c233e918efff32923b8` + `d4485a08900fd84e7e001f3e3a63cbf555d81a6a` + `7b5d4791f2b04ba444f12d6cc4d233dd4316be71` + `57a94ec998101f21dbd8ce40de9f1205bf4ded57`（弹层滚动/签名隔离/自动采集/折叠/TalkBack/通知 Widget/领域契约测试）。
- 预览 APK：`preview/SubsTracker-2.0.0-native.preview.4-qa.apk`，SHA-256 `1b6a7be1dbc8154ac4844122ea6196d52623c043db0cec84d5337b4bb2426516`（29,034,937 字节，versionCode 3004，固定测试密钥签名）；配套 androidTest `preview/SubsTracker-2.0.0-native.preview.4-qa-androidTest.apk`（SHA-256 `87641f24f1b106b5aa1d5a1637d5297a7ad77320f16b092f66bf6018100f1a6b`）；release 为 `app-release-unsigned.apk`（不含 preview 证书）。
- 截图拍摄说明：核心列表/详情/仪表盘/日志/设置/深色列表与 GlassLab 为最终构建拍摄；离线图标队列、备份预检/恢复/拒绝、平板截图均来自 c5577e9 最终构建；早期渠道/调度/MCP/备份/外观/表单/图标/续订/登录截图拍摄于 12dp 顶栏间距与降级指示器对比度微调前，页面内容与交互一致，未重拍的构图差异不视为功能缺陷。
