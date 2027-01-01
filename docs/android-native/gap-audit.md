# 验收矩阵与业务缺口核对（对应 acceptance.csv 114 项）

## 1. 当前统计

`docs/android-native/acceptance.csv` 共 114 项（原始交接 matrix/acceptance.csv）：

- `PASS`：3 项（MODE-M02/M03 向量、NATIVE-18 预览包检查）
- `部分通过`：13 项（R2-D01..D04、C03、U01、U05、U06、U07、I01、I07、I10、MODE-M05）
- `未执行`：98 项

未执行项并不等同于未实现：其中大量条目需要真实服务端、实体设备、同签升级、跨端 iOS/Web 联动或 GitHub Actions 远端矩阵。逐项核对代码后的结论如下。

## 2. 页面与业务实现核对

| 交接页面组 | 原生实现 | 结论 |
|---|---|---|
| A01–A03 首帧/应用锁/登录/实例管理 | `StartupBrandScreen`, `AppLockScreen`, `LoginScreen`, `SettingsHomeScreen` 实例 Sheet | 已实现；锁策略在迁移后读取并保持首帧品牌遮罩；离线缓存入口在锁开启时禁用 |
| S01–S03 列表/筛选/详情 | `SubscriptionsScreen`, `SubscriptionFilterSheet`, `SubscriptionDetailScreen` | 已实现；instrumentation 覆盖计数/筛选/搜索/行点击/删除取消确认；双栏选中高亮 |
| S04–S09 新建/编辑/计算器/日期/续订/付款 | `SubscriptionFormScreen`, `RenewSheet`, `PaymentEditorDialog`, `ReminderRulesEditorSheet` | 已实现；图标与续订弹层有 instrumentation；真实服务端付款/回读场景未执行 |
| H01–H02 归档/回收站/恢复 | `SubscriptionHistoryScreen` + `loadHistory/restoreFromHistory` | 已实现分页、搜索、恢复确认；仅合成 Mock 验证，未逐项覆盖全部恢复异常 |
| D01 仪表盘 | `DashboardScreen` | 已实现统计卡、环图/图例复位、类型条、临期/已付列表；宽度≥720dp 时临期/已付双列（列表区），统计卡仍 2×2；钻取全链路未端到端 |
| L01 日志 | `LogsScreen` + `LogRedactor` | 已实现通知/调度分段、筛选、游标加载、脱敏复制；平板当前为详情弹层而非双栏 |
| T01–T10 设置 | Account/Schedule/Channels(11渠道32字段)/Mcp/Backup/LocalNotify/Appearance/GlassLab/Update | 全部页面已实现；渠道试发、MCP 页面、备份 SAF 合并/非法/超限、外观实时预览已实测；更新下载安装仅模拟/构建验证 |
| R01–R02 提醒规则与排程 | `ReminderRulesEditorSheet`, `ReminderPlanner`, `AndroidSchedulerGateway`, `ReminderAlarmReceiver` | 已实现规则编辑/预设/确认/排程/账本去重；真机通知送达、精确闹钟、重启后触发未执行 |
| I01–I02 图标 | `IconCatalog/Resolver`, `IconPickerSheet`, `IconOutboxFlusher`, `IconConflictDialog` | 36 符号/10 色/24 向量单测；图标选择与离线队列/WorkManager/冲突处理已实现；三端并发冲突未端到端 |
| W01–W02 平板/Widget | `AdaptiveLayout`, `SideRail`, `MainShell` 双栏, `Widgets.kt` | 侧栏 720×600、196/80dp、可用宽≥880dp 双栏、订阅列表+详情/编辑双栏、2× 字号顶栏高度自适应已实现；折叠屏铰链避让与日志/设置全量主从仍待补 |
| N01–N02 主壳/深链 | `AppNavigator`, `SubsTrackerRoot` | 独立四栈、隐藏入口、深链解析/跨实例确认已实现；多窗口/重复深链未执行 |

## 3. 13 项部分通过的原因

- R2-D01..D04：领域日期/仪表盘/备份/版本测试已过；完整 UI 边界与真实服务端时区/DST 联动未全量执行。
- R2-C03：已有 11.1s 录屏与 31 张截图；完整 107 截图 × 3 轮与自动采集管线未执行。
- R2-U01/U05/U06/U07：核心表单/弹层、Telegram 试发、MCP 页面、备份复制/SAF、外观预览已实测；11 渠道逐项、三端并发、重启读回与敏感复制确认未全量执行。
- R2-I01/I07/I10：24 图标向量、图标选择、断网 outbox→WorkManager→revision 回读、合法/非法/超限备份已测；三端同步、替换/密钥/跨服恢复与冲突未执行。
- MODE-M05：未知模式/无效日期领域逻辑已测，服务端缺失能力组合未实联。

## 4. 本轮补齐的业务/工程缺口

1. Android Native CI 初始化：`android-actions/setup-android@v4` 避开已移除的 `tools` 包；根 `lintDebug` 所需的库模块 core library desugaring 全部补齐。
2. 启动顺序：旧版迁移先于主题/锁偏好读取；品牌层覆盖整个迁移窗口；迁移锁开启后同一状态更新设置 `isLocked=true`，不闪现正文；无凭据时禁用离线缓存。
3. 旧版迁移补齐：`icon_sync.v1` confirmed/local/pending、bootstrap/dashboard 缓存与时间戳、提醒账本与旧通知 ID、本地通知开关、更新忽略/检查时间、提醒同步摘要、Widget 快照、HomeWidget 偏好；迁移版本标签 `migration_v2` 允许已 ACTIVE 的旧迁移重跑新字段。
4. 提醒账本接通：`AndroidSchedulerGateway` 读取 consumed/interval 账本参与规划并写入新排程；`ReminderAlarmReceiver` 按 ledgerKey 去重并记录 firedAt；本地通知开关可停止排程。
5. Widget 隐私与升级：私有快照保存时清空实例/名称/金额/条目；2×2 与 4×2 渲染对 isPrivate 全脱敏；`MY_PACKAGE_REPLACED` 先清旧快照并刷新组件。
6. 玻璃专项测试：新增 `GlassRenderingTest`（4 条），校验 BASIC/BLUR_ONLY/FULL 能力矩阵、模拟器降级路径、AGSL RuntimeShader 探针与 GlassLab 当前路径/原因；CI glass 任务改用该类并强制校验实际执行通过。
7. 平板与大字：`AdaptiveLayout` + `SideRail`，720×600 启用侧栏、1080 展开 196dp、双栏可用宽≥880dp；订阅列表+详情/编辑双栏与同 ID 高亮；顶栏高度随 fontScale 调整，2× 字号实测无标题/副标题重叠（`screenshots/TAB03–TAB05`）。

## 4.1 CI 远端验证

GitHub Actions run 53130174254（commit 8994a67）全部 7 个 job 通过：build（JVM 37 tests、根 lint、QA APK）、smoke API24/35、glass API31/33/36、tablet API35。

## 5. 仍待验收/后续缺口

- 实体机（玻璃 FULL AGSL/RenderEffect、应用锁外部观察、真实通知/Widget、同签升级）。
- 真实 HTTPS 服务端与生产签名。
- 平板日志/设置主从双栏、折叠屏铰链安全区、旋转/多窗口；TalkBack 全量。
- 107 截图×3 轮自动化采集与 `check_frames.py` 管线。
