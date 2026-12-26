import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/lunar.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';

/// 公历 / 农历双模式三滚轮日期选择器。
///
/// 返回选定日历日对应的 UTC 日期（`DateTime.utc(year, month, day)`）。
Future<DateTime?> showLunarDatePickerSheet(
  BuildContext context, {
  required DateTime initialDate,
  bool initialLunarMode = false,
  String title = '选择日期',
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _LunarDatePickerSheet(
      initialDate: initialDate,
      initialLunarMode: initialLunarMode,
      title: title,
    ),
  );
}

class _LunarMonthItem {
  const _LunarMonthItem(this.month, this.isLeap, this.label);

  final int month;
  final bool isLeap;
  final String label;
}

class _LunarDatePickerSheet extends StatefulWidget {
  const _LunarDatePickerSheet({
    required this.initialDate,
    required this.initialLunarMode,
    required this.title,
  });

  final DateTime initialDate;
  final bool initialLunarMode;
  final String title;

  @override
  State<_LunarDatePickerSheet> createState() => _LunarDatePickerSheetState();
}

class _LunarDatePickerSheetState extends State<_LunarDatePickerSheet> {
  static const int _minYear = 1900;
  static const int _maxYear = 2100;

  late bool _isLunar;
  late int _solarYear;
  late int _solarMonth;
  late int _solarDay;

  late int _lunarYear;
  late int _lunarMonth;
  late bool _lunarIsLeap;
  late int _lunarDay;

  late FixedExtentScrollController _yearCtrl;
  late FixedExtentScrollController _monthCtrl;
  late FixedExtentScrollController _dayCtrl;

  @override
  void initState() {
    super.initState();
    _isLunar = widget.initialLunarMode;
    _solarYear = widget.initialDate.year.clamp(_minYear, _maxYear);
    _solarMonth = widget.initialDate.month;
    _solarDay = widget.initialDate.day;
    _syncSolarToLunar();
    _initControllers();
  }

  void _initControllers() {
    if (_isLunar) {
      final months = _lunarMonthsFor(_lunarYear);
      final mIdx = months
          .indexWhere((m) => m.month == _lunarMonth && m.isLeap == _lunarIsLeap)
          .clamp(0, months.length - 1);
      _yearCtrl = FixedExtentScrollController(initialItem: _lunarYear - _minYear);
      _monthCtrl = FixedExtentScrollController(initialItem: mIdx);
      _dayCtrl = FixedExtentScrollController(initialItem: _lunarDay - 1);
    } else {
      _yearCtrl = FixedExtentScrollController(initialItem: _solarYear - _minYear);
      _monthCtrl = FixedExtentScrollController(initialItem: _solarMonth - 1);
      _dayCtrl = FixedExtentScrollController(initialItem: _solarDay - 1);
    }
  }

  void _resetControllers() {
    _yearCtrl.dispose();
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    _initControllers();
  }

  @override
  void dispose() {
    _yearCtrl.dispose();
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    super.dispose();
  }

  int _daysInSolarMonth(int year, int month) {
    return DateTime.utc(year, month + 1, 0).day;
  }

  List<_LunarMonthItem> _lunarMonthsFor(int year) {
    final leap = LunarCalendar.leapMonth(year);
    final items = <_LunarMonthItem>[];
    for (var m = 1; m <= 12; m++) {
      items.add(_LunarMonthItem(m, false, '${LunarCalendar.months[m - 1]}月'));
      if (leap == m) {
        items.add(_LunarMonthItem(m, true, '闰${LunarCalendar.months[m - 1]}月'));
      }
    }
    return items;
  }

  int _lunarDaysCount(int year, int month, bool isLeap) {
    return isLeap
        ? LunarCalendar.leapDays(year)
        : LunarCalendar.monthDays(year, month);
  }

  void _syncSolarToLunar() {
    final l = LunarCalendar.solar2lunar(_solarYear, _solarMonth, _solarDay);
    if (l != null) {
      _lunarYear = l.year;
      _lunarMonth = l.month;
      _lunarIsLeap = l.isLeap;
      _lunarDay = l.day;
    } else {
      _lunarYear = _solarYear;
      _lunarMonth = 1;
      _lunarIsLeap = false;
      _lunarDay = 1;
    }
  }

  void _syncLunarToSolar() {
    final s = LunarCalendar.lunar2solar(
      year: _lunarYear,
      month: _lunarMonth,
      day: _lunarDay,
      isLeap: _lunarIsLeap,
    );
    if (s != null) {
      _solarYear = s.year;
      _solarMonth = s.month;
      _solarDay = s.day;
    }
  }

