import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class PriceService {
  PriceService._();

  static const fallbackDisplay = '3,500 Ks / 30 days';
  static final ValueNotifier<String> display = ValueNotifier<String>(
    fallbackDisplay,
  );

  static Future<void> refresh() async {
    try {
      final response = await http
          .get(
            Uri.parse(AmktConfig.pricesJsonUrl),
            headers: const {'User-Agent': 'AmktVPN/1.1'},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return;
      final json = jsonDecode(response.body);
      final plans = json is Map ? json['plans'] : null;
      if (plans is! List || plans.isEmpty || plans.first is! Map) return;
      final plan = Map<String, dynamic>.from(plans.first as Map);
      final price = (plan['price'] ?? '').toString().trim();
      final days = (plan['days'] ?? 30).toString().trim();
      if (price.isNotEmpty) display.value = '$price / $days days';
    } catch (_) {
      // Keep the safe embedded fallback.
    }
  }
}
