# CI 说明

- 唯一工作流：`.github/workflows/android-native-ci.yml`（不改现有 iOS/发布 CI）。push 触发仅包含 `android-native/**` 与 workflow 本身，文档提交不触发矩阵。
- `build`：JDK 17、`setup-android@v4`、SDK 37.0；`domain:test` + `testDebugUnitTest`（JVM 70 tests）、根 `lintDebug`、`assembleDebug/Qa/QaAndroidTest/Release`；检查 QA APK 无 Flutter/WebView/密钥；检查 release APK 不含 preview 证书 SHA-256（无外部密钥时要求 unsigned）；上传 QA/release APK 与测试报告。
- `frames`：Pillow + `tools/check_frames.py` 校验 107 检查点、36 张人工基线截图、空白/低方差/字节重复/缩略图重复/基线漂移。
- `capture`：KVM API35；构建并安装 QA/androidTest APK；`am instrument` 运行 `AutoCaptureTest`（30 检查点，light/dark × r1..r3，共 180 张，内部 `files/capture` + manifest）；`adb exec-out run-as ... tar` 拉取；`check_frames.py --three-round-root capture-rounds --rounds-manifest capture-rounds/manifest.json --rounds-report ... --require-round-set` 校验集合、三轮 MAE、重复组与深浅色差异；上传 capture-rounds 与 instrument.log。
- `smoke`：API24 运行 `AuthJourneyTest`（2/2）；API35 运行全量 `connectedQaAndroidTest`（22/22：含 AutoCapture/SystemIntegration/AccessibilitySemantics），随后切 720×1280@320dpi + font_scale 2.0 跑 `SubscriptionSheetsTest` 3/3、再切 1080×1920@420dpi + font_scale 2.0 跑 3/3；证据拷贝到 `sheets-evidence/{default,compact-2x,regular-2x}`；断言总通过数 ≥28。
- `glass-and-tablet`：API31/33/36 运行 `GlassRenderingTest`（4 条/台）；API35 pixel_c 运行全量 22 条；校验实际执行数且无 skipped/failure/error。
- **远端运行结果（2027-01-01）**：commit `dac1780a094254c1228e98f450152aa3ea205244` 的 GitHub Actions run `53154728661`（https://github.com/Squarelan/SubsTracker-App/actions/runs/53154728661）9/9 job 成功：build、frames、capture、smoke API24、smoke API35、glass API31/33/36、tablet API35。证据 `evidence/logs/github-actions-run-53154728661.json`、`TEST-ci-*-dac1780.xml`、`capture-ci-*-dac1780.*`。前一轮 `53151695045`（57a94ec）同样 9/9 并保留证据。
- 历史：run `53148404231`（7b5d479）8/8；run `53141027362`（d4485a0）8/8；run `53138734121`（56f2520）仅 API35 smoke 因弹层按钮在 1080×1920 被错误提示顶出视口失败。
- 约定：`testBuildType = "qa"`，QA `applicationId=dev.sqdevs.substracker.native.qa`；emulator-runner 每行独立 `sh -c`，脚本必须单行；本机模拟器用于单台专项回归，完整矩阵由 CI 执行。
- 未覆盖：真机玻璃/生物识别/通知/Widget、旧正式签名升级、真实服务端并发、剩余 62 自动 + 11 真机检查点（当前自动三轮 30/96，总映射 34/107）。
