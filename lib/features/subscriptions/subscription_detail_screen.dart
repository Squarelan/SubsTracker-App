import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/domain/expr_parser.dart';
import '../../core/domain/lunar.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/payment_record.dart';
import '../../data/models/reminder_rule.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import 'widgets/lunar_date_picker_sheet.dart';
import 'widgets/math_amount_field.dart';
import 'widgets/reminder_rules_editor.dart';
import 'widgets/renew_sheet.dart';

class SubscriptionDetailScreen extends ConsumerStatefulWidget {
  const SubscriptionDetailScreen({super.key, required this.subscriptionId});

  final String subscriptionId;

  @override
  ConsumerState<SubscriptionDetailScreen> createState() =>
      _SubscriptionDetailScreenState();
}

class _SubscriptionDetailScreenState
    extends ConsumerState<SubscriptionDetailScreen> {
  Subscription? _fetched;
  List<ReminderRule>? _rules;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadDetails);
  }

  Future<void> _loadDetails() async {
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        repo.getById(widget.subscriptionId),
        repo.getReminders(widget.subscriptionId),
      ]);
      if (!mounted) return;
      setState(() {
        _fetched = results[0] as Subscription;
        _rules = results[1] as List<ReminderRule>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Subscription? _resolveSub(List<Subscription> all) {
    if (_fetched != null) return _fetched;
    for (final s in all) {
      if (s.id == widget.subscriptionId) return s;
    }
    return null;
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _loadDetails(),
      ref.read(bootstrapControllerProvider.notifier).refresh(),
      ref.read(dashboardControllerProvider.notifier).refresh(),
    ]);
  }

  Future<void> _toggleRule(Subscription sub, ReminderRule rule, bool enabled) async {
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.updateReminderRule(sub.id, rule.id, {'isEnabled': enabled});
      HapticFeedback.selectionClick();
      await _loadDetails();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('更新规则失败：$e')));
      }
    }
  }

  Future<void> _acknowledgeRule(Subscription sub, ReminderRule rule) async {
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.acknowledgeRule(sub.id, rule.id);
      HapticFeedback.mediumImpact();
      await _loadDetails();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已确认逾期提醒，停止重复催促')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('确认失败：$e')));
      }
    }
  }

  Future<void> _editPayment(
    Subscription sub,
    PaymentRecord payment,
    String timezone,
  ) async {
    final amountCtrl = TextEditingController(
      text: payment.amount.toStringAsFixed(2),
    );
    final noteCtrl = TextEditingController(text: payment.note);
    var currency = payment.currency;
    final parsedDate = DateTime.tryParse(payment.date)?.toUtc() ?? DateTime.now().toUtc();
    final localDate = dateInTimezone(parsedDate, timezone);
    var selectedDate = DateTime.utc(localDate.year, localDate.month, localDate.day);

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final semantic = ctx.semantic;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SafeArea(
              top: false,
              child: Container(
                decoration: BoxDecoration(
                  color: semantic.cardSurface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                  border: Border(top: BorderSide(color: semantic.border)),
                ),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: semantic.fill2,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '编辑支付记录',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await showLunarDatePickerSheet(
                          ctx,
                          initialDate: selectedDate,
                          title: '选择支付日期',
                        );
                        if (picked != null) {
                          setSheetState(() => selectedDate = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: semantic.fill1,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: semantic.border),
                        ),
                        child: Row(
                          children: [
                            const Text('支付日期'),
                            const Spacer(),
                            Text(
                              formatDateInTimezone(selectedDate, 'UTC'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: MathAmountField(
                            controller: amountCtrl,
                            currency: currency,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: currencySymbols.containsKey(currency)
                                ? currency
                                : 'CNY',
                            decoration: const InputDecoration(labelText: '币种'),
                            items: currencySymbols.keys
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setSheetState(() => currency = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(labelText: '备注'),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('保存修改'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (saved == true) {
      final repo = ref.read(subscriptionRepositoryProvider);
      if (repo != null) {
        final evaluated = ExprParser.evaluate(amountCtrl.text.trim());
        if (!evaluated.ok) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(evaluated.error ?? '金额无效')),
            );
          }
        } else {
          try {
            await repo.updatePayment(sub.id, payment.id, {
              'date': formatDateInTimezone(selectedDate, 'UTC'),
              'amount': evaluated.value,
              'currency': currency,
              'note': noteCtrl.text.trim(),
            });
            await _refreshAll();
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('更新失败：$e')));
            }
          }
        }
      }
    }
    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _deletePayment(Subscription sub, PaymentRecord payment) async {
    final semantic = context.semantic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除支付记录'),
        content: const Text('确定删除此条支付记录吗？后端将自动回退订阅到期日。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: semantic.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.deletePayment(sub.id, payment.id);
      HapticFeedback.mediumImpact();
      await _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  Future<void> _deleteSub(Subscription sub) async {
    final semantic = context.semantic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除订阅'),
        content: Text('确定删除「${sub.name}」吗？关联提醒规则也会被清理。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: semantic.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.delete(sub.id);
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    final timezone = bootstrap?.timezone ?? 'Asia/Shanghai';
    final sub = _resolveSub(bootstrap?.subscriptions ?? const []);
    final semantic = context.semantic;
    final theme = Theme.of(context);

    if (sub == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('订阅详情')),
        body: Center(
          child: _loading
              ? const CircularProgressIndicator()
              : Text(
                  _error ?? '未找到该订阅',
                  style: TextStyle(color: semantic.secondaryText),
                ),
        ),
      );
    }

    final exp = sub.parsedExpiryDate;
    final daysRemaining = exp != null
        ? daysBetweenInTimezone(DateTime.now().toUtc(), exp, timezone)
        : 0;
    final expText = exp != null ? formatDateInTimezone(exp, timezone) : '-';
    final lunar = exp != null
        ? (() {
            final l = dateInTimezone(exp, timezone);
            return LunarCalendar.solar2lunar(l.year, l.month, l.day);
          })()
        : null;

    final statusColor = !sub.isActive
        ? semantic.tertiaryText
        : daysRemaining < 0
            ? semantic.danger
            : daysRemaining <= 7
                ? semantic.amber
                : semantic.online;

    final rules = _rules ?? sub.reminderRules;
    final payments = List<PaymentRecord>.from(sub.paymentHistory)
      ..sort((a, b) => b.date.compareTo(a.date));

    // 计算周期内剩余进度（0..1）
    final totalPeriodDays = switch (sub.periodUnit) {
      'day' => sub.periodValue,
      'year' => sub.periodValue * 365,
      _ => sub.periodValue * 30,
    }
        .clamp(1, 36500);
    final ringProgress = !sub.isActive
        ? 0.0
        : (daysRemaining / totalPeriodDays).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: Text(sub.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: '编辑',
            onPressed: () async {
              await context.push(
                '/subscriptions/${Uri.encodeComponent(sub.id)}/edit',
                extra: sub,
              );
              await _loadDetails();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: AdaptiveContentFrame(
          maxWidth: 920,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
            children: [
            // 倒计时 Hero 卡
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    SizedBox(
                      width: 88,
                      height: 88,
                      child: CustomPaint(
                        painter: _CountdownRingPainter(
                          progress: ringProgress,
                          color: statusColor,
                          trackColor: semantic.fill2,
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                !sub.isActive
                                    ? '停用'
                                    : daysRemaining < 0
                                        ? '${-daysRemaining}'
                                        : '$daysRemaining',
                                style: TextStyle(
                                  fontSize: !sub.isActive ? 16 : 24,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (sub.isActive)
                                Text(
                                  daysRemaining < 0 ? '逾期天' : '天',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: semantic.tertiaryText,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (sub.amount != null)
                            Text(
                              '${formatAmount(sub.amount, currency: sub.currency)} / ${sub.periodLabel}',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          const SizedBox(height: 6),
                          Text(
                            '到期日：$expText',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: semantic.secondaryText,
                            ),
                          ),
                          if (lunar != null)
                            Text(
                              '农历：${lunar.fullStr}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: semantic.tertiaryText,
                              ),
                            ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              sub.isActive
                                  ? formatExpiryCountdown(daysRemaining)
                                  : '已停用',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // 快捷操作行
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    final updated =
                        await showRenewSheet(context, ref, sub, timezone);
                    if (updated != null && mounted) {
                      setState(() => _fetched = updated);
                    }
                  },
                  icon: const Icon(Icons.autorenew_rounded, size: 18),
                  label: const Text('续订'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final repo = ref.read(subscriptionRepositoryProvider);
                    if (repo == null) return;
                    try {
                      final msg = await repo.testNotify(sub.id);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(msg)));
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('测试失败：$e')));
                      }
                    }
                  },
                  icon: const Icon(Icons.notifications_active_outlined, size: 18),
                  label: const Text('测试'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final repo = ref.read(subscriptionRepositoryProvider);
                    if (repo == null) return;
                    try {
                      await repo.toggleStatus(sub.id, !sub.isActive);
                      await _refreshAll();
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('切换失败：$e')));
                      }
                    }
                  },
                  icon: Icon(
                    sub.isActive
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 18,
                  ),
                  label: Text(sub.isActive ? '停用' : '启用'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      context.push('/subscriptions/new', extra: sub),
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: const Text('克隆'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: semantic.danger,
                    side: BorderSide(
                      color: semantic.danger.withValues(alpha: 0.4),
                    ),
                  ),
                  onPressed: () => _deleteSub(sub),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('删除'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionHeader('属性信息'),
            Card(
              child: Column(
                children: [
                  _MetaRow(
                    '订阅模式',
                    sub.subscriptionMode == 'reset' ? '到期重置' : '循环订阅',
                  ),
                  Divider(height: 1, color: semantic.border),
                  _MetaRow('分类', sub.category.isEmpty ? '未分类' : sub.category),
                  if (sub.customType.isNotEmpty) ...[
                    Divider(height: 1, color: semantic.border),
                    _MetaRow('类型', sub.customType),
                  ],
                  Divider(height: 1, color: semantic.border),
                  _MetaRow('自动续订', sub.autoRenew ? '开启' : '关闭'),
                  Divider(height: 1, color: semantic.border),
                  _MetaRow(
                    '日历类型',
                    sub.useLunar
                        ? '农历周期'
                        : (sub.endOfMonth ? '公历 · 每月最后一天' : '公历'),
                  ),
                  if (sub.notes.isNotEmpty) ...[
                    Divider(height: 1, color: semantic.border),
                    _MetaRow('备注', sub.notes),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SectionHeader('提醒规则（${rules.length}）'),
            Card(
              child: rules.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '当前未设置提醒规则',
                        style: TextStyle(color: semantic.tertiaryText),
                      ),
                    )
                  : Column(
                      children: rules.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final r = entry.value;
                        final canAck = r.type == 'after_expiry' &&
                            r.repeatUntil == 'acknowledged' &&
                            r.acknowledgedAt == null &&
                            daysRemaining < 0;
                        return Column(
                          children: [
                            if (idx > 0)
                              Divider(height: 1, color: semantic.border),
                            ListTile(
                              title: Text(
                                describeReminderRule(r),
                                style: const TextStyle(fontSize: 13.5),
                              ),
                              subtitle: r.acknowledgedAt != null
                                  ? Text(
                                      '已确认逾期提醒',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: semantic.online,
                                      ),
                                    )
                                  : canAck
                                      ? Align(
                                          alignment: Alignment.centerLeft,
                                          child: TextButton(
                                            onPressed: () =>
                                                _acknowledgeRule(sub, r),
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.zero,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            child: const Text('确认逾期不再催促'),
                                          ),
                                        )
                                      : null,
                              trailing: Switch(
                                value: r.isEnabled,
                                onChanged: (val) => _toggleRule(sub, r, val),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
            ),
            const SizedBox(height: 16),
            _SectionHeader('支付历史（${payments.length}）'),
            Card(
              child: payments.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '暂无支付记录',
                        style: TextStyle(color: semantic.tertiaryText),
                      ),
                    )
                  : Column(
                      children: payments.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final p = entry.value;
                        final pDate = DateTime.tryParse(p.date)?.toUtc();
                        final pDateText = pDate != null
                            ? formatDateInTimezone(pDate, timezone)
                            : p.date;
                        final typeLabel = switch (p.type) {
                          'initial' => '初始',
                          'auto' => '自动',
                          _ => '手动',
                        };
                        return Column(
                          children: [
                            if (idx > 0)
                              Divider(height: 1, color: semantic.border),
                            ListTile(
                              onTap: () => _editPayment(sub, p, timezone),
                              title: Text(
                                formatAmount(p.amount, currency: p.currency),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              subtitle: Text(
                                [
                                  pDateText,
                                  typeLabel,
                                  if (p.note.isNotEmpty) p.note,
                                ].join(' · '),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: semantic.tertiaryText,
                                ),
                              ),
                              trailing: IconButton(
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                  color: semantic.danger,
                                ),
                                onPressed: () => _deletePayment(sub, p),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  _CountdownRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 5;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor;
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: context.semantic.tertiaryText,
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: semantic.tertiaryText),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }
}
