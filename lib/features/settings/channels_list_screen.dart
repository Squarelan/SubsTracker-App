import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/auth_controller.dart';
import 'channel_descriptors.dart';

class ChannelsListScreen extends ConsumerStatefulWidget {
  const ChannelsListScreen({super.key});

  @override
  ConsumerState<ChannelsListScreen> createState() => _ChannelsListScreenState();
}

class _ChannelsListScreenState extends ConsumerState<ChannelsListScreen> {
  Set<String>? _pendingEnabled;
  bool _saving = false;

  Future<void> _toggleChannel(
    String channelId,
    bool enabled,
    List<String> currentEnabled,
  ) async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    final next = Set<String>.from(_pendingEnabled ?? currentEnabled);
    if (enabled) {
      next.add(channelId);
    } else {
      next.remove(channelId);
    }
    setState(() {
      _pendingEnabled = next;
      _saving = true;
    });
    HapticFeedback.selectionClick();
    try {
      await repo.updateConfig({'ENABLED_NOTIFIERS': next.toList()});
      await ref.read(bootstrapControllerProvider.notifier).refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换失败：$e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _pendingEnabled = null;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(bootstrapControllerProvider).data?.config;
    final enabledList = cfg?.enabledNotifiers ?? const <String>[];
    final activeSet = _pendingEnabled ?? enabledList.toSet();
    final semantic = context.semantic;

    return Scaffold(
      appBar: AppBar(
        title: const Text('通知渠道（11）'),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
      body: AdaptiveContentFrame(
        maxWidth: 960,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        itemCount: notificationChannelDescriptors.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (ctx, idx) {
          final ch = notificationChannelDescriptors[idx];
          final isEnabled = activeSet.contains(ch.id);
          final secretKeys = ch.secretKeys;
          final allConfigured = cfg != null &&
              secretKeys.isNotEmpty &&
              secretKeys.every(cfg.isSecretConfigured);

          return Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              onTap: () => context.push('/settings/channels/${ch.id}'),
              title: Row(
                children: [
                  Text(
                    ch.label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (allConfigured)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.onlineSoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '已配置',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: semantic.online,
                        ),
                      ),
                    ),
                ],
              ),
              subtitle: Text(
                ch.description,
                style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
              ),
              trailing: Switch(
                value: isEnabled,
                onChanged: (val) => _toggleChannel(ch.id, val, enabledList),
              ),
            ),
          );
        },
        ),
      ),
    );
  }
}
