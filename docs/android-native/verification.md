# 验证与验收记录（截至 2027-01-01）

> 所有 PASS 均绑定本机实际执行结果；未执行、部分通过、BLOCKED 均不冒充通过。实现提交：`9b244bd16bac17dbd813eb3f03a60912c6851207`（`feat/android-native-compose`，起点 `75c8c69`）；文档/证据提交见 `git log -1`。

## 1. 自动检查（已执行）

| 检查 | 命令/证据 | 结果 |
|---|---|---|
| 交接包校验 | `python3 tools/verify_bundle.py`；`node tools/check_modes.mjs` | PASS（307 files；24 模式向量 + 16 请求） |
| 独立工程编译（无 Flutter） | `./gradlew :app:assembleDebug :app:assembleQa` | PASS |
| 领域单测 | `./gradlew :domain:test` | PASS（16 tests：图标 24 向量、解析器、农历、模式边界、提醒规划、仪表盘日期、备份、版本、渠道字段） |
| 数据层单测 | `./gradlew :data:testDebugUnitTest` | PASS（9 tests：MockWebServer 登录/子路径/鉴权头/401/409/协议错误/重定向拒绝/日志/备份） |
| 日志脱敏 | `./gradlew :feature:logs:testDebugUnitTest` | PASS（2 tests） |
| App 边界单测 | `./gradlew :app:testQaUnitTest` | PASS（3 tests：4999/5000ms 不重锁、5001ms 恰好一次、关闭锁仍隐私遮罩） |
| Lint | `./gradlew :app:lintDebug` | PASS（0 errors；API 27/29 主题属性分 qualifier 后通过） |
| APK 组装 | `app-qa.apk` / `app-qa-androidTest.apk` | PASS；无 `libflutter.so`/`libapp.so`/`flutter_assets`/keystore 文件（`evidence/logs/qa-apk-*`） |
| 预览 APK 签名 | `apksigner verify --print-certs` | 测试签名 `C=US,O=Android,CN=Android Debug`，SHA-256 `f7333023…`，与正式签名不同；sha256 见 `preview/SHA256SUMS.txt` |
| 模拟器 instrumentation | `./gradlew :app:connectedQaAndroidTest`（API 35 `st_api35`） | PASS（4 tests：AuthJourneyTest×2、DashboardRenderingTest、GlassEnvironmentTest；`evidence/logs/TEST-st_api35(AVD) - 15.xml`） |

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

## 3. 未通过 / 部分通过 / BLOCKED（不得算 PASS）

| 项 | 状态 | 原因 |
|---|---|---|
| 实体设备玻璃 A/B、两台 GPU、HyperOS、真机状态栏/三键导航 | BLOCKED | 环境无实体设备；模拟器强制 BASIC 降级 |
| 应用锁真实生物识别/系统凭据、最近任务缩略图、后台 4999/5001ms 外部观察 | BLOCKED（逻辑单测 PASS） | 模拟器无锁屏凭据/生物识别；需真机 |
| 同签原位升级、旧 SharedPreferences/旧任务/Widget 固定、迁移崩溃注入 | BLOCKED | 旧正式签名密钥不随包；需隔离 AVD 与旧新测试 APK |
| 真实服务端联调（能力差异、旧服务端降级、429/503 抖动） | BLOCKED | 无真实服务 URL/账号；仅有合成 Mock 与 MockWebServer |
| 真实通知送达、精确闹钟、重启、保活、主屏 2×2/4×2 点击深链 | BLOCKED | 需真机与通知权限交互 |
| 真实更新下载/签名校验/安装权限拒绝 | BLOCKED（解析与校验代码/单测已备） | 无真实 Release 样本与可安装实体 |
| 107 张截图 × light/dark × 3 轮、自动截图/录屏 CI 管线、全量矩阵 | 未执行/部分 | 本轮仅完成模拟器人工证据与 4 条 instrumentation；CI 未触发 |
| KVM API 24/31/33/35/36 与平板矩阵 | 未执行 | workflow 已编写但未在 GitHub Actions 运行；本机仅 API 35 手机 AVD |
| 性能基准 100/1000/5000 条、帧时间/温控/耗电 | BLOCKED | 需实体设备 release-like 变体与同机 R2 对比 |
| WorkManager 图标队列后台刷新 | 部分 | Room outbox + 前台刷新单飞已实现；约束 Worker 未接入 |
| 备份文件选择器导入端到端 | 未执行 | SAF 代码已编译，Mock 仅验证导出复制与领域 5MiB 校验；未在模拟器完整选择文件 |
| iOS/Web 读写互通 | 未执行 | 仅合成协议验证；未改 iOS/Web，未连接真实测试实例 |

## 4. 结论

- 可编译、可安装、可运行的独立原生工程已交付，核心 R2 业务流程、契约单测（JVM 30 tests、instrumentation 4 tests）、模拟器 UI 冒烟、18 张截图、录屏与预览 APK 均完成。
- 真机玻璃（AGSL/RenderEffect）、应用锁外部观察、同签升级、真实通知/Widget、真实服务端/更新与全量 CI 矩阵保持 BLOCKED/未执行，原因与下一步见 `08-release` 与 `progress.csv`。

## 5. 提交与快照

- 实现提交：`9b244bd16bac17dbd813eb3f03a60912c6851207`（188 files；`android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml`）。
- 预览 APK：`preview/SubsTracker-2.0.0-native.preview.1-qa.apk`，SHA-256 `672b793db25ce4c6243c49704f265112e63ec8f29e69ad269ee0da546165f949`。
- 截图拍摄说明：核心列表/详情/仪表盘/日志/设置/深色列表与 GlassLab 为最终构建拍摄；早期渠道/调度/MCP/备份/外观/表单/图标/续订/登录截图拍摄于最终 12dp 顶栏间距与降级指示器对比度微调前，页面内容与交互一致，未重拍的构图差异不视为功能缺陷。
