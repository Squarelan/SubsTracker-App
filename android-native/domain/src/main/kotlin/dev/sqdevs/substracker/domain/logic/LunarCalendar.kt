package dev.sqdevs.substracker.domain.logic

import java.time.LocalDate
import java.time.temporal.ChronoUnit

data class LunarDate(val year: Int, val month: Int, val day: Int, val isLeap: Boolean, val fullText: String)
data class SolarDate(val year: Int, val month: Int, val day: Int) {
    override fun toString(): String = "%04d-%02d-%02d".format(year, month, day)
}

/** 1900–2100 Chinese lunar calendar conversion (same table/algorithms as R2). */
object LunarCalendar {
    private val lunarInfo = longArrayOf(0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, 0x16554, 0x056a0, 0x09ad0, 0x055d2, 0x04ae0, 0x0a5b6, 0x0a4d0, 0x0d250, 0x1d255, 0x0b540, 0x0d6a0, 0x0ada2, 0x095b0, 0x14977, 0x04970, 0x0a4b0, 0x0b4b5, 0x06a50, 0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970, 0x06566, 0x0d4a0, 0x0ea50, 0x06e95, 0x05ad0, 0x02b60, 0x186e3, 0x092e0, 0x1c8d7, 0x0c950, 0x0d4a0, 0x1d8a6, 0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, 0x0a950, 0x0b557, 0x06ca0, 0x0b550, 0x15355, 0x04da0, 0x0a5b0, 0x14573, 0x052b0, 0x0a9a8, 0x0e950, 0x06aa0, 0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, 0x0f263, 0x0d950, 0x05b57, 0x056a0, 0x096d0, 0x04dd5, 0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, 0x0b6a0, 0x195a6, 0x095b0, 0x049b0, 0x0a974, 0x0a4b0, 0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570, 0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, 0x055c0, 0x0ab60, 0x096d5, 0x092e0, 0x0c960, 0x0d954, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5, 0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930, 0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530, 0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, 0x0d520, 0x0dd45, 0x0b5a0, 0x056d0, 0x055b2, 0x049b0, 0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0, 0x14b63, 0x09370, 0x14a38, 0x04970, 0x064b0, 0x168a6, 0x0ea50, 0x1a978, 0x16aa0, 0x0a6c0, 0x0aa60, 0x16d63, 0x0d260, 0x0d950, 0x0d554, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5, 0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930, 0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530, 0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x1a4bb, 0x0a4d0, 0x0d0b0, 0x0d250)
    private val gan = listOf("甲","乙","丙","丁","戊","己","庚","辛","壬","癸")
    private val zhi = listOf("子","丑","寅","卯","辰","巳","午","未","申","酉","戌","亥")
    private val months = listOf("正","二","三","四","五","六","七","八","九","十","冬","腊")
    private val days = listOf("初一","初二","初三","初四","初五","初六","初七","初八","初九","初十","十一","十二","十三","十四","十五","十六","十七","十八","十九","二十","廿一","廿二","廿三","廿四","廿五","廿六","廿七","廿八","廿九","三十")

    fun leapMonth(year: Int): Int = if (year !in 1900..2100) 0 else (lunarInfo[year - 1900] and 0xfL).toInt()
    fun leapDays(year: Int): Int = if (leapMonth(year) != 0) (if ((lunarInfo[year - 1900] and 0x10000L) != 0L) 30 else 29) else 0
    fun monthDays(year: Int, month: Int): Int = if (year !in 1900..2100 || month !in 1..12) 0 else (if ((lunarInfo[year - 1900] and (0x10000L shr month)) != 0L) 30 else 29)
    fun lunarYearDays(year: Int): Int {
        var sum = 348
        var i = 0x8000L
        while (i > 0x8L) { sum += if ((lunarInfo[year - 1900] and i) != 0L) 1 else 0; i = i shr 1 }
        return sum + leapDays(year)
    }

