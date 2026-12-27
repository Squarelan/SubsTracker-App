import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/domain/widget_snapshot.dart';

const String kIosAppGroup = String.fromEnvironment(
  'IOS_APP_GROUP',
  defaultValue: 'group.dev.sqdevs.substracker',
);
const String kWidgetSnapshotKey = 'substracker_widget_snapshot';

abstract class WidgetStorageAdapter {
  Future<void> setAppGroupId(String groupId);
  Future<void> saveSnapshotJson(String key, String? json);
  Future<void> reloadAllWidgets();
}

class _HomeWidgetAdapter implements WidgetStorageAdapter {
  @override
  Future<void> setAppGroupId(String groupId) async {
    await HomeWidget.setAppGroupId(groupId);
  }

  @override
  Future<void> saveSnapshotJson(String key, String? json) async {
    await HomeWidget.saveWidgetData<String>(key, json);
  }

  @override
  Future<void> reloadAllWidgets() async {
    await HomeWidget.updateWidget(
      androidName: 'SubsTrackerSmallWidgetProvider',
      qualifiedAndroidName:
          'dev.sqdevs.substracker_app.SubsTrackerSmallWidgetProvider',
    );
    await HomeWidget.updateWidget(
      androidName: 'SubsTrackerMediumWidgetProvider',
      qualifiedAndroidName:
          'dev.sqdevs.substracker_app.SubsTrackerMediumWidgetProvider',
    );
    await HomeWidget.updateWidget(
      iOSName: 'SubsTrackerWidget',
      name: 'SubsTrackerWidget',
    );
  }
}

class WidgetSyncService {
  WidgetSyncService({
    WidgetStorageAdapter? adapter,
    this._isMobileOverride,
  }) : _adapter = adapter ?? _HomeWidgetAdapter();

  final WidgetStorageAdapter _adapter;
  final bool? _isMobileOverride;
  bool _initialized = false;

  bool get _isMobilePlatform =>
      _isMobileOverride ??
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS));

  Future<void> init() async {
    if (_initialized || !_isMobilePlatform) return;
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await _adapter.setAppGroupId(kIosAppGroup);
      }
      _initialized = true;
    } catch (e) {
      debugPrint('WidgetSyncService.init error: $e');
    }
  }

  Future<bool> sync(WidgetSnapshot snapshot) async {
    if (!_isMobilePlatform) return false;
    await init();
    try {
      await _adapter.saveSnapshotJson(
        kWidgetSnapshotKey,
        snapshot.toJsonString(),
      );
      await _adapter.reloadAllWidgets();
      return true;
    } catch (e) {
      debugPrint('WidgetSyncService.sync error: $e');
      return false;
    }
  }

  /// 退出登录 / 切服 / 移除实例时清空共享快照并立即刷新两端所有小组件。
  Future<bool> clear() async {
    if (!_isMobilePlatform) return false;
    await init();
    try {
      await _adapter.saveSnapshotJson(kWidgetSnapshotKey, null);
      await _adapter.reloadAllWidgets();
      return true;
    } catch (e) {
      debugPrint('WidgetSyncService.clear error: $e');
      return false;
    }
  }
}

final widgetSyncServiceProvider = Provider<WidgetSyncService>((ref) {
  return WidgetSyncService();
});
