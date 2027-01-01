# 预览 APK 与仓库边界审计

## 1. 仓库差异范围

- 起点：`75c8c697296b3ecd33840b71e394fbd7404e74b5`（`feat/android-r2/ci`）。
- 开发分支：`feat/android-native-compose`。
- 实现提交：`9b244bd16bac17dbd813eb3f03a60912c6851207`（初始原生重构）+ `c5577e9112de161376a75768d8c041f3aeb6b0ba`（WorkManager 图标队列）+ `d5ceabc280e31755f9ebe5446892342b6b440f03`（API24 URLEncoder 兼容修复）+ `d7ccdc4f56644168ccff992c0904a4c9fd7f9eb1`（R8 保留规则）+ `874c5dc862c6569d41794ce229bb9451699c77f5`（订阅列表/删除测试）+ `7359aa78c25e84f85abe35bcf2962a2963c8705c`（图标/续订弹层测试）+ `58a1c556331300e8ec3414ad645c5c687e1efcba`（旧偏好迁移测试）+ `5791be86c8acbca542bb98b05ca627f29e107673`（CI setup v4、迁移顺序、玻璃测试、库模块 desugaring）+ `36eeca12280c0d62cbbe3dc16518769db2c72988`（平板侧栏/双栏/2× 字号）+ `8994a67312eea9cb040d6dda1c2c6a3852136e43`（CI 单行脚本/迁移 v2）+ `ecffd3afa2993ab478d8fda0dfbc290838ebfa68`（固定预览签名/宽屏布局/流程契约/截图基线）+ `76e10489cbe313599634b915eef2770f02dd759e`（CI 单行 if）+ `56f252075eb83356c96d0c233e918efff32923b8`（侧栏 padding/宽屏截图/弹层点击滚动）+ `d4485a08900fd84e7e001f3e3a63cbf555d81a6a`（弹层按钮语义点击）。
- 相对起点只新增：`.github/workflows/android-native-ci.yml`、`android-native/**`、`docs/android-native/**`。`lib/`、旧 `android/`、`ios/`、`web/`、`pubspec*`、既有 workflow 均为 0 改动（`git diff --name-only 75c8c69..HEAD` 可复核）。
- 已推送独立分支 `origin/feat/android-native-compose`；未合并、未打 tag、未发布、未部署。旧 Flutter 工程保留。

## 2. QA 预览 APK

