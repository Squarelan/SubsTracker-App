import BackgroundTasks
import Flutter
import UIKit
import UserNotifications
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var deviceOpsChannel: FlutterMethodChannel?

  private static var refreshTaskIdentifier: String {
    "\(Bundle.main.bundleIdentifier ?? "dev.sqdevs.substracker").refresh"
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self

    if #available(iOS 13.0, *) {
      BGTaskScheduler.shared.register(
        forTaskWithIdentifier: Self.refreshTaskIdentifier,
        using: nil
      ) { task in
        guard let refreshTask = task as? BGAppRefreshTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self.handleAppRefresh(task: refreshTask)
      }
      scheduleAppRefresh()
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    if #available(iOS 13.0, *) {
      scheduleAppRefresh()
    }
    super.applicationDidEnterBackground(application)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "SubsTrackerDeviceOps")?.messenger() {
      let channel = FlutterMethodChannel(
        name: "dev.sqdevs.substracker/device_ops",
        binaryMessenger: messenger
      )
      channel.setMethodCallHandler { call, result in
        if call.method == "openSettings" {
          DispatchQueue.main.async {
            if let url = URL(string: UIApplication.openSettingsURLString) {
              UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
          }
          result(nil)
        } else if call.method == "getNativeGlassCapabilities" {
          result(NativeLiquidGlassCapabilities.current())
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      deviceOpsChannel = channel
    }

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SubsTrackerLiquidGlass") {
      let factory = NativeLiquidGlassViewFactory(messenger: registrar.messenger())
      registrar.register(factory, withId: "dev.sqdevs.substracker/native_liquid_glass")
      registrar.register(
        NativeLiquidGlassButtonViewFactory(messenger: registrar.messenger()),
        withId: "dev.sqdevs.substracker/native_liquid_glass_button"
      )
      registrar.register(
        NativeLiquidGlassMenuViewFactory(messenger: registrar.messenger()),
        withId: "dev.sqdevs.substracker/native_liquid_glass_menu"
      )
    }
  }

  @available(iOS 13.0, *)
  private func scheduleAppRefresh() {
    let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 60 * 60)
    do {
      try BGTaskScheduler.shared.submit(request)
    } catch {
      NSLog("BGTaskScheduler submit failed: \(error.localizedDescription)")
    }
  }

  @available(iOS 13.0, *)
  private func handleAppRefresh(task: BGAppRefreshTask) {
    scheduleAppRefresh()

    var completed = false
    let finish: (Bool) -> Void = { success in
      guard !completed else { return }
      completed = true
      if #available(iOS 14.0, *) {
        WidgetCenter.shared.reloadAllTimelines()
      }
      task.setTaskCompleted(success: success)
    }

    task.expirationHandler = {
      finish(false)
    }

    // 若 Flutter 引擎仍在内存中，通知 Dart 端补充滚动本地通知队列；否则仅刷新小组件时间线。
    if let channel = deviceOpsChannel {
      DispatchQueue.main.async {
        channel.invokeMethod("backgroundRefresh", arguments: nil) { _ in
          finish(true)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
        finish(true)
      }
    } else {
      finish(true)
    }
  }
}

private final class NativeLiquidGlassContainerView: UIView {
  let effectView = UIVisualEffectView()
  var isCapsule: Bool = true
  var cornerRadiusValue: CGFloat = 20
  var isDarkMode: Bool = true
  var tintHex: Int = 0
  var tintAlphaValue: Double = 0
  var isInteractiveMode: Bool = false
  var glassStyleName: String = "regular"

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    effectView.isUserInteractionEnabled = false
    effectView.frame = bounds
    effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(effectView)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(params: [String: Any]) {
    if let v = params["isCapsule"] as? Bool { isCapsule = v }
    if let v = params["cornerRadius"] as? Double { cornerRadiusValue = CGFloat(v) }
    if let v = params["isDark"] as? Bool { isDarkMode = v }
    if let v = params["tintHex"] as? Int { tintHex = v }
    if let v = params["tintAlpha"] as? Double { tintAlphaValue = v }
    if let v = params["interactive"] as? Bool { isInteractiveMode = v }
    if let v = params["style"] as? String { glassStyleName = v }

    effectView.overrideUserInterfaceStyle = isDarkMode ? .dark : .light

    let uiTintColor: UIColor? = tintAlphaValue > 0.001
      ? Self.colorFromRGB(hex: tintHex, alpha: CGFloat(tintAlphaValue))
      : nil

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      let glass = UIGlassEffect(style: glassStyleName == "clear" ? .clear : .regular)
      glass.isInteractive = isInteractiveMode
      if let uiTintColor = uiTintColor {
        glass.tintColor = uiTintColor
      }
      effectView.effect = glass
      // iOS 26 使用原生 cornerConfiguration，避免 layer.cornerRadius 破坏边缘折射高光。
      effectView.layer.borderWidth = 0
      if isCapsule {
        effectView.cornerConfiguration = .capsule()
      } else {
        effectView.cornerConfiguration = .uniformCorners(radius: .fixed(cornerRadiusValue))
      }
      return
    }
    #endif

    let blurStyle: UIBlurEffect.Style = isDarkMode
      ? .systemChromeMaterialDark
      : .systemChromeMaterialLight
    effectView.effect = UIBlurEffect(style: blurStyle)
    effectView.contentView.backgroundColor = uiTintColor ?? .clear
    effectView.clipsToBounds = true
    effectView.layer.cornerCurve = .continuous
    effectView.layer.borderWidth = 0.75
    effectView.layer.borderColor = (isDarkMode
      ? UIColor.white.withAlphaComponent(0.18)
      : UIColor.black.withAlphaComponent(0.08)).cgColor
    updateFallbackRadius()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    effectView.frame = bounds
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      return
    }
    #endif
    updateFallbackRadius()
  }

  private func updateFallbackRadius() {
    if isCapsule {
      effectView.layer.cornerRadius = min(bounds.width, bounds.height) * 0.5
    } else {
      effectView.layer.cornerRadius = cornerRadiusValue
    }
  }

  private static func colorFromRGB(hex: Int, alpha: CGFloat) -> UIColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: alpha)
  }
}

private final class NativeLiquidGlassPlatformView: NSObject, FlutterPlatformView {
  private let container: NativeLiquidGlassContainerView
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.container = NativeLiquidGlassContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "dev.sqdevs.substracker/native_liquid_glass_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    if let dict = args as? [String: Any] {
      container.apply(params: dict)
    }

    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "update", let dict = call.arguments as? [String: Any] {
        self?.container.apply(params: dict)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    container
  }
}

private final class NativeLiquidGlassViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    NativeLiquidGlassPlatformView(
      frame: frame,
      viewId: viewId,
      args: args,
      messenger: messenger
    )
  }
}
