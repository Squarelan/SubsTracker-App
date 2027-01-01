# SubsTracker Android 原生重构 · 交付索引

> 结论：Kotlin + Jetpack Compose + Miuix 独立原生工程已推送独立分支 `feat/android-native-compose`；核心 R2 流程、JVM 70 tests、22 条 instrumentation、30 检查点 × light/dark × 3 轮自动截图（总覆盖 34/107）、固定测试签名预览 APK 与 GitHub Actions 9-job 全绿矩阵已落地。真机玻璃/生物识别、真实服务端、旧正式签名升级、剩余 62 自动检查点与 11 真机检查点仍未完成，均如实标注。

## 1. 分支与提交

| 项 | 值 |
|---|---|
| 仓库 | `Squarelan/SubsTracker-App` |
| 分支 | `feat/android-native-compose`（独立分支，已推送） |
| 起点 | `feat/android-r2/ci` @ `75c8c697296b3ecd33840b71e394fbd7404e74b5` |
| 关键功能提交 | `7b5d4791f2b04ba444f12d6cc4d233dd4316be71`（可滚动弹层 + 固定操作区、发布签名隔离）、`57a94ec998101f21dbd8ce40de9f1205bf4ded57`（自动截图三轮采集、折叠布局、TalkBack/通知/Widget 测试、领域/契约测试） |
| 当前 HEAD | `git -C /root/st-native rev-parse HEAD`（`feat/android-native-compose`） |
| 相对起点范围 | 仅新增/修改 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml` |
| 边界 | 未修改 `lib/`、旧 Flutter `android/`、`ios/`、`web/`、旧 CI；未合并、未发布、未打 tag、未部署 |

## 2. 交付物

- 工程根：`android-native/`（`:domain`、`:data`、`:design`、`:platform`、`:migration`、5 个 `:feature:*`、`:app`、`:benchmark`；minSdk 24 / compileSdk 37 / targetSdk 36；AGP 9.4.1、Kotlin 2.4.20、Compose BOM 2026.09.00、Miuix 0.9.4）
- 预览 APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.3-qa.apk`
- 校验和：`docs/android-native/preview/SHA256SUMS.txt` → `b85d864cd143780330ee9cd8573026195675c0c02bfe26128965488396cd0a4a`（28,175,323 字节，versionCode 3003）
- 截图索引：`docs/android-native/screenshots.html`（人工 36 张 + 自动采集 `evidence/auto/` 30 检查点浅/深色）
- 自动采集三轮证据：`docs/android-native/evidence/auto-rounds-report.json`（30 检查点 × light/dark × 3 轮 MAE；CI 另存 `capture-ci-rounds-report-57a94ec.json`）
- 录屏：`docs/android-native/evidence/recording/native-tour-api35.mp4`（H.264 540×1200，11.1s）
- 证据：`docs/android-native/evidence/`，入口 `evidence/manifest.json`
- 验收表：`docs/android-native/acceptance.csv`（114 行；4 PASS/PASS(向量)、47 部分通过（含限定）、14 BLOCKED、49 未执行分类；每行含实现核对/阻塞类别/后续动作）
- 检查点状态：`docs/android-native/capture-status.csv`（34/107 已映射：自动 34/96、真机 0/11）；`captures.csv` 为交接 107 项副本
- 阶段表：`docs/android-native/progress.csv`（P00–P13）
- 文档：`baseline.md`、`delta.md`、`api-differences.md`、`mapping.md`、`risk-and-rollback.md`、`verification.md`、`audit.md`、`devices.md`、`ci.md`
- CI：`.github/workflows/android-native-ci.yml`（run `53154728661`，commit `dac1780`（versionCode 3003 / 预览 preview.3），9/9 job 成功；https://github.com/Squarelan/SubsTracker-App/actions/runs/53154728661）

## 3. 已实现范围

