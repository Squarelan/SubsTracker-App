import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/domain/date_utils.dart';
import '../../../core/domain/schedule_preview.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_action.dart';

/// 规范化允许发送时段：
/// - 保留 `*` / `ALL` 通配符不擅自展开；
/// - `HH:MM` 与 `HH` 按分钟精度去重并升序排列。
List<String> normalizeTimeSlots(List<String> rawSlots) {
  var hasWildcard = false;
  final minutesMap = <int, String>{};
  for (final raw in rawSlots) {
    final item = raw.trim().replaceAll('：', ':');
    if (item.isEmpty) continue;
    if (item == '*' || item.toUpperCase() == 'ALL') {
      hasWildcard = true;
      continue;
    }
    final hm = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(item);
    if (hm != null) {
      final h = int.parse(hm.group(1)!).clamp(0, 23);
      final m = int.parse(hm.group(2)!).clamp(0, 59);
      final total = h * 60 + m;
      minutesMap[total] =
          '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      continue;
    }
    if (RegExp(r'^\d{1,2}$').hasMatch(item)) {
      final h = int.parse(item).clamp(0, 23);
      final total = h * 60;
      minutesMap[total] = '${h.toString().padLeft(2, '0')}:00';
    }
  }
  if (hasWildcard) return const ['*'];
  final keys = minutesMap.keys.toList()..sort();
  return [for (final k in keys) minutesMap[k]!];
}

/// X17：分钟级发送时段与服务器当地时间预览编辑器。
class TimeSlotEditor extends StatelessWidget {
  const TimeSlotEditor({
    super.key,
    required this.slots,
    required this.timezone,
    required this.onAddSlot,
    required this.onRemoveSlot,
    this.onClearWildcard,
    this.nowUtc,
  });

  final List<String> slots;
  final String timezone;
  final VoidCallback onAddSlot;
  final ValueChanged<String> onRemoveSlot;
  final VoidCallback? onClearWildcard;
  final DateTime? nowUtc;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final refNow = (nowUtc ?? DateTime.now()).toUtc();
    final isWildcard =
        slots.any((s) => s.trim() == '*' || s.trim().toUpperCase() == 'ALL');
    final displaySlots = isWildcard ? const ['*'] : normalizeTimeSlots(slots);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '允许发送的时间点（精确到分钟）',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            GlassCapsuleButton(
              key: const Key('add_time_slot_button'),
              icon: Icons.add_rounded,
              label: '添加',
              tone: GlassActionTone.neutral,
              size: GlassCapsuleSize.toolbar,
              onPressed: onAddSlot,
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (displaySlots.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: semantic.fill1,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: semantic.border),
            ),
            child: Text(
              '未设置固定时段（空列表）：服务端按每整点 (:00) 检查；本地提醒在默认时段（09:00）触发。',
              style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
            ),
          )
        else if (isWildcard)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: semantic.fill1,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: semantic.border),
            ),
            child: Row(
              children: [
                Icon(Icons.all_inclusive_rounded,
                    size: 18, color: semantic.secondaryText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '当前为通配符（*）：允许每个整点 (:00) 触发。不会在未编辑时自动改为固定时段。',
                    style:
                        TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                  ),
                ),
                if (onClearWildcard != null)
                  TextButton(
                    onPressed: onClearWildcard,
                    child: const Text('改为指定'),
                  ),
              ],
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: displaySlots.map((slot) {
              return InputChip(
                key: Key('time_slot_$slot'),
                label: Text(
                  slot,
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                onDeleted: () {
                  HapticFeedback.selectionClick();
                  onRemoveSlot(slot);
                },
              );
            }).toList(),
          ),
        const SizedBox(height: 12),
        SchedulePreviewCard(
          slots: displaySlots,
          timezone: timezone,
          nowUtc: refNow,
        ),
      ],
    );
  }
}

/// 实时显示所选时区当前时间与下一次检查时间。
class SchedulePreviewCard extends StatelessWidget {
  const SchedulePreviewCard({
    super.key,
    required this.slots,
    required this.timezone,
    this.nowUtc,
  });

  final List<String> slots;
  final String timezone;
  final DateTime? nowUtc;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final refNow = (nowUtc ?? DateTime.now()).toUtc();
    final isValidZone = isValidIanaTimezone(timezone);
    final serverLocal = isValidZone ? dateInTimezone(refNow, timezone) : null;
    final serverTimeStr = serverLocal == null
        ? '未知时区'
        : '${serverLocal.year}-${serverLocal.month.toString().padLeft(2, '0')}-${serverLocal.day.toString().padLeft(2, '0')} '
            '${serverLocal.hour.toString().padLeft(2, '0')}:${serverLocal.minute.toString().padLeft(2, '0')}';
    final preview = isValidZone
        ? computeNextSchedulePreview(slots, timezone, refNow)
        : '请先选择有效的 IANA 时区';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: semantic.fill1,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isValidZone ? semantic.border : semantic.danger,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.public_rounded,
                size: 16,
                color: isValidZone ? semantic.secondaryText : semantic.danger,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '服务端当地时间：$serverTimeStr ($timezone)',
                  style: TextStyle(
                    fontSize: 12.5,
                    color:
                        isValidZone ? semantic.secondaryText : semantic.danger,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                size: 16,
                color: isValidZone ? semantic.online : semantic.danger,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '下一次定时检查发送：$preview',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color:
                        isValidZone ? semantic.secondaryText : semantic.danger,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 严格校验 IANA 时区标识符（仅允许 `UTC` 或 tz 数据库中已登记的名称）。
bool isValidIanaTimezone(String zone) {
  final trimmed = zone.trim();
  if (trimmed.isEmpty) return false;
  ensureTimeZonesInitialized();
  if (trimmed == 'UTC') return true;
  return tz.timeZoneDatabase.locations.containsKey(trimmed);
}
