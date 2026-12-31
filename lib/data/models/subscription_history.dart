import 'subscription.dart';

class SubscriptionHistoryItem {
  const SubscriptionHistoryItem({
    required this.subscription,
    required this.lifecycleState,
    required this.revision,
    this.processedAt,
    this.purgeAt,
    this.retentionDays,
    this.canRestore = false,
  });

  final Subscription subscription;
  final String lifecycleState; // 'archived' | 'trashed'
  final int revision;
  final String? processedAt;
  final String? purgeAt;
  final int? retentionDays;
  final bool canRestore;

  String get id => subscription.id;
  String get name => subscription.name;
  String? get expiryDay => subscription.expiryDay;
  String? get expiryDate =>
      subscription.expiryDate.isEmpty ? null : subscription.expiryDate;
  double? get amount => subscription.amount;
  String get currency => subscription.currency;

  factory SubscriptionHistoryItem.fromJson(Map<String, dynamic> json) {
    final sub = Subscription.fromJson(json);
    return SubscriptionHistoryItem(
      subscription: sub,
      lifecycleState: json['lifecycleState'] as String? ?? 'trashed',
      revision: (json['revision'] as num?)?.toInt() ?? sub.revision,
      processedAt: json['processedAt'] as String?,
      purgeAt: json['purgeAt'] as String?,
      retentionDays: (json['retentionDays'] as num?)?.toInt(),
      canRestore: json['canRestore'] == true,
    );
  }
}

class SubscriptionHistoryPage {
  const SubscriptionHistoryPage({
    required this.state,
    required this.items,
    this.nextCursor,
    this.serverNow,
    this.retentionDays = 7,
    this.timezone = 'Asia/Shanghai',
  });

  final String state;
  final List<SubscriptionHistoryItem> items;
  final String? nextCursor;
  final String? serverNow;
  final int retentionDays;
  final String timezone;

  factory SubscriptionHistoryPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) => SubscriptionHistoryItem.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <SubscriptionHistoryItem>[];
    return SubscriptionHistoryPage(
      state: json['state'] as String? ?? 'trashed',
      items: items,
      nextCursor: json['nextCursor'] as String?,
      serverNow: json['serverNow'] as String?,
      retentionDays: (json['retentionDays'] as num?)?.toInt() ?? 7,
      timezone: json['timezone'] as String? ?? 'Asia/Shanghai',
    );
  }
}
