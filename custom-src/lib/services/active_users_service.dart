import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ActiveUsersService {
  ActiveUsersService._();

  static final instance = ActiveUsersService._();
  static final _endpoint = Uri.parse(
    'https://n8n.marratethu.web.id/webhook/amkt-active-users',
  );
  static const _sessionIdKey = 'active_users_anonymous_session_id';

  final ValueNotifier<int?> activeUsers = ValueNotifier<int?>(null);
  Timer? _heartbeatTimer;
  String? _sessionId;
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    final prefs = await SharedPreferences.getInstance();
    _sessionId = prefs.getString(_sessionIdKey);
    if (_sessionId == null || _sessionId!.isEmpty) {
      _sessionId = _uuidV4();
      await prefs.setString(_sessionIdKey, _sessionId!);
    }

    // First heartbeat immediately after app startup.
    await _sendHeartbeat();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      unawaited(_sendHeartbeat());
    });
  }

  Future<void> _sendHeartbeat() async {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    try {
      final response = await http
          .post(
            _endpoint,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'session_id': sessionId}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) return;
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) return;
      final count = (data['active_users'] as num?)?.toInt();
      if (count != null && count >= 0) {
        activeUsers.value = count;
      }
    } catch (_) {
      // Keep the last known count and stay silent when offline or unavailable.
    }
  }

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}
