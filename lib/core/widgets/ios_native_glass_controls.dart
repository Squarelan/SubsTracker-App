import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const String kNativeGlassButtonViewType =
    'dev.sqdevs.substracker/native_liquid_glass_button';
const String kNativeGlassMenuViewType =
    'dev.sqdevs.substracker/native_liquid_glass_menu';
const String kDeviceOpsChannelName = 'dev.sqdevs.substracker/device_ops';

/// Probes iOS 26+ native Liquid Glass `UIButton` / `UIMenu` capability via `device_ops`.
/// Returns `false` on non-iOS platforms, older Xcode/iOS SDKs, and unit tests unless overridden.
final iosNativeGlassControlsSupportedProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
  try {
    const channel = MethodChannel(kDeviceOpsChannelName);
    final res = await channel.invokeMapMethod<String, dynamic>(
      'getNativeGlassCapabilities',
    );
    return res?['supportsNativeLiquidGlassControls'] == true;
  } catch (_) {
    return false;
  }
});

/// Maps Material [IconData] used by toolbars and overflow menus to SF Symbol names.
String? iconDataToSfSymbol(IconData? icon) {
  if (icon == null) return null;
  final code = icon.codePoint;
  if (code == Icons.add_rounded.codePoint || code == Icons.add.codePoint) {
    return 'plus';
  }
  if (code == Icons.tune_rounded.codePoint || code == Icons.filter_list_rounded.codePoint) {
    return 'slider.horizontal.3';
  }
  if (code == Icons.arrow_back_rounded.codePoint ||
      code == Icons.chevron_left_rounded.codePoint) {
    return 'chevron.backward';
  }
  if (code == Icons.close_rounded.codePoint || code == Icons.close.codePoint) {
    return 'xmark';
  }
  if (code == Icons.edit_rounded.codePoint || code == Icons.edit_outlined.codePoint) {
    return 'pencil';
  }
  if (code == Icons.refresh_rounded.codePoint) return 'arrow.clockwise';
  if (code == Icons.more_horiz_rounded.codePoint) return 'ellipsis';
  if (code == Icons.delete_outline_rounded.codePoint ||
      code == Icons.delete_rounded.codePoint) {
    return 'trash';
  }
  if (code == Icons.copy_rounded.codePoint) return 'doc.on.doc';
  if (code == Icons.search_rounded.codePoint) return 'magnifyingglass';
  if (code == Icons.autorenew_rounded.codePoint) {
    return 'arrow.triangle.2.circlepath';
  }
  if (code == Icons.auto_awesome_mosaic_outlined.codePoint) {
    return 'square.grid.2x2';
  }
  if (code == Icons.analytics_outlined.codePoint) return 'chart.pie';
  if (code == Icons.receipt_long_outlined.codePoint) return 'list.bullet.rectangle';
  if (code == Icons.layers_outlined.codePoint) return 'square.stack.3d.up';
  return null;
}

class IosNativeGlassButton extends StatefulWidget {
  const IosNativeGlassButton({
    super.key,
    required this.isCircle,
    required this.tone,
    required this.isDark,
    required this.tintColor,
    required this.enabled,
    required this.loading,
    required this.onPressed,
    this.icon,
    this.label,
    this.accessibilityLabel,
    this.width,
    this.height,
  });

  final bool isCircle;
  final String tone;
  final bool isDark;
  final Color tintColor;
  final bool enabled;
  final bool loading;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? label;
  final String? accessibilityLabel;
  final double? width;
  final double? height;

  @override
  State<IosNativeGlassButton> createState() => _IosNativeGlassButtonState();
}

class _IosNativeGlassButtonState extends State<IosNativeGlassButton> {
  MethodChannel? _channel;
  String? _lastSig;