| 项 | 值 |
|---|---|
| 路径 | `docs/android-native/preview/SubsTracker-2.0.0-native.preview.4-qa.apk` |
| SHA-256 | `1b6a7be1dbc8154ac4844122ea6196d52623c043db0cec84d5337b4bb2426516` |
| 大小 | 29,034,937 字节 |
| 包名 / versionCode / versionName | `dev.sqdevs.substracker.native.qa` / 3004 / `2.0.0-native.preview.4-qa` |
| min / target / compile SDK | 24 / 36 / 37 |
| 签名 | V2，固定测试密钥 `android-native/keystore/preview-test.jks`，`C=US, O=Android, CN=Android Debug`，证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`（测试签名，仅用于 debug/qa/benchmark 隔离测试与预览覆盖安装，禁止用于正式身份） |
| 启动入口 | `dev.sqdevs.substracker_app.MainActivity` |
| 桌面组件 | `SubsTrackerSmallWidgetProvider`、`SubsTrackerMediumWidgetProvider`（RemoteViews） |

## 3. 解包检查

- `unzip -Z1` 检查 `flutter_assets|libflutter\.so|libapp\.so|\.jks$|\.p12$|\.keystore$`：`forbidden_count=0`。
- 无 Dart VM/Flutter 引擎、无 WebView 业务页面、无签名私钥；业务界面全部为 Jetpack Compose + Miuix 组件。
- 应用依赖只含 AndroidX/Compose/Miuix/OkHttp/Kotlinx/Room/DataStore 等原生库；`miuix-blur` 因 minSdk 33 冲突未引入，玻璃在 `:design` 自实现。
- 检查证据：`evidence/logs/qa-apk-badging.txt`、`evidence/logs/qa-apk-signature.txt`、`acceptance.csv` NATIVE-18。

## 4. 增量验证（c5577e9）

- 图标 outbox 抽为共享 `IconOutboxFlusher`（每实例串行、超时同 mutationId 重试、409 停止队列、损坏/404 清理），由前台刷新、ConnectivityManager 回网、WorkManager 约束 Worker 共用；新增 7 条 JVM 单测（data 共 16 tests）。
- API 35 模拟器实测：断网改图标进入「图标待同步」；回网自动 flush 服务端 revision 4；再次断网排队后杀进程，回网由 WorkManager 拉起进程执行 `IconOutboxWorker` SUCCESS，服务端 revision 5、outbox 0。
- SAF 备份端到端：DocumentsUI 选择合法 JSON 完成合并恢复并回显服务端统计（订阅 1/规则 3/分类 5/图标 2/1/1/0）；非法 JSON 与 5MiB+1 文件均在预检阶段拒绝。
- 新增 API 35 平板 AVD（2560×1600@320dpi，1280×800dp）instrumentation 全 PASS，已保存平板列表/仪表盘截图。

## 5. API 24 兼容修复（d5ceabc）

- 在 Android 7.0（API 24）模拟器真实登录后复现 `WidgetSnapshot.fromAppData` 的 `NoSuchMethodError: URLEncoder.encode(String, Charset)`。
- 将 `WidgetSnapshot`、`ReminderPlanner`、`HttpApi` 共 5 处改为 API 1 可用的 `URLEncoder.encode(value, "UTF-8")`。
- 复验：API 24 登录/刷新/10 条列表正常；API 24 `connectedQaAndroidTest` 6 tests PASS；JVM 37 tests、lint、QA APK 构建 PASS。
- API 矩阵：API 24/31/33/35/36 手机与 API 35 平板 AVD 各 10 条 instrumentation PASS（合计 60 次执行，0 failures/errors/skipped）；API33 另验证登录/刷新/列表无崩溃。
- 新增 SubscriptionListTest×2，覆盖计数/快捷筛选/搜索/行点击与删除确认取消零写、确认一次；SubscriptionSheetsTest×3 覆盖图标符号/字符与续订校验提交；LegacyMigrationTest 覆盖旧 Flutter SharedPreferences 只读迁移与凭据不可读。

## 6. Release / Benchmark R8（d7ccdc4）

- 首次 `:app:minifyReleaseWithR8` 因缺少 `app/proguard-rules.pro` 失败；补充 kotlinx.serialization/OkHttp keep 规则后 `assembleRelease`（3.3MB）与 `assembleBenchmark`（18.9MB）PASS。
- release APK 包名 `dev.sqdevs.substracker`、versionCode 3004、minSdk 24、targetSdk 36、无 Flutter/WebView/密钥条目；release **不使用** preview 测试签名（当前无外部 RELEASE_* 密钥时输出 unsigned），仅 debug/qa/benchmark 使用隔离预览测试签名；禁止明文 HTTP。
- 在 API31 模拟器配合本地 HTTPS mock（测试 CA 写入系统信任库）验证 release/R8 登录、刷新与 10 条列表，mock 记录 login/bootstrap/dashboard 200（`RELEASE-https-list-api31.png`、`release-https-runtime.txt`）；真实 HTTPS 服务端与生产签名未验证。

## 7. 复审整改（8994a67）

- CI：`setup-android@v4` + 库模块 desugaring 使根 `lintDebug` 通过；emulator-runner 脚本改单行；push 触发路径移除 docs，避免文档提交重跑全矩阵。
- 迁移：迁移先于偏好/锁读取，首帧品牌层覆盖并直接进入锁定；补齐图标 confirmed/local/pending、离线 outbox、提醒账本、旧通知 ID、本地通知开关、更新偏好、Widget 脱敏与 `migration_v2` 重跑标记。
- 玻璃/平板：`GlassRenderingTest` 4 条区分降级与 AGSL 探针；`SideRail`/双栏/2× 字号顶栏在 API35 平板实测并保存 `TAB03–TAB05`；`gap-audit.md` 逐项核对 114 条验收矩阵。

## 8. 预览覆盖安装、签名隔离与自动截图（ecffd3a → 57a94ec）

- 预览密钥固定为 `android-native/keystore/preview-test.jks`（仅测试），`preview.signingConfig` 只挂到 `debug` / `qa` / `benchmark`；`release` 仅在外部提供 `RELEASE_STORE_FILE`、`RELEASE_STORE_PASSWORD`、`RELEASE_KEY_ALIAS`、`RELEASE_KEY_PASSWORD`（Gradle property 或环境变量）时使用名为 `release` 的签名配置，且强制校验 storeFile 不是 `preview-test.jks`。缺少外部配置时 `assembleRelease` 输出 `app-release-unsigned.apk`，绝不回退测试签名。
- preview.3(3003) → preview.4(3004) 在 API35 模拟器 `adb install -r` 成功：`firstInstallTime` 保持 2027-01-02 02:27:16，DataStore SHA-256 不变（`c2678e9a…`），证书仍 `f7333023…`；详见 `evidence/preview4/overlay-preview3-to-preview4.txt`。CI build job 执行 `assembleRelease` 并检查 release 不含 preview 证书（当前 unsigned）。
- release badging `versionCode=3004 / versionName=2.0.0-native.preview.4`；`evidence/logs/release-apk-signature.txt` 记录 unsigned 与无 preview 证书；`release-r8-build.log` 为最新构建日志。
- 截图：人工 36 张 + `AutoCaptureTest` 30 检查点 × light/dark × 3 轮（180 张，内部目录拉取，不提交全部三轮）；Preview4 新增真实 MainActivity 浅/深玻璃与登录 4 张（`evidence/preview4/captures-main`）、启动首帧截图与两段录屏；`tools/check_frames.py` 新增 `--rounds-manifest` / `--rounds-report` / `--require-round-set`，校验集合、三轮 MAE、重复组、深浅色差异；`tools/import_frames.py` 将 r1 浅/深色导入 `evidence/auto/` 并更新 `capture-status.csv`（34/107：自动 34/96、真机 0/11）。
- CI `KVM capture` job 在 API35 模拟器安装 QA/androidTest APK，`am instrument` 运行 AutoCaptureTest，`run-as` 拉取 capture 目录并运行 `check_frames.py --three-round-root capture-rounds --rounds-manifest ... --require-round-set`；run `53154728661`（预览 3003）9/9 job 通过。
## 9. 证据真实性


- 所有 PASS 只覆盖本机及 GitHub Actions KVM 的 API 24/31/33/35/36 手机、API 35 平板模拟器及合成 Mock/MockWebServer；真机、真实服务端、旧正式签名同签升级、通知/Widget 实机、107×3 截图全量仍受阻或未执行，已在 `verification.md`、`acceptance.csv`、`progress.csv` 明确标注。GitHub Actions 当前 9-job 矩阵（run 53154728661，预览 3003）已全绿。
- 玻璃在模拟器被强制降级为 `BASIC`，模拟器截图不计为 AGSL/RenderEffect 原生折射通过。
