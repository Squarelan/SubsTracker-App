# CI 说明（Preview 5）

- 唯一工作流：`.github/workflows/android-native-ci.yml`（不改现有 iOS/发布 CI）。push 触发仅 `android-native/**` 与 workflow 文件。
- `build`：JDK17、setup-android v4、SDK37；domain/data/logs/app JVM 95 tests、根 `lintDebug`、`assembleDebug/Qa/QaAndroidTest/Release`；QA APK 检查无 Flutter/WebView/密钥；release APK 断言不含 preview 证书 SHA-256 `f7333023…`（无外部 RELEASE_* 时要求 unsigned）；上传 QA/release APK 与测试报告。
- `frames`：`tools/check_frames.py` 校验 36 张人工基线、107 检查点映射、空白/低方差/字节/缩略图重复/基线漂移。
- `capture`：KVM API35；`am instrument` 运行 `AutoCaptureTest`（30 检查点 light/dark ×3，含双重稳定帧/包所有权/blocked 复采），拉取 `capture` 并校验 manifest/MAE/重复/深浅差；再运行 `MainActivityGlassCaptureTest`（真实 MainActivity 浅/深玻璃+登录 4 张，metadata 记录 API/机型/降级原因），上传两组证据。
- `smoke`：API24 `AuthJourneyTest` 2/2；API35 全量 `connectedQaAndroidTest` 46/46（新增 DockInteractionTest 3、Preview5BehaviorTest 5、MainActivityInteractionTest 1），随后 720×1280@320dpi + font_scale 2.0 与 1080×1920@420dpi + font_scale 2.0 各跑 `SubscriptionSheetsTest` 3/3，总校验 ≥52；候选含 BrandAndLoginLayoutTest、TopBarLayoutTest、DeleteConfirmJourneyTest、GlassRenderingTest、AutoCapture、MainActivityInteractionTest、MainActivityGlassCaptureTest。
- `glass-and-tablet`：API31/33/36 `GlassRenderingTest` 5/5；API35 pixel_c 全量 46/46。
- **Preview 5 run `53245933267`（commit `3d2bc6e471107372e4f7f6b74c6d516f2f57b1e2`）**：https://github.com/Squarelan/SubsTracker-App/actions/runs/53245933267 。build（JVM 95、lint、release 签名隔离、QA APK）、frames、capture（AutoCapture 30×3 + MainActivity 浅/深/登录 4 张，blocked=0）、smoke API24（2/2）、smoke API35（46 + 紧凑 2× 3 + 常规 2× 3 = 52）、glass API31/33/36（各 5/5）、tablet API35（46/46）。证据 `evidence/logs/github-actions-run-53245933267.json`、`TEST-ci-*-3d2bc6e.xml`、`capture-ci-*-3d2bc6e.*`。**最终 9/9 job 全绿**：build（JVM 95、lint、release 签名隔离、QA APK）、frames、capture（AutoCapture 30×3 + MainActivity 4 张，blocked=0）、smoke API24（2/2）、smoke API35（46 主套件 + 3+3+3 双字号 sheets XML，合计 55 条全部通过，阈值 ≥52）、glass API31/33/36（各 5/5）、tablet API35（46/46）。
- 历史 Preview4 run `53181335082`（commit `287560ef86bbcc5f4aa2da534b36b1809d6f6922`）9/9 job 全绿：build（JVM 89）、frames、capture（30×3 + MainActivity 4 张）、smoke API24（2/2）、smoke API35（41）、glass API31/33/36（5/5）、tablet API35（35/35）。证据 `evidence/logs/github-actions-run-53181335082.json`、`TEST-ci-*-287560e.xml`。
- 历史：`53154728661`（dac1780，preview3）9/9；`53151695045`、`53148404231`、`53141027362` 均通过。
- 未覆盖：真机 AGSL/生物识别/通知/Widget、旧正式签名升级、真实服务端、107 全量截图与剩余检查点。
