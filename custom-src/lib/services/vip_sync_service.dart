import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'app_store.dart';

class VipSyncResult {
  final bool active;
  final DateTime? expiresAt;
  final String message;

  const VipSyncResult(this.active, this.message, {this.expiresAt});
}

/// Checks Device-ID VIP status through the AMKT bot-backed endpoint.
class VipSyncService {
  VipSyncService._();

  static Future<VipSyncResult> sync(
    AppStore store, {
    bool force = false,
  }) async {
    if (AmktConfig.vipStatusUrl.isEmpty) {
      return const VipSyncResult(false, 'VIP endpoint မထည့်ရသေးပါ');
    }
    if (!force && !store.vipCheckDue) {
      final expiresAt = store.vipExpiresAt;
      final date = expiresAt == null
          ? ''
          : '${expiresAt.year}-${expiresAt.month}-${expiresAt.day}';
      return VipSyncResult(
        store.hasVipAccess,
        store.hasVipAccess ? 'VIP သက်တမ်း $date အထိ' : 'No active VIP',
        expiresAt: expiresAt,
      );
    }
    try {
      final deviceId = await store.getOrCreateDeviceId();
      final response = await http
          .post(
            Uri.parse(AmktConfig.vipStatusUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'device_id': deviceId}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return VipSyncResult(
          false,
          'VIP status စစ်မရပါ (${response.statusCode})',
        );
      }
      final data = jsonDecode(response.body);
      final active = _isActive(data);
      final expiresAt = _expiresAt(data);
      await store.markVipChecked();
      await store.setVipAccess(active, expiresAt: expiresAt);
      final date = expiresAt == null
          ? ''
          : '${expiresAt.year}-${expiresAt.month}-${expiresAt.day}';
      return VipSyncResult(
        active,
        active ? 'VIP သက်တမ်း $date အထိ' : 'No active VIP',
        expiresAt: expiresAt,
      );
    } catch (_) {
      return const VipSyncResult(
        false,
        'VIP status စစ်ရာတွင် connection error ဖြစ်ပါသည်',
      );
    }
  }

  static bool _isActive(Object? data) {
    if (data == true) return true;
    if (data is String && data.toLowerCase() == 'active') return true;
    if (data is! Map<String, dynamic>) return false;
    final nested = data['data'] ?? data['result'];
    return data['active'] == true ||
        data['is_active'] == true ||
        data['vip'] == true ||
        data['is_vip'] == true ||
        data['status']?.toString().toLowerCase() == 'active' ||
        (nested != null && _isActive(nested));
  }

  static DateTime? _expiresAt(Object? data) {
    if (data is! Map<String, dynamic>) return null;
    final raw = data['expires_at'] ?? data['expiresAt'];
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed;
    }
    final nested = data['data'] ?? data['result'];
    return nested == null ? null : _expiresAt(nested);
  }
}
