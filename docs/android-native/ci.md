# CI 说明

- 唯一工作流：`.github/workflows/android-native-ci.yml`（不改现有 iOS/发布 CI）。push 触发仅包含 `android-native/**` 与 workflow 本身，文档提交不触发全矩阵。
- `build`：JDK 17、`setup-android@v4`（默认仅 platform-tools，避开已移除的 `tools` 包）、SDK 37.0、Gradle Wrapper 9.7.1；执行 domain/data/feature/app 单测（JVM 42 tests）、根 `lintDebug`（所有 library 模块已启用 core library desugaring）、`assembleDebug`、`assembleQa`、`assembleQaAndroidTest`；检查 QA APK 包名/minSdk/无 Flutter/WebView/密钥；产出 SHA256SUMS 与 badging 证据。
- `frames`：`pip install pillow` 后运行 `python3 tools/check_frames.py`，校验 107 检查点映射、36 张 PNG 的最小尺寸/空白/低方差/字节重复/缩略图重复/基线漂移；上传报告与基线。
- `smoke`：API 24 运行 `AuthJourneyTest`（2/2）；API 35 跑全量 `connectedQaAndroidTest`（15/15）。emulator-runner 每行由独立 `sh -c` 执行，脚本必须是单行命令或单行 `if ...; then ...; else ...; fi`。
- `glass-and-tablet`：API 31/33/36 运行 `GlassRenderingTest`（4 条：能力分层、模拟器降级、AGSL 探针、GlassLab 路径/原因）；API 35 平板 profile 运行全量 15 条；记录 `wm size`/`wm density`，并校验实际执行通过的测试数。
- **远端运行结果（2027-01-01）**：commit `d4485a08900fd84e7e001f3e3a63cbf555d81a6a` 的 GitHub Actions run `53141027362`（https://github.com/Squarelan/SubsTracker-App/actions/runs/53141027362）8/8 job 成功：JVM build/unit/lint/QA APK、Screenshot checkpoints、KVM smoke API 24、KVM smoke API 35、KVM glass API 31、KVM glass API 33、KVM glass API 36、KVM tablet API 35。证据 `evidence/logs/github-actions-run-53141027362.json` 与 `TEST-ci-*.xml`。
- 历史：run `53130174254`（8994a67）7/7；run `53138734121`（56f2520）仅 API35 smoke 因续订弹层按钮在 1080×1920 被错误提示顶出视口失败，后改用 OnClick 语义触发并在本地 1080×1920 验证 3/3。
- 本地已覆盖：JVM 42 tests、根 `lintDebug`、QA/debug/androidTest APK 组装 PASS；本地 API35 手机全量 15 tests、API35 平板全量 15 tests PASS；早期六 AVD 各 10 条（60 次执行）曾全 PASS。按新优先级，新增测试仅做单台专项回归，完整矩阵交给 CI。
- 约定：`testBuildType = "qa"`；QA APK 为 `app/build/outputs/apk/qa/app-qa.apk`，androidTest APK 为 `app/build/outputs/apk/androidTest/qa/app-qa-androidTest.apk`。
- 全量证据（107 截图 × 3 轮、录屏分段、强停/升级/真机矩阵）仍待补齐；当前自动截图检查覆盖 18/96、真机 0/11。
