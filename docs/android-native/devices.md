# 设备与运行环境清单

| 设备 | 类型 | 系统/API | 分辨率/密度 | GPU | 状态 |
|---|---|---|---|---|---|
| `st_api35` (`sdk_gphone64_x86_64`) | Android Emulator (AVD) | Android 15 / API 35 | 1080×2400 @420dpi（约 411×914dp） | SwiftShader `swiftshader_indirect` | 已运行：10 条 instrumentation、人工 UI 冒烟、18 张截图、录屏 |
| 实体 Android 手机 | — | — | — | — | 未提供，BLOCKED |
| `st_tablet_api35` (`sdk_gphone64_x86_64`) | Android Emulator (AVD, medium_tablet) | Android 15 / API 35 | 2560×1600 @320dpi（1280×800dp，横屏） | SwiftShader `swiftshader_indirect` | 已运行：10 条既有 instrumentation + 专项测试、登录/列表/仪表盘/侧栏双栏/2× 字号截图 |
| `st_api24` (`Android SDK built for x86_64`) | Android Emulator (AVD, medium_phone) | Android 7.0 / API 24 | 1080×2400 @420dpi | SwiftShader `swiftshader_indirect` | 已运行：10 条 instrumentation、登录/刷新/10 条列表截图；修复 URLEncoder API33 依赖 |
| `st_api31` / `st_api33` / `st_api36` | Android Emulator (AVD, medium_phone) | Android 12 / 13 / 16；API 31 / 33 / 36 | 各 1080×2400 @420dpi | SwiftShader `swiftshader_indirect` | 各运行 10 条 instrumentation PASS；API33 另测登录/刷新/列表；API31 另测 release/R8 HTTPS 登录 |
| 旧 Flutter R2 同机对比环境 | — | — | — | — | 未建立，性能/同签升级 BLOCKED |

本机：Linux x86_64（Ubuntu，12 vCPU，27 GiB RAM，KVM 可用），JDK 17.0.21，Android SDK platform `android-37.0` / build-tools 37.0.0，Gradle Wrapper 9.7.1，AGP 9.4.1，Kotlin 2.4.20，Compose BOM 2026.09.00，Miuix 0.9.4。

模拟器设备原始值：`evidence/device/emulator-api35-*.txt`。
