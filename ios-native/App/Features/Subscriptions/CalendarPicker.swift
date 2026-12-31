import SwiftUI
import SubsTrackerCore

/// S07: Date (Gregorian / 1900–2100 Lunar), subscriptionMode, period preset & endOfMonth section.
struct CalendarPeriodSection: View {
    @Binding var subscriptionMode: String
    @Binding var expiryAction: String?
    @Binding var periodValueText: String
    @Binding var periodUnit: String
    @Binding var useLunar: Bool
    @Binding var endOfMonth: Bool
    @Binding var startDateString: String?
    @Binding var expiryDateString: String

    let chooseStart: () -> Void
    let chooseExpiry: () -> Void

    private var isOnce: Bool { subscriptionMode == "once" }
    private var isLifetime: Bool { subscriptionMode == "lifetime" }
    private var isRecurring: Bool { !isOnce && !isLifetime }

    private var hasStartDate: Bool {
        startDateString != nil && !(startDateString?.isEmpty ?? true)
    }

    private var expiryLunarSummary: String? {
        guard let solar = SolarDate.parse(expiryDateString),
              let lunar = LunarCalendar.solar2lunar(year: solar.year, month: solar.month, day: solar.day) else {
            return nil
        }
        return lunar.fullStr
    }

    var body: some View {
        Section {
            Picker("订阅模式", selection: $subscriptionMode) {
                Text("循环").tag("cycle")
                Text("重置").tag("reset")
                Text("一次性").tag("once")
                Text("永久").tag("lifetime")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("editor_mode_picker")

            if isLifetime {
                Label("永久有效 · 仅计入实际支出，不参与月度或年度周期折算；保存时将清空到期日与提醒规则。", systemImage: "infinity")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if isOnce {
                Picker("过期处理", selection: Binding(
                    get: { expiryAction ?? "keep" },
                    set: { expiryAction = $0 }
                )) {
                    Text("自动删除（7 天内可恢复）").tag("delete")
                    Text("自动归档（永久保留历史）").tag("archive")
                    Text("保留记录（不自动移动）").tag("keep")
                }
                .accessibilityIdentifier("editor_once_expiry_action_picker")
            }

            if isRecurring {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        presetChip(label: "每月", value: "1", unit: "month")
                        presetChip(label: "每季", value: "3", unit: "month")
                        presetChip(label: "每半年", value: "6", unit: "month")
                        presetChip(label: "每年", value: "1", unit: "year")
                    }
                    .padding(.vertical, 2)
                }

                HStack {
                    Text("自定义周期")
                    Spacer()
                    TextField("1", text: $periodValueText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 68)
                        .accessibilityIdentifier("editor_period_value_field")
                    Picker("单位", selection: $periodUnit) {
                        Text("天").tag("day")
                        Text("月").tag("month")
                        Text("年").tag("year")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                Toggle("使用农历周期", isOn: Binding(
                    get: { useLunar },
                    set: { next in
                        useLunar = next
                        if next {
                            endOfMonth = false
                        }
                    }
                ))
                .accessibilityIdentifier("editor_lunar_toggle")

                Toggle("月末对齐", isOn: $endOfMonth)
                    .disabled(useLunar)
            }

            if !isLifetime {
                Button {
                    chooseExpiry()
                } label: {
                    HStack {
                        Text("到期日期")
                            .foregroundStyle(.primary)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(expiryDateString)
                                .foregroundStyle(.primary)
                                .monospacedDigit()
                            if isRecurring && useLunar, let lunar = expiryLunarSummary {
                                Text(lunar)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("editor_expiry_date_button")
            }

            Toggle("设置开始日期", isOn: Binding(
                get: { hasStartDate },
                set: { enabled in
                    if enabled {
                        if startDateString == nil || startDateString?.isEmpty == true {
                            startDateString = isLifetime ? CalendarDay.formatYYYYMMDD(Date(), timezone: "Asia/Shanghai") : expiryDateString
                        }
                    } else {
                        startDateString = nil
                    }
                }
            ))

            if hasStartDate {
                Button {
                    chooseStart()
                } label: {
                    HStack {
                        Text(isLifetime ? "购买日期" : "开始日期")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(startDateString ?? "")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        } header: {
            Text(isLifetime ? "订阅模式" : (isOnce ? "一次性与日期" : "日期与周期"))
        } footer: {
            if isOnce {
                Text("到期次日起按所选策略处理，历史实付始终保留。")
            } else if isRecurring && useLunar {
                Text("农历模式自动禁用月末对齐（保存为 false），支持 1900–2100 年与闰月。")
            }
        }
    }

    private func presetChip(label: String, value: String, unit: String) -> some View {
        let active = periodValueText == value && periodUnit == unit
        return Button(label) {
            periodValueText = value
            periodUnit = unit
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(active ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
        .foregroundStyle(active ? .white : .primary)
        .buttonStyle(.plain)
    }
}

struct DualCalendarSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @Binding var dateString: String

    @State private var isLunarMode: Bool
    @State private var solarDate: Date
    @State private var lunarYear: Int
    @State private var lunarMonth: Int
    @State private var lunarDay: Int
    @State private var isLeap: Bool
    @State private var validationMessage: String?

    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    init(title: String, dateString: Binding<String>, preferLunar: Bool) {
        self.title = title
        self._dateString = dateString
        self._isLunarMode = State(initialValue: preferLunar)

        let solar = SolarDate.parse(dateString.wrappedValue) ?? SolarDate(year: 2027, month: 1, day: 1)
        let utc = Self.utcCalendar.date(from: DateComponents(year: solar.year, month: solar.month, day: solar.day)) ?? Date()
        self._solarDate = State(initialValue: utc)

        let lunar = LunarCalendar.solar2lunar(year: solar.year, month: solar.month, day: solar.day)
        self._lunarYear = State(initialValue: lunar?.year ?? max(LunarCalendar.minYear, min(LunarCalendar.maxYear, solar.year)))
        self._lunarMonth = State(initialValue: lunar?.month ?? solar.month)
        self._lunarDay = State(initialValue: lunar?.day ?? solar.day)
        self._isLeap = State(initialValue: lunar?.isLeap ?? false)
    }

    private var leapMonthOfYear: Int {
        LunarCalendar.leapMonth(lunarYear)
    }

    private var maxDaysInLunarMonth: Int {
        let count = isLeap ? LunarCalendar.leapDays(lunarYear) : LunarCalendar.monthDays(lunarYear, lunarMonth)
        return max(1, count)
    }

    private var resolvedSolarFromLunar: SolarDate? {
        LunarCalendar.lunar2solar(year: lunarYear, month: lunarMonth, day: lunarDay, isLeap: isLeap)
    }

    var body: some View {
        let form = Form {
            Section {
                Picker("历法", selection: $isLunarMode) {
                    Text("公历").tag(false)
                    Text("农历").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: isLunarMode) { _, toLunar in
                    if toLunar {
                        syncLunarFromSolar()
                    } else {
                        syncSolarFromLunar()
                    }
                }
            }

            if isLunarMode {
                Section("农历日期（1900–2100）") {
                    Picker("年份", selection: $lunarYear) {
                        ForEach(LunarCalendar.minYear...LunarCalendar.maxYear, id: \.self) { y in
                            Text("\(y) 年").tag(y)
                        }
                    }
                    .onChange(of: lunarYear) { _, _ in normalizeLunar() }

                    Picker("月份", selection: $lunarMonth) {
                        ForEach(1...12, id: \.self) { m in
                            Text("\(LunarCalendar.months[m - 1])月").tag(m)
                        }
                    }
                    .onChange(of: lunarMonth) { _, _ in normalizeLunar() }

                    if leapMonthOfYear == lunarMonth {
                        Toggle("闰\(LunarCalendar.months[lunarMonth - 1])月", isOn: $isLeap)
                            .onChange(of: isLeap) { _, _ in normalizeLunar() }
                    }

                    Picker("日期", selection: $lunarDay) {
                        ForEach(1...maxDaysInLunarMonth, id: \.self) { d in
                            Text(LunarCalendar.days[d - 1]).tag(d)
                        }
                    }

                    if let solar = resolvedSolarFromLunar {
                        HStack {
                            Text("对应公历")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(solar.yyyyMMdd)
                                .monospacedDigit()
                        }
                    } else {
                        Text(validationMessage ?? "当前农历日期组合无效")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            } else {
                Section("公历日期") {
                    DatePicker("日期", selection: $solarDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.calendar, Self.utcCalendar)
                        .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.cancel, "取消") { dismiss() }
                    .accessibilityIdentifier("calendar_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                SystemToolbarAction(.confirm, "确定") {
                    if isLunarMode {
                        if let solar = resolvedSolarFromLunar {
                            dateString = solar.yyyyMMdd
                            dismiss()
                        } else {
                            validationMessage = "当前农历日期组合无效，请重新选择"
                        }
                    } else {
                        let c = Self.utcCalendar.dateComponents([.year, .month, .day], from: solarDate)
                        if let y = c.year, let m = c.month, let d = c.day {
                            dateString = SolarDate(year: y, month: m, day: d).yyyyMMdd
                        }
                        dismiss()
                    }
                }
                    .disabled(isLunarMode && resolvedSolarFromLunar == nil)
            }
        }

        NavigationStack { form }
    }

    private func normalizeLunar() {
        if leapMonthOfYear != lunarMonth {
            isLeap = false
        }
        let maxD = maxDaysInLunarMonth
        if lunarDay > maxD {
            lunarDay = maxD
        }
        validationMessage = nil
    }

    private func syncLunarFromSolar() {
        let c = Self.utcCalendar.dateComponents([.year, .month, .day], from: solarDate)
        guard let y = c.year, let m = c.month, let d = c.day,
              let lunar = LunarCalendar.solar2lunar(year: y, month: m, day: d) else {
            return
        }
        lunarYear = lunar.year
        lunarMonth = lunar.month
        isLeap = lunar.isLeap
        lunarDay = lunar.day
    }

    private func syncSolarFromLunar() {
        guard let solar = resolvedSolarFromLunar,
              let date = Self.utcCalendar.date(from: DateComponents(year: solar.year, month: solar.month, day: solar.day)) else {
            return
        }
        solarDate = date
    }
}
