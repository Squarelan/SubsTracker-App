# Preview 5 Windows / 真机复测交接

## 包与校验

- QA APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.5-qa.apk`
- 配套 androidTest APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.5-qa-androidTest.apk`
- SHA256SUMS：`docs/android-native/preview/SHA256SUMS.txt`
- 预期：包名 `dev.sqdevs.substracker.native.qa`；versionCode `3005`；versionName `2.0.0-native.preview.5-qa`；预览证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`（与 Preview4 一致）
- 源码提交：`3d2bc6e471107372e4f7f6b74c6d516f2f57b1e2`；分支 `feat/android-native-compose`
- GitHub Actions：https://github.com/Squarelan/SubsTracker-App/actions/runs/53245933267

## 安装与覆盖

```bat
adb install -r SubsTracker-2.0.0-native.preview.5-qa.apk
adb install -r SubsTracker-2.0.0-native.preview.5-qa-androidTest.apk
```

覆盖安装（同签，数据保留）：先装 preview.4 保存任意设置（如深色主题），再 `adb install -r preview.5`；核对 `adb shell dumpsys package dev.sqdevs.substracker.native.qa | findstr versionName firstInstallTime` 与主题保持。本地模拟器结果见 `evidence/preview5/overlay-preview4-to-preview5.txt`。

## 自动化复跑

```bat
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.MainActivityInteractionTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.DockInteractionTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.Preview5BehaviorTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
```

录屏（真实操作，动作前/中/后）：`adb shell screenrecord --size 720x1280 --bit-rate 4000000 --time-limit 90 /sdcard/preview5-tour.mp4`，运行 `MainActivityInteractionTest`，结束 `adb pull /sdcard/preview5-tour.mp4`。

## 真机重点复测（未通过项）

1. 登录→强停→冷启→模拟 401→同身份输入新密码登录（检查 token 落盘读回、仅一次登录、首帧锁）；慢响应、旧 401、同名 B 切换、移除 A、旧提醒触发、双窗口。
2. 底栏真实手势：0.25 槽不提交、跨槽一次提交、反向打断、松手回弹；FULL 折射下深色列表滚动无可辨识透字；选中项强调色；360/411/600dp 几何。
3. A10 背景亮度采样：同主题把底纹白↔黑，前景可辨且不随交界闪烁；长时间滚动检查帧时间。
4. 外观拖动重排、搜索三模式、筛选含停用、下拉刷新、左右滑动作、长按更多、计算器键盘/大字号末行、删除/脏退确认、恢复/归档分页。
5. 真实通知/Widget（切服/退出后旧事件不触发、成功后才标记）、生物识别/最近任务、系统栏启动动画、旧正式签名升级、真实 HTTPS 服务端 deleteConfirmed/422。
6. 剩余真机检查点 11 项与 107 截图全量三维复采。
