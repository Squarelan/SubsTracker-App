import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_client.dart';
import '../../core/widgets/page_state_view.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'subscription_form_screen.dart';

/// P06 编辑路由加载器：路径 ID 权威，仅当 `initialSubscription` 的 ID 匹配时才跳过首帧读取；
/// 若缺失或深链冷启动则调用 `getById`，失败绝不退回为新建模式。
class SubscriptionEditLoader extends ConsumerStatefulWidget {
  const SubscriptionEditLoader({
    super.key,
    required this.subscriptionId,
    this.initialSubscription,
  });

  final String subscriptionId;
  final Subscription? initialSubscription;

  @override
  ConsumerState<SubscriptionEditLoader> createState() =>
      _SubscriptionEditLoaderState();
}

class _SubscriptionEditLoaderState
    extends ConsumerState<SubscriptionEditLoader> {
  Subscription? _loaded;
  bool _loading = false;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    final init = widget.initialSubscription;
    if (init != null && init.id == widget.subscriptionId) {
      _loaded = init;
    } else {
      Future.microtask(_load);
    }
  }

  Future<void> _load() async {
    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) {
      setState(() => _error = '当前未连接到服务器');
      return;
    }
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sub = await repo.getById(widget.subscriptionId);
      if (!mounted ||
          seq != _seq ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _loaded = sub;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = e.statusCode == 404 ? '该订阅不存在或已被删除' : e.message;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loaded != null) {
      return SubscriptionFormScreen(
        key: ValueKey('edit_form_${_loaded!.id}'),
        editingSubscription: _loaded,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('编辑订阅')),
      body: _loading
          ? const PageSkeletonList(itemCount: 4, itemHeight: 84)
          : PageStateView.error(
              title: '无法加载要编辑的订阅',
              description: _error ?? '请检查网络后重试',
              onAction: _load,
              secondaryLabel: '返回',
              onSecondary: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/subscriptions');
                }
              },
            ),
    );
  }
}
