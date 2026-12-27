import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'channel_descriptors.dart';

/// 基于当前启用集合切换单个渠道，并保留服务端已有的未知渠道 ID。
List<String> toggleChannelIdPreservingUnknown(
  Iterable<String> currentEnabled,
  String channelId,
  bool enabled,
) {
  final next = LinkedHashSetCompat.from(currentEnabled);
  if (enabled) {
    next.add(channelId);
  } else {
    next.remove(channelId);
  }
  return next.toList();
}

/// 简易保序去重集合。
class LinkedHashSetCompat {
  static Set<String> from(Iterable<String> items) =>
      <String>{...items.where((e) => e.trim().isNotEmpty)};
}

class ChannelsListScreen extends ConsumerStatefulWidget {
  const ChannelsListScreen({super.key});

  @override
  ConsumerState<ChannelsListScreen> createState() => _ChannelsListScreenState();
}

class _ChannelsListScreenState extends ConsumerState<ChannelsListScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  Set<String>? _pendingEnabled;
  Future<void> _toggleQueue = Future<void>.value();
  int _inFlight = 0;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _enqueueToggle(String channelId, bool enabled) {
    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    if (repo == null || bootstrap == null) return;

    final base = _pendingEnabled ?? bootstrap.config.enabledNotifiers.toSet();
    final optimistic =
        toggleChannelIdPreservingUnknown(base, channelId, enabled).toSet();

    setState(() {
      _pendingEnabled = optimistic;
      _inFlight++;
    });
    HapticFeedback.selectionClick();

    _toggleQueue = _toggleQueue.then((_) async {
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      final serverBase = ref
              .read(bootstrapControllerProvider)
              .data
              ?.config
              .enabledNotifiers ??
          base;
      final payloadList =
          toggleChannelIdPreservingUnknown(serverBase, channelId, enabled);
      try {
        await repo.updateConfig({'ENABLED_NOTIFIERS': payloadList});
        if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
        await ref.read(bootstrapControllerProvider.notifier).refresh();
      } catch (e) {
        if (mounted && ref.read(activeSessionStampProvider) == stamp) {
          setState(() => _pendingEnabled = null);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('切换失败，已回滚：$e')));
        }
      } finally {
        if (mounted) {
          setState(() {
            _inFlight = (_inFlight - 1).clamp(0, 999);
            if (_inFlight == 0) _pendingEnabled = null;
          });
        }
      }
    });
  }

  Widget _buildChannelTile(
    BuildContext context,
    ChannelDescriptor ch,
    bool configLoaded,
    Set<String> activeSet,
    dynamic cfg,
  ) {
    final semantic = context.semantic;
    final isEnabled = activeSet.contains(ch.id);
    final secretKeys = ch.secretKeys;
    final allConfigured = cfg != null &&
        secretKeys.isNotEmpty &&
        secretKeys.every(cfg.isSecretConfigured);

    return ListTile(
      minVerticalPadding: 10,
      onTap: () => context.push('/settings/channels/${ch.id}'),
      title: Row(
        children: [
          Flexible(
            child: Text(
              ch.label,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: allConfigured ? semantic.onlineSoft : semantic.fill2,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              allConfigured ? '已配置' : '待配置',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: allConfigured ? semantic.online : semantic.tertiaryText,
              ),
            ),
          ),
        ],
      ),
      subtitle: Text(
        ch.description,
        style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            key: Key('toggle_${ch.id}'),
            value: isEnabled,
            onChanged:
                configLoaded ? (val) => _enqueueToggle(ch.id, val) : null,
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: semantic.tertiaryText,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(bootstrapControllerProvider).data?.config;
    final configLoaded = cfg != null;
    final enabledList = cfg?.enabledNotifiers ?? const <String>[];
    final activeSet = _pendingEnabled ?? enabledList.toSet();
    final knownIds = notificationChannelDescriptors.map((d) => d.id).toSet();
    final knownEnabledCount = activeSet.where(knownIds.contains).length;
    final unknownEnabledCount =
        activeSet.where((id) => !knownIds.contains(id)).length;
    final configuredCount = cfg == null
        ? 0
        : notificationChannelDescriptors.where((ch) {
            final keys = ch.secretKeys;
            return keys.isNotEmpty && keys.every(cfg.isSecretConfigured);
          }).length;
    final semantic = context.semantic;
    final hPad = context.contentHorizontalPadding;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: CustomScrollView(
        controller: _scrollCtrl,
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: '通知渠道',
            subtitle: '已启用 $knownEnabledCount / ${notificationChannelDescriptors.length} · 已配置 $configuredCount / ${notificationChannelDescriptors.length}',
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
            leading: GlassIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back_rounded,
              onPressed: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                } else {
                  context.go('/settings');
                }
              },
            ),
            actions: [
              if (_inFlight > 0)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 1020,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth - hPad * 2 >= 760;

                  final headerBanner = Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '已启用 $knownEnabledCount / ${notificationChannelDescriptors.length}'
                          ' · 已配置 $configuredCount / ${notificationChannelDescriptors.length}'
                          '${unknownEnabledCount > 0 ? '（另含 $unknownEnabledCount 个服务端扩展渠道）' : ''}',
                          key: const Key('channels_enabled_summary'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: semantic.secondaryText,
                          ),
                        ),
                        if (configLoaded && activeSet.isEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: semantic.amberSoft,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: semantic.amber.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              '当前未启用任何远端通知渠道，点击任一行配置并开启开关即可接收推送。',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: semantic.amber,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );

                  if (isWide) {
                    final half = (notificationChannelDescriptors.length + 1) ~/ 2;
                    final left = notificationChannelDescriptors.sublist(0, half);
                    final right = notificationChannelDescriptors.sublist(half);
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        hPad,
                        8,
                        hPad,
                        safeBottom + 24,
                      ),
                      child: Column(
                        children: [
                          headerBanner,
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: SectionGroup(
                                  children: [
                                    for (final ch in left)
                                      _buildChannelTile(
                                        context,
                                        ch,
                                        configLoaded,
                                        activeSet,
                                        cfg,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: SectionGroup(
                                  children: [
                                    for (final ch in right)
                                      _buildChannelTile(
                                        context,
                                        ch,
                                        configLoaded,
                                        activeSet,
                                        cfg,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }

                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      8,
                      hPad,
                      safeBottom + 24,
                    ),
                    child: Column(
                      children: [
                        headerBanner,
                        SectionGroup(
                          children: [
                            for (final ch in notificationChannelDescriptors)
                              _buildChannelTile(
                                context,
                                ch,
                                configLoaded,
                                activeSet,
                                cfg,
                              ),
                          ],
                        ),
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
