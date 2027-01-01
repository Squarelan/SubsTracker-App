# 旧 Flutter R2 → Android 原生映射

> 路径均相对 `android-native/`；标记说明：**已实现**（代码 + 单测/模拟验证）、**部分**（核心完成，边缘待真机/服务端）、**保留/未迁移**（Flutter 专用或不由 Android 承担）。

## 模块与责任

| 旧 R2 路径 | 原生模块 | 说明 |
|---|---|---|
| `lib/core/domain/*`（date/currency/expr/lunar/modes/icon/dashboard/schedule/widget/update） | `:domain` | Kotlin/JVM 纯逻辑；`ExprParser`、`CalendarDays`、`LunarCalendar`、`SubscriptionModes`、`IconCatalog/Resolver`、`ReminderPlanner`、`DashboardDates`、`WidgetSnapshot`、`UpdateParsing/AppVersion`、`BackupValidation`、`ChannelCatalog`、`GlassSpec`、`NavigationPreferences`。 |
| `lib/data/models/*` + `lib/data/repositories/*` | `:domain/model` + `:domain/port` | 数据模型（Subscription/Payment/Reminder/Icon/Bootstrap/Dashboard/Logs/Restore/Update/SafeConfig）与 Repository 端口；HTTP 实现于 `:data/network/HttpApi.kt`。 |
| `lib/core/network/api_client.dart` | `:data/network/HttpApi.kt` | 34 个端点、Bearer/Modes 头、单飞刷新、代次校验、错误映射、跨源跳转拒绝。 |
| `lib/core/storage/server_storage.dart` + snapshots | `:data/store`, `:data/db`, `:data/repository/IconOutboxFlusher.kt` | Room（profile/cache/iconOutbox/reminderLedger/writeJournal/migrationRun/historyCache）+ DataStore + Android Keystore AES-GCM 会话存储；图标 outbox 共享单飞 flush + CONNECTED 约束 WorkManager Worker + ConnectivityManager 回网触发。 |
| `lib/core/theme/theme_controller.dart` / `app_theme.dart` | `:design/theme/Theme.kt` | 5 套主题、浅/深/系统、语义色、Miuix `Colors` 映射。 |
| `lib/core/theme/navigation_preferences.dart` + `glass_spec.dart` | `:domain/model/NavigationPreferences.kt`, `:domain/logic/GlassSpec.kt` | 稳定 DockId、显示/搜索/滚动/动效/八参数材质、4 字素标签、未知 schema 保留、三锚点曲线。 |
| `lib/core/domain/subscription_icon.dart` | `:domain/logic/IconCatalog.kt`, `:design/theme/IconMapping.kt` | 36 图标、10 色、规则、字符/Emoji 字节与标量边界、Miuix/Compose 图标映射。 |
| `lib/core/domain/local_reminder_scheduler.dart` + schedule preview | `:domain/logic/ReminderPlanner.kt`, `app/platform/AndroidGateways.kt` | 60 天窗口/120 槽、日级/小时级/区间/逾期/once、DST 时区、AlarmManager + BootReceiver、账本式去重。 |
| `lib/features/auth/*` | `:feature:auth`, `app/AppViewModel.kt`, `app/ui/SubsTrackerRoot.kt` | 品牌启动、登录/新增实例、实例列表/改名/切换/移除、应用锁（BiometricPrompt + 设备凭据）、5000ms 边界与隐私遮罩。 |
| `lib/features/subscriptions/*` | `:feature:subscriptions` | 列表/搜索/筛选/排序/四模式、详情、新增/编辑/克隆、计算器、日历/农历、图标选择与冲突、提醒规则、续订、付款编辑/删除、归档/回收站恢复。 |
| `lib/features/dashboard/*` | `:feature:dashboard` | 统计卡、分类环图（图例选择/复位）、类型分布条、7 天到期与已付列表、汇率口径。 |
| `lib/features/logs/*` | `:feature:logs` | 通知/调度双分页、筛选、游标翻页、重复游标停止、详情脱敏与复制。 |
| `lib/features/settings/*` | `:feature:settings` | 设置首页、账号/应用锁、时区/时段、11 渠道/32 字段、MCP/第三方 API、备份恢复（SAF 文件选择/导出、5MiB+1 拒绝、预检与合并恢复）、本地通知/Widget、外观导航（实时预览+八参数）、更新校验。 |
| `lib/features/shell/*` + `core/widgets/liquid_glass.dart` + collapsing header | `:design/glass/*` | 单源纯内容录制、`LiquidDock`（拖动/预览/触感/选中指示/读屏单节点）、`FrostedHeader`（0→14dp 渐进模糊 + DST 式羽化）、`GlassAction`、`GlassSurface`、AGSL SDF 折射与降级路径。 |
| `lib/features/widgets/*` + `android/.../*WidgetProvider.kt` | `app/Widgets.kt`, `domain/logic/WidgetSnapshot.kt` | 2×2 / 4×2 RemoteViews、锁定时脱敏、深链 `substracker://sub/{id}?serverId=`、旧 provider 类名保留。 |
| `lib/features/update/*` + `UpdatePackageVerifier.kt` | `app/.../UpdateApkVerifier.kt`, `:feature:settings/UpdateScreen.kt` | GitHub latest/忽略/ABI 选择、SHA256SUMS、下载 .part 校验、包名/版本单调/签名校验、安装权限回跳。 |
| `android/app/src/main/res/*`（brand/widget） | `app/src/main/res/*`, `design/src/main/res/drawable-nodpi/brand_mark.png` | 仅复制 R2 品牌/启动/Widget 资源；Compose 不从旧 Flutter 运行时取资源。 |
| `lib/features/settings/widgets/server_picker.dart` 等旧弹层 | `:feature:auth/AuthScreens.kt`, `:feature:subscriptions/SubscriptionModals.kt` 等 | 统一 Miuix `OverlayDialog`/`OverlayBottomSheet` + root Miuix Scaffold host；危险确认默认取消/显式确认。 |
| 旧 iOS 独有图标偏好迁移/Flutter AppGroup | 不迁移 | 不属于 Android 范围。 |

## 路由映射（19 条）

`A01 /splash` → `StartupBrandScreen/AppLockScreen`；`A02 /login` → `LoginScreen`；`S01 /subscriptions` → `SubscriptionsScreen`；`S04 /subscriptions/new` → `SubscriptionFormScreen(new)`；`S03 /subscriptions/{id}` → `SubscriptionDetailScreen`；`S05 /subscriptions/{id}/edit` → `SubscriptionFormScreen(edit)`；`H01/H02 history` → `SubscriptionHistoryScreen`；`D01 /dashboard` → `DashboardScreen`；`L01 /logs` → `LogsScreen`；`T01 /settings` → `SettingsHomeScreen`；`T02 account`、`T03 schedule`、`T04 channels`、`T05 channels/{id}`、`T06 mcp`、`T07 backup`、`T08 local-notify`、`T09 appearance` → 对应设置屏；`T10 update` → `UpdateScreen`。额外本机诊断 `GlassLab` 不占业务路由。

## 明确不迁移（Flutter/iOS 专用）

- `lib/main.dart`、Riverpod/Material 主题、GoRouter 依赖、Dart FFI/Impeller shader。
- `ios/`、`ios-native/`、Web `src/`、根 Flutter Android 构建插件与 `flutter_embedding`。
- 旧 Flutter local notifications 插件 receiver 类；新原生 AlarmManager receiver 并迁移账本（旧任务身份核验见 06，真机跨版本升级测试 BLOCKED）。
