import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/domain/widget_snapshot.dart';

const String kIosAppGroup = String.fromEnvironment(
  'IOS_APP_GROUP',
  defaultValue: 'group.dev.sqdevs.substracker',
);
const String kWidgetSnapshotKey = 'substracker_widget_snapshot';

class WidgetSyncService {
  bool _initialized = false;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> init() async {
    if (_initialized || !_isMobilePlatform) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(kIosAppGroup);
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
      final jsonStr = snapshot.toJsonString();
      await HomeWidget.saveWidgetData<String>(kWidgetSnapshotKey, jsonStr);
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
      return true;
    } catch (e) {
      debugPrint('WidgetSyncService.sync error: $e');
      return false;
    }
  }
}

final widgetSyncServiceProvider = Provider<WidgetSyncService>((ref) {
  return WidgetSyncService();
});
