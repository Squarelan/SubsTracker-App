import 'safe_config.dart';
import 'subscription.dart';

class BootstrapData {
  const BootstrapData({
    required this.version,
    required this.serverTime,
    required this.timezone,
    required this.config,
    required this.categories,
    required this.subscriptions,
  });

  final String version;
  final String serverTime;
  final String timezone;
  final SafeConfig config;
  final List<String> categories;
  final List<Subscription> subscriptions;

  factory BootstrapData.fromJson(Map<String, dynamic> json) {
    final rawCats = json['categories'];
    final categories = rawCats is List
        ? rawCats.map((e) => e.toString()).toList()
        : <String>[];
    final rawSubs = json['subscriptions'];
    final subscriptions = rawSubs is List
        ? rawSubs
            .whereType<Map>()
            .map((e) => Subscription.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <Subscription>[];
    final rawConfig = json['config'];
    final config = rawConfig is Map
        ? SafeConfig.fromJson(Map<String, dynamic>.from(rawConfig))
        : const SafeConfig({});
    return BootstrapData(
      version: json['version'] as String? ?? '',
      serverTime: json['serverTime'] as String? ?? '',
      timezone: json['timezone'] as String? ?? config.timezone,
      config: config,
      categories: categories,
      subscriptions: subscriptions,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'serverTime': serverTime,
        'timezone': timezone,
        'config': config.toJson(),
        'categories': categories,
        'subscriptions': subscriptions.map((s) => s.toJson()).toList(),
      };
}
