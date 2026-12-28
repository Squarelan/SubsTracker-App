import SwiftUI
import UIKit

/// Hosts an opaque UIKit overlay window above all presented sheets, dialogs, and alerts
/// whenever the app is inactive (privacy curtain), locked, or performing a locked logout.
struct PrivacyLockWindowHost: UIViewRepresentable {
    let isCurtainVisible: Bool
    let isLockedOrLoggingOut: Bool
    let message: String?
    let isAuthenticating: Bool
    let isLoggingOut: Bool
    let forcedDarkMode: Bool
    let onUnlock: () -> Void
    let onLogoutConfirmed: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let scene = uiView.window?.windowScene
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive })

        let content = overlayContent
            .preferredColorScheme(forcedDarkMode ? .dark : nil)

        context.coordinator.update(
            scene: scene,
            visible: isCurtainVisible,
            rootView: AnyView(content)
        )
    }

    @ViewBuilder
    private var overlayContent: some View {
        if isLockedOrLoggingOut {
            LockScreen(
                message: message,
                isAuthenticating: isAuthenticating,
                isLoggingOut: isLoggingOut,
                onUnlock: onUnlock,
                onLogoutConfirmed: onLogoutConfirmed
            )
        } else {
            PrivacyCurtainView()
        }
    }

    final class Coordinator {
        private var overlayWindow: UIWindow?
        private var hostingController: UIHostingController<AnyView>?

        func update(scene: UIWindowScene?, visible: Bool, rootView: AnyView) {
            if !visible {
                if let win = overlayWindow {
                    win.isHidden = true
                    win.resignKey()
                }
                return
            }

            guard let scene else { return }
            if overlayWindow == nil || overlayWindow?.windowScene !== scene {
                let win = UIWindow(windowScene: scene)
                win.windowLevel = .alert + 1
                win.backgroundColor = .systemBackground
                let host = UIHostingController(rootView: rootView)
                host.view.backgroundColor = .systemBackground
                win.rootViewController = host
                overlayWindow = win
                hostingController = host
            } else {
                hostingController?.rootView = rootView
            }

            if let win = overlayWindow {
                if win.isHidden {
                    win.isHidden = false
                }
                win.makeKeyAndVisible()
            }
        }
    }
}

private struct PrivacyCurtainView: View {
    var body: some View {
        VStack(spacing: 16) {
            BrandAppIconView(size: 72)
            Text("SubsTracker")
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("privacy_curtain")
    }
}
