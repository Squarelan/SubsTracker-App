import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/subscription_icon.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/adaptive_sheet.dart';
import '../../../core/widgets/glass_action.dart';
import '../../../data/models/subscription.dart';
import '../../../data/repositories/subscription_repository.dart';
import '../../auth/auth_controller.dart';
import '../icon_sync_store.dart';
import 'subscription_icon_badge.dart';

/// 打开独立图标选择器。
/// - [persistImmediately] 为 `true`（默认）：点击保存时独立调用 `PUT /api/subscriptions/:id/icon`；
///   返回保存后的 [SubscriptionIconPreference]（若取消返回 `null`，零写入）。
/// - [persistImmediately] 为 `false`（新建/克隆表单）：仅返回草稿偏好，由表单在创建订阅成功后跟进提交。
Future<SubscriptionIconPreference?> showSubscriptionIconPickerSheet(
  BuildContext context,
  WidgetRef ref, {
  required Subscription subscription,
  SubscriptionIconPreference? initialPreference,
  int? expectedRevision,
  bool persistImmediately = true,
}) {
  final activeServerId = ref.read(authControllerProvider).activeProfile?.id;
  final store = ref.read(iconSyncStoreProvider);
  final effectiveState = store.effectiveStateFor(activeServerId, subscription);
  final initPref = initialPreference ?? effectiveState.icon;
  final initRev = expectedRevision ?? effectiveState.revision;

  return showModalBottomSheet<SubscriptionIconPreference>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SubscriptionIconPickerSheet(
      subscription: subscription,
      initialPreference: initPref,
      expectedRevision: initRev,
      persistImmediately: persistImmediately,
    ),
  );
}

class _SubscriptionIconPickerSheet extends ConsumerStatefulWidget {
  const _SubscriptionIconPickerSheet({
    required this.subscription,
    required this.initialPreference,
    required this.expectedRevision,
    required this.persistImmediately,
  });

  final Subscription subscription;
  final SubscriptionIconPreference initialPreference;
  final int expectedRevision;
  final bool persistImmediately;

  @override
  ConsumerState<_SubscriptionIconPickerSheet> createState() =>
      _SubscriptionIconPickerSheetState();
}

