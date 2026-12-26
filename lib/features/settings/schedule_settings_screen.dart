import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/domain/date_utils.dart';
import '../../core/domain/schedule_preview.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/auth_controller.dart';

const List<String> _popularTimezones = [
  'Asia/Shanghai',
  'Asia/Hong_Kong',
  'Asia/Taipei',
  'Asia/Tokyo',
  'Asia/Singapore',
  'UTC',
  'America/New_York',
  'America/Los_Angeles',
  'Europe/London',
];

class ScheduleSettingsScreen extends ConsumerStatefulWidget {
  const ScheduleSettingsScreen({super.key});

  @override
  ConsumerState<ScheduleSettingsScreen> createState() =>
      _ScheduleSettingsScreenState();
}

class _ScheduleSettingsScreenState
    extends ConsumerState<ScheduleSettingsScreen> {
  late String _timezone;
  late List<String> _hours;
  late bool _notifyEveryAllowedHour;
  late bool _debugLogs;
  late final TextEditingController _historyLimitCtrl;
  bool _initialized = false;
  bool _saving = false;

  @override
  void dispose() {
    _historyLimitCtrl.dispose();
    super.dispose();
  }

  void _init() {
    if (_initialized) return;
    final cfg = ref.read(bootstrapControllerProvider).data?.config;
    _timezone = cfg?.timezone ?? 'Asia/Shanghai';
    _hours = List<String>.from(cfg?.notificationHours ?? const []);
    _notifyEveryAllowedHour = cfg?.notifyEveryAllowedHour ?? false;
    _debugLogs = cfg?.debugLogs ?? false;
    _historyLimitCtrl = TextEditingController(
      text: (cfg?.paymentHistoryLimit ?? 100).toString(),
    );
    _initialized = true;
  }

  Future<void> _pickTimezone() async {
    ensureTimeZonesInitialized();
    final allZones = <String>{
      ..._popularTimezones,
      ...tz.timeZoneDatabase.locations.keys,
    }.toList()
      ..sort();

    final searchCtrl = TextEditingController();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = q.isEmpty
              ? [
                  ..._popularTimezones,
                  ...allZones.where((z) => !_popularTimezones.contains(z)),
                ]
              : allZones.where((z) => z.toLowerCase().contains(q)).toList();
          return DraggableScrollableSheet(
            initialChildSize: 0.75,
            maxChildSize: 0.92,
            minChildSize: 0.4,
            expand: false,
            builder: (_, scrollCtrl) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: TextField(
                    controller: searchCtrl,
                    decoration: const InputDecoration(
                      hintText: '搜索时区（如 Asia/Shanghai）',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                    onChanged: (_) => setSheet(() {}),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scrollCtrl,
                    itemCount: filtered.length,
                    itemBuilder: (_, idx) {
                      final zone = filtered[idx];
                      return ListTile(
                        title: Text(zone),
                        trailing: zone == _timezone
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () => Navigator.of(ctx).pop(zone),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (chosen != null && mounted) {
      setState(() => _timezone = chosen);
    }
  }

  Future<void> _addTimeSlot() async {
    if (_hours.length >= 24) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('最多添加 24 个时间点')));
      return;
    }
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    if (!_hours.contains(formatted)) {
      HapticFeedback.selectionClick();
      setState(() {
        _hours.add(formatted);
        _hours.sort();
      });
    }
  }

  Future<void> _save() async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    final limit = int.tryParse(_historyLimitCtrl.text.trim()) ?? 100;
    final safeLimit = limit.clamp(10, 1000);
    setState(() => _saving = true);
    try {
      await repo.updateConfig({
        'TIMEZONE': _timezone,
        'NOTIFICATION_HOURS': _hours,
        'NOTIFY_EVERY_ALLOWED_HOUR': _notifyEveryAllowedHour,
        'DEBUG_LOGS': _debugLogs,
        'PAYMENT_HISTORY_LIMIT': safeLimit,
      });
      HapticFeedback.mediumImpact();
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('调度设置已保存')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _init();
    final semantic = context.semantic;
    final preview = computeNextSchedulePreview(
      _hours,
      _timezone,
      DateTime.now().toUtc(),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('时区与调度'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: AdaptiveContentFrame(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
          children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.public_rounded),
              title: const Text('系统时区'),
              subtitle: Text(_timezone),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _pickTimezone,
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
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
                      TextButton.icon(
                        onPressed: _addTimeSlot,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('添加'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_hours.isEmpty)
                    Text(
                      '未设置具体时间点时，默认每个整点（:00）检查并限制每天一次。',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: semantic.tertiaryText,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _hours.map((h) {
                        return InputChip(
                          label: Text(
                            h,
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          onDeleted: () {
                            HapticFeedback.selectionClick();
                            setState(() => _hours.remove(h));
                          },
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.fill1,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: semantic.border),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.timer_outlined,
                            size: 18, color: semantic.online),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '下一次定时检查发送：$preview',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: semantic.secondaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('在每个允许时段重复提醒（全局默认）'),
                    subtitle: const Text('关闭时命中当天仅在首个时间点推送一次'),
                    value: _notifyEveryAllowedHour,
                    onChanged: (v) =>
                        setState(() => _notifyEveryAllowedHour = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  TextField(
                    controller: _historyLimitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '支付历史保留上限（10–1000）',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('调试日志（DEBUG_LOGS）'),
                    value: _debugLogs,
                    onChanged: (v) => setState(() => _debugLogs = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('保存调度设置'),
          ),
        ],
        ),
      ),
    );
  }
}
