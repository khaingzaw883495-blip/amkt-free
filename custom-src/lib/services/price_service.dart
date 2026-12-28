import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class PricePlan {
  final String nameMy;
  final String nameEn;
  final String price;
  final int days;

  const PricePlan({
    required this.nameMy,
    required this.nameEn,
    required this.price,
    required this.days,
  });

  String displayLineFor(String languageCode) =>
      '${languageCode == 'en' ? nameEn : nameMy} — $price';
}

class PriceService {
  PriceService._();

  static const _fallbackPlans = <PricePlan>[
    PricePlan(
      nameMy: 'ကြော်ငြာဖျောက် သီးသန့် ၁ လ',
      nameEn: 'No-Ads Only — 1 Month',
      price: '1,500 Ks',
      days: 30,
    ),
    PricePlan(
      nameMy: 'VIP Server + ကြော်ငြာဖျောက် ၁ လ',
      nameEn: 'VIP Server + No Ads — 1 Month',
      price: '4,000 Ks',
      days: 30,
    ),
    PricePlan(
      nameMy: 'VIP Server + ကြော်ငြာဖျောက် ၂ လ',
      nameEn: 'VIP Server + No Ads — 2 Months',
      price: '7,500 Ks',
      days: 60,
    ),
    PricePlan(
      nameMy: 'VIP Server + ကြော်ငြာဖျောက် ၃ လ',
      nameEn: 'VIP Server + No Ads — 3 Months',
      price: '11,000 Ks',
      days: 90,
    ),
  ];

  static final ValueNotifier<List<PricePlan>> plans =
      ValueNotifier<List<PricePlan>>(_fallbackPlans);

  static final ValueNotifier<String> display = ValueNotifier<String>(
    _fallbackPlans.first.displayLineFor('my'),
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
      final rawPlans = json is Map ? json['plans'] : null;
      if (rawPlans is! List) return;
      final parsed = rawPlans
          .whereType<Map>()
          .toList()
          .asMap()
          .entries
          .map((entry) {
            final raw = entry.value;
            final fallback = entry.key < _fallbackPlans.length
                ? _fallbackPlans[entry.key]
                : null;
            return PricePlan(
              nameMy: (raw['name_my'] ?? raw['name'] ?? fallback?.nameMy ?? '')
                  .toString()
                  .trim(),
              nameEn: (raw['name_en'] ?? fallback?.nameEn ?? raw['name'] ?? '')
                  .toString()
                  .trim(),
              price: (raw['price'] ?? '').toString().trim(),
              days:
                  int.tryParse('${raw['days'] ?? fallback?.days ?? 30}') ?? 30,
            );
          })
          .where(
            (plan) =>
                plan.nameMy.isNotEmpty &&
                plan.nameEn.isNotEmpty &&
                plan.price.isNotEmpty,
          )
          .toList(growable: false);
      if (parsed.isEmpty) return;
      plans.value = parsed;
      display.value = parsed.first.displayLineFor('my');
    } catch (_) {
      // Keep the safe embedded fallback.
    }
  }
}