    fun solarToLunar(year: Int, month: Int, day: Int): LunarDate? {
        if (year !in 1900..2100) return null
        val base = LocalDate.of(1900, 1, 31)
        val target = runCatching { LocalDate.of(year, month, day) }.getOrNull() ?: return null
        var offset = ChronoUnit.DAYS.between(base, target).toInt()
        var temp = 0
        var lunarYear = 1900
        while (lunarYear < 2101 && offset > 0) { temp = lunarYearDays(lunarYear); offset -= temp; lunarYear++ }
        if (offset < 0) { offset += temp; lunarYear-- }
        var lunarMonth = 1
        val leap = leapMonth(lunarYear)
        var isLeap = false
        while (lunarMonth < 13 && offset > 0) {
            if (leap > 0 && lunarMonth == leap + 1 && !isLeap) { lunarMonth--; isLeap = true; temp = leapDays(lunarYear) }
            else temp = monthDays(lunarYear, lunarMonth)
            if (isLeap && lunarMonth == leap + 1) isLeap = false
            offset -= temp
            lunarMonth++
        }
        if (offset == 0 && leap > 0 && lunarMonth == leap + 1) {
            if (isLeap) isLeap = false else { isLeap = true; lunarMonth-- }
        }
        if (offset < 0) { offset += temp; lunarMonth-- }
        val lunarDay = offset + 1
        if (lunarYear !in 1900..2100 || lunarMonth !in 1..12 || lunarDay !in 1..30) return null
        val ganIndex = ((lunarYear - 4) % 10 + 10) % 10
        val zhiIndex = ((lunarYear - 4) % 12 + 12) % 12
        val yearStr = "${gan[ganIndex]}${zhi[zhiIndex]}年"
        val monthStr = "${if (isLeap) "闰" else ""}${months[lunarMonth - 1]}月"
        val dayStr = days[lunarDay - 1]
        return LunarDate(lunarYear, lunarMonth, lunarDay, isLeap, "$yearStr$monthStr$dayStr")
    }

    fun lunarToSolar(year: Int, month: Int, day: Int, isLeap: Boolean = false): SolarDate? {
        if (year !in 1900..2100 || month !in 1..12 || day !in 1..30) return null
        val maxDay = if (isLeap) leapDays(year) else monthDays(year, month)
        if (isLeap && leapMonth(year) != month) return null
        if (day > maxDay) return null
        var offset = 0
        for (y in 1900 until year) offset += lunarYearDays(y)
        val leap = leapMonth(year)
        for (m in 1 until month) { offset += monthDays(year, m); if (leap == m) offset += leapDays(year) }
        if (isLeap) offset += monthDays(year, month)
        offset += day - 1
        val target = LocalDate.of(1900, 1, 31).plusDays(offset.toLong())
        return SolarDate(target.year, target.monthValue, target.dayOfMonth)
    }

    fun addLunarPeriod(lunar: LunarDate, periodValue: Int, periodUnit: String): LunarDate? {
        var year = lunar.year; var month = lunar.month; var isLeap = lunar.isLeap
        when (periodUnit) {
            "year" -> { year += periodValue; isLeap = isLeap && leapMonth(year) == month }
            "month" -> { val total = (year - 1900) * 12 + (month - 1) + periodValue; year = total / 12 + 1900; month = total % 12 + 1; isLeap = isLeap && leapMonth(year) == month }
            "day" -> { val solar = lunarToSolar(lunar.year, lunar.month, lunar.day, lunar.isLeap) ?: return null; val next = LocalDate.of(solar.year, solar.month, solar.day).plusDays(periodValue.toLong()); return solarToLunar(next.year, next.monthValue, next.dayOfMonth) }
        }
        if (year !in 1900..2100) return null
        val maxDay = if (isLeap) leapDays(year) else monthDays(year, month)
        var targetDay = minOf(lunar.day, maxDay)
        while (targetDay > 0) {
            val solar = lunarToSolar(year, month, targetDay, isLeap)
            if (solar != null) return solarToLunar(solar.year, solar.month, solar.day)
            targetDay--
        }
        return null
    }
}
