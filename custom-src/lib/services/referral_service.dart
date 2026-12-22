import 'dart:convert';

import 'package:http/http.dart' as http;

class ReferralData {
  final bool ok;
  final String? message;
  final String code;
  final int verifiedBuyers;
  final int pendingBuyers;
  final int rewardDaysEarned;

  const ReferralData({
    required this.ok,
    this.message,
    this.code = '',
    this.verifiedBuyers = 0,
    this.pendingBuyers = 0,
    this.rewardDaysEarned = 0,
  });

  factory ReferralData.fromJson(Map<String, dynamic> json) {
    int asInt(String key) => (json[key] as num?)?.toInt() ?? 0;
    return ReferralData(
      ok: json['ok'] == true || json['valid'] == true,
      message: json['message']?.toString(),
      code: (json['referral_code'] ?? json['code'] ?? '').toString(),
      verifiedBuyers: asInt('verified_buyers') != 0
          ? asInt('verified_buyers')
          : asInt('referral_count'),
      pendingBuyers: asInt('pending_buyers') != 0
          ? asInt('pending_buyers')
          : asInt('pending_count'),
      rewardDaysEarned: asInt('reward_days_earned'),
    );
  }
}

class ReferralService {
  static const _createUrl =
      'https://n8n.marratethu.web.id/webhook/amkt-referral-create-or-get';
  static const _statusUrl =
      'https://n8n.marratethu.web.id/webhook/amkt-referral-status';
  static const _validateUrl =
      'https://n8n.marratethu.web.id/webhook/amkt-referral-validate';

  static Future<Map<String, dynamic>> _post(
    String url,
    Map<String, dynamic> body,
  ) async {
    final response = await http
        .post(
          Uri.parse(url),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Server error ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw const FormatException('Invalid response');
    return Map<String, dynamic>.from(decoded);
  }

  static Future<ReferralData> createOrGet(String deviceId) async {
    final json = await _post(_createUrl, {'device_id': deviceId});
    return ReferralData.fromJson(json);
  }

  static Future<ReferralData> status(String deviceId) async {
    final json = await _post(_statusUrl, {'device_id': deviceId});
    return ReferralData.fromJson(json);
  }

  static Future<ReferralData> validate({
    required String referralCode,
    required String buyerDeviceId,
  }) async {
    final json = await _post(_validateUrl, {
      'referral_code': referralCode.trim().toUpperCase(),
      'buyer_device_id': buyerDeviceId,
    });
    return ReferralData.fromJson(json);
  }
}
