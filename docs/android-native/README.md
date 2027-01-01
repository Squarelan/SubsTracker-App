# SubsTracker Android 原生重构 · 交付索引

> 结论：Kotlin + Jetpack Compose + Miuix 独立原生工程已完成并推送独立分支 `feat/android-native-compose`；核心 R2 流程、契约单测、33 张模拟器截图、录屏、QA 预览 APK 与 GitHub Actions 7 job 已落地。真机玻璃/应用锁、真实服务端、同签升级与通知/Widget 实机仍未完成，均已明确标注，不冒充通过。

## 1. 分支与提交

| 项 | 值 |
|---|---|
| 仓库 | `Squarelan/SubsTracker-App` |
| 分支 | `feat/android-native-compose`（独立分支） |
| 起点 | `feat/android-r2/ci` @ `75c8c697296b3ecd33840b71e394fbd7404e74b5` |
| 实现提交 | `9b244bd16bac17dbd813eb3f03a60912c6851207`（原生重构）+ `c5577e9112de161376a75768d8c041f3aeb6b0ba`（WorkManager 图标队列）+ `d5ceabc280e31755f9ebe5446892342b6b440f03`（API24 兼容修复）+ `d7ccdc4f56644168ccff992c0904a4c9fd7f9eb1`（R8 保留规则） |
| 当前 HEAD | 文档/证据提交，执行 `git -C /root/st-native rev-parse HEAD` |
| 相对起点范围 | 仅新增 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml` |
| 边界 | 未修改 `lib/`、旧 Flutter `android/`、`ios/`、`web/`、旧 CI；未 push、未合并、未发布、未打 tag、未部署 |

## 2. 交付物

- 工程根：`android-native/`（`:domain`、`:data`、`:design`、`:platform`、`:migration`、5 个 `:feature:*`、`:app`、`:benchmark`；minSdk 24 / compileSdk 37 / targetSdk 36；AGP 9.4.1、Kotlin 2.4.20、Compose BOM 2026.09.00、Miuix 0.9.4）
- 预览 APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.1-qa.apk`
- 校验和：`docs/android-native/preview/SHA256SUMS.txt` → `c41568ac0c662952a68bdd1d2c95b2012808dba7fd237c4cb81f69fcaa3d26f2`
- 截图索引：`docs/android-native/screenshots.html`（33 张，含浅色/深色、登录、列表、详情、表单、图标、续订、仪表盘、日志、设置、调度、渠道、MCP、备份预检/恢复/拒绝、离线图标队列、玻璃降级诊断、平板列表/仪表盘/侧栏双栏/2× 字号、API24/API33 列表、Release HTTPS 运行）
- 录屏：`docs/android-native/evidence/recording/native-tour-api35.mp4`（H.264 540×1200，11.1s）
- 证据：`docs/android-native/evidence/`，入口 `evidence/manifest.json`
- 验收表：`docs/android-native/acceptance.csv`（114 行；3 PASS、11 部分通过，其余未执行）
- 阶段表：`docs/android-native/progress.csv`（P00–P13）
- 文档：`baseline.md`、`delta.md`、`api-differences.md`、`mapping.md`、`risk-and-rollback.md`、`verification.md`、`audit.md`、`devices.md`、`ci.md`
- CI：`.github/workflows/android-native-ci.yml`（run `53130174254` 全部 7 job 成功；https://github.com/Squarelan/SubsTracker-App/actions/runs/53130174254）

## 3. 已实现范围

- 登录/实例管理/应用锁（BiometricPrompt + 设备凭据、5000ms 严格重锁边界）、隐私遮罩、FLAG_SECURE。
- 订阅列表/搜索/筛选/排序/详情/新建/编辑/克隆/续订/付款编辑删除/提醒规则/图标选择与 409 冲突/历史归档回收站。
- 34 个 API：Bearer、`X-SubsTracker-Modes`、单飞刷新、401/403/404/409/410/422/429/503 映射、UnknownWrite 断点核对、跨源重定向拒绝。
- Room + DataStore + Android Keystore AES-GCM 会话；旧 SharedPreferences 只读迁移（不读取旧凭据）；共享图标 outbox flusher（前台刷新/ConnectivityManager 回网/受 CONNECTED 约束 WorkManager Worker 单飞）。
- 仪表盘日期/图表、日志脱敏分页、设置（时区时段、11 渠道/32 字段、MCP/第三方令牌、SAF 备份文件选择/导出与 5MiB+1 预检、本地通知、外观导航八参数实时预览、更新校验）。
- Widget RemoteViews、AlarmManager 提醒（含旧闹钟取消修复）、BootReceiver、APK 校验器。
- 玻璃：Miuix `Scaffold` 作为根弹层宿主；单源 Backdrop + FrostedHeader 渐进折叠 + LiquidDock 拖动指示器；API31 RenderEffect、API33 AGSL 折射，模拟器/低端自动降级 `BASIC`（`GlassLab` 可诊断）。

## 4. 验证结果

