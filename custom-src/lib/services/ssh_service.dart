import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ssh_models.dart';

const sshServersUrl = 'https://raw.githubusercontent.com/khaingzaw883495-blip/amkt-free/main/ssh-servers.json';

class SshRemoteService {
  static const _cacheKey = 'ssh_remote_config_v2';
  static const _customKey = 'ssh_custom_servers_v1';
  static const _secretPrefix = 'amkt_ssh_password_';
  static const _secure = FlutterSecureStorage();

  final SharedPreferences prefs;
  SshRemoteConfig? _config;
  List<SshServer> _custom = const [];

  SshRemoteService(this.prefs) {
    _loadCache();
  }

  SshRemoteConfig get config => _config ?? const SshRemoteConfig(version: 2, updated: '', networks: [], servers: []);
  List<SshServer> get servers => [...config.servers, ..._custom];
  List<SshNetwork> get networks => config.networks;

  void _loadCache() {
    final raw = prefs.getString(_cacheKey);
    if (raw != null) {
      try { _config = SshRemoteConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>); } catch (_) {}
    }
    final customRaw = prefs.getString(_customKey);
    if (customRaw != null) {
      try {
        final list = jsonDecode(customRaw) as List;
        _custom = list.whereType<Map>().map((e) => SshServer.fromJson(Map<String, dynamic>.from(e), password: '')).toList();
      } catch (_) {}
    }
  }

  Future<bool> refresh() async {
    try {
      final response = await http.get(Uri.parse(sshServersUrl)).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw HttpException('SSH list HTTP ${response.statusCode}');
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException('SSH list is not an object');
      final parsed = SshRemoteConfig.fromJson(decoded);
      if (parsed.version < 2) throw const FormatException('SSH list schema version is unsupported');
      _config = parsed;
      await prefs.setString(_cacheKey, parsed.encode());
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<SshServer>> customServersWithPasswords() async {
    final result = <SshServer>[];
    for (final server in _custom) {
      final password = await _secure.read(key: '$_secretPrefix${server.id}') ?? '';
      result.add(server.withPassword(password));
    }
    return result;
  }

  Future<void> saveCustom(SshServer server) async {
    final metadata = server.withPassword('');
    final list = [..._custom]..removeWhere((s) => s.id == server.id)..add(metadata);
    _custom = list;
    await prefs.setString(_customKey, jsonEncode(list.map((s) => s.toJson()).toList()));
    await _secure.write(key: '$_secretPrefix${server.id}', value: server.password);
  }

  Future<void> deleteCustom(String id) async {
    _custom = [..._custom]..removeWhere((s) => s.id == id);
    await prefs.setString(_customKey, jsonEncode(_custom.map((s) => s.toJson()).toList()));
    await _secure.delete(key: '$_secretPrefix$id');
  }
}

enum SshConnectionState { disconnected, connecting, connected, error }

class SshEngine {
  static final instance = SshEngine._();
  SshEngine._();

  final state = StreamController<SshConnectionState>.broadcast();
  SshConnectionState currentState = SshConnectionState.disconnected;
  String? lastError;
  SshServer? currentServer;
  SshMode? currentMode;
  DateTime? connectedSince;

  SSHClient? _client;
  SSHDynamicForward? _dynamicForward;

  void _set(SshConnectionState value, {String? error}) {
    currentState = value;
    if (error != null) lastError = error;
    if (!state.isClosed) state.add(value);
  }

  Future<void> connect(SshServer server, SshMode mode, {SshNetwork? network}) async {
    if (mode != SshMode.direct) {
      throw UnsupportedError('${mode.label} transport is not available in this test build; Direct is supported first.');
    }
    await disconnect();
    _set(SshConnectionState.connecting);
    currentServer = server;
    currentMode = mode;
    try {
      if (server.host.isEmpty || server.port <= 0 || server.username.isEmpty || server.password.isEmpty) {
        throw const FormatException('SSH server details are incomplete');
      }
      final socket = await SSHSocket.connect(server.host, server.port).timeout(const Duration(seconds: 15));
      final client = SSHClient(
        socket,
        username: server.username,
        onPasswordRequest: () => server.password,
        preferredAuthMethods: const [SSHAuthMethod.password],
        maxPasswordAttempts: 1,
      );
      await client.authenticated.timeout(const Duration(seconds: 20));
      final dynamicForward = await client.forwardDynamic(
        bindHost: '127.0.0.1',
        options: const SSHDynamicForwardOptions(
          handshakeTimeout: Duration(seconds: 10),
          connectTimeout: Duration(seconds: 15),
          maxConnections: 128,
        ),
      );
      _client = client;
      _dynamicForward = dynamicForward;
      connectedSince = DateTime.now();
      _set(SshConnectionState.connected);
    } catch (e) {
      await _closeQuietly();
      currentServer = null;
      connectedSince = null;
      final message = e.toString().replaceFirst('Exception: ', '').replaceFirst('SSHException: ', '');
      _set(SshConnectionState.error, error: message);
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await _closeQuietly();
    currentServer = null;
    currentMode = null;
    connectedSince = null;
    _set(SshConnectionState.disconnected);
  }

  Future<void> _closeQuietly() async {
    try { await _dynamicForward?.close(); } catch (_) {}
    _dynamicForward = null;
    try { await _client?.disconnect(); } catch (_) { try { await _client?.close(); } catch (_) {} }
    _client = null;
  }

  String? get localSocksAddress => _dynamicForward == null ? null : '${_dynamicForward!.host}:${_dynamicForward!.port}';
}
