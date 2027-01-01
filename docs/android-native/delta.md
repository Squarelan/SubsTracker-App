# P00 · 差异与边界记录

## 相对基线的变更

- 起点 `75c8c697296b3ecd33840b71e394fbd7404e74b5`（feat/android-r2/ci）创建 `feat/android-native-compose`。
- 允许新增路径：`android-native/**`、`docs/android-native/**`、`.github/workflows/android-native-ci.yml`。
- 不修改：根 `android/`、`lib/`、`ios/`、`ios-native/`、`pubspec.*`、旧 CI/release workflow、`contracts/`、Web、根 README。

## 交接快照与当前 HEAD 的差异分类

`tools/compare_source.py` 以更早的 f09d431 快照为参考，对当前 HEAD 输出 239 个覆盖路径 DIFF/ABSENT。分类如下：

1. **R2 后续修复（作为真实基线）**：提交记录显示 75c8c69 之后（含）修正了构图/弹窗/编辑后返回/删除确认/渲染路径等验收问题；本原生实现以 75c8c69 的 Dart/Kotlin 行为和测试为准，不沿用快照中已修复的旧路径。
2. **快照缺少的仓库文件**：reference/r2 为筛选快照（124 个源文件/92 个测试），不是可构建根；不整体复制。
3. **旧 Android 原生桥接（Flutter 专用）**：`MainActivity.kt` 的 FlutterEngine/MethodChannel、`pubspec` 相关文件不迁移；仅保留组件名 `MainActivity`、`SubsTrackerSmallWidgetProvider`、`SubsTrackerMediumWidgetProvider` 与 `UpdatePackageVerifier` 的语义到新原生实现。
4. **未定稿 UI 实验**：`reference/graphics-experiment.diff.txt` 未应用；`reference/immersive-header.diff.txt` 的 edge-to-edge、透明系统栏、不透明隐私层、无障碍状态栏图标策略已在新 MainActivity/Theme/FrostedHeader 中重写。

## 受保护路径检查

P00/P13 执行 `git diff --name-only <base>..HEAD`、`git status --porcelain` 与 `git diff --check`；任何 `lib/`、`ios/`、`android/` 等旧的差异均视为失败。CI 文件只新增 `android-native-ci.yml`，不触碰现有 iOS 与发布流水线。

## 已知快照/仓库不一致（记录而非覆盖）

- 远端 `feat/android-r2/ci` 在盘点时为 75c8c69（与握手包记录一致）；无同名 `feat/android-native-compose` 分支，故新建。
- `f09d431` 不可从 GitHub 读取，`tools/compare_source.py` 的 DIFF 仅用于提醒快照过期，不作为删除旧功能依据。
- 旧 Flutter 的 `flutter_secure_storage` 凭据不尝试明文读取；迁移提示重新登录（符合 06 第 1 条）。
