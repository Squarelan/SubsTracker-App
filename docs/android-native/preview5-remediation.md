# Preview 5 整改说明（A01–A25 / I01–I30）

基线：Android Preview 4 代码 `287560e` + 文档 `dbed512`；iOS 参照 `fix/ios-r2-parity` `8642240`。
本轮代码提交：`3d2bc6e471107372e4f7f6b74c6d516f2f57b1e2`（分支 `feat/android-native-compose`）。
范围仅 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml`；iOS/Web/旧 Flutter 未修改；不合并、不发布、不打 tag。

## 1. P0：会话、隔离与清理（A01–A04）

- **A01 登录意图**：`LoginScreen.submit()` 对已有实例区分：地址与用户名未变且密码为空 → `onRenameProfile`（零网络）；填写密码或修改地址/用户名 → 必须输入新密码后 `onLogin(..., editingProfileId)`。按钮文案同步为“保存名称/登录”。证据：`Preview5BehaviorTest.loginEditSplitsRenameFromRelogin`。
- **A02 会话持久化**：`SessionStore.saveSession` 改为 `suspend fun ...: Boolean`；`KeystoreSessionStore` 加密后 `commit()` 并读回校验 token，失败清理并返回 false；`AppViewModel.login` 保存失败报“会话安全保存失败，请重新认证”且不切换 profile/session；`HttpApi.refreshLocked` 与令牌轮换保存失败视为失败，不允许明文降级。证据：`Stores.kt`、`HttpApi.kt`、`HttpApiTest`/`LoginRefreshContractTest`。
- **A03 跨实例隔离**：`AppViewModel` 引入 `instanceEpoch` 与 `isCurrent(serverId, epoch)`；登录成功、切服、移除当前实例、登出递增代次。刷新、仪表盘、列表/详情读取、全部写操作（创建/更新/图标/删除/启停/续订/付款/提醒/分类/配置/凭据/备份/恢复）、401 处理、缓存/Widget/调度副作用全部校验当前实例与代次；旧回调返回“实例已切换，结果已忽略”，不写缓存、不弹新会话 401。切服清空 dashboard/pendingIcons/conflicts/serverVersion/loginError 并载入新实例 outbox。
- **A04 退出/提醒/Widget**：`SchedulerGateway.clearPlan()` + `AndroidSchedulerGateway.cancelPreviousAlarms()`，`reconcile()` 在缺失 active/cache/bootstrap 时也取消计划；`logoutCurrent/logoutAll/removeProfile(active)` 先清调度计划与脱敏 Widget 再清会话；`ReminderAlarmReceiver` 发送前校验 `activeServerId == serverId` 且缓存中订阅仍存在，且仅在系统接受通知后才写 `reminderLedger`（失败可重试）。证据：`SystemIntegrationTest` 4 条（包含切服/旧实例丢弃与通知成功写 ledger）。

## 2. 主导航与动能（A05–A13、A23、A24）

- **A05 持久导航宿主**：`MainShell` 建立持久 chrome 宿主（`LocalAppChromeHost`），单一 `LiquidDock` 常驻组合跨路由切换，不再随页面 key 重建；`ScreenScaffold` 在外部宿主下复用共享 `LocalChromeBackdropSource` 并抑制内部 dock，侧栏/平板路径保持。
- **A06 连续拖动**：`DockDragMath` 实现分数槽位、越界阻尼、最近整数预览与一次提交；手势持续 1:1 跟手，跨槽触觉一次，松手一次 `onSelect`，取消回原位；反向打断按当前位置继续。`DockDragMathTest` 3 条 + `DockInteractionTest` 3 条（真实触摸 0.25 槽不提交、1.5 槽只提交一次、反向/取消/点击/semantics）。
- **A07 按压与液滴**：按下立即缩放 0.94/指示器 pressProgress；拖动期间指示器 X 拉伸 ≤12%、Y 收缩，松手按 BOUNCY/STANDARD/STATIC/减少动态 spring/tween 回落；按压高光通过 `GlassSpecResolver(isPressed)` 共用。**剩余**：松手等待进度归零的独立液滴融合阶段只实现了 spring 回落，未做显式双阶段动画。
- **A08 几何统一**：绘制/触摸/预览共用 `slotWidth=(widthDp-16dp)/count`；`DockInteractionTest` 在 411dp、360dp、600dp 断言选中项与指示器中心误差 ≤1dp；RTL 镜像。
- **A09 深色/降级可读性**：选中前景使用强调色，未选中按采样/主题；BASIC/降级回退改为完全不透明表面+rim 高光，避免列表词透出；FULL/BLUR_ONLY 继续低频模糊与独立染色。**真机深色透字待复验**。
- **A10 自适应可读性**：`ReadabilityMath` 从未污染的内容层取 5×5 低频网格（去除外 4% 边缘、截尾 20% 均值），`GlassReadabilityController` 350ms 首次稳定窗口 + 1.5s 切换滞回；仅当 backdrop 控制器 active 时每 ≥1.5s 采样，失效/生命周期/预设变化 `clear()`；弱档位回退主题；`ReadabilityTest` 3 条覆盖网格/截尾均值/稳定与滞回。**FULL 真机采样频率与对比度待复验**。
- **A11 参数落地**：`readabilityScrimAlpha` 与 `innerShadowAlpha` 实际渲染；`GlassAction` 传入 pressed 状态驱动高光/内阴影；**剩余**：滑块单变量像素回归未单独添加。
- **A12 操作键玻璃**：`GlassAction` 读取 `LocalNavigationPreferences` 与 `glassButtons`，经当前布局/预览传入真实偏好；保存角色走 `SAVE_BUTTON`；关闭按钮玻璃时底栏保持玻璃、按钮变实色。
- **A13 滚动模式**：持久 dock 将 `effectiveScroll` 与 `LocalDockCollapse` 联动：COMPACT 高度 72%，HIDE 超阈值隐藏（移除 pointer/semantics 但保留状态），FIXED 常驻；floating=false 时 sideMargin/bottomGap 归零全宽贴底。
- **A23 减少动态**：启动读取 `subs_reduce_motion`；dock 弹簧/缩放、指示器动画在 reduceMotion 或 STATIC 下退化；`useBackdrop` 在 reduceMotion 关闭。
- **A24 列表预计算**：`SubscriptionsScreen` 按 `subscriptions/timezone/分钟桶` 预计算 `SubscriptionRowModel`（days、临期/逾期、搜索文本），排序/筛选只读模型；`collapse` 用 `derivedStateOf`；滚动不重算日期或币种。

## 3. 业务页对齐（A14–A22、I04–I30）

- **A14 三搜索路径**：TOP 顶部字段 / INLINE 快捷栏后字段 / DETACHED 头部“搜索”动作打开独立玻璃 sheet 并显示摘要；`Preview5BehaviorTest` 3 条覆盖。
- **A15 唯一更多**：`FrostedHeader` 紧凑模式若已有“更多/MoreVert”不再追加溢出三点；`TopBarLayoutTest` 覆盖 17 页位置/触摸区/折叠稳定/窄屏收纳。
- **A16 启动**：沿用 Preview4 首帧门控与启动资源；本轮以 `preview5-launch-login.mp4`、`splash-launch-frame.png` 复核；真机 ROM 裁切仍待复验。
- **A17 外观**：预览使用与主壳一致的真实四图标；新增长按 `DragHandle` 拖动排序（44dp 阈值）并保留上下箭头无障碍操作；重置 `RestartAlt`。
- **A18 列表手势与检索**：`SwipeableSubscriptionRow` 左→右仅可续订项露续订，右→左露编辑/启停/删除，整滑不执行；长按与行更多同源；`PullToRefreshBox` 下拉刷新；搜索加入 `customType`；行滑动动作仅在位移时组合，避免圆角漏底。默认活跃（I05），快捷栏 ACTIVE/SOON/OVERDUE/INACTIVE，`includeAll` 在筛选内“全部（含已停用）”可达；清空/重置回活跃。
- **A19 金额/日历**：金额计算器改为真实按键层（0-9、.、+ − × ÷、( )、⌫、C，精确十进制实时结果）；取消保留父表单，只有“使用结果”写回；除零/无效表达式不可提交；`Preview5BehaviorTest` 覆盖 `(12+8)÷2=10.00`、取消保留、除零不关闭。日期/付款/开始日期统一 `resolveCalendarDay` 实例时区。
- **A20 日期时区**：同上；跨午夜前台恢复刷新依赖现有 tick（真机待复验）。
- **A21 草稿隔离**：表单 `remember(serverId, initial?.id)`；`SaveableStateProvider` key 纳入 `activeServerId`，路由栈切换实例不串草稿。
- **A22 恢复与历史**：`SubscriptionHistoryScreen` 同页“已归档/回收站”分段、250ms 防抖+立即搜索、`requestSeq` 取消旧回调、重复 cursor 停止、恢复对话框显示剩余清理时间、恢复失败刷新；`restoreMutations` 按 `active|id|revision` 复用 mutationId（UnknownWrite/Offline 保留，成功/409/410 删除）。
- **I01–I30**：逐项状态与证据见 `preview5-parity.csv`；已由 Preview4 实现并有自动化跳过的条目（删除/四模式/续订锁/图标 outbox/冲突/仪表盘/日志/渠道/备份/更新等）标注“部分验收（真机待复验）”，未把模拟器/桩测试冒充生产联调。

## 4. 验证结果

- JVM：95 tests（domain 39、data 34、logs 2、app 20；新增 DockDragMathTest 3、ReadabilityTest 3）全部 PASS。
- Lint：`:app:lintDebug` PASS；`assembleQa/QaAndroidTest/Release` PASS。
- 本地 API35 模拟器：主套件 46 tests PASS（新增 DockInteractionTest 3、Preview5BehaviorTest 5、MainActivityInteractionTest 1，SubscriptionListTest +1、SystemIntegrationTest +1）；另 2× 字号紧凑/常规 `SubscriptionSheetsTest` 3/3 见 CI。
- AutoCapture：30 检查点 × light/dark × 3 轮，blocked=0，`check_frames.py --require-round-set` 通过；映射 34/107（auto 34/96，real 0/11）。
- 真实操作录屏：`evidence/preview5/recording/preview5-main-interaction-tour.mp4`（真实 MainActivity：列表滚动/底栏连续拖动切页/设置滚动/外观/筛选/新建/计算器/脏退确认/回到列表）、`preview5-launch-login.mp4`（冷启→登录输入→键盘）。
- 覆盖安装：Preview4(3004)→Preview5(3005) 同签 `adb install -r` 成功；`firstInstallTime` 保持、DataStore SHA-256 不变、深色主题保留（`evidence/preview5/overlay-preview4-to-preview5.txt`）。
- GitHub Actions：run `53245933267`（`3d2bc6e`）见 `ci.md` 与 `evidence/logs/github-actions-run-53245933267.json`。

## 5. 仍需真机/后续处理

1. 真机 AGSL/RenderEffect 折射与深色可读性、A10 FULL 采样帧率与滞回、A07 合时钟液滴融合、A11 滑块单变量像素回归。
2. 真机 17 项体感测试（A25）、生物识别/最近任务/系统栏/真实通知与 Widget。
3. 真实 HTTPS 服务端 `deleteConfirmed`/422/恢复/图标冲突联调；旧正式签名升级；剩余 62 自动 + 11 真机检查点与 107×3 全量。
