import SwiftUI

@main
struct SubsTrackerNativeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var deps = AppDependencies.makeLive()

    var body: some Scene {
        WindowGroup {
            AppRoot(deps: deps)
        }
    }
}
