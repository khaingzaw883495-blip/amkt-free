import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Google AdMob test ads only. Replace unit IDs with production IDs only after
/// the app is approved and the real AdMob account is ready.
class AdMobService {
  AdMobService._();

  static const bannerUnitId = 'ca-app-pub-3940256099942544/6300978111';
  static const interstitialUnitId = 'ca-app-pub-3940256099942544/1033173712';
  static const rewardedUnitId = 'ca-app-pub-3940256099942544/5224354917';
  static const appOpenUnitId = 'ca-app-pub-3940256099942544/9257395921';
  static const _appOpenLastShownKey = 'app_open_ad_last_shown_at';
  static DateTime? _appOpenLastShownAt;
  static bool _appOpenShowing = false;

  static Future<void> initialize() async {
    await MobileAds.instance.initialize();
  }

  /// Shows the official Google test App Open ad at most once every three hours.
  static Future<bool> showAppOpenIfEligible({required bool isPaid}) async {
    if (isPaid || _appOpenShowing) return false;
    final prefs = await SharedPreferences.getInstance();
    final storedLast = DateTime.tryParse(
      prefs.getString(_appOpenLastShownKey) ?? '',
    );
    final last = storedLast ?? _appOpenLastShownAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(hours: 3)) {
      return false;
    }
    _appOpenShowing = true;
    final completer = Completer<bool>();
    await AppOpenAd.load(
      adUnitId: appOpenUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdShowedFullScreenContent: (_) {
              _appOpenLastShownAt = DateTime.now();
              unawaited(
                prefs.setString(
                  _appOpenLastShownKey,
                  _appOpenLastShownAt!.toIso8601String(),
                ),
              );
            },
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(true);
            },
            onAdFailedToShowFullScreenContent: (ad, _) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(false);
            },
          );
          ad.show();
        },
        onAdFailedToLoad: (_) {
          if (!completer.isCompleted) completer.complete(false);
        },
      ),
    );
    final shown = await completer.future;
    _appOpenShowing = false;
    return shown;
  }

  static Future<bool> showInterstitial() async {
    final completer = Completer<bool>();
    await InterstitialAd.load(
      adUnitId: interstitialUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(true);
            },
            onAdFailedToShowFullScreenContent: (ad, _) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(false);
            },
          );
          ad.show();
        },
        onAdFailedToLoad: (_) {
          if (!completer.isCompleted) completer.complete(false);
        },
      ),
    );
    return completer.future;
  }

  static Future<bool> showRewarded() async {
    final completer = Completer<bool>();
    var earned = false;
    await RewardedAd.load(
      adUnitId: rewardedUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(earned);
            },
            onAdFailedToShowFullScreenContent: (ad, _) {
              ad.dispose();
              if (!completer.isCompleted) completer.complete(false);
            },
          );
          ad.show(
            onUserEarnedReward: (_, __) {
              earned = true;
            },
          );
        },
        onAdFailedToLoad: (_) {
          if (!completer.isCompleted) completer.complete(false);
        },
      ),
    );
    return completer.future;
  }
}
