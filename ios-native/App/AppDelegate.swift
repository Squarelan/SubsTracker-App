import SwiftUI
import UserNotifications
import SubsTrackerCore
import SubsTrackerShared

extension Notification.Name {
    static let subsTrackerOpenDeepLink = Notification.Name("dev.sqdevs.substracker.openDeepLink")
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        AppDependencies.sharedLive.registerBackgroundRefreshOnLaunch()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let raw = response.notification.request.content.userInfo["deepLink"] as? String,
           let url = URL(string: raw) {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .subsTrackerOpenDeepLink, object: url)
            }
        }
        completionHandler()
    }
}
