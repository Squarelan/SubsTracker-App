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
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      deviceOpsChannel = channel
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

    task.expirationHandler = {
      task.setTaskCompleted(success: false)
    }

    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
    task.setTaskCompleted(success: true)
  }
}
