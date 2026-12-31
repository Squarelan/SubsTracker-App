import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'subscription_detail_body.dart';

class SubscriptionDetailScreen extends ConsumerStatefulWidget {
  const SubscriptionDetailScreen({
    super.key,
    required this.subscriptionId,
    this.onDeleted,
    this.onNotFoundBack,
  });

  final String subscriptionId;
  final void Function(String deletedId)? onDeleted;
  final VoidCallback? onNotFoundBack;

  @override
  ConsumerState<SubscriptionDetailScreen> createState() =>
      _SubscriptionDetailScreenState();
}

class _SubscriptionDetailScreenState
    extends ConsumerState<SubscriptionDetailScreen> {
  void _handleBack() {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    if (widget.onNotFoundBack != null) {
      widget.onNotFoundBack!();
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      GoRouter.maybeOf(context)?.go('/subscriptions');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
        }
      },
      child: Scaffold(
        body: SubscriptionDetailBody(
          subscriptionId: widget.subscriptionId,
          embedded: false,
          showHeader: true,
          onBack: _handleBack,
          onDeleted: widget.onDeleted,
          onNotFoundBack: widget.onNotFoundBack ?? _handleBack,
        ),
      ),
    );
  }
}
