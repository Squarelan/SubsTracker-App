# 风险、限制与回退

## 当前风险与边界

1. **实体设备未验收**：当前环境为 API 24/31/33/35/36 手机与 API 35 平板模拟器（SwiftShader）。`GlassQualityTier` 在模拟器强制降级为 `BASIC`（实色/渐变），不将模拟器截图记为原生 AGSL 折射通过；真机 AGSL/RenderEffect、HyperOS、两种 GPU、滑动帧时间、耗电与温控需后续在目标设备补测。
2. **无真实服务端/凭据**：联调用本机合成 Mock HTTP 服务与 MockWebServer，不连接生产；真实服务端 capabilities、旧版本降级、429/503/网络抖动实联未完成（BLOCKED）。
3. **应用锁系统验证**：代码使用 AndroidX BiometricPrompt（BIOMETRIC_STRONG | DEVICE_CREDENTIAL），但模拟器未配置真实生物识别/锁屏凭据，取消/重试、4999/5000/5001ms 边界仅由逻辑与单测/代码覆盖，待真机外部观察。
4. **同签原位升级/迁移**：旧正式签名密钥不随包；原生 applicationId 为 `dev.sqdevs.substracker`（debug/qa 后缀），发布签名不同无法覆盖 v1.1.0；使用了测试签名并保留迁移读取，但跨进程强停、AVD 同签覆盖、旧任务/Widget/备份恢复验收 BLOCKED。
5. **真实通知/Widget 桌面**：本地通知通道、AlarmManager 与 RemoteViews 代码已实现，模拟器仅能验证权限与测试通知；真实送达、杀进程重启、桌面 2×2/4×2 需真机。
6. **CI 未实际运行**：`.github/workflows/android-native-ci.yml` 已按模板落地并扩展 KVM 矩阵，但本轮未 push/未触发 Actions；所有 CI PASS 需由后续运行证据替换。
7. **Release 运行边界**：release/R8 已在 API31 模拟器配合本地 HTTPS mock 与隔离测试 CA 完成登录/刷新验证；release 按约定禁止明文 HTTP，真实 HTTPS 服务端、生产签名与正式升级流程仍未验收。
8. **图标冲突离线队列**：Room outbox、共享单飞 `IconOutboxFlusher`、ConnectivityManager 回网 flush 与受 CONNECTED 约束的 `IconOutboxWorker` 已接入，并在 API 35 模拟器完成断网排队→回网自动 flush→杀进程后 WorkManager 拉起进程重试的实测（Mock）。真机强杀/重启与真实服务端 409/429/503 仍待补。
9. **平板适配**：API 35 1280×800dp 平板模拟器 10 条 instrumentation 与列表/仪表盘截图通过，但当前为单列铺宽布局，未实现双栏主从；折叠屏/旋转/2 倍字体未全量验收。

## 回退策略

- iOS / Web / 旧 Flutter `android/` 未修改；旧应用继续可构建与安装。
- 原生预览为独立 applicationId（debug `.native.debug` / qa `.native.qa`），与旧正式包并存；直接卸载预览或切回旧应用即可回退。
- 若未来在正式 `dev.sqdevs.subtranker` 身份上切换，回滚必须使用更高 versionCode 且能读取新数据的兼容修复包；禁止降级覆盖或清数据。不可逆写入通过原实例回读核对，不整库盲恢复。
- 本机数据清除仅针对预览包；旧应用数据/服务端数据不受影响。旧 SharedPreferences 只读不清除。
