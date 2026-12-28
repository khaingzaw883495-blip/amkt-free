import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/ad_config.dart';
import '../services/admob_service.dart';

/// Google AdMob test banner shown in free-user ad slots.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  late final BannerAd _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _ad = BannerAd(
      adUnitId: AdMobService.bannerUnitId,
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) setState(() => _loaded = false);
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _ad.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    return SizedBox(
      width: _ad.size.width.toDouble(),
      height: _ad.size.height.toDouble(),
      child: AdWidget(ad: _ad),
    );
  }
}

/// The AMKT channel's dedicated Own Ad banner. This is kept separate from
/// AdMob and remains at the top of Home and in the startup sponsor popup.
class OwnAdBanner extends StatefulWidget {
  const OwnAdBanner({super.key});

  @override
  State<OwnAdBanner> createState() => _OwnAdBannerState();
}

class _OwnAdBannerState extends State<OwnAdBanner> {
  @override
  void initState() {
    super.initState();
    AdConfigService.addListener(_onAdConfigChanged);
  }

  @override
  void dispose() {
    AdConfigService.removeListener(_onAdConfigChanged);
    super.dispose();
  }

  void _onAdConfigChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cfg = AdConfigService.current;
    final imageUrl = cfg.bannerImageUrl;
    final link = cfg.bannerImageLink ?? AmktConfig.telegramUrl;
    return InkWell(
      onTap: () =>
          launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
      child: Container(
        width: 320,
        height: 50,
        decoration: BoxDecoration(
          color: const Color(0xFF1E1A3A),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFF8B5CF6).withValues(alpha: 0.5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageUrl != null && imageUrl.isNotEmpty)
              Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _builtInOwnAd(),
              )
            else
              _builtInOwnAd(),
          ],
        ),
      ),
    );
  }

  Widget _builtInOwnAd() {
    return Container(
      color: const Color(0xFF1E1A3A),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF8B5CF6), Color(0xFF22D3EE)],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.bolt, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          const Text(
            'AMKT VPN',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            't.me/amktvpn',
            style: TextStyle(fontSize: 13, color: Color(0xFF22D3EE)),
          ),
        ],
      ),
    );
  }
}
