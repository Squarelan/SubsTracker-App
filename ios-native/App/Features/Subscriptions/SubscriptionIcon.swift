import SwiftUI
import UIKit
import SubsTrackerCore

enum IconSaveOutcome: Sendable {
    case saved(SubscriptionIconState)
    case conflict(SubscriptionIconState?, message: String)
    case failed(String)
}

struct SubscriptionIcon: Codable, Equatable, Sendable {
    var symbol: String?
    var color: Int?
    var character: String?

    static let colors: [Color] = SubscriptionIconContract.colors.map { spec in
        adaptiveColor(lightHex: spec.lightHex, darkHex: spec.darkHex)
    }

    static let colorNames: [String] = SubscriptionIconContract.colors.map(\.label)

    static let catalog: [(String, [String])] = SubscriptionIconContract.groupOrder.compactMap { groupID in
        let title = SubscriptionIconContract.groupLabels[groupID] ?? groupID
        let sfSymbols = SubscriptionIconContract.symbols.filter { $0.group == groupID }.map(\.sfSymbol)
        guard !sfSymbols.isEmpty else { return nil }
        return (title, sfSymbols)
    }

    init(symbol: String? = nil, color: Int? = nil, character: String? = nil) {
        self.symbol = symbol
        self.color = color
        self.character = character
    }

    init(preference: SubscriptionIconPreference) {
        let colorIdx = preference.color.flatMap { cid in
            SubscriptionIconContract.colors.firstIndex(where: { $0.id == cid })
        }
        switch preference.mode {
        case "character":
            self.symbol = nil
            self.color = colorIdx
            self.character = preference.value
        case "symbol":
            let sf = preference.value.map { SubscriptionIconContract.symbolSpec(id: $0).sfSymbol }
            self.symbol = sf
            self.color = colorIdx
            self.character = nil
        default:
            self.symbol = nil
            self.color = colorIdx
            self.character = nil
        }
    }

    func toPreference() -> SubscriptionIconPreference {
        let colorID: String? = color.flatMap { idx in
            SubscriptionIconContract.colorSpec(legacyIndex: idx)?.id
        }
        if let rawChar = character?.precomposedStringWithCanonicalMapping,
           !rawChar.isEmpty,
           SubscriptionIconContract.validateCharacter(rawChar) == nil {
            return .character(rawChar, color: colorID)
        }
        if let sf = symbol, let sid = SubscriptionIconContract.symbolID(forSFSymbol: sf) {
            return .symbol(sid, color: colorID)
        }
        return .auto(color: colorID)
    }

    static func automatic(_ values: String...) -> SubscriptionIcon {
        let resolved = SubscriptionIconContract.resolve(fields: values)
        let sf = SubscriptionIconContract.symbolSpec(id: resolved.value).sfSymbol
        let idx = SubscriptionIconContract.colors.firstIndex(where: { $0.id == resolved.color }) ?? 8
        return SubscriptionIcon(symbol: sf, color: idx)
    }

    static func key(_ server: String, _ id: String) -> String {
        LegacySubscriptionIconMigrator.legacyKey(serverID: server, subscriptionID: id)
    }

    static func load(_ server: String?, _ id: String?) -> SubscriptionIcon {
        guard let server, let id, let data = UserDefaults.standard.data(forKey: key(server, id)) else {
            return .init()
        }
        return decode(data)
    }

    static func loadLegacyRecord(_ server: String?, _ id: String?) -> LegacySubscriptionIconRecord? {
        guard let server, let id, let data = UserDefaults.standard.data(forKey: key(server, id)),
              let decoded = try? JSONDecoder().decode(LegacySubscriptionIconRecord.self, from: data) else {
            return nil
        }
        return decoded
    }

    static func decode(_ data: Data) -> SubscriptionIcon {
        (try? JSONDecoder().decode(SubscriptionIcon.self, from: data)) ?? .init()
    }

    func save(_ server: String, _ id: String) {
        let storageKey = Self.key(server, id)
        if self == SubscriptionIcon() {
            UserDefaults.standard.removeObject(forKey: storageKey)
        } else if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    static func adaptiveColor(lightHex: String, darkHex: String) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? darkHex : lightHex
            return uiColor(fromHex: hex)
        })
    }

    private static func uiColor(fromHex hex: String) -> UIColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            return .systemGray
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}

struct SubscriptionIconView: View {
    @EnvironmentObject private var iconStore: SubscriptionIconStore
    let subscription: Subscription
    let serverID: String?
    var overridePreference: SubscriptionIconPreference? = nil
    @AppStorage private var data: Data

    init(subscription: Subscription, serverID: String?, overridePreference: SubscriptionIconPreference? = nil) {
        self.subscription = subscription
        self.serverID = serverID
        self.overridePreference = overridePreference
        _data = AppStorage(wrappedValue: Data(), SubscriptionIcon.key(serverID ?? "", subscription.id))
    }