| 范围 | 结果 | 说明 |
|---|---|---|
| JVM 单测 | PASS | 37 tests：domain 16、data 16（MockWebServer 9 + 图标 outbox 7）、logs 2、app 3（LifecycleGuard 4999/5000/5001ms） |
| Lint | PASS | `:app:lintDebug` 0 errors |
| 构建/打包 | PASS | `assembleDebug`、`assembleQa`、`assembleQaAndroidTest`、`assembleBenchmark`、`assembleRelease`（R8；release 为测试签名、未运行 HTTPS 实联、不发布） |
| API 24/31/33/36 手机（模拟器） | PASS（局部） | 各 10 tests PASS（AuthJourney×2、DashboardRendering、GlassEnvironment、SubscriptionList×2、SubscriptionSheets×3、LegacyMigration）；API24 真实登录/刷新/列表并修复 `URLEncoder.encode(String, Charset)` API33 依赖；API33 真实登录/刷新/10 条列表 |
| 手机（API 35 模拟器） | PASS（局部） | `connectedQaAndroidTest` 10 tests；人工 UI 冒烟登录/续订回读/图标/日期/渠道试发/MCP/备份复制/外观/暗色；断网图标队列→回网 flush→杀进程后 WorkManager 拉起进程重试（Mock） |
| 平板（API 35 1280×800dp AVD） | PASS（局部） | `connectedQaAndroidTest` 10 tests PASS；登录/列表/仪表盘截图；当前为单列铺宽，未做双栏主从 |
| Release/R8 运行（API31 + 本地 HTTPS mock） | PASS（局部） | release 3.3MB R8 包登录/刷新/10 条列表无崩溃；`POST /api/login`、bootstrap、dashboard 200；测试 CA 仅隔离模拟器；生产签名/真实 HTTPS 未验证 |
| 性能 | BLOCKED | 无实体设备 release-like 与同机 R2 对比 |
| 真机 | BLOCKED | 无实体设备；玻璃 AGSL/RenderEffect、生物识别、通知、Widget 未真机验收 |
| 联调 | BLOCKED | 仅合成 Mock 与 MockWebServer；无真实测试服务 URL/凭据 |
| GitHub Actions | PASS | run `53130174254`：build（JVM 37 tests + lint + QA APK）、smoke API24/35、glass API31/33/36、tablet API35 全部 7 job 成功；https://github.com/Squarelan/SubsTracker-App/actions/runs/53130174254 |
| 新装 | PASS | debug/qa 包在 API 35 模拟器安装运行 |
| 同签覆盖/升级迁移 | BLOCKED | 无旧正式签名私钥；无法覆盖 v1.1.0 实测 |

实际玻璃路径：本机模拟器 SwiftShader 强制 `BASIC`（实色/渐变降级），故真实 AGSL 折射与 RenderEffect 模糊未得到验证；需要至少两台真实 API 33+ 设备复测。自动认证仅有 5000ms 边界单测与 BiometricPrompt 代码，真机取消/重试/最近任务隐私未验收；通知试发在 Mock 返回成功，真实送达未验收。

## 5. 已知阻塞

1. 实体机玻璃/状态栏/三键导航、应用锁外部观察、真实通知与 Widget 深链。
2. 同签升级、旧任务/Widget/备份迁移崩溃注入。
3. 真实服务端联调（能力差异、旧服务端降级、429/503 抖动）与真实 Release 更新校验安装。
4. 107 截图×3 轮全量采集与 `check_frames.py` 流水线未执行；GitHub Actions 已跑通当前 build/smoke/glass/tablet 7 个 job。
5. 备份替换/含密钥/跨服导入与冲突未端到端；平板侧栏、订阅双栏主从与 2× 字号已实测，日志/设置主从双栏、折叠屏铰链安全区、旋转/多窗口未验收；真实 HTTPS 服务端与生产签名未验证。

## 6. 状态汇报（按 08 模板）

- 分支 / 起点 / 当前 SHA / 范围：`feat/android-native-compose` / `75c8c69` / `9b244bd` + 本文档提交 / 仅白名单新增，旧端未改。
- 当前阶段：P00–P13 已形成独立可运行预览与证据闭环；真机与全量 CI 待补。
- 分流：JVM PASS；手机（模拟器）PASS（局部）；平板（模拟器）PASS（局部）；性能 BLOCKED；真机 BLOCKED；联调 BLOCKED。
- 玻璃/双机/认证/通知：模拟器 `BASIC` 降级；双机未测；自动认证仅边界单测；通知仅 Mock 试发成功。
- 新装/同签覆盖/迁移保护：新装 PASS；同签覆盖 BLOCKED；旧 SharedPreferences 只读迁移代码已实现，崩溃注入未测。
- 预览包与证据：`preview/SubsTracker-2.0.0-native.preview.1-qa.apk`（SHA-256 `c41568ac…`）、`evidence/manifest.json`、`screenshots.html`、`verification.md`。
- 下一步：在有真机的环境补 P02 玻璃与 P04 自动认证/通知证据；获 push 授权后触发 `android-native-ci.yml` 全量矩阵。
