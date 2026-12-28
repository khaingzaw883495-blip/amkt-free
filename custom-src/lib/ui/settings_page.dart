import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/app_store.dart';
import '../services/buyer_servers.dart';
import '../services/fcm_service.dart';
import '../services/referral_service.dart';
import '../services/theme_mode.dart';
import '../services/vpn_engine.dart';
import '../services/vip_sync_service.dart';
import 'battery_guide_page.dart';
import 'history_page.dart';
import 'per_app_vpn_page.dart';

/// Settings tab (v1.0.10): Device ID VIP sync, manual key & subscription entry,
/// Theme, Total Data Usage + Reset, Connection History,
/// Battery Optimization guide, Kill Switch, and Per-App VPN.
class SettingsTab extends StatefulWidget {
  final AppStore store;
  final VoidCallback? onNoAdsChanged;
  final VoidCallback? onDataUsageReset;
  final Future<void> Function()? onCheckForUpdate;

  const SettingsTab({
    super.key,
    required this.store,
    this.onNoAdsChanged,
    this.onDataUsageReset,
    this.onCheckForUpdate,
  });

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  AppStore get _store => widget.store;
  String _tr(String my, String en) => _store.languageCode == 'en' ? en : my;

  bool _syncBusy = false;
  bool _referralBusy = false;
  ReferralData? _referral;
  final _referralCodeController = TextEditingController();
  late final Future<String> _deviceIdFuture;

  @override
  void initState() {
    super.initState();
    _deviceIdFuture = _store.getOrCreateDeviceId();
    _loadReferral();
  }