class _SubscriptionIconPickerSheetState
    extends ConsumerState<_SubscriptionIconPickerSheet> {
  late SubscriptionIconPreference _draft;
  late TextEditingController _charCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String? _charError;
  String? _saveError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialPreference;
    _charCtrl = TextEditingController(
      text: _draft.mode == 'character' ? (_draft.value ?? '') : '',
    );
  }

  @override
  void dispose() {
    _charCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> get _matchFields => [
        widget.subscription.name,
        widget.subscription.customType,
        widget.subscription.category,
      ];

  ResolvedSubscriptionIcon get _preview => resolveSubscriptionIcon(
        fields: _matchFields,
        choice: _draft,
      );

  void _onCharChanged(String raw) {
    final trimmed = raw;
    if (trimmed.isEmpty) {
      setState(() {
        _charError = null;
        if (_draft.mode == 'character') {
          _draft = SubscriptionIconPreference.auto(color: _draft.color);
        }
      });
      return;
    }
    final err = validateSubscriptionIconCharacter(trimmed);
    setState(() {
      _charError = err;
      _saveError = null;
      if (err == null) {
        _draft = SubscriptionIconPreference.character(
          trimmed,
          color: _draft.color,
        );
      }
    });
  }

  void _selectSymbol(String id) {
    HapticFeedback.selectionClick();
    _charCtrl.clear();
    setState(() {
      _charError = null;
      _saveError = null;
      _draft = SubscriptionIconPreference.symbol(id, color: _draft.color);
    });
  }

  void _selectColor(String? colorId) {
    HapticFeedback.selectionClick();
    setState(() {
      _saveError = null;
      _draft = SubscriptionIconPreference(
        v: kSubscriptionIconContractVersion,
        mode: _draft.mode,
        value: _draft.value,
        color: colorId,
      );
    });
  }

  void _resetAuto() {
    HapticFeedback.selectionClick();
    _charCtrl.clear();
    setState(() {
      _charError = null;
      _saveError = null;
      _draft = const SubscriptionIconPreference.auto();
    });
  }

  Future<bool?> _showConflictDialog(SubscriptionIconState? serverState) {
    final semantic = context.semantic;
    final serverResolved = serverState != null
        ? resolveSubscriptionIcon(
            fields: _matchFields,
            choice: serverState.icon,
          )
        : null;
    final localResolved = _preview;

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('图标已被其他设备更新'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '为避免覆盖他人修改，请选择要保留的版本：',
              style: TextStyle(fontSize: 13.5, color: semantic.secondaryText),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (serverResolved != null)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SubscriptionIconBadge(resolved: serverResolved, size: 48),
                      const SizedBox(height: 6),
                      Text(
                        '服务器 v${serverState!.revision}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                const Icon(Icons.compare_arrows_rounded, size: 20),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SubscriptionIconBadge(resolved: localResolved, size: 48),
                    const SizedBox(height: 6),
                    const Text('本机修改', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ],
            ),
          ],
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('采用服务器版本'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保留本机覆盖'),
          ),
        ],
      ),
    );
  }

  Future<void> _save({
    int? overrideRevision,
    String? reuseMutationId,
  }) async {
    if (_saving) return;
    if (_charCtrl.text.isNotEmpty && _charError != null) {
      setState(() => _saveError = _charError);
      return;
    }
    final check = validateSubscriptionIconPreference(_draft.toJson());
    if (!check.valid || check.preference == null) {
      setState(() => _saveError = check.error ?? '图标配置无效');
      return;
    }
    final validPref = check.preference!;

    if (!widget.persistImmediately) {
      Navigator.of(context).pop(validPref);
      return;
    }

    final serverId = ref.read(authControllerProvider).activeProfile?.id;
    final repo = ref.read(subscriptionRepositoryProvider);
    final store = ref.read(iconSyncStoreProvider);
    final supportsRemote =
        ref.read(bootstrapControllerProvider).data?.supportsSubscriptionIcons ??
            false;

    if (serverId == null || serverId.isEmpty) {
      Navigator.of(context).pop(validPref);
      return;
    }

    if (!supportsRemote || repo == null) {
      await store.saveLocalOnly(serverId, widget.subscription.id, validPref);
      ref.read(iconRevisionTickProvider.notifier).bump();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('当前服务端暂不支持图标同步，已仅保存在本机')),
        );
        Navigator.of(context).pop(validPref);
      }
      return;
    }

    final mutationId = reuseMutationId ?? IconSyncStore.newMutationId();
    final expRev = overrideRevision ?? widget.expectedRevision;
    setState(() {
      _saving = true;
      _saveError = null;
    });

    try {
      final saved = await repo.putIcon(
        widget.subscription.id,
        expectedRevision: expRev,
        mutationId: mutationId,
        icon: validPref,
      );
      await store.saveConfirmed(serverId, widget.subscription.id, saved);
      ref.read(iconRevisionTickProvider.notifier).bump();
      if (mounted) {
        HapticFeedback.lightImpact();
        Navigator.of(context).pop(saved.icon);
      }
    } on IconConflictException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final overwrite = await _showConflictDialog(e.serverState);
      if (!mounted) return;
      if (overwrite == true && e.serverState != null) {
        await _save(
          overrideRevision: e.serverState!.revision,
        );
      } else if (overwrite == false) {
        if (e.serverState != null) {
          await store.saveConfirmed(
            serverId,
            widget.subscription.id,
            e.serverState!,
          );
          ref.read(iconRevisionTickProvider.notifier).bump();
          if (mounted) Navigator.of(context).pop(e.serverState!.icon);
        }
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isNetworkError) {
        await store.queuePending(
          serverId,
          subId: widget.subscription.id,
          expectedRevision: expRev,
          icon: validPref,
          mutationId: mutationId,
        );
        ref.read(iconRevisionTickProvider.notifier).bump();
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('网络不可用，图标已加入待同步队列')),
          );
          Navigator.of(context).pop(validPref);
        }
        return;
      }
      setState(() {
        _saving = false;
        _saveError = e.message;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final brightness = Theme.of(context).brightness;
    final q = normalizeIconMatchText(_query);
    final filteredSymbols = kSubscriptionIconSymbols.where((s) {
      if (q.isEmpty) return true;
      final groupLabel = kSubscriptionIconGroupLabels[s.group] ?? '';
      return s.label.toLowerCase().contains(q) ||
          s.id.toLowerCase().contains(q) ||
          s.group.toLowerCase().contains(q) ||
          groupLabel.toLowerCase().contains(q);
    }).toList();

    final grouped = <String, List<SubscriptionIconSymbolSpec>>{};
    for (final s in filteredSymbols) {
      (grouped[s.group] ??= []).add(s);
    }

    return AdaptiveSheet(
      title: '自定义图标',
      subtitle: widget.subscription.name,
      maxWidth: 560,
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 实时预览与来源
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: semantic.fill1,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: semantic.border),
            ),
            child: Row(
              children: [
                SubscriptionIconBadge(
                  resolved: _preview,
                  size: 52,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.subscription.name.isNotEmpty
                            ? widget.subscription.name
                            : '未命名订阅',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '来源：${_draft.sourceLabel}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: semantic.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('icon_picker_reset_auto'),
                  onPressed: _saving ? null : _resetAuto,
                  child: const Text('恢复自动'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 颜色选择
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('自动色'),
                    selected: _draft.color == null,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _selectColor(null),
                  ),
                ),
                for (final c in kSubscriptionIconColors)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Semantics(
                      label: '颜色 ${c.label}',
                      selected: _draft.color == c.id,
                      button: true,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _selectColor(c.id),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.resolve(brightness),
                            border: Border.all(
                              color: _draft.color == c.id
                                  ? Theme.of(context).colorScheme.onSurface
                                  : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                          child: _draft.color == c.id
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 自定义单字符 / Emoji + 搜索
          Row(
            children: [
              SizedBox(
                width: 128,
                child: TextField(
                  key: const Key('icon_picker_char_field'),
                  controller: _charCtrl,
                  onChanged: _onCharChanged,
                  decoration: InputDecoration(
                    labelText: '单字/Emoji',
                    errorText: _charError,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('icon_picker_search_field'),
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    labelText: '搜索图标（中/英/分组）',
                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 6 分组 36 图标网格
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: grouped.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '未找到匹配的图标',
                        style: TextStyle(color: semantic.tertiaryText),
                      ),
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final entry in grouped.entries) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 6),
                          child: Text(
                            kSubscriptionIconGroupLabels[entry.key] ?? entry.key,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: semantic.tertiaryText,
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final sym in entry.value)
                              _SymbolTile(
                                spec: sym,
                                selected: _draft.mode == 'symbol' &&
                                    _draft.value == sym.id,
                                accentColor:
                                    lookupSubscriptionIconColor(_preview.color)
                                        .resolve(brightness),
                                onTap: () => _selectSymbol(sym.id),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
          ),
          if (_saveError != null) ...[
            const SizedBox(height: 10),
            Text(
              _saveError!,
              style: TextStyle(color: semantic.danger, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: GlassCapsuleButton(
                  label: '取消',
                  tone: GlassActionTone.neutral,
                  size: GlassCapsuleSize.primary,
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassCapsuleButton(
                  key: const Key('icon_picker_save_button'),
                  label: '保存图标',
                  tone: GlassActionTone.accent,
                  size: GlassCapsuleSize.primary,
                  loading: _saving,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SymbolTile extends StatelessWidget {
  const _SymbolTile({
    required this.spec,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final SubscriptionIconSymbolSpec spec;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Semantics(
      label: spec.label,
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 68,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: selected
                ? accentColor.withValues(alpha: 0.16)
                : semantic.fill1,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accentColor : semantic.border,
              width: selected ? 1.4 : 0.7,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                spec.iconData,
                size: 20,
                color: selected ? accentColor : semantic.secondaryText,
              ),
              const SizedBox(height: 3),
              Text(
                spec.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  color: selected ? accentColor : semantic.secondaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
