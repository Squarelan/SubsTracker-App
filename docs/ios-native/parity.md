# iOS 原生端覆盖清单（Parity Matrix）

> 基线提交：`2bf45903dea9079f26da4a9072c0ce46b7979684`（`v1.1.0` 文档基线）
> 独立分支：`feat/ios-native`（P2 复审整改代码 `cec40c2`–`7e32809`，详表见 `docs/ios-native/p2-review-response.md`）

| 阶段 | 范围 | 状态 | 备注 |
| --- | --- | --- | --- |
| P0 | 工程隔离、确定性工程生成、Widget 骨架、合成契约 Fixture、macOS CI | DONE（无签名静态） | `verify-scope.sh` `SCOPE_OK`；`ProjectSmokeTests` 5/5；`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`）；签名 entitlements 待真机验 |
| P1 | 启动/锁屏、登录、实例管理、会话隔离、离线串行落盘（A01–A03） | DONE（模拟器/单测） | `SessionIsolationTests` 13/13、`BootstrapPersistenceTests` 4/4、`LaunchHarness` 5/5；UIWindow 锁屏覆盖弹层与登录错误/超时/恢复页全部通过；真机 Face ID/iOS 15 BLOCKED |
| P2 | 订阅首页、筛选排序、详情、跨服深链、iPhone/iPad 竖切片（S01–S03） | DONE_WITH_NOTES（模拟器） | `SubscriptionBrowseTests` 6/6、`AdaptiveJourney` 1/1、`DeepLink` 2/2、10fps 切服审计零 A 闪现、折叠标题/底行/FilterSheet 四段截图已核验；iOS 15 与真机 BLOCKED |
| P3 | 订阅新建/克隆/编辑/金额/双历/续订/支付（S04–S09） | DONE_WITH_NOTES（模拟器/单测） | CI `52360228865`（`fc32f0d`）：32/32 单测（`SubscriptionWriteTests` 4/4）、`BUNDLE_VERIFY=OK`、`Auth` 5/5；`p3-01..10.png` 与 `p3-write-journey.mp4` 全部实拍核验（`testCloneRenewPaymentEditAndDelete` 因 Intel 耗时 406s 超过 360s 限时致 teardown exit 65，将于 P4 CI 放宽限时复跑） |
| P4 | 提醒规则/模板/确认/排程/本地通知/Widget（R01–R02, T08） | DONE_WITH_NOTES（模拟器/单测） | CI `52387978898`（`425aa2f`）：39/39 单测（`ReminderSchedulerTests` 7/7）、`BUNDLE_VERIFY=OK`、`Auth`/`Browse`/`DeepLink`/`iPad` 全绿；`p4-01..05.png` 全部实拍核验；已修复 `RemindersJourney` 开关坐标 `(0.90, 0.5)`，随 P5 CI 复验 `p4-06` |
| P5 | 仪表盘与日志中心（D01, L01） | TODO | - |
| P6 | 设置与所有工具（T01–T07, T09–T10） | TODO | - |
| P7 | 全量迁移、回退与候选验收 | TODO | - |
