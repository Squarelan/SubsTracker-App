# 验收矩阵与业务缺口核对（对应 acceptance.csv 114 项）

## 1. 当前统计

`docs/android-native/acceptance.csv` 共 114 项（原始交接 matrix/acceptance.csv）：

- `PASS` / `PASS(向量)`：4 项（MODE-M02/M03 向量、NATIVE-18 预览包检查、NATIVE-20 固定签名与覆盖安装）
- `部分通过`（含限定项）：47 项（新增领域/契约/导航/折叠/无障碍/通知/Widget/自动采集等单测与注入证据；仍明确标注未完成的端到端部分）
- `未执行（…）`：49 项（真实服务端/跨端契约与并发、真机系统交互、多窗口、真实 Release 样本、非生产鉴权等）
- `BLOCKED（…）`：14 项（真机系统认证/外部观察 8、同签升级/迁移故障注入 4、性能 1、系统栏真机 ROM 1）

已无裸 `未执行` 状态：每行都补充了「实现核对 / 阻塞类别 / 后续动作」。原先把并发/调度类 K05–K08 过度标记为 BLOCKED，已改回“未执行（真实服务端并发/契约）”；40 项新测试证据已映射到对应行。未执行与 BLOCKED 项并不等同于未实现。逐项核对代码后的结论如下。

## 2. 页面与业务实现核对

| 交接页面组 | 原生实现 | 结论 |
|---|---|---|
| A01–A03 首帧/应用锁/登录/实例管理 | `StartupBrandScreen`, `AppLockScreen`, `LoginScreen`, `SettingsHomeScreen` 实例 Sheet | 已实现；锁策略在迁移后读取并保持首帧品牌遮罩；离线缓存入口在锁开启时禁用 |
| S01–S03 列表/筛选/详情 | `SubscriptionsScreen`, `SubscriptionFilterSheet`, `SubscriptionDetailScreen` | 已实现；instrumentation 覆盖计数/筛选/搜索/行点击/删除取消确认；双栏选中高亮 |
| S04–S09 新建/编辑/计算器/日期/续订/付款 | `SubscriptionFormScreen`, `RenewSheet`, `PaymentEditorDialog`, `ReminderRulesEditorSheet` | 已实现；图标与续订弹层有 instrumentation；真实服务端付款/回读场景未执行 |
| H01–H02 归档/回收站/恢复 | `SubscriptionHistoryScreen` + `loadHistory/restoreFromHistory` | 已实现分页、搜索、恢复确认；仅合成 Mock 验证，未逐项覆盖全部恢复异常 |
| D01 仪表盘 | `DashboardScreen` | 已实现统计卡、环图/图例复位、类型条、临期/已付列表；宽度≥900dp 时 4 张统计卡并排、分类环图/类型分布双列；钻取全链路未端到端 |
| L01 日志 | `LogsScreen` + `LogRedactor` | 已实现通知/调度分段、筛选、游标加载、脱敏复制；≥1080dp 时列表 + 右侧脱敏详情侧栏（TAB07） |
| T01–T10 设置 | Account/Schedule/Channels(11渠道32字段)/Mcp/Backup/LocalNotify/Appearance/GlassLab/Update | 全部页面已实现；通知渠道 ≥1080dp 为列表+详情双栏（TAB08）；渠道试发、MCP 页面、备份 SAF 合并/非法/超限、外观实时预览已实测；更新下载安装仅模拟/构建验证 |
| R01–R02 提醒规则与排程 | `ReminderRulesEditorSheet`, `ReminderPlanner`, `AndroidSchedulerGateway`, `ReminderAlarmReceiver` | 已实现规则编辑/预设/确认/排程/账本去重；真机通知送达、精确闹钟、重启后触发未执行 |
| I01–I02 图标 | `IconCatalog/Resolver`, `IconPickerSheet`, `IconOutboxFlusher`, `IconConflictDialog` | 36 符号/10 色/24 向量单测；图标选择与离线队列/WorkManager/冲突处理已实现；三端并发冲突未端到端 |
| W01–W02 平板/Widget | `AdaptiveLayout`, `SideRail`, `MainShell` 双栏, `Widgets.kt` | 侧栏 720×600、196/80dp、可用宽≥880dp 双栏、订阅列表+详情/编辑双栏、日志侧详情、通知渠道双栏、2× 字号顶栏高度自适应已实现（TAB03–TAB08）；折叠屏铰链安全区与旋转/多窗口仍待补 |
| N01–N02 主壳/深链 | `AppNavigator`, `SubsTrackerRoot` | 独立四栈、隐藏入口、深链解析/跨实例确认已实现；多窗口/重复深链未执行 |

