import SwiftUI
import SubsTrackerCore

struct SubscriptionIcon: Codable, Equatable {
    var symbol: String?
    var color: Int?
    var character: String?

    static let colors: [Color] = [.blue, .indigo, .purple, .pink, .red, .orange, .green, .teal, .gray, .black]
    static let colorNames = ["蓝", "靛蓝", "紫", "粉", "红", "橙", "绿", "青", "灰", "黑"]
    static let catalog: [(String, [String])] = [
        ("影音 音乐 娱乐", ["play.fill", "tv.fill", "film.fill", "headphones", "music.note", "gamecontroller.fill"]),
        ("网络 云服务 存储", ["icloud.fill", "globe", "server.rack", "externaldrive.fill", "wifi", "network"]),
        ("工作 开发 AI", ["briefcase.fill", "chevron.left.forwardslash.chevron.right", "sparkles", "cpu", "terminal.fill", "square.grid.2x2.fill"]),
        ("阅读 学习 设计", ["book.fill", "graduationcap.fill", "newspaper.fill", "pencil", "paintpalette.fill", "camera.fill"]),
        ("通讯 社交 安全", ["message.fill", "paperplane.fill", "envelope.fill", "phone.fill", "lock.fill", "key.fill"]),
        ("生活 出行 支付", ["creditcard.fill", "cart.fill", "house.fill", "car.fill", "airplane", "heart.fill"])
    ]
    private static let rules: [([String], String, Int)] = [
        (["spotify", "music", "音乐", "网易云"], "music.note", 6),
        (["netflix", "youtube", "emby", "plex", "disney+", "bilibili", "影音", "视频", "流媒体", "娱乐", "video"], "play.fill", 4),
        (["github", "gitlab", "开发"], "chevron.left.forwardslash.chevron.right", 9),
        (["chatgpt", "claude", "gemini", "人工智能"], "sparkles", 1),
        (["telegram", "电报"], "paperplane.fill", 0),
        (["vpn", "域名", "网络", "domain", "cloudflare"], "globe", 7),
        (["云", "cloud", "存储", "服务器", "vps", "drive", "dropbox"], "icloud.fill", 0),
        (["阅读", "学习", "教育", "book", "kindle"], "book.fill", 5),
        (["工具", "软件"], "square.grid.2x2.fill", 1),
        (["社交", "通讯"], "message.fill", 6)
    ]

    static func automatic(_ values: String...) -> SubscriptionIcon {
        for value in values {
            let text = value.lowercased()
            if text.split(whereSeparator: { !$0.isLetter }).contains("ai") {
                return SubscriptionIcon(symbol: "sparkles", color: 1)
            }
            if let match = rules.first(where: { rule in rule.0.contains(where: { text.contains($0) }) }) {
                return SubscriptionIcon(symbol: match.1, color: match.2)
            }
        }
        return SubscriptionIcon(symbol: "creditcard.fill", color: 8)
    }

    static func key(_ server: String, _ id: String) -> String {
        "subscription.icon.v1.\(server.utf8.count):\(server):\(id)"
    }

    static func load(_ server: String?, _ id: String?) -> SubscriptionIcon {
        guard let server, let id, let data = UserDefaults.standard.data(forKey: key(server, id)) else { return .init() }
        return decode(data)
    }

    static func decode(_ data: Data) -> SubscriptionIcon {
        (try? JSONDecoder().decode(SubscriptionIcon.self, from: data)) ?? .init()
    }

    func save(_ server: String, _ id: String) {
        let key = Self.key(server, id)
        if self == SubscriptionIcon() {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct SubscriptionIconView: View {
    let subscription: Subscription
    @AppStorage private var data: Data

    init(subscription: Subscription, serverID: String?) {
        self.subscription = subscription
        _data = AppStorage(wrappedValue: Data(), SubscriptionIcon.key(serverID ?? "", subscription.id))
    }

    var body: some View {
        SubscriptionBadge(choice: SubscriptionIcon.decode(data), automatic: .automatic(subscription.name, subscription.customType, subscription.category))
            .saturation(subscription.isActive ? 1 : 0)
    }
}

struct SubscriptionBadge: View {
    let choice: SubscriptionIcon
    let automatic: SubscriptionIcon

    var body: some View {
        let index = choice.color ?? automatic.color ?? 8
        let tint = SubscriptionIcon.colors.indices.contains(index) ? SubscriptionIcon.colors[index] : .gray
        if let character = choice.character, !character.isEmpty {
            Text(character).font(.title3.bold()).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(tint, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        } else {
            SettingsGlyph(symbol: choice.symbol ?? automatic.symbol ?? "creditcard.fill", color: tint, large: true)
        }
    }
}

struct SubscriptionIconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var choice: SubscriptionIcon
    @State private var query = ""
    let automatic: SubscriptionIcon
    let apply: (SubscriptionIcon) -> Void

    init(choice: SubscriptionIcon, automatic: SubscriptionIcon, apply: @escaping (SubscriptionIcon) -> Void) {
        _choice = State(initialValue: choice)
        self.automatic = automatic
        self.apply = apply
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        SubscriptionBadge(choice: choice, automatic: automatic)
                        TextField("输入一个字或表情", text: Binding(
                            get: { choice.character ?? "" },
                            set: { value in
                                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                                choice.character = trimmed.last.map { String($0) }
                                choice.symbol = nil
                            }))
                        Button("自动") { choice = SubscriptionIcon() }
                            .nativeAction()
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                        ForEach(SubscriptionIcon.colors.indices, id: \.self) { i in
                            Button {
                                choice.color = i
                            } label: {
                                Circle().fill(SubscriptionIcon.colors[i]).frame(width: 32, height: 32)
                                    .overlay { if choice.color == i { Image(systemName: "checkmark").foregroundStyle(.white) } }
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(SubscriptionIcon.colorNames[i])
                        }
                    }
                    ForEach(SubscriptionIcon.catalog.indices, id: \.self) { i in
                        let group = SubscriptionIcon.catalog[i]
                        let matches = group.1.filter { query.isEmpty || group.0.localizedCaseInsensitiveContains(query) || $0.localizedCaseInsensitiveContains(query) }
                        if !matches.isEmpty {
                            Text(group.0).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))], spacing: 9) {
                                ForEach(matches, id: \.self) { symbol in
                                    Button {
                                        choice.symbol = symbol
                                        choice.character = nil
                                    } label: {
                                        Image(systemName: symbol).font(.title3)
                                            .frame(width: 46, height: 46)
                                            .foregroundStyle(choice.symbol == symbol ? Color.white : Color.primary)
                                            .background(choice.symbol == symbol ? Color.accentColor : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .accessibilityIdentifier("icon_choice_" + symbol)
                                }
                            }
                        }
                    }
                }.padding()
            }
            .navigationTitle("订阅图标")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索分类或符号名")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SystemToolbarAction(.cancel, "取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    SystemToolbarAction(.confirm, "完成") { apply(choice); dismiss() }
                        .accessibilityIdentifier("icon_confirm")
                }
            }
        }
    }
}
