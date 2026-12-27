import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/navigation_preferences.dart';

enum DockScrollVisualState { expanded, compact, hidden }

/// Scroll hysteresis controller for customizable bottom dock (V3 §3):
/// - Downward cumulative delta >= 28dp collapses to `compact` or `hidden`.
/// - Upward cumulative delta >= 14dp, reaching top (<=4dp), or reaching bottom expands.
/// - Small jitter is ignored; fixed mode always stays expanded.
class DockScrollController extends Notifier<DockScrollVisualState> {
  static const double _collapseThreshold = 28.0;
  static const double _expandThreshold = 14.0;
  static const double _edgeEpsilon = 4.0;

  double _downAccum = 0.0;
  double _upAccum = 0.0;

  @override
  DockScrollVisualState build() {
    return DockScrollVisualState.expanded;
  }

  void reset() {
    _downAccum = 0.0;
    _upAccum = 0.0;
    if (state != DockScrollVisualState.expanded) {
      state = DockScrollVisualState.expanded;
    }
  }

  void handleScrollNotification(
    ScrollNotification notification,
    DockScroll mode,
  ) {
    if (mode == DockScroll.fixed) {
      reset();
      return;
    }
    if (notification.metrics.axis != Axis.vertical) return;
    final metrics = notification.metrics;

    // Top or bottom edge always restores expanded state.
    if (metrics.pixels <= metrics.minScrollExtent + _edgeEpsilon ||
        (metrics.maxScrollExtent > _edgeEpsilon &&
            metrics.pixels >= metrics.maxScrollExtent - _edgeEpsilon)) {
      reset();
      return;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta;
      if (delta == null || delta == 0) return;

      if (delta > 0) {
        _upAccum = 0.0;
        _downAccum += delta;
        if (_downAccum >= _collapseThreshold) {
          final target = mode == DockScroll.hide
              ? DockScrollVisualState.hidden
              : DockScrollVisualState.compact;
          if (state != target) state = target;
        }
      } else {
        _downAccum = 0.0;
        _upAccum += -delta;
        if (_upAccum >= _expandThreshold) {
          if (state != DockScrollVisualState.expanded) {
            state = DockScrollVisualState.expanded;
          }
        }
      }
    }
  }
}

final dockScrollControllerProvider =
    NotifierProvider<DockScrollController, DockScrollVisualState>(
  DockScrollController.new,
);