    private var effectiveChoice: SubscriptionIconPreference? {
        if let overridePreference {
            return overridePreference
        }
        let _ = iconStore.revisionTick
        if let synced = iconStore.effectiveState(serverID: serverID, subscription: subscription) {
            return synced.icon
        }
        if let legacy = try? JSONDecoder().decode(LegacySubscriptionIconRecord.self, from: data),
           let migrated = LegacySubscriptionIconMigrator.convert(legacy, remoteState: subscription.iconState) {
            return migrated.preference
        }
        return subscription.iconState?.icon
    }

    var body: some View {
        let resolved = SubscriptionIconContract.resolve(
            fields: [subscription.name, subscription.customType, subscription.category],
            choice: effectiveChoice
        )
        SubscriptionBadge(resolved: resolved)
            .saturation(subscription.isActive ? 1 : 0)
    }
}

struct SubscriptionBadge: View {
    let resolved: ResolvedSubscriptionIcon

    init(resolved: ResolvedSubscriptionIcon) {
        self.resolved = resolved
    }

    init(choice: SubscriptionIcon, automatic: SubscriptionIcon) {
        let idx = choice.color ?? automatic.color ?? 8
        let colorID = SubscriptionIconContract.colorSpec(legacyIndex: idx)?.id ?? SubscriptionIconContract.fallbackColor
        if let ch = choice.character, !ch.isEmpty {
            self.resolved = ResolvedSubscriptionIcon(mode: "character", value: ch, color: colorID)
        } else if let sf = choice.symbol ?? automatic.symbol,
                  let sid = SubscriptionIconContract.symbolID(forSFSymbol: sf) {
            self.resolved = ResolvedSubscriptionIcon(mode: "symbol", value: sid, color: colorID)
        } else {
            self.resolved = ResolvedSubscriptionIcon(
                mode: "symbol",
                value: SubscriptionIconContract.fallbackSymbol,
                color: colorID
            )
        }
    }

    var body: some View {
        let colorSpec = SubscriptionIconContract.colorSpec(id: resolved.color)
        let tint = SubscriptionIcon.adaptiveColor(lightHex: colorSpec.lightHex, darkHex: colorSpec.darkHex)
        if resolved.mode == "character" {
            Text(resolved.value)
                .font(.title3.bold())
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(tint, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        } else {
            let sf = SubscriptionIconContract.symbolSpec(id: resolved.value).sfSymbol
            SettingsGlyph(symbol: sf, color: tint, large: true)
        }
    }
}

struct SubscriptionIconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var preference: SubscriptionIconPreference
    @State private var charText: String
    @State private var charError: String?
    @State private var saveError: String?
    @State private var query = ""
    @State private var isSaving = false
    @State private var conflictServerState: SubscriptionIconState?
    @State private var conflictMessage: String?
    @State private var showingConflict = false

    let matchFields: [String]
    let apply: (SubscriptionIcon) -> Void
    let onSavePreference: ((SubscriptionIconPreference, Int?) async -> IconSaveOutcome)?
    let onAcceptServerConflict: ((SubscriptionIconState) -> Void)?

    init(
        choice: SubscriptionIcon,
        automatic: SubscriptionIcon,
        matchFields: [String] = [],
        initialPreference: SubscriptionIconPreference? = nil,
        apply: @escaping (SubscriptionIcon) -> Void,
        onSavePreference: ((SubscriptionIconPreference, Int?) async -> IconSaveOutcome)? = nil,
        onAcceptServerConflict: ((SubscriptionIconState) -> Void)? = nil
    ) {
        let resolvedPref = initialPreference ?? choice.toPreference()
        _preference = State(initialValue: resolvedPref)
        _charText = State(initialValue: resolvedPref.mode == "character" ? (resolvedPref.value ?? "") : "")
        self.matchFields = matchFields.isEmpty ? [automatic.symbol ?? ""] : matchFields
        self.apply = apply
        self.onSavePreference = onSavePreference
        self.onAcceptServerConflict = onAcceptServerConflict
    }

