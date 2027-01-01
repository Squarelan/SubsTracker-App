# CI 说明

- 新增唯一工作流：`.github/workflows/android-native-ci.yml`（不改现有 iOS/发布 CI）。
- `build`：JDK 17、SDK 37.0、Gradle Wrapper 9.7.1；执行 domain/data/feature/app 单测、`lintDebug`、`assembleDebug`、`assembleQa`、`assembleQaAndroidTest`；检查 QA APK 包名/minSdk/无 Flutter/WebView/密钥；产出 SHA256SUMS 与 badging 证据。
- `smoke`：API 24 与 35 的 KVM 模拟器运行 `AuthJourneyTest`，逐步断言并校验 XML 中没有 skipped/failure/error。
- `glass-and-tablet`：API 31/33/36 与 API 35 平板 profile 运行 `DashboardRenderingTest`，记录 `wm size`/`wm density`。
- 未执行说明：本轮未 push、未触发 GitHub Actions；workflow 的通过证据须由实际 Actions 运行补入。`ci/android-native-ci.yml.example` 仅作模板，不视为已运行结果。
- 本地已覆盖：API 24/31/33/35/36 手机与 API 35 平板 AVD 各 10 条 instrumentation PASS（共 60 次执行）；JVM 37 tests、lint、QA/debug/androidTest APK 组装 PASS。
- 约定：`testBuildType = "qa"`；QA APK 为 `app/build/outputs/apk/qa/app-qa.apk`，androidTest APK 为 `app/build/outputs/apk/androidTest/qa/app-qa-androidTest.apk`。
- 全量证据（107 截图 × 3 轮、录屏分段、FFprobe、强停/升级/真机矩阵）仍按 07 的后续流水线补齐；当前仅本机模拟器证据在 `evidence/`。
