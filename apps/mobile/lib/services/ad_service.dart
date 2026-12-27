import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../config/monetization_config.dart';

/// Handles Google AdMob initialization and the policy-compliant App Open video ad
/// displayed once on cold launch for Free-tier users (never inside the Android IME).
class AdService {
  bool _initialized = false;
  bool _launchAdAttempted = false;
  AppOpenAd? _appOpenAd;

  bool get isSupported => Platform.isAndroid || Platform.isIOS;

  Future<void> init() async {
    if (!isSupported || _initialized) return;
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
    } catch (_) {
      // Non-fatal if Play Services is unavailable
    }
  }

  /// Loads and immediately displays an App Open ad once on first app launch
  /// when [isPro] is false.
  Future<void> showLaunchAppOpenAdIfEligible({required bool isPro}) async {
    if (isPro || !isSupported || _launchAdAttempted) return;
    _launchAdAttempted = true;

    await init();
    if (!_initialized) return;

    final unitId = MonetizationConfig.appOpenAdUnitId;
    if (unitId.isEmpty) return;

    try {
      await AppOpenAd.load(
        adUnitId: unitId,
        request: const AdRequest(),
        adLoadCallback: AppOpenAdLoadCallback(
          onAdLoaded: (AppOpenAd ad) {
            _appOpenAd = ad;
            ad.fullScreenContentCallback = FullScreenContentCallback(
              onAdDismissedFullScreenContent: (ad) {
                ad.dispose();
                _appOpenAd = null;
              },
              onAdFailedToShowFullScreenContent: (ad, _) {
                ad.dispose();
                _appOpenAd = null;
              },
            );
            ad.show();
          },
          onAdFailedToLoad: (_) {
            _appOpenAd = null;
          },
        ),
      );
    } catch (_) {}
  }

  void dispose() {
    _appOpenAd?.dispose();
    _appOpenAd = null;
  }
}

/// Anchored bottom AdMob Banner shown only to Free-tier users inside the main Flutter app.
class AdBannerStrip extends StatefulWidget {
  const AdBannerStrip({
    super.key,
    required this.showAd,
    this.enabled = true,
  });

  final bool showAd;
  final bool enabled;

  @override
  State<AdBannerStrip> createState() => _AdBannerStripState();
}

class _AdBannerStripState extends State<AdBannerStrip> {
  BannerAd? _bannerAd;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _syncAd();
  }

  @override
  void didUpdateWidget(covariant AdBannerStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showAd != widget.showAd || oldWidget.enabled != widget.enabled) {
      _syncAd();
    }
  }

  void _syncAd() {
    if (!widget.showAd ||
        !widget.enabled ||
        !(Platform.isAndroid || Platform.isIOS)) {
      _disposeAd();
      return;
    }
    if (_bannerAd != null) return;

    final unitId = MonetizationConfig.bannerAdUnitId;
    if (unitId.isEmpty) return;

    final ad = BannerAd(
      adUnitId: unitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _loaded = false;
            });
          }
        },
      ),
    );
    _bannerAd = ad;
    ad.load();
  }

  void _disposeAd() {
    _bannerAd?.dispose();
    _bannerAd = null;
    if (_loaded && mounted) {
      setState(() => _loaded = false);
    } else {
      _loaded = false;
    }
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showAd || !widget.enabled || !_loaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surface,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: SizedBox(
        width: _bannerAd!.size.width.toDouble(),
        height: _bannerAd!.size.height.toDouble(),
        child: AdWidget(ad: _bannerAd!),
      ),
    );
  }
}
