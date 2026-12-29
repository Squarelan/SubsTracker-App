# iOS 原生端覆盖清单（Parity Matrix）

> 基线提交：`2bf45903dea9079f26da4a9072c0ce46b7979684`（`main`）
> 独立分支：`feat/ios-native`（代码 HEAD `0da86b9`，Swift 源码自 `df0c0a1` 起未再改动）
> 复审整改单：`SubsTracker-iOS-P7-Review.md`（R1–R4 全部落地，单测 64/64 全绿）

| 阶段 | 范围 | 状态 | 备注 |
| --- | --- | --- | --- |
| P0 | 工程隔离、确定性工程生成、Widget 骨架、合成契约 Fixture、macOS CI | DONE（无签名静态） | CI `52532422621`（`0da86b9`）：`verify-scope.sh` `SCOPE_OK`、`ProjectSmokeTests` 5/5、`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`）；签名 entitlements 待真机 |
| P1 | 启动/锁屏、登录、实例管理、会话隔离、离线串行落盘（A01–A03） | DONE_WITH_NOTES（模拟器/单测） | CI `52532422621`（`0da86b9`）：`SessionIsolationTests` 13/13、`BootstrapPersistenceTests` 4/4、`Auth` UI SUCCESS（26m17s）、`DeepLink` UI SUCCESS（Attempt 2，21m44s）；真机 Face ID/iOS 15 BLOCKED |
| P2 | 订阅首页、筛选排序、详情、跨服深链、iPhone/iPad 竖切片（S01–S03） | DONE_WITH_NOTES（模拟器） | CI `52532422621`（`0da86b9`）：`SubscriptionBrowseTests` 6/6、`Browse` UI SUCCESS（22m52s）、`iPad` SplitView SUCCESS（26m54s）；iOS 15 与真机 BLOCKED |
| P3 | 订阅新建/克隆/编辑/金额/双历/续订/支付 + R4 未知写入阻断（S04–S09） | PARTIAL（单测全绿/R4 后独立 UI 待补） | 单测全绿（`SubscriptionWriteTests` 4/4 + R4 守护 2/2）；同源码 `df0c0a1`（`52517810549`）I10 续订/改付/删付 UI 通过；`0da86b9` P3 UI 遇 Intel AX/动画卡死取消（零断言失败），前序 `52398573257` 2/2 全绿 |
| P4 | 提醒规则/模板/确认/排程/本地通知/Widget + R2 后台/R3 台账（R01–R02, T08） | DONE_WITH_NOTES（模拟器/单测） | CI `52532422621`（`0da86b9`）：`P4` UI SUCCESS（11m53s）、`ReminderSchedulerTests` 7/7 + R2/R3 回归单测 3/3；真机 App Group/BGAppRefresh/送达 BLOCKED |
| P5 | 仪表盘与日志中心 + I10 连续链路（D01, L01） | PARTIAL（I10 实测通过/`0da86b9` P5 UI 卡死待补） | 同源码 `df0c0a1`（`52517810549`）I10 连续链路 274.85s 0 失败通过（`p5-07..09.png` + `p5-i10-chained-journey.mp4`）；`0da86b9` P5 UI 遇 Intel 模拟器丢失/AX 超时未完成，前序 `52411799688` 全绿 |
| P6 | 设置与所有工具 + I17 成败反馈（T01–T07, T09–T10） | DONE（模拟器/单测） | CI `52532422621`（`0da86b9`）：`SettingsToolsTests` 7/7、`P6` UI SUCCESS（505.26s，0 失败；`p6-01..06.png` + `p6-04b-channel-test-failure.png` + 录屏） |
| P7 | 全量迁移、R1–R4 闭环整改与五层验收（I23 等） | PARTIAL（单测全绿/7-9 同 SHA CI/真机 BLOCKED） | CI `52532422621`（`0da86b9`）：**64/64** 单测、`BUNDLE_VERIFY=OK`、**7/9 Job SUCCESS**、2/9（`P3`/`P5`）Intel AX 卡死取消；详情见 [acceptance.md](acceptance.md) 与 [final-report.md](final-report.md) |
