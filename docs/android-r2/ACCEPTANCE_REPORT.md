# SubsTracker R2 三端重构与对齐验收报告

> 生成时间：2026-12-31（UTC+8）
> 范围：严格隔离在三条独立工作分支实施；**未合并、未打标签、未发布 Release、未部署生产环境**。

## 1. 分支与受保护基线核验

| 仓库 | 工作分支 | 最终提交 SHA | 受保护基线分支 | 核验 SHA（未改动） |
|---|---|---|---|---|
| `Squarelan/SubsTracker`（Web） | `refactor/icon-sync-v1` | `fd5de40` | `refs/heads/master` | `65f5366bb566a8f71eeab7382c3673cfb6de6a72` |
| `Squarelan/SubsTracker-App`（Android） | `feat/android-r2/ci` | `89ef9ad`（代码）/ 本报告提交 | `refs/heads/main` | `2bf45903dea9079f26da4a9072c0ce46b7979684` |
| `Squarelan/SubsTracker-App`（iOS Native） | `fix/ios-r2-parity` | `c382746` | `refs/heads/feat/ios-native` | `e6bd55f4e8e5ece0371ff373380c59c75c2cd312` |

### 冻结图标契约目录摘要（三端完全一致）
- `icon-catalog.v1.json` SHA-256：
  `BC8979202B78703328C6734A8B595A546DE3360665B76BD1BB2403D5F479ECE6`
- 三端副本位置：
  - Web：`contracts/subscription-icons/v1/icon-catalog.v1.json`
  - Android：`contracts/subscription-icons/v1/icon-catalog.v1.json`
  - iOS：`ios-native/Tests/Fixtures/icon-catalog.v1.json`

## 2. 自动化测试与 CI 证据汇总

| 端 | 阶段 / 内容 | 提交 SHA | 测试与 CI 结果 |
|---|---|---|---|
| Web | D0 + W1 + W2 + W3 | `fd5de40` | `tsc --noEmit` 0 错误；`npx vitest run --no-file-parallelism` **46/46 文件，482/482 用例通过**；`npm run test:node` **16/16 通过**（注：Windows 下默认并发 workerd 易触发 loopback `#1225`，串行文件隔离模式稳定全绿） |
| iOS | D0 + K0 + S4 | `c382746` | [`ios-native-ci.yml` run `52959818103`](https://github.com/Squarelan/SubsTracker-App/actions/runs/52959818103)（`macos-26`, `suite=unit`）**completed/success**（`Scope, Unit Tests & Preview Bundle` 全绿）；前序 auth UI 跑 [`52955016830`](https://github.com/Squarelan/SubsTracker-App/actions/runs/52955016830) 与 p5 [`52952767116`](https://github.com/Squarelan/SubsTracker-App/actions/runs/52952767116) 均为 `completed/success` |
| Android | D0 + K0 + A0 + A1 + A2 + A3 + A4 + A5 | `89ef9ad` | `flutter analyze` **0 问题**；`flutter test` **269/269 通过**；`dart run tools/check_release_artifacts.dart --check-project` **PASSED** |
| Android CI | API 35 x86_64 模拟器冒烟 + 录屏 | `89ef9ad` | [`android-ui-ci.yml` run `52960306984`](https://github.com/Squarelan/SubsTracker-App/actions/runs/52960306984) **completed/success**；Artifact `android-smoke-api35-52960306984-1`（1,301,921 字节）含 `manifest.json`、`S01-scrolled.png`（323 KB）、`S02-search.png`（292 KB）、`system-final.png`（203 KB）及 3 段 MP4（`smoke_dark_seg1/2/3.mp4`）；失败诊断归档曾由 [`52948083757`](https://github.com/Squarelan/SubsTracker-App/actions/runs/52948083757) 验证 |

## 3. 本轮新发现并已修复的真实缺陷

1. **`FIX-LOG-CURSOR`**（`lib/features/logs/logs_controller.dart`，commit `a39966d`）：分页接口返回与上次相同的游标时未终止分页，存在无限翻页循环风险。已修复为检测 `repeatedCursor` 后立即置 `hasMore = false` 并清空 `cursor`，由 `r2_ui_parity_test.dart` 锁回归。
2. **`FIX-ROW-OVERFLOW`**（`lib/features/subscriptions/widgets/subscription_row.dart`，commit `89ef9ad`）：360dp 窄屏开启 2.0x 系统字号缩放时，订阅行出现右侧 `14px` 横向 `RenderFlex` 溢出。已修复为字号缩放 ≥1.5x 时自动将金额与倒计时徽章折行置于标题下方，由 `adaptive_window_r2_test.dart`（P04）锁回归。

## 4. 明确限制与 `BLOCKED` 项（未伪造 PASS）

- **真机硬件缺失（`adb devices -l` 当前为空）**：
  - `P03` 真机 ARM64 Profile 模式 GPU 帧耗时（p50/p95、掉帧率）—— `BLOCKED (无真机接入)`（已完成 100/1000/5000 列表投影性能单测）。
  - `P05` 真机通知权限、精确闹钟、设备重启后恢复、后台保活、桌面小组件 2×2/4×2 实际渲染与深链点击 —— `BLOCKED (无真机接入)`。
  - `K01/K02/K11/K12` 真机最近任务缩略图遮挡与真实生物识别弹窗 —— 待真机复核（已完成单元与模拟认证测试）。
- **三端实时 staging 联调**：
  - `I02` 等需部署同一套非生产测试 Worker 的 6 方向跨端读写互操作 —— 标记 `待三端 staging 实联调`（三端各自已通过同一冻结目录 SHA-256 与 24 组契约向量测试，Web 已通过真实 workerd SQLite DO 并发 409/幂等/墓碑测试）。
- **Android 扩展 CI 矩阵**：
  - `C03` 三轮重复截图基线一致性对比、`C04` `run-suite.sh --suite persistence` 真实强停 PID 变更验证、以及 `C02` AVD 启动失败/空白截图反测尚未在托管机手动派发执行。
  - `I14` Web 5000 条批读当前仅完成 510 条分块 SQL 批读实测（已验证 `<=80` SQL 参数分块逻辑）。

## 5. 分层回退方案

1. **图标同步关闭（零业务损失）**：在 Web 侧移除 `ICON_COORDINATOR` 绑定或关闭 `capabilities.subscriptionIcons`，Web/Android/iOS 会自动优雅降级为仅读取/本地模式，主订阅业务（CRUD/续订/提醒/支付/备份）完全不受影响。
2. **代码回退**：
   - Web：`refactor/icon-sync-v1` 与 `master` 完全隔离，不合并即无生产影响；若后续合入，按 `fd5de40` → `2d8bb2a` → `cf7d67f` 逆序 revert，保留 DO 历史数据。
   - Android：`feat/android-r2/ci` 与 `main` 完全隔离；旧客户端写入 `toJson()` 时不含 `iconState`，不会破坏或覆盖新图标状态。
   - iOS：`fix/ios-r2-parity` 严格限制在 `ios-native/**` 白名单，不影响旧 Flutter iOS 与 `feat/ios-native`。
3. **数据保护**：恢复备份时优先使用 `merge` 模式；禁止直接整库覆盖回灌，也禁止用旧会话 token 复活已登出实例。
