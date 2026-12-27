# 更新日志 · Changelog

[简体中文](README.md) · [English](README_EN.md)

发布日期按 UTC 记录。Dates are in UTC.

## [v1.1.0](https://github.com/Squarelan/SubsTracker-App/releases/tag/v1.1.0) · 2026-12-27

**Android 升级提醒**　此版本开始使用固定发布证书。从 v1.0.0 或预览版升级前，请先同步并备份数据。若遇签名冲突，卸载旧版后再安装。iOS 提供未签名 IPA。

- 重构订阅、仪表盘、日志和设置页面。宽屏可同时查看订阅列表和详情。
- 新增底栏预览、排序、改名和显隐设置，可切换液态玻璃和实色按钮。支持的 iOS 26 设备可使用原生玻璃控件。
- 减少滚动时重复计算，修复 iOS 实色模式仍显示原生玻璃的问题。
- 修复切换服务器或退出后旧请求覆盖当前状态的问题。提醒排程失败时可重试，无需重复保存规则。
- Android 更新包增加完整性、签名和版本检查。构建编号为 `2002`。

**Android upgrade**　This release introduces a stable signing certificate. Sync and back up before upgrading from v1.0.0 or a preview. If signatures conflict, uninstall the old app before installing this release. The iOS IPA is unsigned.

- Redesigned subscriptions, dashboard, logs and settings. Wide screens can display the subscription list and details together.
- Preview, reorder, rename and hide optional navigation items. Choose glass or solid buttons, with native glass controls on supported iOS 26 devices.
- Reduced repeated calculations while scrolling and fixed native glass appearing in solid mode on iOS.
- Prevented stale requests from overwriting state after switching servers or signing out. Retry reminder scheduling without saving rules again.
- Added integrity, signature and version checks for Android updates. Build number is `2002`.

[完整变更 · Full comparison](https://github.com/Squarelan/SubsTracker-App/compare/v1.0.0...v1.1.0)

## [v1.0.0](https://github.com/Squarelan/SubsTracker-App/releases/tag/v1.0.0) · 2026-12-26

首个 Android 和 iOS 正式版。支持连接自托管 SubsTracker 服务端，管理订阅和扣费记录，查看支出仪表盘和通知日志，并使用本机提醒、小组件、生物识别锁和深链。

The first Android and iOS release connects to a self-hosted SubsTracker server. Manage subscriptions and payments, review spending and notification logs, and use local reminders, widgets, biometric locking and deep links.
