import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/domain/date_utils.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/adaptive_sheet.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'widgets/time_slot_editor.dart';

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

bool _isKnownTimezone(String zone) {
  final trimmed = zone.trim();
  if (trimmed.isEmpty) return false;
  ensureTimeZonesInitialized();
  return trimmed == 'UTC' || tz.timeZoneDatabase.locations.containsKey(trimmed);
}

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
  String? _historyError;
  String? _timezoneError;

  @override
  void dispose() {
    _historyLimitCtrl.dispose();
    super.dispose();
  }

  void _init() {
    if (_initialized) return;
    final cfg = ref.read(bootstrapControllerProvider).data?.config;
    _timezone = cfg?.timezone ?? 'Asia/Shanghai';
    final rawHours = cfg?.notificationHours ?? const [];
    final hasWildcard = rawHours
        .any((s) => s.trim() == '*' || s.trim().toUpperCase() == 'ALL');
    _hours = hasWildcard
        ? ['*']
        : List<String>.from(normalizeTimeSlots(rawHours));
    _notifyEveryAllowedHour = cfg?.notifyEveryAllowedHour ?? false;
    _debugLogs = cfg?.debugLogs ?? false;
    _historyLimitCtrl = TextEditingController(
      text: (cfg?.paymentHistoryLimit ?? 100).toString(),
    );
    _timezoneError = _isKnownTimezone(_timezone) ? null : '当前时区无效，请选择有效 IANA 时区';
    _initialized = true;
  }

  String? _validateHistoryLimit(String raw) {
    final trimmed = raw.trim();
    final n = int.tryParse(trimmed);
    if (n == null || n < 10 || n > 1000) {
      return '请输入 10–1000 之间的整数';
    }
    return null;
  }

  Future<void> _pickTimezone() async {
    ensureTimeZonesInitialized();
    final allZones = <String>{
      ..._popularTimezones,
      if (_isKnownTimezone(_timezone)) _timezone,
      ...tz.timeZoneDatabase.locations.keys,
    }.toList()
      ..sort();

    final searchCtrl = TextEditingController();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final q = searchCtrl.text.trim().toLowerCase();
          final orderedPopular = [
            if (_isKnownTimezone(_timezone) &&
                !_popularTimezones.contains(_timezone))
              _timezone,
            ..._popularTimezones,
          ];
          final filtered = q.isEmpty
              ? [
                  ...orderedPopular,
                  ...allZones.where((z) => !orderedPopular.contains(z)),
                ]
              : allZones.where((z) => z.toLowerCase().contains(q)).toList();
          final maxH = (MediaQuery.sizeOf(ctx).height * 0.56).clamp(220.0, 480.0);
          return AdaptiveSheet(
            title: '选择时区',
            maxWidth: 520,
            contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                    hintText: '搜索 IANA 时区（如 Asia/Shanghai）',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                  onChanged: (_) => setSheet(() {}),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: maxH,
                  child: ListView.builder(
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
      setState(() {
        _timezone = chosen;
        _timezoneError = null;
      });
    }
  }

  Future<void> _addTimeSlot() async {
    final isWildcard = _hours.contains('*');
    if (!isWildcard && _hours.length >= 24) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('最多添加 24 个时间点')));
      return;
    }
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
      helpText: '选择提醒时间',
      cancelText: '取消',
      confirmText: '确定',
      hourLabelText: '时',
      minuteLabelText: '分',
      errorInvalidText: '请输入有效时间',
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    HapticFeedback.selectionClick();
    setState(() {
      final base = isWildcard ? <String>[] : List<String>.from(_hours);
      base.add(formatted);
      _hours = normalizeTimeSlots(base);
    });
  }

  Future<void> _save() async {
    final tzValid = _isKnownTimezone(_timezone);
    final limitErr = _validateHistoryLimit(_historyLimitCtrl.text);
    setState(() {
      _timezoneError = tzValid ? null : '时区无效（$_timezone），请重新选择有效 IANA 时区';
      _historyError = limitErr;
    });
    if (!tzValid || limitErr != null) return;

    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null) return;

    final limit = int.parse(_historyLimitCtrl.text.trim());
    final payloadHours =
        _hours.contains('*') ? const ['*'] : normalizeTimeSlots(_hours);

    setState(() => _saving = true);
    try {
      await repo.updateConfig({
        'TIMEZONE': _timezone.trim(),
        'NOTIFICATION_HOURS': payloadHours,
        'NOTIFY_EVERY_ALLOWED_HOUR': _notifyEveryAllowedHour,
        'DEBUG_LOGS': _debugLogs,
        'PAYMENT_HISTORY_LIMIT': limit,
      });
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      HapticFeedback.mediumImpact();
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('调度设置已保存')));
      }
    } catch (e) {
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败，已保留草稿：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _init();
    final semantic = context.semantic;
    final hasWildcard = _hours.contains('*');
    final normalizedSlots =
        hasWildcard ? const ['*'] : normalizeTimeSlots(_hours);

    final timezoneGroup = SectionGroup(
      title: '时区与时段',
      children: [
        ListTile(
          key: const Key('timezone_picker_tile'),
          leading: Icon(
            Icons.public_rounded,
            color: _timezoneError != null ? semantic.danger : null,
          ),
          title: const Text('系统时区（IANA）'),
          subtitle: Text(
            _timezoneError ?? _timezone,
            style: _timezoneError != null
                ? TextStyle(color: semantic.danger)
                : null,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _pickTimezone,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: TimeSlotEditor(
            slots: normalizedSlots,
            timezone: _timezone,
            onAddSlot: _addTimeSlot,
            onRemoveSlot: (slot) {
              setState(() {
                _hours = _hours.where((h) => h != slot).toList();
              });
            },
            onClearWildcard: () {
              setState(() => _hours = []);
            },
          ),
        ),
        SwitchListTile(
          title: const Text('在每个允许时段重复提醒（全局默认）'),
          subtitle: const Text('关闭时命中当天仅在首个时间点推送；单条规则可覆盖此项'),
          value: _notifyEveryAllowedHour,
          onChanged: (v) => setState(() => _notifyEveryAllowedHour = v),
        ),
      ],
    );

    final advancedGroup = SectionGroup(
      title: '数据与日志',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: TextField(
            key: const Key('history_limit_field'),
            controller: _historyLimitCtrl,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: InputDecoration(
              labelText: '支付历史保留上限（10–1000）',
              errorText: _historyError,
            ),
            onChanged: (v) =>
                setState(() => _historyError = _validateHistoryLimit(v)),
          ),
        ),
        SwitchListTile(
          title: const Text('调试日志（DEBUG_LOGS）'),
          subtitle: const Text('记录更详细的定时调度诊断日志'),
          value: _debugLogs,
          onChanged: (v) => setState(() => _debugLogs = v),
        ),
      ],
    );

    final previewGroup = SectionGroup(
      title: '实时调度预览',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SchedulePreviewCard(
                slots: normalizedSlots,
                timezone: _timezone,
              ),
              const SizedBox(height: 10),
              Text(
                '当前策略：${_notifyEveryAllowedHour ? '每个允许时段重复触发' : '命中当天仅首个允许时段触发'}（单条订阅规则中的重复策略优先级更高）。夏令时切换日按 IANA 时区规则自动避重。',
                style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
              ),
            ],
          ),
        ),
      ],
    );

    final saveButton = GlassCapsuleButton(
      key: const Key('schedule_save_button'),
      label: '保存调度设置',
      tone: GlassActionTone.accent,
      size: GlassCapsuleSize.primary,
      expand: true,
      loading: _saving,
      onPressed: _saving ? null : _save,
    );

    final hPad = context.contentHorizontalPadding;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: '时区与调度',
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
            actionsReservedWidth: 108,
            leading: GlassIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back_rounded,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            actions: [
              GlassCapsuleButton(
                label: '保存',
                size: GlassCapsuleSize.toolbar,
                tone: GlassActionTone.accent,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 1020,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth - hPad * 2 >= 760;
                  if (isWide) {
                    return Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                timezoneGroup,
                                const SizedBox(height: 16),
                                advancedGroup,
                              ],
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                previewGroup,
                                const SizedBox(height: 16),
                                saveButton,
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        timezoneGroup,
                        const SizedBox(height: 16),
                        advancedGroup,
                        const SizedBox(height: 16),
                        previewGroup,
                        const SizedBox(height: 18),
                        saveButton,
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
