import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../config/monetization_config.dart';

class ProPurchaseOutcome {
  const ProPurchaseOutcome({
    required this.success,
    required this.isPro,
    this.message,
  });

  final bool success;
  final bool isPro;
  final String? message;
}

/// Manages Pro subscriptions and lifetime purchases via RevenueCat (`purchases_flutter`).
class EntitlementService {
  bool _configured = false;
  bool get isConfigured => _configured;

  Offerings? _cachedOfferings;
  Offerings? get offerings => _cachedOfferings;

  void Function(bool isPro)? onProStatusChanged;

  Future<bool> init() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return false;
    final apiKey = MonetizationConfig.revenueCatApiKey;
    if (apiKey.isEmpty) {
      return false;
    }

    try {
      if (kDebugMode) {
        await Purchases.setLogLevel(LogLevel.warn);
      }
      await Purchases.configure(PurchasesConfiguration(apiKey));
      _configured = true;

      Purchases.addCustomerInfoUpdateListener((info) {
        final active = _hasProEntitlement(info);
        onProStatusChanged?.call(active);
      });

      final info = await Purchases.getCustomerInfo();
      await fetchOfferings();
      return _hasProEntitlement(info);
    } catch (_) {
      return false;
    }
  }

  Future<Offerings?> fetchOfferings() async {
    if (!_configured) return null;
    try {
      _cachedOfferings = await Purchases.getOfferings();
      return _cachedOfferings;
    } catch (_) {
      return null;
    }
  }

  List<Package> get availablePackages {
    final current = _cachedOfferings?.current;
    if (current == null) return const <Package>[];
    return current.availablePackages;
  }

  Future<ProPurchaseOutcome> purchasePackage(Package package) async {
    if (!_configured) {
      return const ProPurchaseOutcome(
        success: false,
        isPro: false,
        message: 'RevenueCat API key not configured yet.',
      );
    }
    try {
      final result = await Purchases.purchase(PurchaseParams.package(package));
      final pro = _hasProEntitlement(result.customerInfo);
      onProStatusChanged?.call(pro);
      return ProPurchaseOutcome(
        success: pro,
        isPro: pro,
        message: pro ? 'Scanner Pro unlocked!' : 'Purchase did not activate Pro.',
      );
    } catch (_) {
      return const ProPurchaseOutcome(
        success: false,
        isPro: false,
        message: 'Purchase cancelled or failed.',
      );
    }
  }

  Future<ProPurchaseOutcome> restorePurchases() async {
    if (!_configured) {
      return const ProPurchaseOutcome(
        success: false,
        isPro: false,
        message: 'RevenueCat API key not configured yet.',
      );
    }
    try {
      final info = await Purchases.restorePurchases();
      final pro = _hasProEntitlement(info);
      onProStatusChanged?.call(pro);
      return ProPurchaseOutcome(
        success: pro,
        isPro: pro,
        message: pro
            ? 'Scanner Pro restored!'
            : 'No active Pro purchase found on this store account.',
      );
    } catch (_) {
      return const ProPurchaseOutcome(
        success: false,
        isPro: false,
        message: 'Could not restore purchases right now.',
      );
    }
  }

  bool _hasProEntitlement(CustomerInfo info) {
    return info.entitlements.active.containsKey(
      MonetizationConfig.proEntitlementId,
    );
  }
}
