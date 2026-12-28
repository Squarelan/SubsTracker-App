# SubsTracker iOS 原生重构验收记录

> 严格遵循交接单 `05-acceptance.md`：无截图的视觉验收、无真机的系统行为均不得标记 PASS。

## 运行环境

- 本地工作站：Windows（生成源码、Fixture 与确定性 Xcode 工程）
- macOS CI：`.github/workflows/ios-native-ci.yml`（`macos-26`，无生产 secrets，`contents: read`）

## 阶段验收摘要

- **P0**：待 macOS CI 首次验证（`ProjectSmokeTests`、`verify-scope.sh`、`verify-bundle.sh`）。
