import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:scanner_core/scanner_core.dart';

class ConnectedPhone {
  ConnectedPhone({
    required this.id,
    required this.deviceName,
    required this.platform,
    required this.remoteAddress,
    required this.connectedAt,
    required this.socket,
    required this.cipher,
    this.isPro = false,
  });

  final String id;
  final String deviceName;
  final String platform;
  final String remoteAddress;
  final DateTime connectedAt;
  final WebSocket socket;
  final LocalLanCipher cipher;
  final bool isPro;
  int scanCount = 0;
  DateTime? lastActivityAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'deviceName': deviceName,
    'platform': platform,
    'remoteAddress': remoteAddress,
    'connectedAt': connectedAt.toUtc().toIso8601String(),
    'lastActivityAt': lastActivityAt?.toUtc().toIso8601String(),
    'scanCount': scanCount,
    'online': true,
  };
}

class AgentIncomingScan {
  const AgentIncomingScan({
    required this.record,
    required this.postAction,
    required this.clientName,
    required this.remoteAddress,
  });

  final ScanRecord record;
  final PostScanAction postAction;
  final String clientName;
  final String remoteAddress;
}

/// Encrypted LAN WebSocket server + UDP auto-discovery beacon compatible with `apps/mobile`.
class AgentLanServer {
  AgentLanServer({
    required this.onScanReceived,
    required this.onInventorySynced,
    required this.onPhoneConnected,
    required this.onClientsChanged,
    required this.onLog,
  });

  final Future<bool> Function(AgentIncomingScan event) onScanReceived;
  final Future<void> Function(InventoryList syncedList, String sourceDevice)
  onInventorySynced;
  final void Function(ConnectedPhone phone) onPhoneConnected;
  final void Function(List<ConnectedPhone> clients) onClientsChanged;
  final void Function(String message) onLog;

  HttpServer? _httpServer;
  RawDatagramSocket? _udpBeacon;
  Timer? _beaconTimer;

  final Map<String, ConnectedPhone> _clients = <String, ConnectedPhone>{};

  bool get isRunning => _httpServer != null;
  int get boundPort => _httpServer?.port ?? _port;
  List<ConnectedPhone> get clients => _clients.values.toList();

  late String _sharedSecret;
  late String _pin;
  late String _deviceName;
  int _port = kDefaultWsPort;
  bool _discoveryEnabled = true;

