# SubsTracker Android 原生重构 · Preview 6 交付索引

> 结论：Preview 6（versionCode 3006 / `2.0.0-native.preview.6`）针对 Preview 5 独立复审报告重新打开并整改未完整项目：提醒重复去重、登录/刷新代次边界、启动图标安全区、页面转场与底栏隐藏、液滴速度采样、局部小图可读性采样、底栏内嵌/独立搜索、公农历可视选择与草稿恢复、GlassLab 唯一标签及真实交互验证。仍不合并、不发布、不打 tag、不改 iOS/Web/旧 Flutter、不改签名。

## 1. 分支、提交与边界

| 项 | 值 |
|---|---|
| 仓库 / 分支 | `Squarelan/SubsTracker-App` / `feat/android-native-compose`（独立分支，已推送） |
| Preview 6 起点 | Preview 5 代码 `3d2bc6e` / 文档 `ee5076b`（CI `53245933267` 9/9） |
| Preview 6 代码提交 | `6712ba246bb4c38ef6caffaecff1945fab36e599`；后续文档/证据提交见 `git log -1` |
| 复审输入 | `Preview5-Review.zip`（Review.md 10 项 + glass-lab-tier.patch） |
| 范围 | 仅 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml` |

## 2. 交付物

- Preview 6 QA APK：`preview/SubsTracker-2.0.0-native.preview.6-qa.apk`
  - versionCode `3006`，versionName `2.0.0-native.preview.6-qa`
  - SHA-256 `6455cf5544c8c055d2e076288b70374d4d49fe4418749982fe765fd90ad50325`
  - 预览证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`
- 配套 androidTest APK：`preview/SubsTracker-2.0.0-native.preview.6-qa-androidTest.apk`（SHA-256 `c5a2b64e478359babc201446e95dc4944b477515f46246d96c892ff8b71da799`）
- 校验和：`preview/SHA256SUMS.txt`（含 Preview 4/5/6 历史与当前）
- 复审整改：
  - `preview6-findings.csv`（R01–R10 逐项整改/证据/剩余）
  - `preview6-acceptance.csv`（分列实现/组件验证/端到端验证）
  - `preview6-remediation.md`、`preview6-windows-retest.md`
- 证据：`evidence/preview6/`
  - `recording/preview6-main-interaction-tour.mp4`（真实 MainActivity：底栏搜索/滚动/拖动切页/设置/外观/新建/计算器/脏退）
  - `recording/preview6-launch-login.mp4`（冷启安全区启动首帧 + 登录输入）
  - `splash-f007.png`、`screenshots/tour-t*.png`
  - `overlay-preview5-to-preview6.txt` + 深色登录截图
  - `preview6-test-summary.txt`
- 历史：Preview 4/5 文档、`acceptance.csv`、`capture-status.csv`（107 检查点，自动 34/107）、`evidence/auto/`、`evidence/preview5/`

## 3. Preview 6 重点整改

- **提醒去重**：每次 occurrence 独立 `occ:` 键（含实例/订阅/规则版本/计划时刻）；interval 进度键分离；DAO 原子 claim/complete/release；接收端复核实例/会话/启用订阅/有效规则/计划代次；失败可重试。3 次×2 广播只发送 3 次实测。
- **会话边界**：登录绑定开始代次；刷新序号与每个挂起点后复核；迟到登录/慢刷新不覆盖新实例；登录→冷开→401→重登真实请求计数测试。
- **启动图标**：透明安全区前景（最大内容半径 0.321）替代满版图；资源断言 + 冷启录屏无裁切。
- **转场与底栏**：路由 AnimatedContent 可打断进退场；底栏 alpha/位移/高度连续动画；隐藏移出屏幕且不再消费触摸；内容底部留白收缩；深处小幅反向 28px 阈值恢复折叠。
- **液滴速度**：32ms 时间窗 slots/s 采样，Animatable 松手/取消带初速弹簧；60/120Hz 一致、反向/取消不跳变。
- **局部采样与参数**：底栏上方 24dp 条带 PixelCopy 8×4 小图，记录有效样本/耗时/错误并失败回退；可读性/高光单滑块像素对照测试；GlassLab 唯一 `glass-lab-tier-value` 精确断言。
- **搜索布局**：INLINE 底栏内嵌第 5 搜索槽；DETACHED 独立悬浮搜索键；活动搜索态（取消/实时结果/隐藏底栏）；TOP 顶部字段。
- **日历与草稿**：公历月历 + 农历闰月/日网格可视选择；表单主要字段 `rememberSaveable` + `StateRestorationTester` 重建测试；订阅列表 15s 分钟桶跨日刷新。
- **测试分层**：preview6-acceptance.csv 明确实现/组件/端到端；新增 13 条自动化（SessionIsolation 3、SystemIntegration +2、GlassReadabilitySampler 1、GlassMaterialPixel 2、Preview5Behavior +3、DockInteraction +1、BrandAndLogin +1，另 formDraft 1 条）。

## 4. 验证结果（本地）

| 范围 | 结果 | 说明 |
|---|---|---|
| JVM 单测 | PASS | 99 tests：domain 40、data 34、logs 2、app 23 |
| Lint / 构建 | PASS | lintDebug 0 errors；assembleQa/QaAndroidTest/Release PASS |
| API35 本地/CI instrumentation | PASS | 60 tests（CI 60/60；本地全量 58 + formDraft 1 + split solar/lunar 单项复验）；含真实 MainActivity 互动 1 条 |
| 真实录屏 | PASS（模拟器） | 启动首帧/登录输入；真实主壳交互（无 filter 底部按钮依赖） |
| Preview5→6 覆盖 | PASS | firstInstallTime 保持 2027-01-02 15:33:26；DataStore SHA-256 不变；深色主题保留；版本 3006 |
| GitHub Actions | PASS | run `53266403576`（`6712ba2`）9/9 全绿：build（JVM 99）、frames、capture（30×3+4，blocked=0）、smoke API24 2/2、smoke API35 69 条（阈值 66）、glass 31/33/36 各 5/5、tablet 60/60 |

## 5. 待真机复验

FULL 真机读回耗时/硬件位图异常、真机 ROM 启动遮罩与反色、隐藏位置穿透点击/折叠屏/手势返回逐帧、真机 60/120Hz 液滴、真实闹钟 Doze 时序、旋转/折叠/锁定恢复与午夜等待、真实通知/Widget、真实服务端/正式签名升级、107 全量。

## 6. 交付方式

APK/androidTest APK 在 `docs/android-native/preview/`；CI artifact `native-build-*` 与 `native-capture-*` 见 Actions。Windows 真机复测步骤见 `preview6-windows-retest.md`，隔离测试账号注意 `MainActivityInteractionTest`/`MainActivityGlassCaptureTest` 会清 QA 数据。
