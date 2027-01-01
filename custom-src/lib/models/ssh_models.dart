import 'dart:convert';

enum SshMode { direct, websocket, tlsSni, customHeader }

extension SshModeLabel on SshMode {
  String get label => switch (this) {
    SshMode.direct => 'Direct',
    SshMode.websocket => 'WebSocket',
    SshMode.tlsSni => 'TLS-SNI',
    SshMode.customHeader => 'Custom Header',
  };

  String get wire => switch (this) {
    SshMode.direct => 'direct',
    SshMode.websocket => 'websocket',
    SshMode.tlsSni => 'tls',
    SshMode.customHeader => 'custom_header',
  };

  static SshMode parse(String? value) {
    switch ((value ?? '').toLowerCase().replaceAll('-', '_')) {
      case 'websocket':
      case 'ws': return SshMode.websocket;
      case 'tls':
      case 'tls_sni': return SshMode.tlsSni;
      case 'custom_header':
      case 'header': return SshMode.customHeader;
      default: return SshMode.direct;
    }
  }
}

class SshNetwork {
  final String id;
  final String name;
  final SshMode mode;
  final String sni;
  final String headerTemplate;
  final String wsPath;
  final bool enabled;

  const SshNetwork({
    required this.id,
    required this.name,
    required this.mode,
    required this.sni,
    required this.headerTemplate,
    required this.wsPath,
    required this.enabled,
  });

  factory SshNetwork.fromJson(Map<String, dynamic> j) => SshNetwork(
    id: j['id']?.toString() ?? '',
    name: j['name']?.toString() ?? 'Network',
    mode: SshModeLabel.parse(j['mode']?.toString()),
    sni: j['sni']?.toString() ?? '',
    headerTemplate: j['header_template']?.toString() ?? '',
    wsPath: j['ws_path']?.toString() ?? '/',
    enabled: j['enabled'] != false,
  );
}

class SshServer {
  final String id;
  final String name;
  final String country;
  final String source;
  final String host;
  final int port;
  final String username;
  final String password;
  final List<SshMode> modes;
  final String wsPath;
  final String sni;
  final String headerTemplate;
  final bool allowInsecure;
  final bool enabled;
  final bool isCustom;

  const SshServer({
    required this.id,
    required this.name,
    required this.country,
    required this.source,
    required this.host,
    required this.port,
    required this.username,
    required this.password,
    required this.modes,
    required this.wsPath,
    required this.sni,
    required this.headerTemplate,
    required this.allowInsecure,
    required this.enabled,
    this.isCustom = false,
  });

  factory SshServer.fromJson(Map<String, dynamic> j, {String? password}) {
    final rawModes = j['modes'] is List ? (j['modes'] as List) : const [];
    return SshServer(
      id: j['id']?.toString() ?? '',
      name: j['name']?.toString() ?? 'SSH server',
      country: j['country']?.toString() ?? '',
      source: j['source']?.toString() ?? 'shared',
      host: j['host']?.toString() ?? '',
      port: (j['port'] as num?)?.toInt() ?? 22,
      username: j['username']?.toString() ?? '',
      password: password ?? j['password']?.toString() ?? '',
      modes: rawModes.map((e) => SshModeLabel.parse(e?.toString())).toList(),
      wsPath: j['ws_path']?.toString() ?? '/',
      sni: j['sni']?.toString() ?? '',
      headerTemplate: j['header_template']?.toString() ?? '',
      allowInsecure: j['allow_insecure'] == true,
      enabled: j['enabled'] != false,
    );
  }

  Map<String, dynamic> toJson({bool includePassword = false}) => {
    'id': id,
    'name': name,
    'country': country,
    'source': source,
    'host': host,
    'port': port,
    'username': username,
    if (includePassword) 'password': password,
    'modes': modes.map((m) => m.wire).toList(),
    'ws_path': wsPath,
    'sni': sni,
    'header_template': headerTemplate,
    'allow_insecure': allowInsecure,
    'enabled': enabled,
  };

  SshServer withPassword(String value) => SshServer(
    id: id, name: name, country: country, source: source, host: host,
    port: port, username: username, password: value, modes: modes,
    wsPath: wsPath, sni: sni, headerTemplate: headerTemplate,
    allowInsecure: allowInsecure, enabled: enabled, isCustom: isCustom,
  );
}

class SshRemoteConfig {
  final int version;
  final String updated;
  final List<SshNetwork> networks;
  final List<SshServer> servers;

  const SshRemoteConfig({required this.version, required this.updated, required this.networks, required this.servers});

  factory SshRemoteConfig.fromJson(Map<String, dynamic> j) => SshRemoteConfig(
    version: (j['version'] as num?)?.toInt() ?? 1,
    updated: j['updated']?.toString() ?? '',
    networks: (j['networks'] is List ? j['networks'] as List : const [])
        .whereType<Map>().map((e) => SshNetwork.fromJson(Map<String, dynamic>.from(e))).where((n) => n.enabled).toList(),
    servers: (j['servers'] is List ? j['servers'] as List : const [])
        .whereType<Map>().map((e) => SshServer.fromJson(Map<String, dynamic>.from(e))).where((s) => s.enabled && s.host.isNotEmpty && s.username.isNotEmpty).toList(),
  );

  Map<String, dynamic> toJson() => {
    'version': version, 'updated': updated,
    'networks': networks.map((n) => {'id': n.id, 'name': n.name, 'mode': n.mode.wire, 'sni': n.sni, 'header_template': n.headerTemplate, 'ws_path': n.wsPath, 'enabled': n.enabled}).toList(),
    'servers': servers.map((s) => s.toJson()).toList(),
  };

  String encode() => jsonEncode(toJson());
}
