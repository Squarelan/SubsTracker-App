import Foundation

public struct LunarDate: Equatable, Hashable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int
    public let isLeap: Bool
    public let yearStr: String
    public let monthStr: String
    public let dayStr: String
    public let fullStr: String

    public init(
        year: Int,
        month: Int,
        day: Int,
        isLeap: Bool,
        yearStr: String,
        monthStr: String,
        dayStr: String,
        fullStr: String
    ) {
        self.year = year
        self.month = month
        self.day = day
        self.isLeap = isLeap
        self.yearStr = yearStr
        self.monthStr = monthStr
        self.dayStr = dayStr
        self.fullStr = fullStr
    }
}

public struct SolarDate: Equatable, Hashable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public var yyyyMMdd: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func parse(_ raw: String) -> SolarDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let datePart = trimmed.split(separator: "T").first.map(String.init) ?? trimmed
        let parts = datePart.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1...12).contains(m),
              (1...31).contains(d) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        let check = cal.dateComponents([.year, .month, .day], from: date)
        guard check.year == y, check.month == m, check.day == d else { return nil }
        return SolarDate(year: y, month: m, day: d)
    }
}

/// 1900–2100 lunar conversion & period arithmetic (1:1 port of `lib/core/domain/lunar.dart`).
public enum LunarCalendar {
    public static let minYear = 1900
    public static let maxYear = 2100

    public static let lunarInfo: [Int] = [
        0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, 0x16554, 0x056a0, 0x09ad0, 0x055d2,
        0x04ae0, 0x0a5b6, 0x0a4d0, 0x0d250, 0x1d255, 0x0b540, 0x0d6a0, 0x0ada2, 0x095b0, 0x14977,
        0x04970, 0x0a4b0, 0x0b4b5, 0x06a50, 0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970,
        0x06566, 0x0d4a0, 0x0ea50, 0x06e95, 0x05ad0, 0x02b60, 0x186e3, 0x092e0, 0x1c8d7, 0x0c950,
        0x0d4a0, 0x1d8a6, 0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, 0x0a950, 0x0b557,
        0x06ca0, 0x0b550, 0x15355, 0x04da0, 0x0a5b0, 0x14573, 0x052b0, 0x0a9a8, 0x0e950, 0x06aa0,
        0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, 0x0f263, 0x0d950, 0x05b57, 0x056a0,
        0x096d0, 0x04dd5, 0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, 0x0b6a0, 0x195a6,
        0x095b0, 0x049b0, 0x0a974, 0x0a4b0, 0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570,
        0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, 0x055c0, 0x0ab60, 0x096d5, 0x092e0,
        0x0c960, 0x0d954, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5,
        0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930,
        0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530,
        0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, 0x0d520, 0x0dd45,
        0x0b5a0, 0x056d0, 0x055b2, 0x049b0, 0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0,
        0x14b63, 0x09370, 0x14a38, 0x04970, 0x064b0, 0x168a6, 0x0ea50, 0x1a978, 0x16aa0, 0x0a6c0,
        0x0aa60, 0x16d63, 0x0d260, 0x0d950, 0x0d554, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7,
        0x025d0, 0x092d0, 0x0cab5, 0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0,
        0x15176, 0x052b0, 0x0a930, 0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0,
        0x0d260, 0x0ea65, 0x0d530, 0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x1a4bb, 0x0a4d0, 0x0d0b0,
        0x0d250,
    ]

