import SwiftUI

@main
struct SubsTrackerNativeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var deps = AppDependencies.sharedLive

    var body: some Scene {
        WindowGroup {
            AppRoot(deps: deps, lockController: deps.lockController)
        }
    }
}