- 登录/实例管理/应用锁（BiometricPrompt + 设备凭据、5000ms 严格重锁边界）、隐私遮罩、FLAG_SECURE。
- 订阅列表/搜索/筛选/排序/详情/新建/编辑/克隆/续订/付款编辑删除/提醒规则/图标选择与 409 冲突/历史归档回收站。
- 34 个 API：Bearer、`X-SubsTracker-Modes`、单飞刷新、401/403/404/409/410/422/429/503 映射、UnknownWrite 断点核对、跨源重定向拒绝。
- Room + DataStore + Android Keystore AES-GCM 会话；旧 SharedPreferences 只读迁移（不读取旧凭据）；共享图标 outbox flusher（前台刷新/ConnectivityManager 回网/受 CONNECTED 约束 WorkManager Worker 单飞）。
- 仪表盘日期/图表、日志脱敏分页、设置（时区时段、11 渠道/32 字段、MCP/第三方令牌、SAF 备份文件选择/导出与 5MiB+1 预检、本地通知、外观导航八参数实时预览、更新校验）。
- Widget RemoteViews（`WidgetViews` 可注入测试；私密快照脱敏）、AlarmManager 提醒（含旧闹钟取消修复）、BootReceiver、APK 校验器。
- 玻璃：Miuix `Scaffold` 作为根弹层宿主；单源 Backdrop + FrostedHeader 渐进折叠 + LiquidDock 拖动指示器；API31 RenderEffect、API33 AGSL 折射，模拟器/低端自动降级 `BASIC`（`GlassLab` 可诊断）。
- 弹层：`AppSheet` 主体可滚动 + 固定底部操作区（键盘/错误提示/窄屏/2× 字号均不遮挡主按钮），RenewSheet/IconPicker 已接入；`SubscriptionSheetsTest` 使用真实触摸并断言按钮可见、可点击。
- 宽屏/折叠：侧栏 720×600、196/80dp、≥880dp 双栏；Dashboard ≥900dp 四卡并排；Logs 侧详情；Settings 渠道双栏；`androidx.window` FoldingFeature 垂直铰链左右分栏策略与 tabletop 安全高度；2× 字号顶栏自适应。
- 无障碍：SideRail/LiquidDock 提供 Tab 角色、标签、选中态与点击语义；`GlassAction`/`LightAction` 保持按钮描述。
- 通知/Widget：通知渠道、测试通知、ReminderAlarmReceiver 账本去重、Widget 公开绑定与私密脱敏均有真机/模拟器 instrumentation 覆盖。

## 4. 验证结果