  @override
  void dispose() {
    _referralCodeController.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _setTheme(String mode) async {
    await _store.setThemeMode(mode);
    appThemeMode.value = themeModeFromString(mode);
    if (mounted) setState(() {});
  }

  Future<void> _setLanguage(String code) async {
    await _store.setLanguageCode(code);
    if (mounted) setState(() {});
  }

  Future<void> _syncVip() async {
    if (!mounted) return;
    setState(() => _syncBusy = true);
    final result = await VipSyncService.sync(_store, force: true);
    if (!mounted) return;
    if (result.active) {
      await BuyerServersService.refreshBuyerServers(_store);
    }
    await FcmService.syncTierTopic(isPaid: _store.hasPaidAccess);
    setState(() => _syncBusy = false);
    _snack(
      _tr(
        result.message,
        result.active ? 'VIP status synced' : 'No active VIP found',
      ),
    );
    widget.onNoAdsChanged?.call();
    setState(() {});
  }

  Future<void> _loadReferral() async {
    try {
      final deviceId = await _deviceIdFuture;
      final data = await ReferralService.createOrGet(deviceId);
      if (mounted) setState(() => _referral = data);
    } catch (_) {
      // Referral is optional; do not block or disrupt the main app.
    }
  }

  Future<void> _validateReferral() async {
    final code = _referralCodeController.text.trim();
    if (code.isEmpty) {
      _snack(_tr('Referral code ထည့်ပါ', 'Enter a referral code'));
      return;
    }
    setState(() => _referralBusy = true);
    try {
      final deviceId = await _deviceIdFuture;
      final data = await ReferralService.validate(
        referralCode: code,
        buyerDeviceId: deviceId,
      );
      if (mounted) {
        _referralCodeController.clear();
        _snack(
          data.ok
              ? (_store.languageCode == 'en'
                    ? 'Referral code accepted. The reward is applied after a VIP purchase.'
                    : (data.message ??
                          'Referral code လက်ခံပြီးပါပြီ။ VIP ဝယ်ပြီးရင် မိတ်ဆွေကို VIP 3 ရက် ရပါမယ်။'))
              : (_store.languageCode == 'en'
                    ? 'Invalid referral code'
                    : (data.message ?? 'Referral code မမှန်ပါ')),
        );
      }
    } catch (_) {
      if (mounted) {
        _snack(
          _tr(
            'Referral code စစ်မရပါ။ Internet ပြန်စစ်ပါ။',
            'Could not validate referral code. Check your internet connection.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _referralBusy = false);
    }
  }

  Future<void> _refreshReferral() async {
    setState(() => _referralBusy = true);
    try {
      final deviceId = await _deviceIdFuture;
      final data = await ReferralService.status(deviceId);
      if (mounted) setState(() => _referral = data);
    } catch (_) {
      if (mounted) {
        _snack(
          _tr(
            'Referral status ဖတ်မရပါ။ Internet ပြန်စစ်ပါ။',
            'Could not load referral status. Check your internet connection.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _referralBusy = false);
    }
  }

  Future<void> _confirmResetDataUsage() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _tr('ဒေတာ သုံးစွဲမှု Reset လုပ်မလား?', 'Reset data usage?'),
        ),
        content: Text(
          _tr(
            'စုစုပေါင်း ဒေတာသုံးစွဲမှု မှတ်တမ်းကို 0 ပြန်ချပါမယ်။',
            'Total data usage history will be reset to 0.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_tr('မလုပ်ဘူး', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _store.resetTotalDataBytes();
      widget.onDataUsageReset?.call();
      if (mounted) {
        setState(() {});
        _snack(_tr('ဒေတာ သုံးစွဲမှု Reset လုပ်ပြီးပြီ', 'Data usage reset'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.white70 : const Color(0xFF475569);
    final faint = isDark ? Colors.white54 : const Color(0xFF64748B);
    final linkColor = isDark
        ? const Color(0xFF22D3EE)
        : const Color(0xFF0284C7);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _tr('Settings', 'Settings'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
        ),
        const SizedBox(height: 16),
        Text(
          _tr('Account & VIP', 'Account & VIP'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: widget.onCheckForUpdate,
          icon: const Icon(Icons.system_update),
          label: Text(_tr('အပ်ဒိတ် စစ်မယ်', 'Check for updates')),
        ),
        const SizedBox(height: 8),
        FutureBuilder<String>(
          future: _deviceIdFuture,
          builder: (context, snapshot) {
            final id = snapshot.data;
            return Card(
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.phone_android),
                title: Text(_tr('Device ID', 'Device ID')),
                subtitle: Text(
                  id ?? _tr('ဖတ်နေတယ်…', 'Loading…'),
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                trailing: id == null
                    ? null
                    : IconButton(
                        tooltip: _tr('ကူးရန်', 'Copy'),
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: id));
                          if (mounted)
                            _snack(
                              _tr('Device ID ကူးပြီးပြီ', 'Device ID copied'),
                            );
                        },
                      ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _syncBusy ? null : _syncVip,
          icon: const Icon(Icons.sync),
          label: Text(
            _syncBusy
                ? _tr('VIP စစ်နေတယ်…', 'Checking VIP…')
                : 'Sync VIP Status',
          ),
        ),
        if (store.hasVipAccess && store.vipExpiresAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _tr(
                'VIP သက်တမ်း ${_fmtDate(store.vipExpiresAt)} အထိ',
                'VIP expires ${_fmtDate(store.vipExpiresAt)}',
              ),
              style: const TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        if (store.hasWelcomeNoAdsAccess && store.welcomeNoAdsExpiresAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _tr(
                'ကြော်ငြာပိတ်ထားသည် — ${_fmtDate(store.welcomeNoAdsExpiresAt)} အထိ',
                'Ads off — expires ${_fmtDate(store.welcomeNoAdsExpiresAt)}',
              ),
              style: const TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          children: [
            Text(
              _tr('ဆက်သွယ်ရန် ', 'Contact '),
              style: TextStyle(color: muted),
            ),
            GestureDetector(
              onTap: () => launchUrl(
                Uri.parse('https://t.me/mmoutlinekey_bot'),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(
                '@mmoutlinekey_bot',
                style: TextStyle(
                  color: linkColor,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
            const SizedBox.shrink(),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.card_giftcard),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _tr(
                          'မိတ်ဆွေဖိတ်ပြီး VIP ရယူရန်',
                          'Invite friends and earn VIP',
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _referralBusy ? null : _refreshReferral,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_referral?.code.isNotEmpty == true) ...[
                  SelectableText(
                    _referral!.code,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: linkColor,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: _referral!.code),
                          );
                          if (mounted) {
                            _snack(
                              _tr(
                                'Referral code ကူးပြီးပြီ',
                                'Referral code copied',
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: Text(_tr('ကူးရန်', 'Copy')),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => launchUrl(
                          Uri.parse(
                            'https://t.me/share/url?text=${Uri.encodeComponent('AMKT VPN Referral Code: ${_referral!.code}')}',
                          ),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.share, size: 16),
                        label: const Text('Share'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _tr(
                      'ဖိတ်ထားသူ: ${_referral!.verifiedBuyers} ယောက် · ရပြီးသား: ${_referral!.rewardDaysEarned} ရက်',
                      'Verified buyers: ${_referral!.verifiedBuyers} · Reward earned: ${_referral!.rewardDaysEarned} days',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ] else
                  Text(
                    _store.languageCode == 'en'
                        ? 'Loading referral code…'
                        : (_referral?.message ?? 'Referral code ဖတ်နေတယ်…'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                const SizedBox(height: 8),
                Text(
                  _tr(
                    'မိတ်ဆွေတစ်ယောက် VIP ဝယ်တိုင်း VIP 3 ရက် အခမဲ့ ရပါမယ်။',
                    'Earn 3 free VIP days whenever a friend buys VIP with your code.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                const Divider(height: 24),
                TextField(
                  controller: _referralCodeController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: _tr(
                      'မိတ်ဆွေရဲ့ Referral code ထည့်ရန်',
                      'Enter a friend\'s referral code',
                    ),
                    hintText: 'AMKTXXXXXXXX',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _referralBusy ? null : _validateReferral,
                  icon: const Icon(Icons.verified_outlined),
                  label: Text(
                    _referralBusy
                        ? _tr('စစ်နေတယ်…', 'Checking…')
                        : _tr('Referral code စစ်မယ်', 'Validate referral code'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _tr('Privacy & Support', 'Privacy & Support'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(_tr('Privacy Policy', 'Privacy Policy')),
            subtitle: Text(
              _tr(
                'ကိုယ်ရေးအချက်အလက် မူဝါဒကို ဖတ်ရန်',
                'Read our privacy policy',
              ),
              style: TextStyle(color: muted, fontSize: 12),
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => launchUrl(
              Uri.parse(AmktConfig.privacyPolicyUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
        const SizedBox(height: 24),
        // ---- Connection & Tools ----
        Text(
          _tr('Connection & Tools', 'Connection & Tools'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.data_usage),
                title: Text(
                  _tr('ဒေတာ သုံးစွဲမှု စုစုပေါင်း', 'Total data usage'),
                ),
                subtitle: Text(
                  _fmtBytes(store.totalDataBytes),
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                trailing: TextButton(
                  onPressed: _confirmResetDataUsage,
                  child: const Text('Reset'),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(_tr('ချိတ်ဆက်မှု မှတ်တမ်း', 'Connection history')),
                subtitle: Text(
                  _tr(
                    'ချိတ်ဆက်ခဲ့တဲ့ ဆာဗာနဲ့ အချိန် မှတ်တမ်းများ (${store.connectionHistory.length})',
                    'Connected servers and times (${store.connectionHistory.length})',
                  ),
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HistoryPage(store: store),
                    ),
                  );
                  if (mounted) setState(() {});
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.battery_saver),
                title: Text(
                  _tr(
                    'Battery Optimization လမ်းညွှန်',
                    'Battery optimization guide',
                  ),
                ),
                subtitle: Text(
                  _tr(
                    'Screen ပိတ်ချိန် VPN မပြုတ်အောင် ချိန်ညှိနည်း',
                    'Keep VPN connected when the screen is off',
                  ),
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const BatteryGuidePage()),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // ---- language ----
        Text(
          _tr('ဘာသာစကား', 'Language'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: RadioGroup<String>(
            groupValue: store.languageCode,
            onChanged: (v) => v != null ? _setLanguage(v) : null,
            child: Column(
              children: [
                RadioListTile<String>(
                  title: Text(_tr('မြန်မာ (Burmese)', 'Burmese')),
                  value: 'my',
                ),
                RadioListTile<String>(
                  title: const Text('English'),
                  value: 'en',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        // ---- appearance ----
        Text(
          _tr('အသွင်အပြင်', 'Appearance'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: RadioGroup<String>(
            groupValue: store.themeMode,
            onChanged: (v) => v != null ? _setTheme(v) : null,
            child: Column(
              children: [
                RadioListTile<String>(
                  title: Text(
                    _tr('အလင်း — အပြာနု (Light)', 'Light — Light Blue'),
                  ),
                  value: 'light',
                ),
                RadioListTile<String>(
                  title: Text(_tr('အမှောင် (Dark)', 'Dark')),
                  value: 'dark',
                ),
                RadioListTile<String>(
                  title: Text(_tr('စစ်စတန် (System)', 'System default')),
                  value: 'system',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          _tr('Kill Switch', 'Kill Switch'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: SwitchListTile(
            title: Text(
              _tr(
                'VPN ပြုတ်ရင် အင်တာနက် ပိတ်ထားမယ်',
                'Block internet when VPN disconnects',
              ),
            ),
            subtitle: Text(
              _tr(
                'VPN ချိတ်မထားချိန် အင်တာနက် မသုံးရအောင် ပိတ်တာ — IP မပေါက်စေဖို့။ အပြည့်အဝ အလုပ်လုပ်ဖို့ Android system setting ထဲမှာ AMKT VPN အတွက် "Block connections without VPN" ဖွင့်ရမယ်။',
                'Blocks internet while VPN is disconnected to prevent IP leaks. For full protection, enable "Block connections without VPN" for AMKT VPN in Android system settings.',
              ),
              style: TextStyle(color: muted, fontSize: 12),
            ),
            value: store.killSwitch,
            onChanged: (value) async {
              final messenger = ScaffoldMessenger.of(context);
              await store.setKillSwitch(value);
              await VpnEngine.instance.applyKillSwitch(value);
              if (!mounted) return;
              setState(() {});
              if (value) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      _tr(
                        'Kill switch ဖွင့်ပြီးပြီ — အပြည့်အဝ အလုပ်လုပ်ဖို့ system setting မှာ "Block connections without VPN" ဖွင့်ပါ။',
                        'Kill switch enabled — enable "Block connections without VPN" in system settings for full protection.',
                      ),
                    ),
                    action: SnackBarAction(
                      label: _tr(
                        'System setting ဖွင့်မယ်',
                        'Open system settings',
                      ),
                      onPressed: () =>
                          VpnEngine.instance.openSystemVpnSettings(),
                    ),
                    duration: const Duration(seconds: 8),
                  ),
                );
              }
            },
          ),
        ),
        const SizedBox(height: 24),
        Text(
          _tr('App ရွေးချယ် VPN', 'Per-App VPN'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: ListTile(
            leading: const Icon(Icons.apps),
            title: Text(_tr('ဘယ် app တွေ VPN သုံးမလဲ', 'Apps using VPN')),
            subtitle: Text(
              store.perAppPackages.isEmpty
                  ? _tr(
                      'မရွေးထားဘူး — app အားလုံး VPN သုံးနေပါတယ်။',
                      'No apps selected — all apps use VPN.',
                    )
                  : _tr(
                      'App ${store.perAppPackages.length} ခု ရွေးထားတယ် — အဲဒီ app တွေပဲ VPN သုံးမယ်။',
                      '${store.perAppPackages.length} apps selected — only those apps use VPN.',
                    ),
              style: TextStyle(color: muted, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const PerAppVpnPage()));
              if (mounted) setState(() {});
            },
          ),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () => launchUrl(
            Uri.parse(AmktConfig.telegramUrl),
            mode: LaunchMode.externalApplication,
          ),
          icon: const Icon(Icons.send),
          label: Text(_tr('Telegram — @amktvpn', 'Telegram — @amktvpn')),
        ),
        const SizedBox(height: 24),
        Text(
          _tr(
            'AMKT VPN ${AmktConfig.currentVersion}\nCore: sing-box 1.14.4 (VLESS / VMess / Trojan / Shadowsocks)',
            'AMKT VPN ${AmktConfig.currentVersion}\nCore: sing-box 1.14.4 (VLESS / VMess / Trojan / Shadowsocks)',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: faint, fontSize: 12),
        ),
      ],
    );
  }

  String _fmtDate(DateTime? d) {
    if (d == null) return '—';
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  String _fmtBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}
