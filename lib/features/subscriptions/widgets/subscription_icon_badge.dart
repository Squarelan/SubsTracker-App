import 'package:material_ui/material_ui.dart';

import '../../../core/domain/subscription_icon.dart';
import '../../../core/theme/surface_policy.dart';

/// 订阅图标徽章（严格白名单 Material Rounded 图标或单个安全字符/Emoji，不渲染 HTML/任意字符串）。
class SubscriptionIconBadge extends StatelessWidget {
  const SubscriptionIconBadge({
    super.key,
    required this.resolved,
    this.size = 40,
    this.iconSize,
    this.borderRadius,
    this.dimmed = false,
  });

  final ResolvedSubscriptionIcon resolved;
  final double size;
  final double? iconSize;
  final double? borderRadius;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final colorSpec = lookupSubscriptionIconColor(resolved.color);
    final baseColor = colorSpec.resolve(brightness);
    final effectiveColor = dimmed ? baseColor.withValues(alpha: 0.55) : baseColor;
    final radius = borderRadius ??
        (size <= 42 ? SurfacePolicy.iconBadgeRadius : size * 0.28);
    final glyphSize = iconSize ?? size * 0.52;

    final Widget child;
    if (resolved.mode == 'character') {
      child = Text(
        resolved.value,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: glyphSize,
          height: 1.0,
          color: effectiveColor,
          fontWeight: FontWeight.w700,
        ),
      );
    } else {
      final sym = lookupSubscriptionIconSymbol(resolved.value);
      child = Icon(
        sym.iconData,
        size: glyphSize,
        color: effectiveColor,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: effectiveColor.withValues(
          alpha: brightness == Brightness.dark ? 0.22 : 0.13,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}