| 范围 | 结果 | 说明 |
|---|---|---|
| JVM 单测 | PASS | 70 tests：domain 34（模式/时间边界/生命周期/提醒规划/DST/备份校验/解析器/图标）、data 24（MockWebServer 17 + outbox 7）、logs 2、app 10（导航、折叠策略、LifecycleGuard） |
| Lint | PASS | `:app:lintDebug` 0 errors |
| 构建/打包 | PASS | `assembleDebug`、`assembleQa`、`assembleQaAndroidTest`、`assembleBenchmark`、`assembleRelease`（R8；release 未签名，不发布） |
| 发布签名隔离 | PASS | `preview-test.jks` 仅用于 debug/qa/benchmark；release 仅在外部 `RELEASE_STORE_FILE/PASSWORD/KEY_ALIAS/KEY_PASSWORD` 齐全时使用非 preview 证书，否则输出 `app-release-unsigned.apk`；CI 构建并断言 release 不含 preview 证书 SHA-256 |
| 手机 API 35 instrumentation | PASS | 本地/CI 全量 22 tests：AuthJourney×2、Dashboard、GlassEnvironment、GlassRendering×4、SubscriptionList×2、SubscriptionSheets×3、LegacyMigration、AdaptiveLayout×2、AccessibilitySemantics×2、SystemIntegration×3、AutoCapture |
| 紧凑屏 + 2× 字号 | PASS | CI 在 API35 pixel_2 上切 720×1280@320dpi + font_scale 2.0 运行 SubscriptionSheetsTest 3/3；再切 1080×1920@420dpi + font_scale 2.0 3/3；本地同样验证 |
| 平板 API 35 | PASS | 本地/CI 全量 22 tests；侧栏 196dp、订阅/日志/渠道双栏、2× 字号、宽屏仪表盘（TAB03–TAB08） |
| API 24 | PASS | CI smoke AuthJourneyTest 2/2；早期全量 10 tests 通过；真实登录/刷新/列表截图 |
| API 31/33/36 glass | PASS | CI 各 `GlassRenderingTest` 4/4；API33 真实登录/刷新/列表 |
| 自动截图三轮 | PASS（30 检查点） | `AutoCaptureTest` 设备内渲染 30 场景，UiDevice 截取 light/dark × 3 轮共 180 张；`check_frames --rounds-manifest --require-round-set` 校验集合/MAE/重复/深浅色差异；总覆盖 34/107 |
| 截图基线检查 | PASS | 36 张人工 PNG 基线、字节/缩略图重复、空白/低方差检查 0 errors；CI `frames` job |
| Release/R8 运行 | PASS（局部） | release/benchmark R8 构建成功；API31 + 本地 HTTPS mock 登录/刷新/列表通过；生产签名/真实 HTTPS 未验证 |
| GitHub Actions | PASS | run `53154728661`（`dac1780`，预览 3003）9/9：build（JVM 70 + lint + release 签名检查 + QA APK）、frames、KVM capture（30×3）、smoke API24（2）、smoke API35（28）、glass API31/33/36、tablet API35（22）；前一轮 `53151695045`（57a94ec）同样 9/9 |
| 性能 | BLOCKED | 无实体设备 release-like 与同机 R2 对比 |
| 真机 | BLOCKED | 无实体设备；玻璃 AGSL/RenderEffect、生物识别、真实通知、Widget 固定未真机验收 |
| 联调 | BLOCKED | 仅合成 Mock 与 MockWebServer；无真实测试服务 URL/凭据 |
| 同签覆盖/升级迁移 | PASS（预览密钥）/ BLOCKED（旧正式签名） | 固定测试密钥下 preview.2(3002)→preview.3(3003) `adb install -r` 成功且证书一致；无旧正式签名私钥，无法覆盖 v1.1.0 实测 |

## 5. 已知阻塞与未完成

1. 实体机玻璃/状态栏/三键导航、应用锁外部观察、真实通知与 Widget 固定/重启。
2. 旧正式签名升级、旧任务/Widget/备份迁移崩溃注入。
3. 真实服务端联调（能力差异、旧服务端降级、并发/429/503 抖动）与真实 Release 更新校验安装。
4. 自动截图覆盖 34/107（自动 34/96、真机 0/11）；剩余 62 个自动检查点与 11 个真机检查点未采集，107 全量仍需补齐。
5. 实体折叠屏旋转/分屏/IME、TalkBack 全流程、键盘导航与横向小窗未验收；真实 HTTPS 服务端与生产签名未验证（release 保持未签名，等待正式签名材料）。

## 6. 状态汇报

- 分支 / 起点 / 当前 SHA / 范围：`feat/android-native-compose` / `75c8c69` / 见 `git log -1`（关键功能 `57a94ec`）/ 仅白名单文件，旧端未改。
- 当前阶段：P00–P13 已形成独立可运行预览与证据闭环；9-job CI 全绿。
- 分流：JVM PASS；手机/平板模拟器 PASS；自动截图三轮 PASS（30 项）；性能/真机/联调 BLOCKED。
- 预览包与证据：`preview/SubsTracker-2.0.0-native.preview.3-qa.apk`（SHA-256 `b85d864c…`，versionCode 3003，固定测试签名）、`evidence/manifest.json`、`screenshots.html`、`verification.md`。
- 下一步：在真机安装 preview.3 验收玻璃/生物识别/通知/Widget；扩展自动采集场景至 96 自动检查点。
