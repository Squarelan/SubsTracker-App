# SubsTracker Android 原生重构 · Preview 5 交付索引

> 结论：Preview 5（versionCode 3005 / `2.0.0-native.preview.5`）按交接包完成 A01–A25 整改与 I01–I30 交互对齐逐项处理，重点修复登录意图/会话保存、跨实例 epoch 隔离、退出提醒与 Widget 清理、持久化导航宿主、连续拖动与底栏物理动画；液态玻璃延续并补齐低频可读性采样、降级实色防透字与按压参数落地。仍不合并、不发布、不打 tag、不部署，不改 iOS/Web/旧 Flutter；真机项未冒充通过。

## 1. 分支、提交与边界

| 项 | 值 |
|---|---|
| 仓库 / 分支 | `Squarelan/SubsTracker-App` / `feat/android-native-compose`（独立分支，已推送） |
| Preview 5 起点 | 代码 `287560ef86bbcc5f4aa2da534b36b1809d6f6922` / 文档 `dbed512cdd6c32d32e5c31c98608dfbb14d96886`（Preview 4） |
| Preview 5 代码提交 | `3d2bc6e471107372e4f7f6b74c6d516f2f57b1e2`；后续文档/证据提交见 `git log -1` |
| iOS 参照 | `fix/ios-r2-parity` @ `86422402b9abffadbd84201a75f8cb5951c668f9`（仅 `git show` 只读，未切工作树） |
| 范围 | 仅 `android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml` |

## 2. 交付物

- 工程根：`android-native/`（minSdk 24 / compileSdk 37 / targetSdk 36；Kotlin / Jetpack Compose / Miuix 原生架构）
- Preview 5 QA APK：`preview/SubsTracker-2.0.0-native.preview.5-qa.apk`
  - versionCode `3005`，versionName `2.0.0-native.preview.5-qa`
  - SHA-256 `dbd37eca9e2d74b65dda32a66e8da26d56203a5f3096a0a1cee9db3f8c9ffb52`
  - 预览证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`（与 Preview 4 一致）
- 配套 androidTest APK：`preview/SubsTracker-2.0.0-native.preview.5-qa-androidTest.apk`（SHA-256 `55b2ccb79f17fab1bc8d144ff337c8049c2dfcb1f9b1cfac2f7f038f0f6291b0`）
- 校验和：`preview/SHA256SUMS.txt`（保留 Preview 4 两个历史包并新增 Preview 5）
- 验收/整改表：
  - `preview5-findings.csv`（25 项 A01–A25，含状态与证据）
  - `preview5-parity.csv`（30 项 I01–I30，含状态/SHA/证据）
  - `preview5-acceptance.csv`（33 行交付验收）
  - `preview5-remediation.md`、`preview5-windows-retest.md`
- 证据目录：`evidence/preview5/`
  - `captures-main/`：真实 MainActivity 浅/深列表与登录 4 张 + metadata（BASIC 降级，agslPassed=false）
  - `auto-rounds-report.json`、`capture-quality.json`、`screenshots/`、`splash-launch-frame.png`
  - `recording/preview5-main-interaction-tour.mp4`（真实主壳：列表滚动→底栏连续拖动切换→设置→外观→返回→筛选→新建→计算器→脏退确认→回列表）
  - `recording/preview5-launch-login.mp4`（冷启→登录输入→键盘）
  - `overlay-preview4-to-preview5.txt` + `overlay-preview4-to-preview5-dark-login.png`
  - `preview5-test-summary.txt`
- 历史：`preview4-*`、`acceptance.csv`（R2 114 项）、`capture-status.csv`（107 检查点，当前自动 34/107）

## 3. Preview 5 已实现范围

- **P0 会话与隔离**：A01 登录/重登/纯改名；A02 加密会话 commit+读回校验；A03 `instanceEpoch` 覆盖全部读写/401/缓存/Widget/调度；A04 登出先清计划与脱敏 Widget、通知前校验实例与订阅、通知成功后才写 ledger。
- **持久导航与动能**：`MainShell` 共享 chrome 宿主与单一持久 `LiquidDock`；连续分数拖动、越界阻尼、一次提交、取消回位；按下/速度形变/松手 spring；411/360/600dp 几何 ≤1dp；滚动 COMPACT/HIDE 与 floating 全宽贴底；减少动态重启读回。
- **液态玻璃**：选中强调色；BASIC/降级实色防透字；A10 低频 5×5 背景亮度采样 + 350ms 稳定/1.5s 滞回；readability scrim 与 innerShadow、按压高光落地；GlassAction 使用真实导航偏好与玻璃按钮开关。
- **业务页对齐**：默认活跃 + 筛选内“全部（含已停用）”；搜索 TOP/INLINE/DETACHED；下拉刷新、左右滑动作、长按更多；详情/紧凑顶栏唯一更多；金额真实数字键盘与公农历/时区归一；历史同页分段/防抖/游标与恢复 mutationId；外观真实四图标 + 长按拖动重排；列表模型预计算。
- **验证自动化**：新增 `DockInteractionTest`、`Preview5BehaviorTest`、`MainActivityInteractionTest`、JVM `DockDragMathTest`/`ReadabilityTest`；真实主壳录屏；Preview4→5 同签覆盖保留数据。

## 4. 验证结果（本地）

| 范围 | 结果 | 说明 |
|---|---|---|
| JVM 单测 | PASS | 95 tests：domain 39、data 34、logs 2、app 20（+6） |
| Lint | PASS | `:app:lintDebug` 0 errors |
| 构建 | PASS | assembleQa/QaAndroidTest/Release（release unsigned） |
| 预览签名 | PASS | QA/androidTest 证书 SHA-256 `f7333023…`；Preview4/5 一致 |
| API35 本地 instrumentation | PASS | 主套件 46 tests；含真实 MainActivity 互动旅程 1 条 |
| AutoCapture | PASS | 30 检查点 × light/dark × 3 轮，blocked=0；映射 34/107 |
| 真实主壳录屏 | PASS（模拟器） | `preview5-main-interaction-tour.mp4`、`preview5-launch-login.mp4` |
| Preview4→5 覆盖 | PASS | `firstInstallTime` 保持 2027-01-02 05:37:31；DataStore SHA-256 不变；深色主题保留；版本 3005 |
| GitHub Actions | PASS | run `53245933267`（`3d2bc6e`）9/9 全绿：JVM 95、smoke API24 2、smoke API35 55 条通过（阈值 52）、tablet 46、glass 31/33/36 各 5、capture 30×3 + MainActivity 4（blocked=0） |

## 5. 待真机复验 / 未完成

1. A07 松手等待进度归零的独立液滴融合阶段、A11 滑块单变量像素回归。
2. 真机 AGSL/RenderEffect 折射与深色可读性、A10 FULL 采样帧率与滞回、A13 真机滚动三态。
3. 真机 17 项体感测试（A25）、生物识别/最近任务/系统栏 ROM、真实通知与 Widget。
4. 真实 HTTPS 服务端 deleteConfirmed/422/恢复/图标冲突联调、旧正式签名升级。
5. 剩余 62 自动 + 11 真机检查点与 107×3 全量；TalkBack/折叠屏/分屏/IME/性能基准。

## 6. 交付方式

- QA 与 androidTest APK：`docs/android-native/preview/`；CI artifact `native-build-<sha>-<attempt>`；Windows 复测步骤见 `preview5-windows-retest.md`。
- 复测顺序：先装 QA APK 再装 androidTest APK；真机重点项见 `preview5-windows-retest.md` 与 `preview5-remediation.md` 第 5 节。
