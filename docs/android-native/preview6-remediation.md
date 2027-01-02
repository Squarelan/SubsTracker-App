# Preview 6 复审整改说明

基线：Preview 5 代码 `3d2bc6e` / 文档 `ee5076b`（CI `53245933267`）。复审输入：`Preview5-Review.zip`（Review.md + glass-lab-tier.patch）。
本轮代码提交：`6712ba246bb4c38ef6caffaecff1945fab36e599`；范围仅 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml`；未合并、未发布、未改 iOS/Web/旧 Flutter、未改签名。

## 1. A04 重复提醒与接收端复核（R01）

- **原因**：`after_expiry` 小时分支给多个 occurrence 相同 `intervalKey`，调度器把它当 ledgerKey，接收端 `firedAt != null` 即返回，首个成功投递吞掉后续 11:00/13:00。
- **修复**：
  - `ScheduledLocalReminder.occurrenceKey`：含实例、订阅、规则与字段版本（含 `sub.revision`）、到期日、计划时刻 epochSecond；调度器对非 once 计划使用 `occ:<occurrenceKey>` 作为每次 occurrence 去重键。
  - 间隔规则的“上次发送/排程”状态仍用 `interval:<intervalKey>` 行，只有成功投递后写成 occurrence 的 `scheduledAtMillis`（不是投递墙钟），与 occurrence 去重键完全分离。
  - DAO 原子状态机：`claimReminderLedger`（firedAt 置 -1 且要求 NULL 或陈旧 -1）、`completeReminderLedger`、`releaseReminderLedger`、`bumpReminderInterval`。并发/重复广播只有一个 claim 成功；通知失败释放 claim 可重试；完成后的行不能被再次 claim。
  - 接收端发送前复核：activeServerId 匹配、会话存在、缓存存在且订阅存在并启用、lifecycleState=normal、有效规则存在且启用且未确认（legacy/default 兼容）、`planGeneration` 与调度器当前代次一致。调度器每次重排/清空更新 `plan_generation`，旧任务/切服/退出/停用规则迟到即丢弃。
- **测试**：`ReminderPlannerTest.hourlyIntervalOccurrencesHaveDistinctDedupeKeysAndSharedIntervalStateKey`（09/11/13 三点、key 不同、intervalKey 相同）；`SystemIntegrationTest` 6 条（3 occurrence×2 广播只 3 条 ledger、interval 进度=13:00、旧代次/停用规则/停用订阅/旧实例丢弃、claim/重试/stale/complete；通知发送成功才写 ledger）。

## 2. A03 会话/刷新代次边界（R02）

- **修复**：`login()` 开始时绑定 `loginEpoch`；网络返回成功后、保存加密会话前、写入 profile 前、错误写状态前均校验；切服/登出/移除递增 epoch 并清理 `loginBusy`。`refreshAll()` 引入 `refreshSeq`，在 `saveCache` 后、profile upsert 后、写 bootstrap/version/401/离线/错误/dashboard 前、`flushIconOutbox` 前、Widget/调度副作用前逐一复核 `isRefreshCurrent(active, epoch, seq)`；`refreshDashboard` 加独立 seq；`updateWidgetAndSchedule` 读状态前与每个挂起点后校验实例代次。
- **测试**：`SessionIsolationTest` 3 条（隔离 MockWebServer）：① A 登录挂起时切 B → 迟到响应不切换、不存新凭据、profile 集合不变；② A 慢 bootstrap 挂起时切 B → 迟到响应不覆盖 B 的 bootstrap；③ 登录 → 新 ViewModel 冷开（登录请求数仍 1）→ 401 清会话 → 同身份重登（请求数 2、profile id 不变、token 落盘读回）。

## 3. A16 启动图标安全区（R03）

- **修复**：替换 `drawable-nodpi/brand_splash.png` 与 `drawable-night-nodpi/brand_splash.png` 为透明 1024 画布、540px 居中前景（不透明内容最大半径 0.321×画布，系统圆形遮罩约 0.333），主题背景仍由 `windowSplashScreenBackground` 提供；不直接用满版图作前景。
- **验证**：`BrandAndLoginLayoutTest.splashForegroundFitsInsideSystemMaskSafeZone`（解码资源断言内容最大半径 ≤0.34 且非空）；模拟器冷启动录屏 `evidence/preview6/recording/preview6-launch-login.mp4` 与抽帧 `splash-f007.png` 目视无箭头/日历裁切。真机 ROM 遮罩/反色待复验。

## 4. A05/A13 页面转场、底栏隐藏与滚动恢复（R04）

- **转场**：`MainShell` 路由内容用 `AnimatedContent`（fade + 8% slide + 0.992 scale，200–260ms，`SizeTransform(clip=false)`），可被打断；`SaveableStateProvider` key 绑定 `activeServerId + route.key`，返回页面恢复状态；退出动画用旧 route 参数渲染，不会把新页面画进旧帧。
- **底栏**：不再按阈值直接跳 alpha/高度。`dockAlpha` 200ms、`dockShift` 200ms、`dockHeightDp` 紧凑 72% 均 `animate*AsState`；隐藏时 `offset` 下移 280dp 出屏，`clearAndSetSemantics`，**移除原先消费全部触摸的 pointerInput**，下方列表可操作；`ScreenScaffold` 的底部内容留白随 HIDE/COMPACT 平滑收缩。
- **滚动恢复**：新增 `ScrollCollapseMath`/`rememberScrollCollapse`（snapshotFlow 只读布局滚动增量）：向下累积收展，反向累计 28px 后开始恢复，深处小幅反向即可降低折叠，不必回到页顶；订阅/仪表盘/设置统一使用。`ScrollCollapseTest` 2 条覆盖阈值、方向清零与边界。
- **录屏**：`preview6-main-interaction-tour.mp4` 包含底栏拖动/切页/外观进出/搜索/表单/计算器/脏退确认。

## 5. A06/A07 液滴速度与连续跟手（R05）

- **修复**：`DockDragMath.velocitySlotsPerSecond(samples, 32ms)` 用时间戳窗口计算 slots/s，与刷新率无关，限制 [-40,40]，重复时间戳返回 0；拖动按 `change.uptimeMillis` 采样并保留最近 100ms 样本；松手/取消都把 `releaseVelocityPx = velocity * slotPx` 传给 `Animatable.animateTo(initialVelocity=...)`，从当前 `dragPos` snap 后弹簧回落，使用 BOUNCY/STANDARD/STATIC/减少动态规格；起始位置取当前渲染值而非选中整数；修复 pointerInput 闭包捕获旧 `selectedIndex` 导致反向手势重复提交（改用 `rememberUpdatedState`）；指示器拉伸按速度比例 0.008 上限 12%；RTL 坐标统一为逻辑槽 → 视觉槽映射。
- **测试**：`DockDragMathTest` 新增 60/120Hz 同轨迹速度一致、快速反向为负、重复/单样本不除零；`DockInteractionTest` 4 条覆盖 0.25 槽不提交、1.5 槽一次、反向不提交、点击/重选、几何、inline 搜索槽。

## 6. A10/A11 局部采样与材质像素（R06，部分）

- **修复**：删除整层 `GraphicsLayer.toImageBitmap()` 全屏读回；改为 `ReadabilitySampler.sampleWindowRegion` 对底栏上方 24dp 局部条带做 `PixelCopy`（8×4 小图），记录 `samplingValidSamples/lastSampleDurationMs/lastSampleError/lastSampleLuma/lastSampleAt`；失败/无窗口/空矩形/异常时保留主题回退不崩溃；采样频率 400ms 首次稳定 / 1.5s 稳态，350ms 稳定窗与 1.5s 滞回。`ReadabilitySampler` 使用 Context 解包 Activity Window；`LocalView` 传入。
- **测试**：`GlassReadabilitySamplerTest` 在 Compose 测试宿主上真实 PixelCopy 局部条带，断言 32 有效样本、错误为空、记录耗时；空矩形降级记录错误；`GlassMaterialPixelTest` 单改可读性滑块→内部像素显著变化，单改高光→边缘 rim 变化且中心不变；`ReadabilityTest` 3 条保持。`GlassLabScreen` 路径行加 `glass-lab-tier-value`，`GlassRenderingTest` 精确匹配完整值（应用复审补丁）；`GlassLabScreen` 保留完整 tier label。
- **剩余**：FULL 真机读回耗时/硬件位图 getPixel 异常/有效样本数与 60fps 性能需真机测量；模拟器 BASIC 不做光学验收。

## 7. A14 搜索布局（R07）

- **修复**：`LiquidDock` 支持 `searchPlacement`/`onSearch`：INLINE 在底栏内追加真实第 5 槽（参与统一 slotWidth、几何、RTL、label 模式、触碰 48dp/semantics “搜索订阅”）；DETACHED 在 `MainShell` 底栏右侧独立悬浮 `GlassAction` 搜索键（保留 floating 宽度/间隙）；两者触发订阅页活动搜索态：标题“搜索订阅”、副标题“实时结果 · N 项”、左侧“取消搜索”、顶部聚焦输入框、隐藏快捷栏与底栏、退出清空 query；TOP 仍是顶部字段。移除旧 DETACHED 顶部搜索按钮与搜索 sheet。
- **测试**：`DockInteractionTest.inlineSearchOccupiesExtraDockSlotAndInvokesCallback`；`Preview5BehaviorTest` 搜索 3 条（TOP 字段、INLINE 活动搜索、DETACHED 无头部按钮/活动搜索）；`MainActivityInteractionTest` 真实点击独立搜索键→取消→列表恢复；`TopBarLayoutTest` 更新窄屏更多菜单不再包含搜索。

## 8. A19/A20/A21 日历、草稿与跨日（R08，部分）

- **公农历可视选择**：`DatePickerDialog` 新增公历月历（‹ 上月/下月 ›、周一..周日、7 列日期网格、选中高亮、点击写回年/月/日，保留精确输入框）；农历模式显示年步进、月份 chips（正..腊+闰月仅当年存在）、7 列初一..三十网格，点选经 `LunarCalendar.lunarToSolar` 解析，切入农历时由当前公历自动同步。
- **草稿重建**：订阅表单 16 个主要字段由 `remember` 改 `rememberSaveable(serverId, initial?.id)`；`StateRestorationTester` 测试修改名称→模拟保存态恢复→文本仍在。
- **跨日**：`SubscriptionsScreen` 15s 分钟桶 ticker 主动更新 `now`/模型（静置跨午夜无需滚动）；`Dashboard/Settings` 用 `rememberScrollCollapse`。
- **测试**：公历翻月选 2026-02-10；农历切换选二月·初一后经农历反算断言；`formDraftSurvivesStateRestoration`。旋转/折叠/锁定真实恢复与午夜等待需真机复验。

## 9. A25 与 I01/I20 的验证分层（R09/R10）

- 重复标签修复见 R06；新增测试共 13 条（SessionIsolation 3、SystemIntegration +2、GlassReadabilitySampler 1、GlassMaterialPixel 2、Preview5Behavior +3、DockInteraction +1、BrandAndLogin +1）与 `formDraft` 1 条；`MainActivityInteractionTest` 更新为真实独立搜索键与外观/表单/计算器/脏退全流程；录屏已保存。
- I01/I20 在 `preview6-acceptance.csv` 分列“实现/组件验证/端到端验证”；I01 端到端由 `SessionIsolationTest` 计数与落盘校验；I20 历史分段/搜索/清空/恢复确认由 `Preview5BehaviorTest`，真实输入法/服务端录像仍待真机。

## 10. 验证结果

- JVM 99 tests PASS（domain 40、data 34、logs 2、app 23）；Lint PASS；assembleQa/QaAndroidTest/Release PASS。
- 本地/CI API35：60 条主套件 PASS（CI 60/60；本地全量 58 后新增 formDraft 与拆分的公历/农历单项复验通过）。
- 真实录屏：`evidence/preview6/recording/preview6-main-interaction-tour.mp4`（真实 MainActivity）、`preview6-launch-login.mp4`（含安全区启动首帧与登录输入）。
- 覆盖：Preview5(3005)→Preview6(3006) 同签安装，firstInstallTime 与 DataStore SHA-256 不变，深色主题保留。
- GitHub Actions：run `53266403576`（`6712ba2`），最终结果见 `ci.md` 与 `evidence/logs/github-actions-run-53266403576.json`。

## 11. 仍需真机/后续

FULL 真机 PixelCopy 耗时与硬件位图异常、真机 ROM 启动遮罩/反色、真机隐藏位置穿透点击与折叠屏/手势返回逐帧、真机 60/120Hz 液滴体感、真实闹钟 Doze 时序与通知重试、旋转/折叠/锁定恢复与跨午夜等待、真实服务端/正式签名升级、107 全量三维截图。