  /// Lists local non-loopback IPv4 addresses, prioritizing common private LAN subnets
  /// (192.168.x.x, 10.x.x.x, 172.16-31.x.x) ahead of virtual adapters.
  Future<List<String>> getLocalIpv4Addresses() async {
    final preferred = <String>[];
    final others = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final iface in interfaces) {
        final ifaceLower = iface.name.toLowerCase();
        final isVirtual =
            ifaceLower.contains('vethernet') ||
            ifaceLower.contains('wsl') ||
            ifaceLower.contains('docker') ||
            ifaceLower.contains('vmware') ||
            ifaceLower.contains('virtualbox') ||
            ifaceLower.contains('tailscale');
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final ip = addr.address;
          final isLan =
              ip.startsWith('192.168.') ||
              ip.startsWith('10.') ||
              _isPrivate172(ip);
          if (isLan && !isVirtual) {
            preferred.add(ip);
          } else {
            others.add(ip);
          }
        }
      }
    } catch (_) {
      // Fallback below
    }
    final all = <String>{...preferred, ...others}.toList();
    if (all.isEmpty) {
      all.add('127.0.0.1');
    }
    return all;
  }

  bool _isPrivate172(String ip) {
    if (!ip.startsWith('172.')) return false;
    final parts = ip.split('.');
    if (parts.length < 2) return false;
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }

  Future<void> start({
    required String sharedSecret,
    required String pin,
    required String deviceName,
    int port = kDefaultWsPort,
    bool discoveryEnabled = true,
  }) async {
    await stop();
    _sharedSecret = sharedSecret;
    _pin = pin;
    _deviceName = deviceName;
    _port = port;
    _discoveryEnabled = discoveryEnabled;

    _httpServer = await HttpServer.bind(
      InternetAddress.anyIPv4,
      _port,
      shared: true,
    );
    _port = _httpServer!.port;
    onLog('Encrypted LAN receiver listening on port $_port');

    _httpServer!.listen((HttpRequest request) async {
      if (request.uri.path == '/ws' &&
          WebSocketTransformer.isUpgradeRequest(request)) {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.pingInterval = const Duration(seconds: 15);
        final remoteIp =
            request.connectionInfo?.remoteAddress.address ?? 'unknown';
        _handleSocket(socket, remoteIp);
      } else if (request.uri.path == '/health') {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'app': 'Scanner Pro Agent',
              'deviceName': _deviceName,
              'port': _port,
              'status': 'ready',
            }),
          );
        await request.response.close();
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });

    if (_discoveryEnabled) {
      await _startDiscoveryBeacon();
    }
  }

  void updateConfig({
    required String sharedSecret,
    required String pin,
    required String deviceName,
    required bool discoveryEnabled,
  }) {
    _sharedSecret = sharedSecret;
    _pin = pin;
    _deviceName = deviceName;
    _discoveryEnabled = discoveryEnabled;
    if (!_discoveryEnabled) {
      _stopDiscoveryBeacon();
    } else if (_httpServer != null && _beaconTimer == null) {
      _startDiscoveryBeacon();
    }
  }

  Future<void> _startDiscoveryBeacon() async {
    try {
      _udpBeacon = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      _udpBeacon!.broadcastEnabled = true;

      void broadcast() {
        if (_udpBeacon == null) return;
        final payload = jsonEncode(
          DiscoveredDesktop(
            host: '',
            port: _port,
            deviceName: _deviceName,
            platform: Platform.operatingSystem,
            seenAt: DateTime.now(),
          ).toBeaconJson(),
        );
        final data = utf8.encode(payload);
        try {
          _udpBeacon!.send(
            data,
            InternetAddress('255.255.255.255'),
            kDefaultDiscoveryPort,
          );
        } catch (_) {
          // Ignore transient offline broadcast errors
        }
      }

      broadcast();
      _beaconTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => broadcast(),
      );
    } catch (e) {
      onLog('LAN auto-discovery beacon unavailable: $e');
    }
  }

  void _stopDiscoveryBeacon() {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _udpBeacon?.close();
    _udpBeacon = null;
  }

  void _handleSocket(WebSocket socket, String remoteIp) {
    final clientId =
        '$remoteIp:${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

    ConnectedPhone? authedClient;

    socket.listen(
      (dynamic raw) async {
        if (raw is! String) return;

        LocalLanCipher? matchedCipher = authedClient?.cipher;
        Map<String, dynamic>? message;

        if (matchedCipher != null) {
          message = matchedCipher.decryptJson(raw);
        } else {
          final qrCipher = LocalLanCipher(_sharedSecret);
          final pinCipher = LocalLanCipher(
            PairingCredentials.deriveKeyFromPin(_pin),
          );
          message = qrCipher.decryptJson(raw);
          if (message != null) {
            matchedCipher = qrCipher;
          } else {
            message = pinCipher.decryptJson(raw);
            if (message != null) {
              matchedCipher = pinCipher;
            }
          }
        }

        if (message == null || matchedCipher == null) {
          onLog('Rejected unauthenticated packet from $remoteIp');
          await socket.close(WebSocketStatus.policyViolation, 'Auth failed');
          return;
        }

        final type = message['type']?.toString();
        if (type == ProtocolMessageType.hello) {
          final deviceName = (message['deviceName'] ?? 'Mobile Scanner')
              .toString();
          final platform = (message['platform'] ?? 'mobile').toString();
          final phoneIsPro = message['isPro'] == true;
          // Deduplicate any stale socket from the same device reconnecting
          final staleIds = _clients.entries
              .where(
                (e) =>
                    e.key != clientId &&
                    e.value.remoteAddress == remoteIp &&
                    e.value.deviceName == deviceName,
              )
              .map((e) => e.key)
              .toList();
          for (final staleId in staleIds) {
            final stale = _clients.remove(staleId);
            try {
              stale?.socket.close();
            } catch (_) {}
          }
          authedClient = ConnectedPhone(
            id: clientId,
            deviceName: deviceName,
            platform: platform,
            remoteAddress: remoteIp,
            connectedAt: DateTime.now(),
            socket: socket,
            cipher: matchedCipher,
            isPro: phoneIsPro,
          );
          _clients[clientId] = authedClient!;
          onPhoneConnected(authedClient!);
          onClientsChanged(clients);
          onLog('Paired with $deviceName ($remoteIp)${phoneIsPro ? ' [Pro]' : ''}');

          socket.add(
            matchedCipher.encryptJson({
              'type': ProtocolMessageType.helloAck,
              'deviceName': _deviceName,
              'platform': Platform.operatingSystem,
              'status': 'paired',
              'pcPro': phoneIsPro,
            }),
          );
          return;
        }

        if (authedClient == null) return;
        authedClient!.lastActivityAt = DateTime.now();

        if (type == ProtocolMessageType.ping) {
          socket.add(
            authedClient!.cipher.encryptJson({
              'type': ProtocolMessageType.pong,
              'ts': DateTime.now().millisecondsSinceEpoch,
            }),
          );
          return;
        }

        if (type == ProtocolMessageType.scan) {
          final rawValue = (message['rawValue'] ?? '').toString();
          final formattedValue = (message['formattedValue'] ?? rawValue)
              .toString();
          final format = ScannerBarcodeFormat.fromName(
            message['format']?.toString(),
          );
          final postAction = PostScanAction.fromName(
            message['postAction']?.toString(),
          );
          final scanId = (message['id'] ?? clientId).toString();
          final gs1 = message['gs1Fields'] is Map
              ? Map<String, String>.from(
                  (message['gs1Fields'] as Map).map(
                    (k, v) => MapEntry(k.toString(), v.toString()),
                  ),
                )
              : const <String, String>{};

          final record = ScanRecord(
            id: scanId,
            rawValue: rawValue,
            formattedValue: formattedValue,
            format: format,
            timestamp: DateTime.now(),
            deviceName: authedClient!.deviceName,
            sentToDesktop: true,
            postActionName: postAction.name,
            gs1Fields: gs1,
          );

          authedClient!.scanCount++;
          onClientsChanged(clients);

          final typed = await onScanReceived(
            AgentIncomingScan(
              record: record,
              postAction: postAction,
              clientName: authedClient!.deviceName,
              remoteAddress: remoteIp,
            ),
          );

          socket.add(
            authedClient!.cipher.encryptJson({
              'type': ProtocolMessageType.scanAck,
              'id': scanId,
              'typed': typed,
            }),
          );
          return;
        }

        if (type == ProtocolMessageType.countSync) {
          final listJson = message['list'];
          if (listJson is Map) {
            final synced = InventoryList.fromJson(
              Map<String, dynamic>.from(listJson),
            );
            await onInventorySynced(synced, authedClient!.deviceName);
            socket.add(
              authedClient!.cipher.encryptJson({
                'type': ProtocolMessageType.countSyncAck,
                'listId': synced.id,
                'items': synced.items.length,
              }),
            );
          }
        }
      },
      onDone: () {
        if (_clients.remove(clientId) != null) {
          onClientsChanged(clients);
          onLog('Disconnected: ${authedClient?.deviceName ?? remoteIp}');
        }
      },
      onError: (_) {
        if (_clients.remove(clientId) != null) {
          onClientsChanged(clients);
        }
      },
    );
  }

  Future<bool> disconnectClient(String clientId) async {
    final client = _clients.remove(clientId);
    if (client == null) return false;
    try {
      await client.socket.close();
    } catch (_) {}
    onClientsChanged(clients);
    return true;
  }

  Future<void> disconnectAll() async {
    for (final client in _clients.values.toList()) {
      try {
        await client.socket.close();
      } catch (_) {}
    }
    _clients.clear();
    onClientsChanged(clients);
  }

  Future<void> stop() async {
    _stopDiscoveryBeacon();
    await disconnectAll();
    await _httpServer?.close(force: true);
    _httpServer = null;
  }
}
