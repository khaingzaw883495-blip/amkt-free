import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/ad_config.dart';

/// Full-size own-ad bottom sheet shown only during a cold start for free users.
/// Eligibility is persisted locally: at most four times per local day and at
/// least six hours between displays. It intentionally uses popup_* fields,
/// never the normal banner fields.
class OwnAdPopup {
  OwnAdPopup._();

  static const _maxPerDay = 4;
  static const _gap = Duration(hours: 6);
  static const _countDateKey = 'own_popup_count_date';
  static const _countKey = 'own_popup_count';
  static const _lastShownKey = 'own_popup_last_shown_ms';

  static Future<void> showIfEligible(BuildContext context) async {
    final cfg = AdConfigService.current;
    final imageUrl = cfg.popupImageUrl;
    final link = cfg.popupImageLink;
    if (imageUrl == null || imageUrl.isEmpty || link == null || link.isEmpty) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey();
    final count = prefs.getString(_countDateKey) == today
        ? (prefs.getInt(_countKey) ?? 0)
        : 0;
    if (count >= _maxPerDay) return;

    final last = prefs.getInt(_lastShownKey);
    if (last != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(last)) <
            _gap) {
      return;
    }

    await prefs.setString(_countDateKey, today);
    await prefs.setInt(_countKey, count + 1);
    await prefs.setInt(_lastShownKey, DateTime.now().millisecondsSinceEpoch);
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => _OwnAdBottomSheet(
        imageUrl: imageUrl,
        link: link,
        title: cfg.popupImageTitle,
      ),
    );
  }

  static String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }
}

class _OwnAdBottomSheet extends StatelessWidget {
  final String imageUrl;
  final String link;
  final String? title;

  const _OwnAdBottomSheet({
    required this.imageUrl,
    required this.link,
    this.title,
  });

  Future<void> _openAd() async {
    final uri = Uri.tryParse(link);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FractionallySizedBox(
      heightFactor: 0.55,
      child: Material(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                child: Column(
                  children: [
                    const Text(
                      'Ads Sponsor',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: InkWell(
                        onTap: _openAd,
                        child: SizedBox(
                          width: double.infinity,
                          child: Image.network(
                            imageUrl,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Center(
                              child: Icon(Icons.image_not_supported, size: 48),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (title != null && title!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        title!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('ပိတ်မယ်'),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  tooltip: 'ပိတ်မယ်',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
