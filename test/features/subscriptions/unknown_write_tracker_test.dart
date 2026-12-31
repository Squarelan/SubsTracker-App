import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/unknown_write_tracker.dart';

void main() {
  setUpAll(ensureTimeZonesInitialized);

  const stampA = SessionStamp(serverId: 'srv-a', epoch: 1);
  const stampB = SessionStamp(serverId: 'srv-b', epoch: 1);

  test('single-flight guard isolates servers and prevents duplicate submits', () {
    final tracker = UnknownWriteTracker();
    expect(tracker.beginInFlight(stampA, 'renew:sub-1'), isTrue);
    expect(tracker.beginInFlight(stampA, 'renew:sub-1'), isFalse);
    expect(tracker.beginInFlight(stampB, 'renew:sub-1'), isTrue);
    tracker.endInFlight(stampA, 'renew:sub-1');
    expect(tracker.beginInFlight(stampA, 'renew:sub-1'), isTrue);
  });

  test('reconcile create verifies unique match and flags duplicates as ambiguous', () {
    final tracker = UnknownWriteTracker();
    tracker.recordUnknown(
      stampA,
      'create:Demo',
      UnknownWriteRecord(
        kind: UnknownWriteKind.create,
        expectedName: 'Demo',
        expectedExpiryDate: '2027-01-15',
        expectedAmount: 25,
        expectedCurrency: 'CNY',
        baselineSubIds: {'old-1'},
        recordedAt: DateTime.utc(2026, 12, 31),
        message: '状态未知',
      ),
    );

    final dup = tracker.reconcileAfterRefresh(stampA, 'create:Demo', [
      const Subscription(id: 'new-1', name: 'Demo', expiryDate: '2027-01-15', amount: 25),
      const Subscription(id: 'new-2', name: 'Demo', expiryDate: '2027-01-15', amount: 25),
    ]);
    expect(dup.status, UnknownWriteStatus.ambiguous);
    expect(tracker.getRecord(stampA, 'create:Demo'), isNotNull);

    final uniq = tracker.reconcileAfterRefresh(stampA, 'create:Demo', [
      const Subscription(id: 'old-1', name: 'Demo', expiryDate: '2027-01-15', amount: 25),
      const Subscription(id: 'new-1', name: 'Demo', expiryDate: '2027-01-15', amount: 25),
    ]);
    expect(uniq.status, UnknownWriteStatus.verifiedApplied);
    expect(uniq.matched?.id, 'new-1');
    expect(tracker.getRecord(stampA, 'create:Demo'), isNull);
  });

  test('reconcile renew checks both new payment and expiry change', () {
    final tracker = UnknownWriteTracker();
    tracker.recordUnknown(
      stampA,
      'renew:sub-1',
      UnknownWriteRecord(
        kind: UnknownWriteKind.renew,
        subscriptionId: 'sub-1',
        baselineExpiry: '2027-01-01',
        baselinePaymentIds: {'p-old'},
        expectedAmount: 19.9,
        expectedCurrency: 'CNY',
        expectedPaymentDate: '2026-12-31',
        expectedPaymentNote: '手动续订',
        recordedAt: DateTime.utc(2026, 12, 31),
        message: '状态未知',
      ),
    );

    // Only expiry changed without matching payment -> ambiguous
    final partial = tracker.reconcileAfterRefresh(stampA, 'renew:sub-1', [
      const Subscription(
        id: 'sub-1',
        name: 'Cloud',
        expiryDate: '2027-02-01',
        paymentHistory: [
          PaymentRecord(id: 'p-old', date: '2026-12-01', amount: 19.9, currency: 'CNY'),
        ],
      ),
    ]);
    expect(partial.status, UnknownWriteStatus.ambiguous);

    // Both matching payment and new expiry -> verifiedApplied
    final matched = tracker.reconcileAfterRefresh(stampA, 'renew:sub-1', [
      const Subscription(
        id: 'sub-1',
        name: 'Cloud',
        expiryDate: '2027-02-01',
        paymentHistory: [
          PaymentRecord(id: 'p-old', date: '2026-12-01', amount: 19.9, currency: 'CNY'),
          PaymentRecord(
            id: 'p-new',
            date: '2026-12-31',
            amount: 19.9,
            currency: 'CNY',
            note: '手动续订',
          ),
        ],
      ),
    ]);
    expect(matched.status, UnknownWriteStatus.verifiedApplied);
  });

  test('reconcile edit verifies notes and reminder rule count', () {
    final tracker = UnknownWriteTracker();
    tracker.recordUnknown(
      stampA,
      'edit:sub-2',
      UnknownWriteRecord(
        kind: UnknownWriteKind.edit,
        subscriptionId: 'sub-2',
        expectedName: 'Music',
        expectedExpiryDate: '2027-03-01',
        expectedAmount: 15,
        expectedCurrency: 'CNY',
        expectedNotes: '家庭拼车',
        expectedIsActive: true,
        expectedRuleCount: 0,
        recordedAt: DateTime.utc(2026, 12, 31),
        message: '状态未知',
      ),
    );
    final res = tracker.reconcileAfterRefresh(stampA, 'edit:sub-2', [
      const Subscription(
        id: 'sub-2',
        name: 'Music',
        expiryDate: '2027-03-01',
        amount: 15,
        notes: '家庭拼车',
      ),
    ]);
    expect(res.status, UnknownWriteStatus.verifiedApplied);
  });
}
