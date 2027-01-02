import SwiftUI
import SubsTrackerCore

private struct LoginBrandHeader: View, Animatable {
    var collapse: CGFloat
    @State private var descriptionHeight: CGFloat = 0

    var animatableData: CGFloat {
        get { collapse }
        set { collapse = newValue }
    }

    var body: some View {
        let progress = min(1, max(0, collapse))
        let expanded = (1 - progress) * (1 - progress)
        let fadeEnd: CGFloat = 1.0 / 3.0
        let remaining = min(1, (1 - progress) / (1 - fadeEnd))

        VStack(spacing: 0) {
            BrandAppIconView(size: 40 + 16 * expanded)
                .padding(.bottom, 4 + 6 * expanded)
            Text("登录 SubsTracker")
                .font(.title3.weight(.bold))
                .accessibilityIdentifier("login_brand_title")

            // Once transparent, only empty space can move through the header.
            if progress < fadeEnd {
                Text("连接你的自托管实例，数据仅保存在本机与服务端之间")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        descriptionHeight = $0
                    }
                    .opacity(Double(1 - progress / fadeEnd))
                    .accessibilityIdentifier("login_brand_description")
                    .transition(.identity)
            } else {
                Color.clear
                    .frame(height: descriptionHeight * remaining * remaining)
                    .accessibilityHidden(true)
                    .transition(.identity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .allowsHitTesting(false)
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}

struct LoginView: View {
    @StateObject private var model = LoginModel()
    let profiles: [ServerProfile]
    let coordinator: SessionCoordinator
    let initialError: String?
    var preselectedServerID: String? = nil
    var showsCancel: Bool = false
    var cancelTitle: String = "取消"
    var onCancel: (() -> Void)?
    var onLoggedIn: (() -> Void)?

    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedField: Field?

    private enum Field {
        case url, alias, username, password
    }

    private var wideLogin: Bool {
        layoutMetrics.usesSplitShell && layoutMetrics.windowHeight >= 320 && !layoutMetrics.isAccessibilityCategory
    }

    private var brandHeader: some View {
        // A keyboard can reduce the available height below the pinned header threshold.
        // Keep the same compact state even when the header moves into the scrolling form.
        let compact = layoutMetrics.usesSplitShell && !layoutMetrics.isAccessibilityCategory
            && (focusedField != nil || layoutMetrics.windowHeight < 600)
        return LoginBrandHeader(collapse: compact ? 1 : 0)
            .animation(reduceMotion ? nil : .linear(duration: compact ? 0.15 : 0.18), value: compact)
            .transition(.identity)
    }

    private var loginButton: some View {
        Button(action: submitLogin) {
            if model.isSubmitting {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Text("登录").fontWeight(.semibold).frame(maxWidth: .infinity)
            }
        }
        .nativeAction(prominent: true)
        .controlSize(.large)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("login_submit_button")
    }

    var body: some View {
        ScrollViewReader { proxy in
            let form = Form {
                if !wideLogin {
                    Section {
                        brandHeader
                    }
                    .listRowBackground(Color.clear)
                }

                if !profiles.isEmpty {
                    Section("已保存实例") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(profiles) { profile in
                                    Button {
                                        model.selectProfile(profile)
                                        focusedField = .password
                                    } label: {
                                        Label(profile.name.isEmpty ? profile.hostDisplay : profile.name, systemImage: "server.rack")
                                            .font(.footnote.weight(.medium))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                    }
                                    .nativeAction()
                                    .disabled(model.isSubmitting)
                                    .accessibilityIdentifier("login_saved_\(profile.id)")
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("服务器与凭据") {
                    TextField("服务器地址（如 https://sub.example.com）", text: $model.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .url)
                        .onSubmit { focusedField = .alias }
                        .accessibilityIdentifier("login_url_field")

                    TextField("实例备注（可选）", text: $model.alias)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .alias)
                        .onSubmit { focusedField = .username }
                        .accessibilityIdentifier("login_alias_field")

                    TextField("用户名", text: $model.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .username)
                        .onSubmit { focusedField = .password }
                        .accessibilityIdentifier("login_username_field")

                    SecureField("密码", text: $model.password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focusedField, equals: .password)
                        .onSubmit { submitLogin() }
                        .accessibilityIdentifier("login_password_field")
                }

                if let error = model.errorMessage ?? initialError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("login_error_banner")
                    }
                    .id("login_error_anchor")
                }

                if !wideLogin {
                    Section {
                        loginButton
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .scrollIndicators(wideLogin ? .hidden : .automatic, axes: .vertical)
            .scrollDismissesKeyboard(.interactively)
            .clipped()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if wideLogin {
                    loginButton
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color(.systemGroupedBackground))
                }
            }

            VStack(spacing: 0) {
                if wideLogin {
                    brandHeader
                        .padding(.horizontal, 16)
                        .fixedSize(horizontal: false, vertical: true)
                        .clipped()
                }
                form
            }
            .centeredAdaptiveMaxWidth(layoutMetrics.loginFormMaxWidth)
            .frame(maxHeight: wideLogin ? (profiles.isEmpty ? 540 : 660) : .infinity)
            .frame(maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .onChange(of: model.errorMessage) { _, next in
                if next != nil {
                    withAnimation {
                        proxy.scrollTo("login_error_anchor", anchor: .center)
                    }
                }
            }
        }
        .navigationTitle(showsCancel ? (cancelTitle == "取消切换" ? "登录目标实例" : "新增实例") : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(showsCancel ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if showsCancel, let onCancel {
                    Button(cancelTitle, action: onCancel)
                        .accessibilityIdentifier("login_cancel_button")
                }
            }
        }
        .onAppear {
            applyPreselection()
        }
        .onChange(of: preselectedServerID) { _, _ in
            applyPreselection()
        }
    }

    private func applyPreselection() {
        if let targetID = preselectedServerID,
           let matched = profiles.first(where: { $0.id == targetID }) {
            model.selectProfile(matched)
        } else if model.baseURL.isEmpty, let first = profiles.first {
            model.selectProfile(first)
        }
    }

    private func submitLogin() {
        Task {
            await model.submit(coordinator: coordinator) {
                onLoggedIn?()
            }
        }
    }
}
