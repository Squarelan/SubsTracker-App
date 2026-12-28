# iOS 原生端覆盖清单（Parity Matrix）

> 基线提交：`2bf45903dea9079f26da4a9072c0ce46b7979684`（`v1.1.0` 文档基线）
> 独立分支：`feat/ios-native`（最新代码提交 `2683e6a`，CI 运行 `52261394896` 全绿）

| 阶段 | 范围 | 状态 | 备注 |
| --- | --- | --- | --- |
| P0 | 工程隔离、确定性工程生成、Widget 骨架、合成契约 Fixture、macOS CI | DONE（模拟器/无签名） | `verify-scope.sh` `SCOPE_OK`；`ProjectSmokeTests` 5/5；`BUNDLE_VERIFY=OK`（`FLUTTER_CHECK=CLEAN`、`EXTENSION_COUNT=1`）；签名 entitlements 待真机验 |
| P1 | 启动/锁屏、登录、实例管理、会话隔离（A01–A03） | DONE（模拟器/无签名） | `SessionIsolationTests` 6/6；`LaunchHarness` 1/1；切换 A→B 零闪现通过 1fps 帧审计；真机 Face ID/Keychain 与登录表单截图待补 |
| P2 | 订阅首页、筛选排序、详情、iPhone/iPad 竖切片（S01–S03） | DONE（待用户评审） | `SubscriptionBrowseTests` 6/6；iPhone UI 3/3；iPad SplitView UI 1/1；已产出浅/深色、搜索、筛选、详情、切服、iPad 横竖屏截图与裁切录屏；暂停等待用户确认原生交互质量 |
| P3 | 订阅新建/克隆/编辑/金额/双历/续订/支付（S04–S09） | TODO | 待 P2 评审确认后启动 |
| P4 | 提醒规则/模板/确认/排程/本地通知/Widget（R01–R02, T08） | TODO | - |
| P5 | 仪表盘与日志中心（D01, L01） | TODO | - |
| P6 | 设置与所有工具（T01–T07, T09–T10） | TODO | - |
| P7 | 全量迁移、回退与候选验收 | TODO | - |
