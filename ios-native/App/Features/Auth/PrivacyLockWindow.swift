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
    let isRetryRequired: Bool
    let forcedDarkMode: Bool
    let preferredColorScheme: ColorScheme?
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
        // Bind strictly to this host's own windowScene when available so multi-window
        // iPadOS Scenes never steal or hide each other's privacy/lock overlay windows.
        let scene = uiView.window?.windowScene

        let effectiveScheme: ColorScheme? = forcedDarkMode ? .dark : preferredColorScheme
        let content = overlayContent
            .preferredColorScheme(effectiveScheme)

        context.coordinator.update(
            hostView: uiView,
            scene: scene,
            visible: isCurtainVisible,
            forcedDarkMode: forcedDarkMode,
            preferredColorScheme: effectiveScheme,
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
                isRetryRequired: isRetryRequired,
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
        private var pendingRetry = false
        private var desiredVisible = false

        func update(
            hostView: UIView,
            scene: UIWindowScene?,
            visible: Bool,
            forcedDarkMode: Bool,
            preferredColorScheme: ColorScheme?,
            rootView: AnyView
        ) {
            desiredVisible = visible
            UIView.performWithoutAnimation {
                if !visible {
                    pendingRetry = false
                    if let win = overlayWindow, !win.isHidden {
                        win.isHidden = true
                        win.resignKey()
                        hostView.window?.makeKey()
                    }
                    return
                }

                guard let scene else {
                    if !pendingRetry {
                        pendingRetry = true
                        DispatchQueue.main.async { [weak self, weak hostView] in
                            guard let self, self.pendingRetry, self.desiredVisible else { return }
                            self.pendingRetry = false
                            if let hostView, let resolvedScene = hostView.window?.windowScene {
                                self.update(hostView: hostView, scene: resolvedScene, visible: true, forcedDarkMode: forcedDarkMode, preferredColorScheme: preferredColorScheme, rootView: rootView)
                            }
                        }
                    }
                    return
                }

                pendingRetry = false
                let targetStyle: UIUserInterfaceStyle
                if forcedDarkMode || preferredColorScheme == .dark {
                    targetStyle = .dark
                } else if preferredColorScheme == .light {
                    targetStyle = .light
                } else {
                    targetStyle = hostView.window?.overrideUserInterfaceStyle ?? .unspecified
                }
                if overlayWindow == nil || overlayWindow?.windowScene !== scene {
                    let win = UIWindow(windowScene: scene)
                    win.windowLevel = .alert + 1
                    win.isOpaque = true
                    win.overrideUserInterfaceStyle = targetStyle
                    win.backgroundColor = .systemBackground
                    let host = UIHostingController(rootView: rootView)
                    host.view.isOpaque = true
                    host.view.backgroundColor = .systemBackground
                    win.rootViewController = host
                    overlayWindow = win
                    hostingController = host
                } else {
                    overlayWindow?.overrideUserInterfaceStyle = targetStyle
                    overlayWindow?.isOpaque = true
                    overlayWindow?.backgroundColor = .systemBackground
                    hostingController?.view.isOpaque = true
                    hostingController?.view.backgroundColor = .systemBackground
                    hostingController?.rootView = rootView
                }

                if let win = overlayWindow {
                    if win.isHidden {
                        win.isHidden = false
                    }
                    // Keep scene-bound curtain visible without stealing key focus from another active scene.
                    if scene.activationState == .foregroundActive {
                        win.makeKeyAndVisible()
                    } else {
                        win.isHidden = false
                    }
                }
            }
        }
    }
}

private struct PrivacyCurtainView: View {
    var body: some View {
        VStack(spacing: 16) {
            BrandAppIconView(size: 56)
            Text("SubsTracker")
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("privacy_curtain")
    }
}
