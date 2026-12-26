import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'subscription_detail_body.dart';
import 'subscriptions_screen.dart';

/// 自适应订阅主从工作区：
/// - 当扣除侧栏后的实际可用宽度达到 `useDetailPaneFor` 断点时，左列表右详情同屏呈现；
/// - 窄屏或矮屏时，保持单栏列表并 push `/subscriptions/:id`；
/// - 切服时自动清空选中态，防止串服展示旧实例详情。
class SubscriptionWorkspace extends ConsumerStatefulWidget {
  const SubscriptionWorkspace({
    super.key,
    this.initialQuick,
    this.initialSelectedId,
  });

  final String? initialQuick;
  final String? initialSelectedId;

  @override
  ConsumerState<SubscriptionWorkspace> createState() =>
      _SubscriptionWorkspaceState();
}

class _SubscriptionWorkspaceState extends ConsumerState<SubscriptionWorkspace> {
  String? _selectedId;
  SessionStamp? _boundStamp;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialSelectedId;
  }

  @override
  void didUpdateWidget(covariant SubscriptionWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSelectedId != oldWidget.initialSelectedId &&
        widget.initialSelectedId != null) {
      _selectedId = widget.initialSelectedId;
    }
  }

  void _syncSession(SessionStamp? currentStamp) {
    if (_boundStamp != currentStamp) {
      _boundStamp = currentStamp;
      _selectedId = widget.initialSelectedId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final stamp = ref.watch(activeSessionStampProvider);
    _syncSession(stamp);
    final subs = ref.watch(bootstrapControllerProvider).data?.subscriptions ?? [];
    final semantic = context.semantic;

    return LayoutBuilder(
      builder: (context, constraints) {
        final showDetailPane = useDetailPaneFor(constraints.maxWidth);
        if (!showDetailPane) {
          return SubscriptionsScreen(
            initialQuick: widget.initialQuick,
            selectedId: null,
            embeddedInWorkspace: false,
            onSelect: (id) {
              context.push('/subscriptions/${Uri.encodeComponent(id)}');
            },
          );
        }

        final selectedId = _selectedId;
        final selectedExistsInBootstrap = selectedId != null &&
            subs.any((s) => s.id == selectedId);

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Row(
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.42).clamp(360.0, 480.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(color: semantic.border, width: 0.8),
                    ),
                  ),
                  child: SubscriptionsScreen(
                    initialQuick: widget.initialQuick,
                    selectedId: selectedId,
                    embeddedInWorkspace: true,
                    onSelect: (id) => setState(() => _selectedId = id),
                    onDeleted: () => setState(() => _selectedId = null),
                  ),
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: selectedId == null
                      ? PageStateView.empty(
                          icon: Icons.touch_app_outlined,
                          title: '选择一条订阅查看详情',
                          description: '在左侧列表中点击任意条目即可在此查看到期时间、提醒规则与续费记录。',
                        )
                      : SubscriptionDetailBody(
                          key: ValueKey('detail_${stamp?.serverId}_$selectedId'),
                          subscriptionId: selectedId,
                          embedded: true,
                          outOfFilterHint:
                              !selectedExistsInBootstrap && subs.isNotEmpty,
                          onDeleted: () => setState(() => _selectedId = null),
                          onNotFoundBack: () =>
                              setState(() => _selectedId = null),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
