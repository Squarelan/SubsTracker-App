# iOS 原生端覆盖清单（Parity Matrix）

> 基线提交：`2bf45903dea9079f26da4a9072c0ce46b7979684`（`v1.1.0` 文档基线）
> 独立分支：`feat/ios-native`（P2 复审整改代码 `cec40c2`–`7e32809`，详表见 `docs/ios-native/p2-review-response.md`）

| 阶段 | 范围 | 状态 | 备注 |
| --- | --- | --- | --- |
| P0 | 工程隔离、确定性工程生成、Widget 骨架、合成契约 Fixture、macOS CI | DONE（无签名静态） | `verify-scope.sh` `SCOPE_OK`；`ProjectSmokeTests` 5/5；`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`）；签名 entitlements 待真机验 |
| P1 | 启动/锁屏、登录、实例管理、会话隔离、离线串行落盘（A01–A03） | DONE（模拟器/单测） | `SessionIsolationTests` 13/13、`BootstrapPersistenceTests` 4/4、`LaunchHarness` 5/5；UIWindow 锁屏覆盖弹层与登录错误/超时/恢复页全部通过；真机 Face ID/iOS 15 BLOCKED |
| P2 | 订阅首页、筛选排序、详情、跨服深链、iPhone/iPad 竖切片（S01–S03） | DONE_WITH_NOTES（模拟器） | `SubscriptionBrowseTests` 6/6、`AdaptiveJourney` 1/1、`DeepLink` 2/2、10fps 切服审计零 A 闪现、折叠标题/底行/FilterSheet 四段截图已核验；iOS 15 与真机 BLOCKED |
| P3 | 订阅新建/克隆/编辑/金额/双历/续订/支付（S04–S09） | DONE（模拟器/单测） | CI `52398573257`（`7b5c154`）：44/44 单测（`SubscriptionWriteTests` 4/4）、`BUNDLE_VERIFY=OK`、`ui-iphone-p3-write` 2/2 全绿（20m22s）；`p3-01..10.png` 与 `p3-write-journey.mp4` 实拍核验 |
| P4 | 提醒规则/模板/确认/排程/本地通知/Widget（R01–R02, T08） | DONE（模拟器/单测） | CI `52398573257`（`7b5c154`）：44/44 单测（`ReminderSchedulerTests` 7/7）、`BUNDLE_VERIFY=OK`、`ui-iphone-p4-reminders` 1/1 全绿；`p4-01..06.png`（含 `✓ 已排程 16 条本地提醒`）与 `p4-reminders-journey.mp4` 核验；真机 App Group/BGTask BLOCKED |
| P5 | 仪表盘与日志中心（D01, L01） | DONE（模拟器/单测） | CI `52411799688`（`badc48f`）：44/44 单测（`DashboardLogsTests` 5/5）、`BUNDLE_VERIFY=OK`、`ui-iphone-p5-dashboard-logs` 1/1 全绿；`p5-01..06.png`（Swift Charts、7 天到期下钻、脱敏与调度日志）与 `p5-dashboard-logs-journey.mp4` 核验 |
| P6 | 设置与所有工具（T01–T07, T09–T10） | DONE（模拟器/单测） | CI `52505024967`（`38a7cb6`）+ `52509577814`（`4fd8df6`）：`SettingsToolsTests` 7/7、`SettingsJourney` 通过（iter2 357.6s；`p6-01..06.png`、`p6-settings-journey.mp4`），`MCP_API_TOKEN` 与 `streamable-http` 已对齐 |
| P7 | 全量迁移、回退与候选验收 | DONE_WITH_NOTES（单测/无签名静态） | CI `52509577814`（`4fd8df6`）：**57/57** 单测（`LegacyMigrationTests` 6/6）、`BUNDLE_VERIFY=OK`、`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`、`OUTSIDE_WHITELIST=0`；27 项验收矩阵与 GO/NO-GO 报告见 [acceptance.md](acceptance.md) 与 [final-report.md](final-report.md)（iOS 15 运行时与签名真机 BLOCKED） |
