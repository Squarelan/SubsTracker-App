# SubsTracker iOS 原生重构终验报告（GO / NO-GO Review）

> **结论**：**CONDITIONAL GO（代码与模拟器/单测/无签名静态门禁全部通过；待签名真机与 iOS 15 运行时补验后再评估正式替换发布）**
> 严格遵守约束：**未合并 `main`、未创建 Tag、未发布 Release、未触碰 Android / Flutter 公共代码 / 旧 `ios/` 工程**。

## 1. 变更范围与隔离性校验

- 分支：`feat/ios-native`（基于 `main` 提交 `2bf45903dea9079f26da4a9072c0ce46b7979684`）
- 白名单校验：`verify-scope.sh origin/main` → **`SCOPE_OK`（`OUTSIDE_WHITELIST=0`）**
- 仅修改目录：`ios-native/**`、`docs/ios-native/**`、`.github/workflows/ios-native-ci.yml`
- 无签名产物校验（CI `52509577814`）：
  - `BUNDLE_ID=dev.sqdevs.substracker.native.preview`（与正式包隔离）
  - `VERSION=1.1.0 (2002)` · `MIN_OS=15.0` · `WIDGET_MIN_OS=16.0`
  - `APP_GROUP=group.dev.sqdevs.substracker.native.preview`
  - `URL_SCHEME=substracker-preview` · `BGTASK=dev.sqdevs.substracker.native.preview.refresh`
  - `FLUTTER_CHECK=CLEAN` · `EXTENSION_COUNT=1` · `SIGNING_STATUS=UNSIGNED` · **`BUNDLE_VERIFY=OK`**

## 2. 全阶段交付与 CI 证据索引（P0–P7）

| 阶段 | CI Run | 关键结果 | 关键产物 |
| --- | --- | --- | --- |
| P0–P2 | `52305491099` / `52379117028` / `52387978898` | 隔离工程、登录/锁屏、订阅浏览/筛选/详情、iPad 分栏、跨服深链全绿 | `p2-login-*.png`, `p2-iphone-*.png`, `p2-ipad-01..05.png`, `p2-iphone-server-switch.mp4` |
| P3 | `52398573257` | `ui-iphone-p3-write` **2/2 PASSED**（新建/编辑/脏表单/续订/支付/克隆/删除） | `p3-01..10.png`, `p3-write-journey.mp4` (340.1s) |
| P4 | `52398573257` | `ui-iphone-p4-reminders` **1/1 PASSED**（规则/模板/逾期确认/本地通知排程 16 条） | `p4-01..06.png`, `p4-reminders-journey.mp4` (250.3s) |
| P5 | `52411799688` | `ui-iphone-p5-dashboard-logs` **1/1 PASSED**（Swift Charts、7 天钻取、脱敏日志） | `p5-01..06.png`, `p5-dashboard-logs-journey.mp4` (460.0s) |
| P6 | `52505024967` | `ui-iphone-p6-settings` **PASSED**（iter2 357.6s；设置/时段/11 渠道/Bark/外观导航/仅 iOS `.ipa` 更新） | `p6-01..06.png`, `p6-settings-journey.mp4` (719.3s) |
| P7 | `52509577814` | **57/57 单测零失败**（含 `LegacyMigrationTests` 6/6 与 `MCP_API_TOKEN` 对齐）+ **`BUNDLE_VERIFY=OK`** | `unit-tests.log`, `bundle-verify.txt` |

## 3. 迁移、回退与安全控制说明

- **协议对齐**：全部 11 渠道 32 字段 14 个密钥（含 `MCP_API_TOKEN` 与 `THIRD_PARTY_API_TOKEN`）、MCP `streamable-http` 配置示例、5 MiB 解码前备份预检、测试发送剥离 `CLEAR_SECRET_FIELDS`、更新检查仅选择 `.ipa`（零 `.apk`）。
- **旧版 Flutter 迁移（`LegacyMigrationCoordinator`）**：
  - 遵循「检查 journal → **先迁生物锁** → 读旧 `flutter.*` / 裸键 → Keychain 暂锁延后 → 校验计数与 ID → 写新命名空间 → 切活动指针 → 写完成标记」幂等顺序；
  - 迁移期间旧源严格只读，Token 绝不写入 `UserDefaults`，损坏/来源不明的旧缓存直接丢弃；
  - 用户主动登出、移除实例或修改密码时调用 `revokeLegacyCredentials` 清理旧凭据与旧缓存，防止回滚复活已撤销会话。
- **回退方案**：保留旧版发布线；若预览阶段发现问题，撤回预览包即可。如需正式回退，使用合规递增版本号的旧代码构建并重新登录、刷新服务端数据、重建提醒与小组件；严禁回滚服务端交易。

## 4. 构建复现命令

```bash
# 生成确定性 Xcode 工程
python3 ios-native/Scripts/generate-xcodeproj.py

# 验证白名单范围
bash ios-native/Scripts/verify-scope.sh origin/main

# macOS CI 按模块触发（macos-26-intel）
gh workflow run ios-native-ci.yml --ref feat/ios-native -f runner=macos-26-intel -f suite=all
```

## 5. 停止条件核查与待真机事项

- **未触发任何 NO-GO 停止项**：无串服、无令牌泄露、无锁屏绕过、无重复扣费、无正式身份混入开发包、Android/旧工程零改动、`FLUTTER_CHECK=CLEAN`。
- **必须由签名真机 / iOS 15 环境补验后方可正式发版**：
  1. iOS 15 运行时（登录、导航、表单、无 Swift Charts 降级图表）；
  2. 签名真机（`.entitlements`、Face ID/Touch ID、App Switcher 隐私缩略图、App Group Widget 进程间共享、Keychain 实机覆盖升级与异团队重签、BGAppRefresh 真实唤醒、系统通知真实触发/点击、真机 VoiceOver/辅助大字/外接键盘）；
  3. 1,000 条订阅 Instruments 滚动帧率采样。
