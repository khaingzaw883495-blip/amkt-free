import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/ssh_models.dart';
import '../services/app_store.dart';
import '../services/ssh_service.dart';
import '../services/time_credit.dart';
import '../services/vpn_engine.dart';
import '../widgets/interstitial_ad.dart';

class SshPage extends StatefulWidget {
  final AppStore store;
  final TimeCreditService? timeCredit;
  const SshPage({super.key, required this.store, this.timeCredit});

  @override
  State<SshPage> createState() => _SshPageState();
}

class _SshPageState extends State<SshPage> {
  late final SshRemoteService _remote;
  StreamSubscription<SshConnectionState>? _sub;
  SshServer? _selected;
  SshNetwork? _network;
  SshMode _mode = SshMode.direct;
  bool _loading = true;
  bool _refreshing = false;
  DateTime? _tick;
  Timer? _timer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _remote = SshRemoteService(widget.store.prefs);
    _sub = SshEngine.instance.state.stream.listen((_) { if (mounted) setState(() {}); });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (mounted) setState(() => _tick = DateTime.now());
      final credit = widget.timeCredit;
      if (!widget.store.hasAdFreeAccess &&
          credit != null &&
          credit.remainingSeconds <= 0 &&
          SshEngine.instance.currentState == SshConnectionState.connected) {
        await SshEngine.instance.disconnect();
        if (mounted) _snack('Free အချိန်ကုန်သွားပြီ — SSH ဖြုတ်လိုက်ပါတယ်');
      }
    });
    _load();
  }

  Future<void> _load() async {
    await _remote.refresh();
    final customs = await _remote.customServersWithPasswords();
    if (customs.isNotEmpty) _remoteServersOverride = customs;
    if (mounted) setState(() => _loading = false);
  }

  List<SshServer> _remoteServersOverride = const [];
  List<SshServer> get _servers => [..._remote.servers.where((s) => !s.isCustom), ..._remoteServersOverride];

  List<SshMode> get _availableModes {
    if (_network != null) return [_network!.mode];
    final modes = _selected?.modes ?? const <SshMode>[];
    return modes.isEmpty ? SshMode.values : modes.toSet().toList();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  String _duration() {
    final start = SshEngine.instance.connectedSince;
    if (start == null) return '00:00:00';
    final seconds = DateTime.now().difference(start).inSeconds;
    return TimeCreditService.format(seconds);
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    await _remote.refresh();
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _connect() async {
    final server = _selected;
    if (server == null) { _snack('SSH server ရွေးပါ'); return; }
    if (SshEngine.instance.currentState == SshConnectionState.connected || SshEngine.instance.currentState == SshConnectionState.connecting) {
      await SshEngine.instance.disconnect();
      return;
    }
    final credit = widget.timeCredit;
    if (!widget.store.hasAdFreeAccess && credit != null && credit.remainingSeconds <= 0) {
      _snack('Free အချိန်ကုန်သွားပြီ — Add Time လုပ်ပါ');
      return;
    }
    if (!widget.store.hasAdFreeAccess && !widget.store.hasConnectAdAccess) {
      final ok = await showConnectAdGate(context);
      if (!ok || !mounted) return;
      await widget.store.grantConnectAdAccess();
    }
    // Only one transport may be active. VPN reconnect intent is cleared by disconnect().
    await VpnEngine.instance.disconnect();
    try {
      await widget.store.setLastTransport('ssh');
      await SshEngine.instance.connect(server, _mode, network: _network);
      _tick = DateTime.now();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = SshEngine.instance.lastError ?? e.toString());
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _customForm() async {
    final result = await showModalBottomSheet<SshServer>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => const _CustomSshForm(),
    );
    if (result == null) return;
    await _remote.saveCustom(result);
    final customs = await _remote.customServersWithPasswords();
    setState(() {
      _remoteServersOverride = customs;
      _selected = customs.firstWhere((s) => s.id == result.id, orElse: () => result);
      _mode = result.modes.isEmpty ? SshMode.direct : result.modes.first;
    });
  }

  @override
  Widget build(BuildContext context) {
    final engine = SshEngine.instance;
    final connected = engine.currentState == SshConnectionState.connected;
    final connecting = engine.currentState == SshConnectionState.connecting;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(children: [
          const Expanded(child: Text('SSH', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
          IconButton(onPressed: _refreshing ? null : _refresh, icon: _refreshing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh)),
        ]),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<SshServer>(
            value: _selected,
            decoration: const InputDecoration(labelText: 'Remote Server'),
            items: _servers.map((s) => DropdownMenuItem(value: s, child: Text('${s.country.isEmpty ? '' : '${s.country} · '}${s.name}'))).toList(),
            onChanged: connected || connecting ? null : (value) => setState(() { _selected = value; if (value != null && value.modes.isNotEmpty) _mode = value.modes.first; }),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<SshNetwork?>(
            value: _network,
            decoration: const InputDecoration(labelText: 'Remote Network'),
            items: [const DropdownMenuItem<SshNetwork?>(value: null, child: Text('No network')), ..._remote.networks.map((n) => DropdownMenuItem(value: n, child: Text(n.name)))],
            onChanged: connected || connecting ? null : (value) => setState(() { _network = value; if (value != null) _mode = value.mode; }),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<SshMode>(
            value: _availableModes.contains(_mode) ? _mode : _availableModes.first,
            decoration: const InputDecoration(labelText: 'Mode'),
            items: _availableModes.map((m) => DropdownMenuItem(value: m, child: Text(m.label))).toList(),
            onChanged: connected || connecting ? null : (value) => setState(() => _mode = value ?? SshMode.direct),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text(connected ? 'Connected  ${_duration()}' : connecting ? 'Connecting…' : engine.currentState == SshConnectionState.error ? 'Error' : 'Disconnected', style: TextStyle(fontWeight: FontWeight.w700, color: connected ? Colors.green : connecting ? Colors.orange : null))),
            ElevatedButton.icon(onPressed: _loading ? null : _connect, icon: Icon(connected || connecting ? Icons.stop : Icons.play_arrow), label: Text(connected || connecting ? 'Disconnect' : 'Connect')),
          ]),
          if (_error != null || engine.lastError != null) ...[
            const SizedBox(height: 10),
            SelectableText(_error ?? engine.lastError!, style: const TextStyle(color: Colors.red)),
            Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: _error ?? engine.lastError!)), icon: const Icon(Icons.copy, size: 16), label: const Text('Copy error'))),
          ],
          if (connected && engine.localSocksAddress != null) ...[
            const SizedBox(height: 4),
            Text('Local SOCKS: ${engine.localSocksAddress}', style: Theme.of(context).textTheme.bodySmall),
            Text('Test build: system traffic routing is not enabled yet.', style: Theme.of(context).textTheme.bodySmall),
          ],
        ]))),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: _customForm, icon: const Icon(Icons.add), label: const Text('Custom Server')),
        if (_servers.isEmpty && !_loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('SSH server မရှိသေးပါ'))),
        if (_loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      ],
    );
  }
}

