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
  String _tr(String my, String en) => my;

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
    _snack(result.message);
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
      _snack('Referral code ထည့်ပါ');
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
              ? (data.message ??
                    'Referral code လက်ခံပြီးပါပြီ။ VIP ဝယ်ပြီးရင် မိတ်ဆွေကို VIP 3 ရက် ရပါမယ်။')
              : (data.message ?? 'Referral code မမှန်ပါ'),
        );
      }
    } catch (_) {
      if (mounted) _snack('Referral code စစ်မရပါ။ Internet ပြန်စစ်ပါ။');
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
      if (mounted) _snack('Referral status ဖတ်မရပါ။ Internet ပြန်စစ်ပါ။');
    } finally {
      if (mounted) setState(() => _referralBusy = false);
    }
  }

  Future<void> _confirmResetDataUsage() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ဒေတာ သုံးစွဲမှု Reset လုပ်မလား?'),
        content: const Text(
          'စုစုပေါင်း ဒေတာသုံးစွဲမှု မှတ်တမ်းကို 0 ပြန်ချပါမယ်။',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('မလုပ်ဘူး'),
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
        _snack('ဒေတာ သုံးစွဲမှု Reset လုပ်ပြီးပြီ');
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
        const Text(
          'Account & VIP',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: widget.onCheckForUpdate,
          icon: const Icon(Icons.system_update),
          label: const Text('အပ်ဒိတ် စစ်မယ်'),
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
                  id ?? 'ဖတ်နေတယ်…',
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
                        'မိတ်ဆွေဖိတ်ပြီး VIP ရယူရန်',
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
                          if (mounted) _snack('Referral code ကူးပြီးပြီ');
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('ကူးရန်'),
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
                    'ဖိတ်ထားသူ: ${_referral!.verifiedBuyers} ယောက် · ရပြီးသား: ${_referral!.rewardDaysEarned} ရက်',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ] else
                  Text(
                    _referral?.message ?? 'Referral code ဖတ်နေတယ်…',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                const SizedBox(height: 8),
                Text(
                  'မိတ်ဆွေတစ်ယောက် VIP ဝယ်တိုင်း VIP 3 ရက် အခမဲ့ ရပါမယ်။',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                const Divider(height: 24),
                TextField(
                  controller: _referralCodeController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'မိတ်ဆွေရဲ့ Referral code ထည့်ရန်',
                    hintText: 'AMKTXXXXXXXX',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _referralBusy ? null : _validateReferral,
                  icon: const Icon(Icons.verified_outlined),
                  label: Text(
                    _referralBusy ? 'စစ်နေတယ်…' : 'Referral code စစ်မယ်',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Privacy & Support',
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
        const Text(
          'Connection & Tools',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.data_usage),
                title: const Text('ဒေတာ သုံးစွဲမှု စုစုပေါင်း'),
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
                title: const Text('ချိတ်ဆက်မှု မှတ်တမ်း'),
                subtitle: Text(
                  'ချိတ်ဆက်ခဲ့တဲ့ ဆာဗာနဲ့ အချိန် မှတ်တမ်းများ (${store.connectionHistory.length})',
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
                title: const Text('Battery Optimization လမ်းညွှန်'),
                subtitle: Text(
                  'Screen ပိတ်ချိန် VPN မပြုတ်အောင် ချိန်ညှိနည်း',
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
        // ---- appearance ----
        const Text(
          'Appearance',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: RadioGroup<String>(
            groupValue: store.themeMode,
            onChanged: (v) => v != null ? _setTheme(v) : null,
            child: const Column(
              children: [
                RadioListTile<String>(
                  title: Text('အလင်း — အပြာနု (Light)'),
                  value: 'light',
                ),
                RadioListTile<String>(
                  title: Text('အမှောင် (Dark)'),
                  value: 'dark',
                ),
                RadioListTile<String>(
                  title: Text('စစ်စတန် (System)'),
                  value: 'system',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Kill Switch',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: SwitchListTile(
            title: const Text('VPN ပြုတ်ရင် အင်တာနက် ပိတ်ထားမယ်'),
            subtitle: Text(
              'VPN ချိတ်မထားချိန် အင်တာနက် မသုံးရအောင် ပိတ်တာ — IP မပေါက်စေဖို့။ အပြည့်အဝ အလုပ်လုပ်ဖို့ Android system setting ထဲမှာ AMKT VPN အတွက် "Block connections without VPN" ဖွင့်ရမယ်။',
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
                    content: const Text(
                      'Kill switch ဖွင့်ပြီးပြီ — အပြည့်အဝ အလုပ်လုပ်ဖို့ system setting မှာ "Block connections without VPN" ဖွင့်ပါ။',
                    ),
                    action: SnackBarAction(
                      label: 'System setting ဖွင့်မယ်',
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
        const Text(
          'App ရွေးချယ် VPN',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          child: ListTile(
            leading: const Icon(Icons.apps),
            title: const Text('ဘယ် app တွေ VPN သုံးမလဲ'),
            subtitle: Text(
              store.perAppPackages.isEmpty
                  ? 'မရွေးထားဘူး — app အားလုံး VPN သုံးနေပါတယ်။'
                  : 'App ${store.perAppPackages.length} ခု ရွေးထားတယ် — အဲဒီ app တွေပဲ VPN သုံးမယ်။',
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
          label: const Text('Telegram — @amktvpn'),
        ),
        const SizedBox(height: 24),
        Text(
          'AMKT VPN ${AmktConfig.currentVersion}\nCore: sing-box 1.14.4 (VLESS / VMess / Trojan / Shadowsocks)',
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
