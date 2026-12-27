import '../../core/domain/date_utils.dart';
import '../../data/models/subscription.dart';

/// 临期边界契约：活跃且 `0 <= daysLeft <= 7`（停用或日期无效均为 false）。
bool isDueSoon({required bool active, required int? daysLeft}) =>
    active && daysLeft != null && daysLeft >= 0 && daysLeft <= 7;

enum SubscriptionQuickTab { allActive, dueSoon, overdue, inactive }

enum SubscriptionSortOrder { expiryAsc, nameAsc, amountDesc }

class SubscriptionListItem {
  const SubscriptionListItem({
    required this.subscription,
    required this.daysLeft,
  });

  final Subscription subscription;

  /// 解析并按实例时区计算后的剩余天数；日期无效为 `null` 并始终排末。
  final int? daysLeft;

  bool get isOverdue => subscription.isActive && daysLeft != null && daysLeft! < 0;
  bool get isDueSoonItem =>
      isDueSoon(active: subscription.isActive, daysLeft: daysLeft);
}

class SubscriptionFilterState {
  const SubscriptionFilterState({
    this.tab = SubscriptionQuickTab.allActive,
    this.category,
    this.mode,
    this.sortOrder = SubscriptionSortOrder.expiryAsc,
  });

  final SubscriptionQuickTab tab;
  final String? category;
  final String? mode; // null | 'cycle' | 'reset'
  final SubscriptionSortOrder sortOrder;

  int get activeExtraCount =>
      (category != null ? 1 : 0) +
      (mode != null ? 1 : 0) +
      (sortOrder != SubscriptionSortOrder.expiryAsc ? 1 : 0);

  SubscriptionFilterState copyWith({
    SubscriptionQuickTab? tab,
    String? category,
    bool clearCategory = false,
    String? mode,
    bool clearMode = false,
    SubscriptionSortOrder? sortOrder,
  }) {
    return SubscriptionFilterState(
      tab: tab ?? this.tab,
      category: clearCategory ? null : (category ?? this.category),
      mode: clearMode ? null : (mode ?? this.mode),
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

/// 单次预计算订阅天数、计数、币种可比性与筛选排序结果（1000+ 项仅解析一次日期）。
class SubscriptionListSnapshot {
  const SubscriptionListSnapshot({
    required this.allItems,
    required this.activeCount,
    required this.dueSoonCount,
    required this.overdueCount,
    required this.inactiveCount,
    required this.categories,
    required this.canSortByAmount,
    required this.singleCurrencyCode,
  });

  final List<SubscriptionListItem> allItems;
  final int activeCount;
  final int dueSoonCount;
  final int overdueCount;
  final int inactiveCount;
  final List<String> categories;
  final bool canSortByAmount;
  final String? singleCurrencyCode;

  factory SubscriptionListSnapshot.build({
    required List<Subscription> subscriptions,
    required List<String> serverCategories,
    required String timezone,
    DateTime? nowUtc,
  }) {
    final refNow = (nowUtc ?? DateTime.now()).toUtc();
    final items = <SubscriptionListItem>[];
    final catSet = <String>{...serverCategories.where((c) => c.trim().isNotEmpty)};
    final pricedCurrencies = <String>{};

    var activeCount = 0;
    var dueSoonCount = 0;
    var overdueCount = 0;
    var inactiveCount = 0;

    for (final s in subscriptions) {
      final exp = s.parsedExpiryDate;
      final daysLeft =
          exp != null ? daysBetweenInTimezone(refNow, exp, timezone) : null;
      final item = SubscriptionListItem(subscription: s, daysLeft: daysLeft);
      items.add(item);

      if (s.category.trim().isNotEmpty) {
        catSet.add(s.category);
      }
      if (s.amount != null) {
        pricedCurrencies.add(s.currency.toUpperCase());
      }

      if (s.isActive) {
        activeCount++;
        if (item.isOverdue) overdueCount++;
        if (item.isDueSoonItem) dueSoonCount++;
      } else {
        inactiveCount++;
      }
    }

    final categories = catSet.toList()..sort();
    final canSortByAmount = pricedCurrencies.length <= 1;

    return SubscriptionListSnapshot(
      allItems: items,
      activeCount: activeCount,
      dueSoonCount: dueSoonCount,
      overdueCount: overdueCount,
      inactiveCount: inactiveCount,
      categories: categories,
      canSortByAmount: canSortByAmount,
      singleCurrencyCode:
          pricedCurrencies.length == 1 ? pricedCurrencies.first : null,
    );
  }

  List<SubscriptionListItem> filterAndSort({
    required SubscriptionFilterState filter,
    required String query,
  }) {
    final q = query.trim().toLowerCase();
    final result = <SubscriptionListItem>[];

    for (final item in allItems) {
      final s = item.subscription;
      final passTab = switch (filter.tab) {
        SubscriptionQuickTab.allActive => s.isActive,
        SubscriptionQuickTab.dueSoon => item.isDueSoonItem,
        SubscriptionQuickTab.overdue => item.isOverdue,
        SubscriptionQuickTab.inactive => !s.isActive,
      };
      if (!passTab) continue;
      if (filter.category != null && s.category != filter.category) continue;
      if (filter.mode != null && s.subscriptionMode != filter.mode) continue;
      if (q.isNotEmpty) {
        final haystack =
            '${s.name} ${s.category} ${s.customType} ${s.notes}'.toLowerCase();
        if (!haystack.contains(q)) continue;
      }
      result.add(item);
    }

    final effectiveSort =
        (filter.sortOrder == SubscriptionSortOrder.amountDesc &&
                !canSortByAmount)
            ? SubscriptionSortOrder.expiryAsc
            : filter.sortOrder;

    result.sort((a, b) {
      int cmp = 0;
      switch (effectiveSort) {
        case SubscriptionSortOrder.expiryAsc:
          if (a.daysLeft == null && b.daysLeft == null) {
            cmp = 0;
          } else if (a.daysLeft == null) {
            cmp = 1; // 无效日期始终排末
          } else if (b.daysLeft == null) {
            cmp = -1;
          } else {
            cmp = a.daysLeft!.compareTo(b.daysLeft!);
          }
        case SubscriptionSortOrder.nameAsc:
          cmp = a.subscription.name
              .toLowerCase()
              .compareTo(b.subscription.name.toLowerCase());
        case SubscriptionSortOrder.amountDesc:
          final amtA = a.subscription.amount;
          final amtB = b.subscription.amount;
          if (amtA == null && amtB == null) {
            cmp = 0;
          } else if (amtA == null) {
            cmp = 1; // 未定价排末
          } else if (amtB == null) {
            cmp = -1;
          } else {
            cmp = amtB.compareTo(amtA);
          }
      }
      if (cmp != 0) return cmp;
      return a.subscription.id.compareTo(b.subscription.id);
    });

    return result;
  }
}