  Map<String, dynamic> _params() => <String, dynamic>{
        'symbol': iconDataToSfSymbol(widget.icon),
        'label': widget.label,
        'isCircle': widget.isCircle,
        'tone': widget.tone,
        'isDark': widget.isDark,
        'tintHex': widget.tintColor.toARGB32() & 0x00FFFFFF,
        'enabled': widget.enabled,
        'loading': widget.loading,
        'accessibilityLabel': widget.accessibilityLabel,
      };

  String _sig(Map<String, dynamic> p) =>
      '${p['symbol']}|${p['label']}|${p['isCircle']}|${p['tone']}|${p['isDark']}|${p['tintHex']}|${p['enabled']}|${p['loading']}|${p['accessibilityLabel']}';

  void _sync() {
    final p = _params();
    final s = _sig(p);
    if (s == _lastSig) return;
    _lastSig = s;
    final ch = _channel;
    if (ch != null) {
      unawaited(ch.invokeMethod<void>('update', p).catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _params();
    _sync();
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: UiKitView(
        viewType: kNativeGlassButtonViewType,
        creationParams: p,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (id) {
          final ch = MethodChannel('${kNativeGlassButtonViewType}_$id');
          ch.setMethodCallHandler((call) async {
            if (call.method == 'onPressed' && widget.enabled && !widget.loading) {
              widget.onPressed?.call();
            }
          });
          _channel = ch;
          _lastSig = _sig(p);
        },
      ),
    );
  }
}

class IosNativeGlassMenuPayloadItem {
  const IosNativeGlassMenuPayloadItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.onSelected,
    this.isDanger = false,
    this.badgeText,
  });

  final String id;
  final String label;
  final IconData icon;
  final VoidCallback onSelected;
  final bool isDanger;
  final String? badgeText;
}

class IosNativeGlassMenuButton extends StatefulWidget {
  const IosNativeGlassMenuButton({
    super.key,
    required this.actions,
    required this.isDark,
    required this.loading,
    this.tooltip = '更多操作',
    this.diameter = 40.0,
  });

  final List<IosNativeGlassMenuPayloadItem> actions;
  final bool isDark;
  final bool loading;
  final String tooltip;
  final double diameter;

  @override
  State<IosNativeGlassMenuButton> createState() => _IosNativeGlassMenuButtonState();
}

class _IosNativeGlassMenuButtonState extends State<IosNativeGlassMenuButton> {
  MethodChannel? _channel;
  String? _lastSig;

  Map<String, dynamic> _params() => <String, dynamic>{
        'isDark': widget.isDark,
        'loading': widget.loading,
        'accessibilityLabel': widget.tooltip,
        'actions': [
          for (final a in widget.actions)
            <String, dynamic>{
              'id': a.id,
              'label': a.label,
              'symbol': iconDataToSfSymbol(a.icon),
              'isDanger': a.isDanger,
              'badgeText': a.badgeText,
            },
        ],
      };

  String _sig(Map<String, dynamic> p) =>
      '${p['isDark']}|${p['loading']}|${p['accessibilityLabel']}|${(p['actions'] as List).map((e) => (e as Map).values.join(',')).join(';')}';

  void _sync() {
    final p = _params();
    final s = _sig(p);
    if (s == _lastSig) return;
    _lastSig = s;
    final ch = _channel;
    if (ch != null) {
      unawaited(ch.invokeMethod<void>('update', p).catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _params();
    _sync();
    return SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: SizedBox(
          width: widget.diameter,
          height: widget.diameter,
          child: UiKitView(
            viewType: kNativeGlassMenuViewType,
            creationParams: p,
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: (id) {
              final ch = MethodChannel('${kNativeGlassMenuViewType}_$id');
              ch.setMethodCallHandler((call) async {
                if (call.method == 'onActionSelected' && call.arguments is String) {
                  final targetId = call.arguments as String;
                  for (final action in widget.actions) {
                    if (action.id == targetId) {
                      action.onSelected();
                      break;
                    }
                  }
                }
              });
              _channel = ch;
              _lastSig = _sig(p);
            },
          ),
        ),
      ),
    );
  }
}
