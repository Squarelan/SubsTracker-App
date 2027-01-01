# Preview 4 Windows / 真机复测交接

## 包与校验

- QA APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.4-qa.apk`
- 配套 androidTest APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.4-qa-androidTest.apk`
- SHA256SUMS：`docs/android-native/preview/SHA256SUMS.txt`
- 预期包名：`dev.sqdevs.substracker.native.qa`；versionCode `3004`；versionName `2.0.0-native.preview.4-qa`；测试证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`
- 源码提交：`287560ef86bbcc5f4aa2da534b36b1809d6f6922`；分支 `feat/android-native-compose`
- GitHub Actions 运行：https://github.com/Squarelan/SubsTracker-App/actions/runs/53181335082（9/9 成功）
  - Artifact `native-build-287560ef86bbcc5f4aa2da534b36b1809d6f6922-1`：QA APK、androidTest APK、单测/lint 报告
  - Artifact `native-capture-287560ef86bbcc5f4aa2da534b36b1809d6f6922-1`：AutoCapture 三轮与 MainActivity 采集
  - Artifact `native-smoke-35-...` / `native-35-pixel_c-...`：API35 手机/平板 instrumentation XML

## 安装与覆盖

```bat
adb install -r SubsTracker-2.0.0-native.preview.4-qa.apk
adb install -r SubsTracker-2.0.0-native.preview.4-qa-androidTest.apk
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.AutoCaptureTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.MainActivityGlassCaptureTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
```

覆盖 Preview3 前先保留一份真机偏好；同签名下 `adb install -r` 不会清数据。Linux 侧已验证 DataStore 哈希与 `firstInstallTime` 保留（`evidence/preview4/overlay-preview3-to-preview4.txt`）。

## 真机复验清单（未通过前请如实记录）

1. `GlassLabScreen` 实际后端 = `AGSL RuntimeShader + RenderEffect`（`FULL`），记录 API/机型/GPU；检查上/下/左/右四边折射、拖动/旋转/回前台后采样、深色文字可读性；模拟器 `BASIC` 不得记为 AGSL 通过。
2. 系统启动首帧（强停后从桌面点开）是否仍有方角/重复 Splash/图标跳变；系统首帧按系统主题，Compose 首帧按应用主题。
3. 真实生物识别/设备凭据、后台 4999/5000/5001ms、最近任务隐私；真实通知权限、精确闹钟、重启、主屏 2×2/4×2 Widget 脱敏与深链。
4. 真实 HTTPS 服务端：一次性自动删除创建/编辑/提前到期/切换策略/已过期重新启用时，拒绝带 `422`、仅真实确认后发送 `deleteConfirmed=true`；记录服务端回显。
5. 剩余 62 自动 + 11 真机截图检查点与 107×3 全量；六处深色超差场景按新稳定帧/浮层守卫脚本复采并核对 `capture-quality.json`。
6. 旧正式签名 v1.1.0 原位升级与 Release 正式签名（当前 release 仅 unsigned，不复用 preview 测试密钥）。
