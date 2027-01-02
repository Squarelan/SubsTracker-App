# Preview 6 Windows / 真机复测交接

## 包与校验

- QA APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.6-qa.apk`
  - versionCode `3006`，versionName `2.0.0-native.preview.6-qa`
  - SHA-256 `6455cf5544c8c055d2e076288b70374d4d49fe4418749982fe765fd90ad50325`（仓库交付文件）
  - 证书 SHA-256 `f7333023ba83f7816b1ec2d3cbd23f73fb311ab8bb0a48c6ad5b697a3588ac18`（与 Preview 4/5 一致）
- 配套 androidTest APK：`docs/android-native/preview/SubsTracker-2.0.0-native.preview.6-qa-androidTest.apk`
  - SHA-256 `c5a2b64e478359babc201446e95dc4944b477515f46246d96c892ff8b71da799`
- 源码提交：`6712ba246bb4c38ef6caffaecff1945fab36e599`；分支 `feat/android-native-compose`
- CI artifact 中的 APK 哈希与上方仓库文件分开记录于 `docs/android-native/ci.md`（CI 构建可能与本地存在非确定性字节差异）

## 安装与覆盖

```bat
adb install -r SubsTracker-2.0.0-native.preview.6-qa.apk
adb install -r SubsTracker-2.0.0-native.preview.6-qa-androidTest.apk
```

Preview5(3005)→Preview6(3006) 同签覆盖：本地模拟器 firstInstallTime 保持 2027-01-02 15:33:26、DataStore SHA-256 不变、深色主题保留（`evidence/preview6/overlay-preview5-to-preview6.txt`）。

## 自动化（真机可先跑隔离测试账号）

```bat
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.SessionIsolationTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.SystemIntegrationTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.DockInteractionTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e class dev.sqdevs.substracker_app.journeys.Preview5BehaviorTest dev.sqdevs.substracker.native.qa.test/androidx.test.runner.AndroidJUnitRunner
```

注意：`MainActivityInteractionTest` / `MainActivityGlassCaptureTest` 会清空 QA 数据，请只在空白测试用户或隔离设备运行。

## 真机重点复验（本轮复审优先项）

1. **启动图标**：冷启动慢放（0.3–0.6s）核对圆角/圆形系统遮罩不切箭头与日历环；系统浅/深与应用强制反色各验；检查 HyperOS/OneUI 启动动画。
2. **提醒去重**：构造 after_expiry 每 2 小时间隔规则，在 09:00/11:00/13:00 各触发两次（或改系统时间/闹钟）只应三次；中途重排、重启、停用规则、退出、旧任务迟到均不发送；通知失败后可重试且不吞后续时间点。
3. **会话隔离**：A 登录慢响应时切 B/退出；A 慢刷新时切 B；同实例重登后旧 401 晚到；双窗口操作；强停冷启检查首帧锁与 token 读取。
4. **转场与底栏**：真实手势横拖底栏、跨半格、快速反向、抬手/取消；页面推入/返回/标签切换的转场是否可打断；列表滚到底部触发 HIDE 后在原底栏位置点击下方列表是否响应；深处小幅反向滑动底栏恢复；折叠屏/分屏/手势返回。
5. **搜索布局**：外观选择 INLINE 底栏出现内嵌搜索槽；DETACHED 底栏旁独立悬浮搜索键；点击后进入活动搜索（取消/实时结果/隐藏底栏）；TOP 顶部字段；RTL 镜像。
6. **日历与草稿**：公历月历/农历闰月网格点选与今天/清空；旋转、折叠、锁屏恢复保留草稿；静置跨午夜倒计时与列表刷新。
7. **采样与材质**：FULL 真机下检查局部小图采样耗时、有效样本、失败回退；只调可读性/高光单滑块时像素变化可解释；GlassLab 只显示一个完整 `FULL/AGSL` 路径值。
8. **遗留整体项**：真实通知/Widget、生物识别/最近任务、真实 HTTPS deleteConfirmed 联调、旧正式签名升级、剩余 107 检查点全量。