class _CustomSshForm extends StatefulWidget { const _CustomSshForm(); @override State<_CustomSshForm> createState() => _CustomSshFormState(); }
class _CustomSshFormState extends State<_CustomSshForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _host = TextEditingController(), _port = TextEditingController(text: '22'), _user = TextEditingController(), _password = TextEditingController(), _path = TextEditingController(text: '/'), _sni = TextEditingController(), _header = TextEditingController();
  SshMode _mode = SshMode.direct;
  @override void dispose() { for (final c in [_name,_host,_port,_user,_password,_path,_sni,_header]) c.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Padding(padding: EdgeInsets.only(left: 16, right: 16, top: 12, bottom: MediaQuery.viewInsetsOf(context).bottom + 16), child: Form(key: _form, child: ListView(shrinkWrap: true, children: [
    const Text('Custom Server', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    for (final item in [(_name, 'Name'),(_host, 'Host'),(_port, 'Port'),(_user, 'Username')]) Padding(padding: const EdgeInsets.only(top: 10), child: TextFormField(controller: item.$1, decoration: InputDecoration(labelText: item.$2), validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null)),
    Padding(padding: const EdgeInsets.only(top: 10), child: TextFormField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password'), validator: (v) => (v == null || v.isEmpty) ? 'Required' : null)),
    const SizedBox(height: 10), DropdownButtonFormField<SshMode>(value: _mode, decoration: const InputDecoration(labelText: 'Mode'), items: SshMode.values.map((m) => DropdownMenuItem(value: m, child: Text(m.label))).toList(), onChanged: (v) => setState(() => _mode = v ?? SshMode.direct)),
    for (final item in [(_path, 'WS Path'),(_sni, 'SNI/Host'),(_header, 'Custom Header template')]) Padding(padding: const EdgeInsets.only(top: 10), child: TextFormField(controller: item.$1, decoration: InputDecoration(labelText: item.$2), maxLines: item.$1 == _header ? 3 : 1)),
    const SizedBox(height: 14), ElevatedButton(onPressed: () { if (!_form.currentState!.validate()) return; Navigator.pop(context, SshServer(id: 'custom-${DateTime.now().microsecondsSinceEpoch}', name: _name.text.trim(), country: '', source: 'custom', host: _host.text.trim(), port: int.tryParse(_port.text.trim()) ?? 22, username: _user.text.trim(), password: _password.text, modes: [_mode], wsPath: _path.text.trim().isEmpty ? '/' : _path.text.trim(), sni: _sni.text.trim(), headerTemplate: _header.text, allowInsecure: false, enabled: true, isCustom: true)); }, child: const Text('Save')),
  ])));
}