    public static let gan = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
    public static let zhi = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
    public static let months = ["正", "二", "三", "四", "五", "六", "七", "八", "九", "十", "冬", "腊"]
    public static let days = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十",
    ]

    public static func leapMonth(_ year: Int) -> Int {
        guard year >= minYear && year <= maxYear else { return 0 }
        return lunarInfo[year - minYear] & 0xf
    }

    public static func leapDays(_ year: Int) -> Int {
        guard leapMonth(year) != 0 else { return 0 }
        return (lunarInfo[year - minYear] & 0x10000) != 0 ? 30 : 29
    }

    public static func monthDays(_ year: Int, _ month: Int) -> Int {
        guard year >= minYear && year <= maxYear && month >= 1 && month <= 12 else { return 0 }
        return (lunarInfo[year - minYear] & (0x10000 >> month)) != 0 ? 30 : 29
    }

    public static func lunarYearDays(_ year: Int) -> Int {
        guard year >= minYear && year <= maxYear else { return 0 }
        var sum = 348
        var mask = 0x8000
        while mask > 0x8 {
            sum += (lunarInfo[year - minYear] & mask) != 0 ? 1 : 0
            mask >>= 1
        }
        return sum + leapDays(year)
    }

    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    public static func solar2lunar(year: Int, month: Int, day: Int) -> LunarDate? {
        guard year >= minYear && year <= maxYear else { return nil }
        let cal = utcCalendar
        guard let base = cal.date(from: DateComponents(year: 1900, month: 1, day: 31)),
              let obj = cal.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        let check = cal.dateComponents([.year, .month, .day], from: obj)
        guard check.year == year, check.month == month, check.day == day else { return nil }

        var offset = Int((obj.timeIntervalSince(base) / 86_400.0).rounded())
        guard offset >= 0 else { return nil }

        var temp = 0
        var lunarYear = 1900
        while lunarYear < 2101 && offset > 0 {
            temp = lunarYearDays(lunarYear)
            offset -= temp
            if offset >= 0 {
                lunarYear += 1
            } else {
                offset += temp
                break
            }
        }
        if lunarYear > maxYear { return nil }

        let leap = leapMonth(lunarYear)
        var isLeap = false
        var lunarMonth = 1
        while lunarMonth < 13 && offset > 0 {
            if leap > 0 && lunarMonth == (leap + 1) && !isLeap {
                lunarMonth -= 1
                isLeap = true
                temp = leapDays(lunarYear)
            } else {
                temp = monthDays(lunarYear, lunarMonth)
            }
            if isLeap && lunarMonth == (leap + 1) {
                isLeap = false
            }
            offset -= temp
            if offset >= 0 {
                lunarMonth += 1
            } else {
                offset += temp
                break
            }
        }

        if offset == 0 && leap > 0 && lunarMonth == leap + 1 {
            if isLeap {
                isLeap = false
            } else {
                isLeap = true
                lunarMonth -= 1
            }
        }

        let lunarDay = offset + 1
        guard (minYear...maxYear).contains(lunarYear),
              (1...12).contains(lunarMonth),
              (1...30).contains(lunarDay) else {
            return nil
        }

        let ganIndex = ((lunarYear - 4) % 10 + 10) % 10
        let zhiIndex = ((lunarYear - 4) % 12 + 12) % 12
        let yearStr = "\(gan[ganIndex])\(zhi[zhiIndex])年"
        let monthStr = "\(isLeap ? "闰" : "")\(months[lunarMonth - 1])月"
        let dayStr = days[lunarDay - 1]
        return LunarDate(
            year: lunarYear,
            month: lunarMonth,
            day: lunarDay,
            isLeap: isLeap,
            yearStr: yearStr,
            monthStr: monthStr,
            dayStr: dayStr,
            fullStr: "\(yearStr)\(monthStr)\(dayStr)"
        )
    }

    public static func lunar2solar(year: Int, month: Int, day: Int, isLeap: Bool = false) -> SolarDate? {
        guard (minYear...maxYear).contains(year),
              (1...12).contains(month),
              (1...30).contains(day) else {
            return nil
        }
        if isLeap && leapMonth(year) != month { return nil }
        let maxDay = isLeap ? leapDays(year) : monthDays(year, month)
        guard day <= maxDay else { return nil }

        var offset = 0
        for y in minYear..<year {
            offset += lunarYearDays(y)
        }
        let leap = leapMonth(year)
        for m in 1..<month {
            offset += monthDays(year, m)
            if leap == m {
                offset += leapDays(year)
            }
        }
        if isLeap {
            offset += monthDays(year, month)
        }
        offset += (day - 1)

        let cal = utcCalendar
        guard let base = cal.date(from: DateComponents(year: 1900, month: 1, day: 31)),
              let target = cal.date(byAdding: .day, value: offset, to: base) else {
            return nil
        }
        let comps = cal.dateComponents([.year, .month, .day], from: target)
        guard let ty = comps.year, let tm = comps.month, let td = comps.day else { return nil }
        return SolarDate(year: ty, month: tm, day: td)
    }

    public static func addLunarPeriod(_ lunar: LunarDate, value: Int, unit: String) -> LunarDate? {
        var year = lunar.year
        var month = lunar.month
        var day = lunar.day
        var isLeap = lunar.isLeap

        if unit == "year" {
            year += value
            isLeap = isLeap && leapMonth(year) == month
        } else if unit == "month" {
            let totalMonths = (year - minYear) * 12 + (month - 1) + value
            year = (totalMonths / 12) + minYear
            month = (totalMonths % 12) + 1
            isLeap = isLeap && leapMonth(year) == month
        } else if unit == "day" {
            guard let solar = lunar2solar(year: lunar.year, month: lunar.month, day: lunar.day, isLeap: lunar.isLeap) else {
                return nil
            }
            let cal = utcCalendar
            guard let base = cal.date(from: DateComponents(year: solar.year, month: solar.month, day: solar.day)),
                  let next = cal.date(byAdding: .day, value: value, to: base) else {
                return nil
            }
            let c = cal.dateComponents([.year, .month, .day], from: next)
            guard let ny = c.year, let nm = c.month, let nd = c.day else { return nil }
            return solar2lunar(year: ny, month: nm, day: nd)
        }

        guard (minYear...maxYear).contains(year) else { return nil }
        let maxDay = isLeap ? leapDays(year) : monthDays(year, month)
        var targetDay = min(day, maxDay)
        while targetDay > 0 {
            if let solar = lunar2solar(year: year, month: month, day: targetDay, isLeap: isLeap) {
                return solar2lunar(year: solar.year, month: solar.month, day: solar.day)
            }
            targetDay -= 1
        }
        return nil
    }
}
