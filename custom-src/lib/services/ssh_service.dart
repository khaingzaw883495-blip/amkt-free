import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ssh_models.dart';
import 'vpn_engine.dart';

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
      try {
        _config = SshRemoteConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    final customRaw = prefs.getString(_customKey);
    if (customRaw != null) {
      try {
        final list = jsonDecode(customRaw) as List;
        _custom = list.whereType<Map>().map((e) {
          final server = SshServer.fromJson(Map<String, dynamic>.from(e), password: '');
          return SshServer(
            id: server.id,
            name: server.name,
            country: server.country,
            source: server.source,
            host: server.host,
            port: server.port,
            username: server.username,
            password: '',
            modes: server.modes,
            wsPath: server.wsPath,
            sni: server.sni,
            headerTemplate: server.headerTemplate,
            allowInsecure: server.allowInsecure,
            enabled: server.enabled,
            isCustom: true,
          );
        }).toList();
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
  SSHSocket? _socket;
  SSHDynamicForward? _dynamicForward;

  void _set(SshConnectionState value, {String? error}) {
    currentState = value;
    if (error != null) lastError = error;
    if (!state.isClosed) state.add(value);
  }

  Future<void> connect(SshServer server, SshMode mode, {SshNetwork? network}) async {
    await disconnect();
    _set(SshConnectionState.connecting);
    currentServer = server;
    currentMode = network?.mode ?? mode;
    try {
      if (server.host.isEmpty || server.port <= 0 || server.username.isEmpty || server.password.isEmpty) {
        throw const FormatException('SSH server details are incomplete');
      }
      final effectiveMode = network?.mode ?? mode;
      final effectivePath = network?.wsPath.isNotEmpty == true ? network!.wsPath : server.wsPath;
      final effectiveSni = network?.sni.isNotEmpty == true ? network!.sni : server.sni;
      final effectiveHeader = network?.headerTemplate.isNotEmpty == true ? network!.headerTemplate : server.headerTemplate;
      final socket = await _openTransport(
        server: server,
        mode: effectiveMode,
        path: effectivePath,
        sni: effectiveSni,
        header: effectiveHeader,
      );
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
      _socket = socket;
      _client = client;
      _dynamicForward = dynamicForward;
      await VpnEngine.instance.connectSocksTunnel(
        host: dynamicForward.host,
        port: dynamicForward.port,
      );
      connectedSince = DateTime.now();
      _set(SshConnectionState.connected);
      unawaited(_watchUnexpectedDrop(client));
    } catch (e) {
      await _closeQuietly();
      currentServer = null;
      connectedSince = null;
      final message = _safeError(e, server);
      _set(SshConnectionState.error, error: message);
      rethrow;
    }
  }

  Future<SSHSocket> _openTransport({
    required SshServer server,
    required SshMode mode,
    required String path,
    required String sni,
    required String header,
  }) async {
    switch (mode) {
      case SshMode.direct:
        return SSHSocket.connect(server.host, server.port, timeout: const Duration(seconds: 15));
      case SshMode.websocket:
        return _openWebSocket(server.host, server.port, path, sni.isEmpty ? server.host : sni);
      case SshMode.tlsSni:
        final tlsHost = sni.isEmpty ? server.host : sni;
        final secure = await SecureSocket.connect(
          tlsHost,
          server.port,
          onBadCertificate: server.allowInsecure ? (_) => true : null,
        ).timeout(const Duration(seconds: 15));
        return _SocketAdapter.fromStream(
          secure,
          onClose: () async => secure.close(),
          onDestroy: secure.destroy,
        );
      case SshMode.customHeader:
        if (header.trim().isEmpty) throw const FormatException('Custom Header template is empty');
        final socket = await Socket.connect(server.host, server.port, timeout: const Duration(seconds: 15));
        final rendered = _renderHeader(header, server.host, server.port);
        socket.add(utf8.encode(rendered));
        await socket.flush();
        return _SocketAdapter.fromStream(
          socket,
          onClose: () async => socket.close(),
          onDestroy: socket.destroy,
        );
    }
  }

  Future<SSHSocket> _openWebSocket(String host, int port, String path, String headerHost) async {
    final scheme = port == 443 ? 'wss' : 'ws';
    final uri = Uri(scheme: scheme, host: host, port: port, path: path.isEmpty ? '/' : path);
    try {
      final ws = await WebSocket.connect(uri.toString(), headers: {'Host': headerHost}).timeout(const Duration(seconds: 15));
      return _SocketAdapter.fromStream(
        ws,
        onClose: () async => ws.close(),
        onDestroy: () => unawaited(ws.close()),
      );
    } catch (e) {
      throw SocketException('WebSocket HTTP Upgrade failed for ${uri.toString()}: $e');
    }
  }

  String _renderHeader(String template, String host, int port) => template
      .replaceAll('[host]', host)
      .replaceAll('[port]', '$port')
      .replaceAll('[crlf]', '\r\n');

  Future<void> _watchUnexpectedDrop(SSHClient client) async {
    try {
      await client.done;
      if (_client == client && currentState == SshConnectionState.connected) {
        _set(SshConnectionState.error, error: 'SSH connection dropped — Connect ပြန်နှိပ်ပါ');
        await disconnect();
      }
    } catch (_) {}
  }

  Future<void> disconnect() async {
    await VpnEngine.instance.disconnect();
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
    try { await _socket?.close(); } catch (_) {}
    _socket = null;
  }

  String _safeError(Object error, SshServer server) {
    var message = error.toString().replaceFirst('Exception: ', '');
    if (server.username.isNotEmpty) message = message.replaceAll(server.username, '<username>');
    if (server.password.isNotEmpty) message = message.replaceAll(server.password, '<password>');
    return message;
  }

  String? get localSocksAddress => _dynamicForward == null ? null : '${_dynamicForward!.host}:${_dynamicForward!.port}';
}

class _SocketAdapter extends SSHSocket {
  final Stream<Uint8List> _stream;
  final StreamSink<List<int>> _sink;
  final Future<void> _done;
  final Future<void> Function() _onClose;
  final void Function() _onDestroy;

  _SocketAdapter(this._stream, this._sink, this._done, this._onClose, this._onDestroy);

  factory _SocketAdapter.fromStream(
    Stream<dynamic> source, {
    required Future<void> Function() onClose,
    required void Function() onDestroy,
  }) {
    final controller = StreamController<Uint8List>();
    final outgoing = StreamController<List<int>>();
    outgoing.stream.listen((bytes) {
      (source as dynamic).add(bytes);
    });
    source.listen(
      (data) {
        if (data is List<int>) controller.add(Uint8List.fromList(data));
        else if (data is String) controller.add(Uint8List.fromList(utf8.encode(data)));
      },
      onError: controller.addError,
      onDone: controller.close,
      cancelOnError: false,
    );
    return _SocketAdapter(controller.stream, outgoing.sink, controller.done, onClose, onDestroy);
  }

  @override Stream<Uint8List> get stream => _stream;
  @override StreamSink<List<int>> get sink => _sink;
  @override Future<void> get done => _done;
  @override Future<void> close() async { await _onClose(); }
  @override void destroy() => _onDestroy();
}