## 3. 19 项部分通过（含限定）的原因

- R2-D01..D04：领域日期/仪表盘/备份/版本测试已过；完整 UI 边界与真实服务端时区/DST 联动未全量执行。
- R2-C03：已有 36 张人工截图 + 30 检查点自动 light/dark × 3 轮（180 张），`check_frames.py` 集合/MAE/重复/深浅色检查通过，映射 34/107；剩余 62 自动 + 11 真机未采集。
- R2-U01/U05/U06/U07：核心表单/弹层、Telegram 试发、MCP 页面、备份复制/SAF、外观预览、5 条 API 流程契约（四模式续订、历史恢复、图标冲突重提、备份替换/密钥、提醒/渠道/cursor）已测；11 渠道逐项、三端并发、重启读回与敏感复制确认未全量执行。
- R2-I01/I07/I10：24 图标向量、图标选择、断网 outbox→WorkManager→revision 回读、合法/非法/超限备份、图标冲突 409 后最新 revision/new mutation 重提已测；三端同步、替换/密钥/跨服恢复未执行。
- MODE-M05：未知模式/无效日期领域逻辑已测，服务端缺失能力组合未实联。
- 其余限定部分通过项（基线检查、版本/校验解析、深浅色/中文、API 单测）：已具备脚本或单测证据，完整实机/多端验证仍待补。

## 4. 本轮补齐的业务/工程缺口

