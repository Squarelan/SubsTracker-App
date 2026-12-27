import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// 统一弹层外壳（V2 规范 X05–X18）：
/// - 严格三分结构：固定顶部标题区 / 中间可滚动正文区 / 固定底部取消与确认区；
/// - 基于可见屏幕高度（扣除键盘 viewInsets 与顶部安全区）自适应限高，避免短横屏或软键盘遮挡按钮。
class AdaptiveSheet extends StatelessWidget {
  const AdaptiveSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.body,
    this.footer,
    this.maxWidth = 520,
    this.contentPadding = const EdgeInsets.fromLTRB(20, 10, 20, 16),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget body;
  final Widget? footer;
  final double maxWidth;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final availableHeight = math.max(
      200.0,
      media.size.height - media.viewInsets.bottom - media.padding.top - 24.0,
    );
    final maxHeight = math.min(availableHeight, 680.0);

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: LiquidGlassSheet(
            maxWidth: maxWidth,
            padding: contentPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (subtitle != null &&
                              subtitle!.trim().isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: semantic.tertiaryText,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: body,
                  ),
                ),
                if (footer != null) ...[
                  const SizedBox(height: 14),
                  footer!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
