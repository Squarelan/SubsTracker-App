# iOS 原生端覆盖清单（Parity Matrix）

> 基线提交：`2bf45903dea9079f26da4a9072c0ce46b7979684`（`main`）
> 独立分支：`feat/ios-native`（代码 HEAD **`fd7f392`**）
> 第二轮复审整改单：`SubsTracker-iOS-P7-Recheck-2.md`（统一单调票据分配器 + R4 守护加固 + 单 SHA `suite=all` **11/11 全绿**）

| 阶段 | 范围 | 状态 | 备注 |
| --- | --- | --- | --- |
| P0 | 工程隔离、确定性工程生成、Widget 骨架、合成契约 Fixture、macOS CI | DONE（无签名静态） | CI `52600949590`（`fd7f392`）：`verify-scope.sh` `SCOPE_OK`、`ProjectSmokeTests` 5/5、`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`）；签名 entitlements 待真机 |
| P1 | 启动/锁屏、登录、实例管理、会话隔离、统一单调票据与离线串行落盘（A01–A03） | DONE_WITH_NOTES（模拟器/单测） | CI `52600949590`（`fd7f392`）：`SessionIsolationTests` 13/13、`BootstrapPersistenceTests` 4/4、第二轮单调票据回归 3/3、`Auth` UI SUCCESS（A2，12m01s）、`DeepLink` UI SUCCESS（A1，24m06s，iter2）；真机 Face ID/iOS 15 BLOCKED |
| P2 | 订阅首页、筛选排序、详情、跨服深链、iPhone/iPad 竖切片基线（S01–S03） | DONE_WITH_NOTES（模拟器） | CI `52600949590`（`fd7f392`）：`SubscriptionBrowseTests` 6/6、`Browse` UI SUCCESS（A2，15m26s）、`iPad` SplitView SUCCESS（A1，15m14s）；**注：此处仅含基线 SplitView/旋转/窄栏筛选，不等同 P8 iPadOS 全页面专项优化** |
| P3 | 订阅新建/克隆/编辑/金额/双历/续订/支付 + R4 第二轮加固（S04–S09） | DONE_WITH_NOTES（模拟器/单测） | CI `52600949590`（`fd7f392`）：`SubscriptionWriteTests` 4/4 + R4 加固单测（续订意图/16 字段归一化回读/延迟写入禁自动解锁/新建克隆关重开阻断）全绿；`P3a` SUCCESS（A1，459.113s 0 fail）、`P3b` SUCCESS（A2，278.178s 0 fail）；真实弱网断连待真机 |
| P4 | 提醒规则/模板/确认/排程/本地通知/Widget + R2 后台/R3 台账（R01–R02, T08） | DONE_WITH_NOTES（模拟器/单测） | CI `52600949590`（`fd7f392`）：`P4` UI SUCCESS（A1，256.757s 0 fail）、`ReminderSchedulerTests` 7/7 + R2/R3 + 慢后台不覆盖前台 Widget/提醒回归单测全绿；真机 App Group/BGAppRefresh/送达 BLOCKED |
| P5 | 仪表盘与日志中心 + I10 连续链路（D01, L01） | DONE_WITH_NOTES（模拟器/单测） | CI `52600949590`（`fd7f392`）：`DashboardLogsTests` 5/5；`P5a` SUCCESS（A3，165.294s 0 fail）、`P5b` I10 连续链路 SUCCESS（A1，304.615s 0 fail）；iOS 15 无 Charts 运行时 BLOCKED |
| P6 | 设置与所有工具 + I17 成败反馈（T01–T07, T09–T10） | DONE（模拟器/单测） | CI `52600949590`（`fd7f392`）：`SettingsToolsTests` 7/7、`P6` UI SUCCESS（A2，198.501s 0 fail；`p6-01..06.png` + `p6-04b-channel-test-failure.png` + 录屏） |
| P7 | 全量迁移、R1–R4 与第二轮整改终验（I01–I27） | DONE_WITH_NOTES（11/11 同 SHA CI / 真机 BLOCKED） | CI `52600949590`（`fd7f392`）：**70/70** 单测、`BUNDLE_VERIFY=OK`、**11/11 Job SUCCESS**（58 PNG + 10 MP4 实核）；详情见 [acceptance.md](acceptance.md) 与 [final-report.md](final-report.md) |
| P8 | iPadOS 全页面专项优化（独立后续阶段） | NOT_STARTED | 待独立规划与实施（涵盖多栏密度、侧边栏/工具栏、弹窗/表单、键盘快捷键、多窗口及大屏横竖屏体验） |