1. Android Native CI 初始化：`android-actions/setup-android@v4` 避开已移除的 `tools` 包；根 `lintDebug` 所需的库模块 core library desugaring 全部补齐。
2. 启动顺序：旧版迁移先于主题/锁偏好读取；品牌层覆盖整个迁移窗口；迁移锁开启后同一状态更新设置 `isLocked=true`，不闪现正文；无凭据时禁用离线缓存。
3. 旧版迁移补齐：`icon_sync.v1` confirmed/local/pending、bootstrap/dashboard 缓存与时间戳、提醒账本与旧通知 ID、本地通知开关、更新忽略/检查时间、提醒同步摘要、Widget 快照、HomeWidget 偏好；迁移版本标签 `migration_v2` 允许已 ACTIVE 的旧迁移重跑新字段。
4. 提醒账本接通：`AndroidSchedulerGateway` 读取 consumed/interval 账本参与规划并写入新排程；`ReminderAlarmReceiver` 按 ledgerKey 去重并记录 firedAt；本地通知开关可停止排程。
5. Widget 隐私与升级：私有快照保存时清空实例/名称/金额/条目；2×2 与 4×2 渲染对 isPrivate 全脱敏；`MY_PACKAGE_REPLACED` 先清旧快照并刷新组件。
6. 玻璃专项测试：新增 `GlassRenderingTest`（4 条），校验 BASIC/BLUR_ONLY/FULL 能力矩阵、模拟器降级路径、AGSL RuntimeShader 探针与 GlassLab 当前路径/原因；CI glass 任务改用该类并强制校验实际执行通过。
7. 平板与大字：`AdaptiveLayout` + `SideRail`，720×600 启用侧栏、1080 展开 196dp、双栏可用宽≥880dp；订阅列表+详情/编辑双栏与同 ID 高亮；仪表盘 ≥900dp 四卡并排与图表双列，日志 ≥1080dp 侧详情，通知渠道列表+详情双栏；顶栏高度随 fontScale 调整，2× 字号实测无标题/副标题重叠（`screenshots/TAB03–TAB08`）。
8. 流程契约测试：`HttpApiTest` 累计 17 条 MockWebServer 契约（四模式/续订、历史分页/410 恢复、图标 409 重提、备份 replace/includeSecrets、提醒/渠道/cursor、故障状态矩阵、类别/付款/提醒端点）；JVM 共 70 tests（domain 34、data 24、logs 2、app 10）。
9. 预览签名隔离与覆盖安装：`preview-test.jks` 仅用于 debug/qa/benchmark；release 需外部 `RELEASE_*` 且拒绝 preview 文件，否则输出 unsigned。versionCode 3004 / `preview.4`；API35 验证 preview.3(3003)→preview.4(3004) `adb install -r` 成功、DataStore 保留、证书 SHA-256 不变；CI 断言 release 无 preview 证书。
10. 截图基线与 107 检查点：`check_frames.py` + `import_frames.py`、`captures.csv`、`capture-status.csv`（34/107 已映射：自动 34/96、真机 0/11）、`screenshots-baseline.json`（36 张人工）、`AutoCaptureTest` 30 检查点 × light/dark ×3 轮（180 张，CI 拉取并核对 manifest/MAE）；CI 有 `frames` 与 `capture` job。
11. acceptance.csv：114 行全部处理，无裸未执行；新增实现核对/阻塞类别/后续动作列。
12. CI 扩展：build job 运行 JVM 70 tests + 根 lint + QA APK + release 签名隔离断言；API24 AuthJourneyTest；API35 与 tablet API35 运行全量 22 条 instrumentation；API35 额外在 720×1280@320dpi 2× 字号与 1080×1920 2× 字号各跑 SubscriptionSheetsTest；glass API31/33/36 运行 GlassRenderingTest；frames job 校验截图；新增 KVM capture job 自动采集 30 检查点 × light/dark × 3 轮并校验 manifest/MAE。
13. 弹层与签名整改 (7b5d479)：AppSheet 主体滚动 + 固定底部操作区（IME/窄屏/2× 字号）；RenewSheet/IconPicker 接入真实触摸测试；release 不再挂 preview 签名，外部未提供 RELEASE_* 时输出 unsigned APK；CI 断言 release 无 preview 证书指纹。
14. 折叠/无障碍/系统测试 (57a94ec)：androidx.window FoldingFeature 垂直铰链双栏与 tabletop 策略；SideRail/LiquidDock TalkBack 语义；WidgetViews 可注入 + 私密脱敏；通知渠道/测试通知/ReminderAlarmReceiver 账本去重 instrumentation；新增领域 18、app 7、data 3 条 JVM 测试与 7 条 instrumentation；AutoCaptureTest 30 检查点 ×3 轮。

## 4.1 CI 远端验证

GitHub Actions run `53154728661`（commit `dac1780`，预览 3003）9/9 job 通过：build（JVM 70 tests、lint、release 签名隔离检查、QA APK）、frames、KVM capture（30 检查点 light/dark×3）、smoke API24（2/2）、smoke API35（22 + 3 + 3 = 28）、glass API31/33/36（各 4/4）、tablet API35（22/22）。前一轮 run 53151695045（57a94ec）同样 9/9；更早 run 53148404231（7b5d479）8/8 通过（含紧凑/2× 字号弹层真实触摸与 release unsigned 检查）；run 53141027362（d4485a0）8/8 通过。

## 5. 仍待验收/后续缺口

- 实体机（玻璃 FULL AGSL/RenderEffect、应用锁外部观察、真实通知/Widget、同签升级）。
- 真实 HTTPS 服务端与生产签名。
- 实体折叠屏旋转/分屏/IME、多窗口、TalkBack 全流程与键盘导航。
- 剩余 73 个检查点（自动 62 + 真机 11）；当前自动三轮采集 30/96，总映射 34/107。
- 真实服务端/跨端 UI 全流程 E2E（当前为 API 契约 + 模拟器 UI 级）。
- 生产签名材料与真实 Release 升级安装；当前 release 按设计为 unsigned，等待外部 RELEASE_* 密钥。
