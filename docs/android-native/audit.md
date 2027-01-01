# 预览 APK 与仓库边界审计

## 1. 仓库差异范围

- 起点：`75c8c697296b3ecd33840b71e394fbd7404e74b5`（`feat/android-r2/ci`）。
- 开发分支：`feat/android-native-compose`。
- 实现提交：`9b244bd16bac17dbd813eb3f03a60912c6851207`（本审计随后的文档/证据提交见 `git log -1`）。
- 相对起点只新增：`.github/workflows/android-native-ci.yml`、`android-native/**`、`docs/android-native/**`。`lib/`、旧 `android/`、`ios/`、`web/`、`pubspec*`、既有 workflow 均为 0 改动（`git diff --name-only 75c8c69..HEAD` 可复核）。
- 未 push、未合并、未打 tag、未发布、未部署。旧 Flutter 工程保留。

## 2. QA 预览 APK

| 项 | 值 |
|---|---|
| 路径 | `docs/android-native/preview/SubsTracker-2.0.0-native.preview.1-qa.apk` |
| SHA-256 | `672b793db25ce4c6243c49704f265112e63ec8f29e69ad269ee0da546165f949` |
| 大小 | 28,999,368 字节 |
| 包名 / versionCode / versionName | `dev.sqdevs.substracker.native.qa` / 3001 / `2.0.0-native.preview.1-qa` |
| min / target / compile SDK | 24 / 36 / 37 |
| 签名 | V2，`C=US, O=Android, CN=Android Debug`，证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`（测试签名，非正式身份） |
| 启动入口 | `dev.sqdevs.substracker_app.MainActivity` |
| 桌面组件 | `SubsTrackerSmallWidgetProvider`、`SubsTrackerMediumWidgetProvider`（RemoteViews） |

## 3. 解包检查

- `unzip -Z1` 检查 `flutter_assets|libflutter\.so|libapp\.so|\.jks$|\.p12$|\.keystore$`：`forbidden_count=0`。
- 无 Dart VM/Flutter 引擎、无 WebView 业务页面、无签名私钥；业务界面全部为 Jetpack Compose + Miuix 组件。
- 应用依赖只含 AndroidX/Compose/Miuix/OkHttp/Kotlinx/Room/DataStore 等原生库；`miuix-blur` 因 minSdk 33 冲突未引入，玻璃在 `:design` 自实现。
- 检查证据：`evidence/logs/qa-apk-badging.txt`、`evidence/logs/qa-apk-signature.txt`、`acceptance.csv` NATIVE-18。

## 4. 证据真实性

- 所有 PASS 只覆盖本机 API 35 模拟器与合成 Mock/MockWebServer；真机、真实服务端、同签升级、通知/Widget 实机、GitHub Actions 全量矩阵均未通过或未执行，已在 `verification.md`、`acceptance.csv`、`progress.csv` 明确标注。
- 玻璃在模拟器被强制降级为 `BASIC`，模拟器截图不计为 AGSL/RenderEffect 原生折射通过。
