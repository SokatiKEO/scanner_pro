import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:scanner_core/scanner_core.dart';

/// Central configuration for RevenueCat (`purchases_flutter`) and Google AdMob.
///
/// Replace the empty production constants below (or pass via `--dart-define`)
/// before building your Play Store / App Store release bundle.
class MonetizationConfig {
  const MonetizationConfig._();

  static const String androidPackageId = 'com.scannerpro.scanner_pro_mobile';

  /// Free tier daily scan limit shared across Scan-to-PC and the Android IME keyboard.
  static const int freeDailyScanLimit = kDefaultFreeDailyScanLimit; // 50

  /// RevenueCat entitlement identifier configured in the RevenueCat dashboard.
  static const String proEntitlementId = 'pro';

  /// RevenueCat public SDK keys (overridable via `--dart-define=RC_ANDROID_KEY=...`).
  static const String _rcAndroidKey = String.fromEnvironment(
    'RC_ANDROID_KEY',
    defaultValue: 'goog_AILniSGwoDiTcMtqoPdWBSCnnjY',
  );
  static const String _rcIosKey = String.fromEnvironment(
    'RC_IOS_KEY',
    defaultValue: '',
  );

  // Google official AdMob TEST Ad Unit IDs (safe for development & QA).
  static const String _testAppOpenAndroid =
      'ca-app-pub-3940256099942544/9257395921';
  static const String _testAppOpenIos =
      'ca-app-pub-3940256099942544/5575463023';
  static const String _testBannerAndroid =
      'ca-app-pub-3940256099942544/6300978111';
  static const String _testBannerIos =
      'ca-app-pub-3940256099942544/2934735716';

  // Real AdMob Production Ad Unit IDs (auto-used in release builds; debug builds stay on Google Test IDs).
  static const String _prodAppOpenAndroid = String.fromEnvironment(
    'ADMOB_APP_OPEN_ANDROID',
    defaultValue: 'ca-app-pub-6098141690057393/8073035203',
  );
  static const String _prodAppOpenIos = String.fromEnvironment(
    'ADMOB_APP_OPEN_IOS',
    defaultValue: '',
  );
  static const String _prodBannerAndroid = String.fromEnvironment(
    'ADMOB_BANNER_ANDROID',
    defaultValue: 'ca-app-pub-6098141690057393/4251696925',
  );
  static const String _prodBannerIos = String.fromEnvironment(
    'ADMOB_BANNER_IOS',
    defaultValue: '',
  );

  static String get revenueCatApiKey {
    if (Platform.isAndroid) return _rcAndroidKey;
    if (Platform.isIOS) return _rcIosKey;
    return '';
  }

  static bool get isRevenueCatConfigured => revenueCatApiKey.trim().isNotEmpty;

  static String get appOpenAdUnitId {
    if (Platform.isAndroid) {
      if (!kDebugMode && _prodAppOpenAndroid.isNotEmpty) {
        return _prodAppOpenAndroid;
      }
      return _testAppOpenAndroid;
    }
    if (Platform.isIOS) {
      if (!kDebugMode && _prodAppOpenIos.isNotEmpty) {
        return _prodAppOpenIos;
      }
      return _testAppOpenIos;
    }
    return '';
  }

  static String get bannerAdUnitId {
    if (Platform.isAndroid) {
      if (!kDebugMode && _prodBannerAndroid.isNotEmpty) {
        return _prodBannerAndroid;
      }
      return _testBannerAndroid;
    }
    if (Platform.isIOS) {
      if (!kDebugMode && _prodBannerIos.isNotEmpty) {
        return _prodBannerIos;
      }
      return _testBannerIos;
    }
    return '';
  }
}
