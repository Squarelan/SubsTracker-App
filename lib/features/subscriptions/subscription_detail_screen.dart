import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import 'subscription_detail_body.dart';

class SubscriptionDetailScreen extends ConsumerStatefulWidget {
  const SubscriptionDetailScreen({super.key, required this.subscriptionId});

  final String subscriptionId;

  @override
  ConsumerState<SubscriptionDetailScreen> createState() =>
      _SubscriptionDetailScreenState();
}

class _SubscriptionDetailScreenState
    extends ConsumerState<SubscriptionDetailScreen> {
  String? _resolvedTitle;

  @override
  Widget build(BuildContext context) {
    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    String title = _resolvedTitle ?? '订阅详情';
    if (_resolvedTitle == null && bootstrap != null) {
      for (final s in bootstrap.subscriptions) {
        if (s.id == widget.subscriptionId) {
          title = s.name;
          break;
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: '编辑',
            onPressed: () {
              context.push(
                '/subscriptions/${Uri.encodeComponent(widget.subscriptionId)}/edit',
              );
            },
          ),
        ],
      ),
      body: SubscriptionDetailBody(
        subscriptionId: widget.subscriptionId,
        embedded: false,
        onTitleChanged: (name) {
          if (mounted && _resolvedTitle != name) {
            setState(() => _resolvedTitle = name);
          }
        },
      ),
    );
  }
}
