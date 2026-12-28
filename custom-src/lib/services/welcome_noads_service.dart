import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_store.dart';

class WelcomeNoAdsResult {
  final bool granted;
  final DateTime? expiresAt;
  final String message;

  const WelcomeNoAdsResult({
    required this.granted,
    required this.message,
    this.expiresAt,
  });
}

/// Grants the one-time three-day welcome No-Ads offer to genuinely new installs.
/// This is intentionally separate from VIP/No-Ads codes and never unlocks servers.
class WelcomeNoAdsService {
  WelcomeNoAdsService._();

  static const endpoint =
      'https://n8n.marratethu.web.id/webhook/amkt-welcome-noads';
  static Future<WelcomeNoAdsResult?>? _inFlight;

  static Future<WelcomeNoAdsResult?> claimIfEligible(AppStore store) async {
    final running = _inFlight;
    if (running != null) return running;
    final future = _claim(store);
    _inFlight = future;
    try {
      return await future;
    } finally {
      _inFlight = null;
    }
  }

  static Future<WelcomeNoAdsResult?> _claim(AppStore store) async {
    if (store.welcomeNoAdsClaimed) return null;

    final prefs = await SharedPreferences.getInstance();
    if (_hasReturningUserData(prefs)) {
      await store.markWelcomeNoAdsClaimed();
      return null;
    }

    try {
      final deviceId = await store.getOrCreateDeviceId();
      final response = await http
          .post(
            Uri.parse(endpoint),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'device_id': deviceId}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final granted = decoded['granted'] == true;
      final alreadyClaimed = decoded['already_claimed'] == true;
      final existingUser = decoded['existing_user'] == true;
      final expiresAt = _parseDate(decoded['expires_at']);

      if (!granted && !alreadyClaimed && !existingUser) return null;
      await store.markWelcomeNoAdsClaimed();
      if (!granted) return null;

      await store.saveWelcomeNoAds(expiresAt);
      return WelcomeNoAdsResult(
        granted: true,
        expiresAt: expiresAt,
        message: (decoded['message'] as String?)?.trim().isNotEmpty == true
            ? (decoded['message'] as String).trim()
            : 'ကြိုဆိုပါတယ်၊ ကြော်ငြာ ၃ ရက် ပိတ်ပေးထားပါတယ်။',
      );
    } catch (_) {
      // Do not mark the claim on timeout/network failure; retry next launch.
      return null;
    }
  }

  static DateTime? _parseDate(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }

  static bool _hasReturningUserData(SharedPreferences prefs) {
    const oldUserKeys = <String>{
      'active_users_anonymous_session_id',
      'time_credit_remaining_seconds',
      'time_credit_extends_date',
      'time_credit_extends_used',
      'noads_device_id',
      'noads_code',
      'noads_expires_at',
      'vip_active',
      'vip_expires_at',
      'vip_last_check_at',
      'connect_ad_access_until',
      'subscriptions',
      'servers_cache',
      'selected_server_id',
      'favourite_server_ids',
      'subscription_userinfo',
      'connection_history',
      'total_data_bytes',
      'server_use_counts',
    };
    return oldUserKeys.any(prefs.containsKey);
  }
}
