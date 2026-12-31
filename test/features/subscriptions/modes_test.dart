import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/dashboard_dates.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/core/domain/subscription_modes.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';

void main() {
  group('Subscription Modes Contract (M01–M07)', () {
    test('matches all 24 frozen transitions.json vectors', () {
      final raw = File('contracts/subscription-modes/v1/transitions.json')
          .readAsStringSync();
      final vectors = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      expect(vectors, hasLength(24));

      for (final c in vectors) {
        final actual = decideLifecycleTransition(
          subscriptionMode: c['subscriptionMode'] as String? ?? '',
          expiryDay: c['expiryDay'] as String?,
          expiryAction: c['expiryAction'] as String?,
          lifecycleState: c['lifecycleState'] as String? ?? 'normal',
          isActive: c['isActive'] == true,
          revision: (c['revision'] as num?)?.toInt() ?? 0,
          taskRevision: (c['taskRevision'] as num?)?.toInt(),
          nowIso: c['now'] as String,
          timezone: c['timezone'] as String,
          processedAt: c['processedAt'] as String?,
          purgeAt: c['purgeAt'] as String?,
        );
        expect(actual, c['expected'], reason: 'vector ${c['id']}');
      }
    });

    test('round-trips nullable fields for all 6 canonical payloads and unknown mode', () {
      final raw = File('contracts/subscription-modes/v1/payloads.json')
          .readAsStringSync();
      final payloads = jsonDecode(raw) as Map<String, dynamic>;
      final creates = (payloads['create'] as List).cast<Map<String, dynamic>>();
      expect(creates, hasLength(6));

      for (final item in creates) {
        final sub = Subscription.fromJson({
          ...item,
          'id': 'sub-${item['subscriptionMode']}-${item['expiryAction'] ?? 'none'}',
        });
        expect(sub.isUnknownMode, isFalse);
        final json = sub.toJson();
        if (item['subscriptionMode'] == 'lifetime') {
          expect(sub.mode, SubscriptionMode.lifetime);
          expect(sub.parsedExpiryDate, isNull);
          expect(sub.canRenew, isFalse);
          expect(sub.canScheduleExpiry, isFalse);
          expect(sub.isRecurring, isFalse);
          expect(sub.expiryLabel, '永久有效');
          expect(json['expiryDate'], isNull);
        } else if (item['subscriptionMode'] == 'once') {
          expect(sub.mode, SubscriptionMode.once);
          expect(sub.canRenew, isFalse);
          expect(sub.canScheduleExpiry, isTrue);
          expect(sub.isRecurring, isFalse);
          expect(ExpiryAction.tryParse(sub.expiryAction), ExpiryAction.tryParse(item['expiryAction'] as String?));
        } else {
          expect(sub.canRenew, isTrue);
          expect(sub.isRecurring, isTrue);
        }
      }

      final unknown = Subscription.fromJson({
        'id': 'sub-unknown',
        'name': 'Future Plan',
        'subscriptionMode': 'alien_v9',
        'expiryDate': '2027-02-01T00:00:00Z',
        'isActive': true,
      });
      expect(unknown.isUnknownMode, isTrue);
      expect(unknown.canRenew, isFalse);
      expect(unknown.canScheduleExpiry, isFalse);
    });

    test('filters lifetime, unknown, non-normal, and expired once from scheduler & widget', () {
      final now = DateTime.utc(2027, 1, 16, 2, 0); // Shanghai 2027-01-16 10:00
      final rule = const ReminderRule(
        id: 'r1',
        type: 'before_expiry',
        value: 3,
        unit: 'days',
        matchMode: 'exact',
      );
      final subs = [
        Subscription.fromJson({
          'id': 'cycle-ok',
          'name': 'Cycle Active',
          'subscriptionMode': 'cycle',
          'expiryDate': '2027-01-20T00:00:00Z',
          'isActive': true,
          'reminderRules': [rule.toJson()],
        }),
        Subscription.fromJson({
          'id': 'life-1',
          'name': 'Lifetime Tool',
          'subscriptionMode': 'lifetime',
          'expiryDate': null,
          'isActive': true,
          'reminderRules': [rule.toJson()],
        }),
        Subscription.fromJson({
          'id': 'once-expired',
          'name': 'Expired Once',
          'subscriptionMode': 'once',
          'expiryAction': 'keep',
          'expiryDate': '2027-01-15',
          'isActive': true,
          'reminderRules': [rule.toJson()],
        }),
        Subscription.fromJson({
          'id': 'once-future',
          'name': 'Future Once',
          'subscriptionMode': 'once',
          'expiryAction': 'archive',
          'expiryDate': '2027-01-18',
          'isActive': true,
          'reminderRules': [rule.toJson()],
        }),
        Subscription.fromJson({
          'id': 'trashed-1',
          'name': 'Trashed Sub',
          'subscriptionMode': 'once',
          'lifecycleState': 'trashed',
          'expiryDate': '2027-01-20',
          'isActive': true,
        }),
        Subscription.fromJson({
          'id': 'unknown-1',
          'name': 'Unknown Sub',
          'subscriptionMode': 'v99',
          'expiryDate': '2027-01-20',
          'isActive': true,
        }),
      ];

      final plan = buildLocalReminderPlan(
        subscriptions: subs,
        notificationHours: const ['09:00', '21:00'],
        timezone: 'Asia/Shanghai',
        now: now,
      );
      final plannedIds = plan.map((e) => e.subscriptionId).toSet();
      expect(plannedIds, contains('cycle-ok'));
      expect(plannedIds, isNot(contains('life-1')));
      expect(plannedIds, isNot(contains('once-expired')));
      expect(plannedIds, isNot(contains('trashed-1')));
      expect(plannedIds, isNot(contains('unknown-1')));

      final snapshot = WidgetSnapshot.fromAppData(
        bootstrap: BootstrapData(
          version: '3.0.0',
          serverTime: now.toIso8601String(),
          config: const SafeConfig({}),
          categories: const [],
          subscriptions: subs,
          timezone: 'Asia/Shanghai',
        ),
        now: now,
      );
      final widgetIds = snapshot.upcomingItems.map((e) => e.id).toSet();
      expect(widgetIds, containsAll(['cycle-ok', 'once-future']));
      expect(widgetIds, isNot(contains('life-1')));
      expect(widgetIds, isNot(contains('once-expired')));
      expect(widgetIds, isNot(contains('trashed-1')));
      expect(widgetIds, isNot(contains('unknown-1')));
      // Lifetime still counts as active when dashboard summary is absent
      expect(snapshot.activeCount, 5);
    });

    test('parses purged payment and once upcoming dashboard flags', () {
      final p = DashboardPaymentEntry.fromJson({
        'id': 'pay-1',
        'name': '旧券',
        'amount': 12,
        'currency': 'CNY',
        'paymentDate': '2027-01-10',
        'subscriptionPurged': true,
      });
      expect(p.subscriptionPurged, isTrue);

      final u = DashboardUpcomingEntry.fromJson({
        'subscriptionId': 'once-1',
        'name': '流量券',
        'subscriptionMode': 'once',
        'canRenew': false,
        'renewalDate': '2027-01-15',
      });
      expect(u.isOnce, isTrue);
      expect(u.canRenew, isFalse);
    });
  });
}
