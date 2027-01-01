# CI 说明

- 新增唯一工作流：`.github/workflows/android-native-ci.yml`（不改现有 iOS/发布 CI）。push 触发仅包含 `android-native/**` 与 workflow 本身，文档提交不触发全矩阵。
- `build`：JDK 17、`setup-android@v4`（默认仅 platform-tools，避开已移除的 `tools` 包）、SDK 37.0、Gradle Wrapper 9.7.1；执行 domain/data/feature/app 单测、根 `lintDebug`（所有 library 模块已启用 core library desugaring）、`assembleDebug`、`assembleQa`、`assembleQaAndroidTest`；检查 QA APK 包名/minSdk/无 Flutter/WebView/密钥；产出 SHA256SUMS 与 badging 证据。
- `smoke`：API 24 与 35 的 KVM 模拟器运行 `AuthJourneyTest`，逐步断言并校验 XML 中没有 skipped/failure/error；Gradle 调用为单行（emulator-runner 以 sh -c 执行，避免反斜杠续行被当成任务名）。
- `glass-and-tablet`：API 31/33/36 与 API 35 平板 profile 运行 `GlassRenderingTest`（4 条：能力分层、模拟器降级、AGSL 探针、GlassLab 当前路径/原因），记录 `wm size`/`wm density`，并校验实际执行通过的测试数。
- **远端运行结果（2027-01-01）**：commit `8994a67312eea9cb040d6dda1c2c6a3852136e43` 的 GitHub Actions run `53130174254`（https://github.com/Squarelan/SubsTracker-App/actions/runs/53130174254）全部 7 个 job 成功：JVM build/unit/lint/QA APK、KVM smoke API 24、KVM smoke API 35、KVM glass API 31、KVM glass API 33、KVM glass API 36、KVM tablet API 35。验证记录见 `evidence/logs/github-actions-run-53130174254.json`。
- 本地已覆盖：JVM 37 tests、根 `lintDebug`、QA/debug/androidTest APK 组装 PASS；API 24/31/33/35/36 手机与 API 35 平板既有 10 条 instrumentation 曾全 PASS（60 次执行）；新增 `GlassRenderingTest`×4、`AdaptiveLayoutTest`×1 与扩展 `LegacyMigrationTest` 按新优先级仅在 API35 单机回归 PASS。
- 约定：`testBuildType = "qa"`；QA APK 为 `app/build/outputs/apk/qa/app-qa.apk`，androidTest APK 为 `app/build/outputs/apk/androidTest/qa/app-qa-androidTest.apk`。
- 全量证据（107 截图 × 3 轮、录屏分段、FFprobe、强停/升级/真机矩阵）仍按 07 的后续流水线补齐；当前仅本机模拟器证据在 `evidence/`。
