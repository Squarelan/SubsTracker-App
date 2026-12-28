# iOS 原生重构架构决策记录

1. **完全独立的 Xcode 工程（`ios-native/SubsTrackerNative.xcodeproj`）**：避免加载 Flutter 引擎、双路由及双份本地通知调度器。原 `ios/`、`lib/`、`android/`、`pubspec.*`、`test/`、`tools/`、`.github/workflows/ci.yml` 与 `release.yml` 保持只读零修改。
2. **模块分层**：
   - `SubsTrackerShared`（iOS 15.0，`APPLICATION_EXTENSION_API_ONLY=YES`）：共享身份信息、Widget 快照模型与深链构造器。
   - `SubsTrackerCore`（iOS 15.0）：网络、存储、领域模型、仓储与设备服务。无 SwiftUI 依赖。
   - `SubsTrackerNative`（iOS 15.0）：SwiftUI App + 局部 UIKit 系统交互，支持 iPhone/iPad 多窗口。
   - `SubsTrackerNativeWidget`（iOS 16.0）：仅链接 `SubsTrackerShared` 与 `WidgetKit`，零凭据/网络。
3. **测试与预览隔离**：`Preview.xcconfig` 使用 `dev.sqdevs.substracker.native.preview`、`group.dev.sqdevs.substracker.native.preview`、`substracker-preview`、`dev.sqdevs.substracker.native.preview.refresh`，与正式身份完全隔离。
4. **LiveContainer 参考取舍**：借鉴系统 `TabView`、系统大标题 `navigationTitle(.large)` + `.searchable` 折叠、`Form`/`Section`/`NavigationLink` 与原生 `sheet`/`Menu`/`confirmationDialog`，不复制任何外部代码或图标；自绘液态折射参数保留在旧客户端，iOS 26 由系统提供标准材质。
5. **macOS CI 构建方式**：当前开发机为 Windows，所有编译、单元测试、iPhone/iPad XCUITest、截图与录屏均通过 `.github/workflows/ios-native-ci.yml` 在 `macos-26` Runner 上实测执行，仅读取仓库内容（`contents: read`），无生产 secrets，不发布 Release。
