/// Default daily scan quota for Free tier users (resets daily at local midnight).
const int kDefaultFreeDailyScanLimit = 50;

/// Represents the current Free vs. Pro license and daily scan quota state.
class EntitlementState {
  const EntitlementState({
    this.isPro = false,
    this.dailyLimit = kDefaultFreeDailyScanLimit,
    this.usedToday = 0,
    this.bonusToday = 0,
    required this.dateKey,
    this.entitlementSource = 'free',
    this.proExpiresAt,
  });

  final bool isPro;
  final int dailyLimit;
  final int usedToday;
  final int bonusToday;
  final String dateKey;
  final String entitlementSource;
  final DateTime? proExpiresAt;

  static String dateKeyFor(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  factory EntitlementState.initial({
    DateTime? now,
    int dailyLimit = kDefaultFreeDailyScanLimit,
  }) {
    return EntitlementState(
      isPro: false,
      dailyLimit: dailyLimit,
      usedToday: 0,
      bonusToday: 0,
      dateKey: dateKeyFor(now ?? DateTime.now()),
    );
  }

  bool get isEffectivePro {
    if (!isPro) return false;
    final exp = proExpiresAt;
    if (exp == null) return true;
    return DateTime.now().isBefore(exp);
  }

  int get effectiveDailyCap => dailyLimit + bonusToday;

  int get remainingToday {
    if (isEffectivePro) return 999999;
    final rem = effectiveDailyCap - usedToday;
    return rem < 0 ? 0 : rem;
  }

  bool get canScan => isEffectivePro || usedToday < effectiveDailyCap;
  bool get canBatchScan => isEffectivePro;
  bool get canExport => isEffectivePro;
  bool get canUseAutomation => isEffectivePro;
  bool get shouldShowAds => !isEffectivePro;

  /// Rolls over `usedToday` and `bonusToday` to 0 when the calendar date advances.
  EntitlementState normalizedForDate([DateTime? now]) {
    final today = dateKeyFor(now ?? DateTime.now());
    if (today == dateKey) return this;
    return copyWith(
      usedToday: 0,
      bonusToday: 0,
      dateKey: today,
    );
  }

  EntitlementState consumeScan([DateTime? now]) {
    final current = normalizedForDate(now);
    return current.copyWith(usedToday: current.usedToday + 1);
  }

  EntitlementState grantBonusScans(int extra, [DateTime? now]) {
    final current = normalizedForDate(now);
    return current.copyWith(bonusToday: current.bonusToday + extra);
  }

  EntitlementState copyWith({
    bool? isPro,
    int? dailyLimit,
    int? usedToday,
    int? bonusToday,
    String? dateKey,
    String? entitlementSource,
    DateTime? proExpiresAt,
    bool clearExpiry = false,
  }) {
    return EntitlementState(
      isPro: isPro ?? this.isPro,
      dailyLimit: dailyLimit ?? this.dailyLimit,
      usedToday: usedToday ?? this.usedToday,
      bonusToday: bonusToday ?? this.bonusToday,
      dateKey: dateKey ?? this.dateKey,
      entitlementSource: entitlementSource ?? this.entitlementSource,
      proExpiresAt: clearExpiry ? null : (proExpiresAt ?? this.proExpiresAt),
    );
  }

  Map<String, dynamic> toJson() => {
    'isPro': isEffectivePro,
    'dailyLimit': dailyLimit,
    'usedToday': usedToday,
    'bonusToday': bonusToday,
    'remainingToday': remainingToday,
    'dateKey': dateKey,
    'entitlementSource': entitlementSource,
    'proExpiresAt': proExpiresAt?.toUtc().toIso8601String(),
  };

  factory EntitlementState.fromJson(
    Map<String, dynamic> json, {
    DateTime? now,
    int defaultDailyLimit = kDefaultFreeDailyScanLimit,
  }) {
    final state = EntitlementState(
      isPro: json['isPro'] == true,
      dailyLimit: (json['dailyLimit'] as num?)?.toInt() ?? defaultDailyLimit,
      usedToday: (json['usedToday'] as num?)?.toInt() ?? 0,
      bonusToday: (json['bonusToday'] as num?)?.toInt() ?? 0,
      dateKey: (json['dateKey'] as String?)?.isNotEmpty == true
          ? json['dateKey'] as String
          : dateKeyFor(now ?? DateTime.now()),
      entitlementSource: (json['entitlementSource'] as String?) ?? 'free',
      proExpiresAt: DateTime.tryParse(
        (json['proExpiresAt'] ?? '').toString(),
      )?.toLocal(),
    );
    return state.normalizedForDate(now);
  }
}
