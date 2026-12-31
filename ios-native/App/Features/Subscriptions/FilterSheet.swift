import SwiftUI
import SubsTrackerCore

struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss

    let snapshot: SubscriptionListSnapshot
    let activeQuery: String
    let initialFilter: SubscriptionFilterState
    let onApply: (SubscriptionFilterState) -> Void

    @State private var draft: SubscriptionFilterState

    init(
        snapshot: SubscriptionListSnapshot,
        activeQuery: String,
        initialFilter: SubscriptionFilterState,
        onApply: @escaping (SubscriptionFilterState) -> Void
    ) {
        self.snapshot = snapshot
        self.activeQuery = activeQuery
        self.initialFilter = initialFilter
        self.onApply = onApply
        self._draft = State(initialValue: initialFilter)
    }

    private var matchCount: Int {
        snapshot.filterAndSort(filter: draft, query: activeQuery).count
    }

    var body: some View {
        let form = Form {
            Section {
                Picker("排序方式", selection: $draft.sortOrder) {
                    Text("到期日最近").tag(SubscriptionSortOrder.expiryAsc)
                    Text("名称 A–Z").tag(SubscriptionSortOrder.nameAsc)
                    if snapshot.canSortByAmount {
                        if let code = snapshot.singleCurrencyCode {
                            Text("金额高到低（\(code)）").tag(SubscriptionSortOrder.amountDesc)
                        } else {
                            Text("金额高到低").tag(SubscriptionSortOrder.amountDesc)
                        }
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()

                if !snapshot.canSortByAmount {
                    Label("当前包含多种币种且无统一换算汇率，已禁用金额排序以免误导。", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("multi_currency_sort_notice")
                }
            } header: {
                Text("排序")
            }

            Section("订阅模式") {
                Picker("订阅模式", selection: $draft.mode) {
                    Text("全部模式").tag(String?.none)
                    Text("循环订阅").tag(String?.some("cycle"))
                    Text("到期重置").tag(String?.some("reset"))
                    Text("一次性").tag(String?.some("once"))
                    Text("永久买断").tag(String?.some("lifetime"))
                }
                .pickerStyle(.menu)
            }

            if !snapshot.categories.isEmpty {
                Section("分类") {
                    Picker("分类", selection: $draft.category) {
                        Text("全部分类").tag(String?.none)
                        ForEach(snapshot.categories, id: \.self) { category in
                            Text(category).tag(String?.some(category))
                        }
                    }
                    .pickerStyle(.inline)
                .labelsHidden()
                }
            }

            Section {
                Button("重置筛选") {
                    draft = SubscriptionFilterState(tab: initialFilter.tab)
                }
                .accessibilityIdentifier("filter_reset_button")
            } footer: {
                Text(activeQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "命中 \(matchCount) 项"
                     : "关键字「\(activeQuery)」· 命中 \(matchCount) 项")
            }
        }
        .navigationTitle("筛选与排序")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.cancel, "取消") { dismiss() }
                    .accessibilityIdentifier("filter_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("应用（\(matchCount)）") {
                    onApply(draft)
                    dismiss()
                }
                .font(.body.weight(.semibold))
                .accessibilityIdentifier("filter_apply_button")
                .nativeAction(prominent: true)
            }
        }

        NavigationStack { form }
    }
}
