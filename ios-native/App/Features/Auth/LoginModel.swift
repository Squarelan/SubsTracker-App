import Foundation
import SubsTrackerCore

@MainActor
final class LoginModel: ObservableObject {
    @Published var baseURL: String = ""
    @Published var alias: String = ""
    @Published var username: String = "admin"
    @Published var password: String = ""
    @Published var isSubmitting: Bool = false
    @Published var errorMessage: String?

    func selectProfile(_ profile: ServerProfile) {
        guard !isSubmitting else { return }
        baseURL = profile.baseUrl
        alias = profile.name
        username = profile.username
        password = ""
        errorMessage = nil
    }

    func submit(coordinator: SessionCoordinator, onSuccess: @escaping () -> Void) async {
        guard !isSubmitting else { return }
        let normalized = ServerProfile.normalizeBaseUrl(baseURL)
        let probe = ServerProfile(id: "probe", name: alias, baseUrl: normalized, username: username)
        guard probe.isValidServerURL else {
            errorMessage = "请输入合法的服务器地址（如 https://sub.example.com）"
            return
        }
        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            errorMessage = "请完整填写用户名和密码"
            return
        }

        isSubmitting = true
        errorMessage = nil
        do {
            _ = try await coordinator.login(
                baseURL: normalized,
                username: username,
                password: password,
                alias: alias.isEmpty ? nil : alias
            )
            password = ""
            isSubmitting = false
            onSuccess()
        } catch {
            isSubmitting = false
            errorMessage = error.localizedDescription
        }
    }
}