  void _switchMode(bool toLunar) {
    if (_isLunar == toLunar) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (toLunar) {
        _syncSolarToLunar();
      } else {
        _syncLunarToSolar();
      }
      _isLunar = toLunar;
      _resetControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final lunarPreview =
        LunarCalendar.solar2lunar(_solarYear, _solarMonth, _solarDay);
    final solarPreview =
        '${_solarYear.toString().padLeft(4, '0')}-${_solarMonth.toString().padLeft(2, '0')}-${_solarDay.toString().padLeft(2, '0')}';

    final lunarMonths = _lunarMonthsFor(_lunarYear);
    final maxDays = _isLunar
        ? _lunarDaysCount(_lunarYear, _lunarMonth, _lunarIsLeap)
        : _daysInSolarMonth(_solarYear, _solarMonth);

    return SafeArea(
      top: false,
      child: LiquidGlassSheet(
        maxWidth: 520,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  Expanded(
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final now = DateTime.now();
                      setState(() {
                        _solarYear = now.year.clamp(_minYear, _maxYear);
                        _solarMonth = now.month;
                        _solarDay = now.day;
                        _syncSolarToLunar();
                        _resetControllers();
                      });
                    },
                    child: const Text('今天'),
                  ),
                  TextButton(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop(
                        DateTime.utc(_solarYear, _solarMonth, _solarDay),
                      );
                    },
                    child: const Text('确定'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('公历')),
                  ButtonSegment(value: true, label: Text('农历')),
                ],
                selected: {_isLunar},
                onSelectionChanged: (sel) => _switchMode(sel.first),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: semantic.fill1,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '公历 $solarPreview  ·  农历 ${lunarPreview?.fullStr ?? '-'}（范围 1900–2100）',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: semantic.secondaryText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 190,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: ListWheelScrollView.useDelegate(
                            controller: _yearCtrl,
                            itemExtent: 40,
                            physics: const FixedExtentScrollPhysics(),
                            perspective: 0.003,
                            onSelectedItemChanged: (idx) {
                              HapticFeedback.selectionClick();
                              final y = _minYear + idx;
                              setState(() {
                                if (_isLunar) {
                                  _lunarYear = y;
                                  if (_lunarIsLeap &&
                                      LunarCalendar.leapMonth(y) != _lunarMonth) {
                                    _lunarIsLeap = false;
                                  }
                                  final maxD = _lunarDaysCount(
                                      _lunarYear, _lunarMonth, _lunarIsLeap);
                                  if (_lunarDay > maxD) _lunarDay = maxD;
                                  _syncLunarToSolar();
                                } else {
                                  _solarYear = y;
                                  final maxD =
                                      _daysInSolarMonth(_solarYear, _solarMonth);
                                  if (_solarDay > maxD) _solarDay = maxD;
                                  _syncSolarToLunar();
                                }
                              });
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: _maxYear - _minYear + 1,
                              builder: (_, idx) => Center(
                                child: Text(
                                  '${_minYear + idx}年',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: ListWheelScrollView.useDelegate(
                            controller: _monthCtrl,
                            itemExtent: 40,
                            physics: const FixedExtentScrollPhysics(),
                            perspective: 0.003,
                            onSelectedItemChanged: (idx) {
                              HapticFeedback.selectionClick();
                              setState(() {
                                if (_isLunar) {
                                  if (idx < 0 || idx >= lunarMonths.length) return;
                                  final item = lunarMonths[idx];
                                  _lunarMonth = item.month;
                                  _lunarIsLeap = item.isLeap;
                                  final maxD = _lunarDaysCount(
                                      _lunarYear, _lunarMonth, _lunarIsLeap);
                                  if (_lunarDay > maxD) _lunarDay = maxD;
                                  _syncLunarToSolar();
                                } else {
                                  _solarMonth = idx + 1;
                                  final maxD =
                                      _daysInSolarMonth(_solarYear, _solarMonth);
                                  if (_solarDay > maxD) _solarDay = maxD;
                                  _syncSolarToLunar();
                                }
                              });
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: _isLunar ? lunarMonths.length : 12,
                              builder: (_, idx) => Center(
                                child: Text(
                                  _isLunar
                                      ? lunarMonths[idx].label
                                      : '${idx + 1}月',
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: ListWheelScrollView.useDelegate(
                            controller: _dayCtrl,
                            itemExtent: 40,
                            physics: const FixedExtentScrollPhysics(),
                            perspective: 0.003,
                            onSelectedItemChanged: (idx) {
                              HapticFeedback.selectionClick();
                              setState(() {
                                if (_isLunar) {
                                  _lunarDay = (idx + 1).clamp(1, maxDays);
                                  _syncLunarToSolar();
                                } else {
                                  _solarDay = (idx + 1).clamp(1, maxDays);
                                  _syncSolarToLunar();
                                }
                              });
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: maxDays,
                              builder: (_, idx) => Center(
                                child: Text(
                                  _isLunar
                                      ? LunarCalendar.days[idx]
                                      : '${idx + 1}日',
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
