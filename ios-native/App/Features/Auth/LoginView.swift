import SwiftUI
import SubsTrackerCore

struct LoginView: View {
    @StateObject private var model = LoginModel()
    let profiles: [ServerProfile]
    let coordinator: SessionCoordinator
    let initialError: String?
    var showsCancel: Bool = false
    var onCancel: (() -> Void)?
    var onLoggedIn: (() -> Void)?

    @FocusState private var focusedField: Field?

    private enum Field {
        case url, alias, username, password
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    BrandAppIconView(size: 56)
                    Text("登录 SubsTracker")
                        .font(.title3.weight(.bold))
                    Text("连接你的自托管实例，数据仅保存在本机与服务端之间")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .listRowBackground(Color.clear)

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
                                .buttonStyle(.bordered)
                                .disabled(model.isSubmitting)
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

                TextField("实例备注（可选）", text: $model.alias)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .alias)
                    .onSubmit { focusedField = .username }

                TextField("用户名", text: $model.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .username)
                    .onSubmit { focusedField = .password }

                SecureField("密码", text: $model.password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .focused($focusedField, equals: .password)
                    .onSubmit { submitLogin() }
            }

            if let error = model.errorMessage ?? initialError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button(action: submitLogin) {
                    if model.isSubmitting {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("登录")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(model.isSubmitting)
                .accessibilityIdentifier("login_submit_button")
            }
        }
        .navigationTitle(showsCancel ? "新增实例" : "SubsTracker")
        .navigationBarTitleDisplayMode(showsCancel ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if showsCancel, let onCancel {
                    Button("取消", action: onCancel)
                }
            }
        }
        .onAppear {
            if model.baseURL.isEmpty, let first = profiles.first {
                model.selectProfile(first)
            }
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