    private var previewResolved: ResolvedSubscriptionIcon {
        SubscriptionIconContract.resolve(fields: matchFields, choice: preference)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        SubscriptionBadge(resolved: previewResolved)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("实时预览")
                                .font(.subheadline.weight(.semibold))
                            Text("来源：\(preference.sourceLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("恢复自动") {
                            preference = .auto()
                            charText = ""
                            charError = nil
                            saveError = nil
                        }
                        .nativeAction()
                        .accessibilityIdentifier("icon_reset_auto")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        TextField("输入单个字符或 Emoji", text: Binding(
                            get: { charText },
                            set: { value in
                                charText = value
                                saveError = nil
                                if value.isEmpty {
                                    charError = nil
                                    if preference.mode == "character" {
                                        preference = .auto(color: preference.color)
                                    }
                                    return
                                }
                                let nfc = value.precomposedStringWithCanonicalMapping
                                if let err = SubscriptionIconContract.validateCharacter(nfc) {
                                    charError = err
                                } else {
                                    charError = nil
                                    preference = .character(nfc, color: preference.color)
                                }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("icon_char_field")

                        if let charError {
                            Text(charError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42))], spacing: 8) {
                        Button {
                            preference = SubscriptionIconPreference(
                                mode: preference.mode,
                                value: preference.value,
                                color: nil
                            )
                        } label: {
                            Text("自动")
                                .font(.caption2.weight(.semibold))
                                .frame(width: 38, height: 34)
                                .background(
                                    preference.color == nil ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill),
                                    in: Capsule()
                                )
                        }
                        .accessibilityLabel("自动配色")

                        ForEach(SubscriptionIconContract.colors, id: \.id) { spec in
                            let tint = SubscriptionIcon.adaptiveColor(lightHex: spec.lightHex, darkHex: spec.darkHex)
                            Button {
                                preference = SubscriptionIconPreference(
                                    mode: preference.mode,
                                    value: preference.value,
                                    color: spec.id
                                )
                            } label: {
                                Circle().fill(tint).frame(width: 32, height: 32)
                                    .overlay {
                                        if preference.color == spec.id {
                                            Image(systemName: "checkmark").foregroundStyle(.white)
                                        }
                                    }
                                    .frame(width: 42, height: 42)
                            }
                            .accessibilityLabel(spec.label)
                        }
                    }

                    ForEach(SubscriptionIconContract.groupOrder, id: \.self) { groupID in
                        let groupLabel = SubscriptionIconContract.groupLabels[groupID] ?? groupID
                        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
                        let matches = SubscriptionIconContract.symbols.filter { spec in
                            guard spec.group == groupID else { return false }
                            if trimmedQuery.isEmpty { return true }
                            return groupLabel.localizedCaseInsensitiveContains(trimmedQuery)
                                || groupID.localizedCaseInsensitiveContains(trimmedQuery)
                                || spec.label.localizedCaseInsensitiveContains(trimmedQuery)
                                || spec.id.localizedCaseInsensitiveContains(trimmedQuery)
                                || spec.sfSymbol.localizedCaseInsensitiveContains(trimmedQuery)
                        }
                        if !matches.isEmpty {
                            Text(groupLabel)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 10) {
                                ForEach(matches, id: \.id) { spec in
                                    let isSelected = preference.mode == "symbol" && preference.value == spec.id
                                    Button {
                                        charText = ""
                                        charError = nil
                                        saveError = nil
                                        preference = .symbol(spec.id, color: preference.color)
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: spec.sfSymbol)
                                                .font(.title3)
                                            Text(spec.label)
                                                .font(.caption2)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 56, height: 56)
                                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                                        .background(
                                            isSelected ? Color.accentColor : Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 12)
                                        )
                                    }
                                    .accessibilityLabel(spec.label)
                                    .accessibilityIdentifier("icon_choice_\(spec.id)")
                                }
                            }
                        }
                    }

                    if let saveError {
                        Text(saveError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding()
            }
            .navigationTitle("订阅图标")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索图标（中文/英文/分组）")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SystemToolbarAction(.cancel, "取消") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SystemToolbarAction(.confirm, "完成", busy: isSaving) {
                        commit(overrideRevision: nil)
                    }
                    .disabled(isSaving || (!charText.isEmpty && charError != nil))
                    .accessibilityIdentifier("icon_confirm")
                }
            }
            .alert("图标已被其他设备更新", isPresented: $showingConflict) {
                Button("采用服务器版本", role: .cancel) {
                    if let serverState = conflictServerState {
                        onAcceptServerConflict?(serverState)
                        apply(SubscriptionIcon(preference: serverState.icon))
                    }
                    dismiss()
                }
                if let serverState = conflictServerState {
                    Button("保留本机覆盖", role: .destructive) {
                        commit(overrideRevision: serverState.revision)
                    }
                }
            } message: {
                Text(conflictMessage ?? "请选择采用服务器最新版本，或保留本机修改覆盖。")
            }
        }
    }

    private func commit(overrideRevision: Int?) {
        if !charText.isEmpty, let charError {
            saveError = charError
            return
        }
        guard case .success(let validPref) = SubscriptionIconContract.validateJSONObject(preference.toJSONObject()) else {
            saveError = "图标参数无效"
            return
        }
        guard let onSavePreference else {
            apply(SubscriptionIcon(preference: validPref))
            dismiss()
            return
        }
        isSaving = true
        saveError = nil
        Task {
            let outcome = await onSavePreference(validPref, overrideRevision)
            isSaving = false
            switch outcome {
            case .saved(let state):
                apply(SubscriptionIcon(preference: state.icon))
                dismiss()
            case .conflict(let serverState, let message):
                conflictServerState = serverState
                conflictMessage = message
                showingConflict = true
            case .failed(let message):
                saveError = message
            }
        }
    }
}
