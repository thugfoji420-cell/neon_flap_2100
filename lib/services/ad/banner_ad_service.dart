import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_analytics.dart';
import 'ad_constants.dart';

/// Manages banner ad lifecycle with auto-reload and exponential backoff retry.
class BannerAdService {
  BannerAdService(this._analytics);

  final AdAnalytics _analytics;

  BannerAd? _bannerAd;
  int _retryCount = 0;
  Timer? _retryTimer;
  static const int _maxRetries = 5;
  static const Duration _baseRetryDelay = Duration(seconds: 5);

  BannerAd? get bannerAd => _bannerAd;
  bool get isLoaded => _bannerAd != null;

  Future<void> load() async {
    if (_bannerAd != null) return;
    _analytics.log(AdEventType.bannerLoaded, {'attempt': _retryCount + 1});

    final unitId = AdConstants.bannerAdUnitId;
    _bannerAd = BannerAd(
      adUnitId: unitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          _retryCount = 0;
          _analytics.log(AdEventType.bannerLoaded);
        },
        onAdFailedToLoad: (ad, error) {
          _analytics.log(AdEventType.bannerFailed, {'error': error.message});
          ad.dispose();
          _bannerAd = null;
          _scheduleRetry();
        },
        onAdClicked: (_) =>
            _analytics.log(AdEventType.bannerClicked),
        onAdClosed: (_) => _analytics.log(AdEventType.bannerClosed),
      ),
    )..load();
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    if (_retryCount >= _maxRetries) {
      if (kDebugMode) debugPrint('BannerAdService: max retries reached');
      return;
    }
    final delay = _baseRetryDelay * pow(2, _retryCount);
    _retryCount++;
    if (kDebugMode) {
      debugPrint('BannerAdService: retry $_retryCount in $delay');
    }
    _retryTimer = Timer(delay, load);
  }

  void dispose() {
    _retryTimer?.cancel();
    _bannerAd?.dispose();
    _bannerAd = null;
    _retryCount = 0;
  }
}
