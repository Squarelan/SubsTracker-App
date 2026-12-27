import Flutter
import UIKit

/// Native iOS 26 Liquid Glass `UIButton` PlatformView (`UIButton.Configuration.glass()` / `.prominentGlass()`).
/// Falls back cleanly to standard `UIButton.Configuration.tinted()` / `.gray()` on earlier SDKs / iOS versions.
final class NativeLiquidGlassButtonViewFactory: NSObject, FlutterPlatformViewFactory {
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
    NativeLiquidGlassButtonPlatformView(
      frame: frame,
      viewId: viewId,
      args: args,
      messenger: messenger
    )
  }
}

private final class NativeLiquidGlassButtonPlatformView: NSObject, FlutterPlatformView {
  private let container = UIView()
  private let button = UIButton(type: .system)
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.channel = FlutterMethodChannel(
      name: "dev.sqdevs.substracker/native_liquid_glass_button_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    container.frame = frame
    container.backgroundColor = .clear
    button.frame = container.bounds
    button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    button.addAction(
      UIAction { [weak self] _ in
        self?.channel.invokeMethod("onPressed", arguments: nil)
      },
      for: .touchUpInside
    )
    container.addSubview(button)

    if let dict = args as? [String: Any] {
      apply(params: dict)
    }

    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "update", let dict = call.arguments as? [String: Any] {
        self?.apply(params: dict)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    container
  }

  private func apply(params: [String: Any]) {
    let symbol = params["symbol"] as? String
    let label = params["label"] as? String
    let isCircle = (params["isCircle"] as? Bool) ?? false
    let tone = (params["tone"] as? String) ?? "neutral"
    let isDark = (params["isDark"] as? Bool) ?? true
    let tintHex = (params["tintHex"] as? Int) ?? 0x3B82F6
    let enabled = (params["enabled"] as? Bool) ?? true
    let loading = (params["loading"] as? Bool) ?? false
    let a11yLabel = params["accessibilityLabel"] as? String

    container.overrideUserInterfaceStyle = isDark ? .dark : .light
    button.isEnabled = enabled && !loading
    button.accessibilityLabel = a11yLabel ?? label

    let accentColor = Self.colorFromRGB(hex: tintHex, alpha: 1.0)
    let isEmphasized = tone == "accent" || tone == "danger"

    var config: UIButton.Configuration
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      config = isEmphasized ? .prominentGlass() : .glass()
    } else {
      config = isEmphasized ? .filled() : .gray()
    }
    #else
    config = isEmphasized ? .filled() : .gray()
    #endif

    config.cornerStyle = .capsule
    config.showsActivityIndicator = loading
    config.imagePadding = (label != nil && !(label?.isEmpty ?? true)) ? 6 : 0

    if isEmphasized {
      config.baseBackgroundColor = accentColor
      config.baseForegroundColor = .white
    } else {
      config.baseForegroundColor = isDark ? .white : .label
    }

    if let label = label, !label.isEmpty, !isCircle {
      config.title = loading ? "" : label
    } else {
      config.title = nil
    }

    if let symbol = symbol, !symbol.isEmpty, !loading {
      let pt: CGFloat = isCircle ? 17 : 15
      let symCfg = UIImage.SymbolConfiguration(pointSize: pt, weight: .semibold)
      config.image = UIImage(systemName: symbol, withConfiguration: symCfg)
    } else {
      config.image = nil
    }

    config.contentInsets = isCircle
      ? .zero
      : NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)

    button.configuration = config
  }

  private static func colorFromRGB(hex: Int, alpha: CGFloat) -> UIColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: alpha)
  }
}

/// Native iOS 26 Liquid Glass `UIMenu` overflow button (`showsMenuAsPrimaryAction = true`).
final class NativeLiquidGlassMenuViewFactory: NSObject, FlutterPlatformViewFactory {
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
    NativeLiquidGlassMenuPlatformView(
      frame: frame,
      viewId: viewId,
      args: args,
      messenger: messenger
    )
  }
}

private final class NativeLiquidGlassMenuPlatformView: NSObject, FlutterPlatformView {
  private let container = UIView()
  private let button = UIButton(type: .system)
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.channel = FlutterMethodChannel(
      name: "dev.sqdevs.substracker/native_liquid_glass_menu_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    container.frame = frame
    container.backgroundColor = .clear
    button.frame = container.bounds
    button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    button.showsMenuAsPrimaryAction = true
    container.addSubview(button)

    if let dict = args as? [String: Any] {
      apply(params: dict)
    }

    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "update", let dict = call.arguments as? [String: Any] {
        self?.apply(params: dict)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    container
  }

  private func apply(params: [String: Any]) {
    let isDark = (params["isDark"] as? Bool) ?? true
    let loading = (params["loading"] as? Bool) ?? false
    let tooltip = (params["accessibilityLabel"] as? String) ?? "更多操作"
    let rawActions = (params["actions"] as? [[String: Any]]) ?? []

    container.overrideUserInterfaceStyle = isDark ? .dark : .light
    button.accessibilityLabel = tooltip
    button.isEnabled = !loading && !rawActions.isEmpty

    var config: UIButton.Configuration
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      config = .glass()
    } else {
      config = .gray()
    }
    #else
    config = .gray()
    #endif
    config.cornerStyle = .capsule
    config.showsActivityIndicator = loading
    config.contentInsets = .zero
    config.baseForegroundColor = isDark ? .white : .label
    if !loading {
      let symCfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
      config.image = UIImage(systemName: "ellipsis", withConfiguration: symCfg)
    }
    button.configuration = config

    var regularItems: [UIAction] = []
    var dangerItems: [UIAction] = []
    for item in rawActions {
      guard let id = item["id"] as? String,
            let label = item["label"] as? String else { continue }
      let symbol = item["symbol"] as? String
      let isDanger = (item["isDanger"] as? Bool) ?? false
      let subtitle = item["badgeText"] as? String
      let image = (symbol != nil && !symbol!.isEmpty)
        ? UIImage(systemName: symbol!)
        : nil

      let action = UIAction(
        title: label,
        subtitle: subtitle,
        image: image,
        attributes: isDanger ? [.destructive] : []
      ) { [weak self] _ in
        self?.channel.invokeMethod("onActionSelected", arguments: id)
      }
      if isDanger {
        dangerItems.append(action)
      } else {
        regularItems.append(action)
      }
    }

    var children: [UIMenuElement] = regularItems
    if !dangerItems.isEmpty {
      children.append(UIMenu(title: "", options: .displayInline, children: dangerItems))
    }
    button.menu = UIMenu(title: "", children: children)
  }
}

enum NativeLiquidGlassCapabilities {
  static func current() -> [String: Any] {
    let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    var supported = false
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      supported = true
    }
    #endif
    return [
      "iosMajorVersion": major,
      "supportsNativeLiquidGlassControls": supported,
    ]
  }
}
