import 'package:scanner_core/scanner_core.dart';
import 'package:test/test.dart';

void main() {
  group('EntitlementState', () {
    test('enforces 50 free scans per day and resets on next day', () {
      final day1 = DateTime(2026, 12, 27, 10, 0);
      var state = EntitlementState.initial(now: day1);

      expect(state.isEffectivePro, isFalse);
      expect(state.dailyLimit, 50);
      expect(state.remainingToday, 50);
      expect(state.canScan, isTrue);
      expect(state.shouldShowAds, isTrue);
      expect(state.canBatchScan, isFalse);

      for (var i = 0; i < 50; i++) {
        state = state.consumeScan(day1);
      }
      expect(state.usedToday, 50);
      expect(state.remainingToday, 0);
      expect(state.canScan, isFalse);

      // Next day automatically resets usedToday to 0
      final day2 = DateTime(2026, 12, 28, 8, 0);
      final nextDay = state.normalizedForDate(day2);
      expect(nextDay.usedToday, 0);
      expect(nextDay.remainingToday, 50);
      expect(nextDay.canScan, isTrue);
    });

    test('Pro unlocks unlimited scans, hides ads, and enables batch/export', () {
      final pro = EntitlementState.initial().copyWith(
        isPro: true,
        entitlementSource: 'revenuecat',
        usedToday: 500,
      );
      expect(pro.isEffectivePro, isTrue);
      expect(pro.canScan, isTrue);
      expect(pro.canBatchScan, isTrue);
      expect(pro.canExport, isTrue);
      expect(pro.shouldShowAds, isFalse);
    });
  });
}
