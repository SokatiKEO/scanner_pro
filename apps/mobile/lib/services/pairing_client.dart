import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:scanner_core/scanner_core.dart';

enum PairingConnectionState {
  disconnected('Disconnected'),
  connecting('Connecting...'),
  connected('Paired (Encrypted)');

  const PairingConnectionState(this.label);

  final String label;
}

class MobilePairingClient {
  MobilePairingClient({
    required this.onStateChanged,
    required this.onDiscoveredChanged,
    required this.onStatusMessage,
  });

  final void Function(
    PairingConnectionState state,
    String? desktopName,
    String? error,
  )
  onStateChanged;
  final void Function(List<DiscoveredDesktop> desktops) onDiscoveredChanged;
  final void Function(String message) onStatusMessage;

  WebSocket? _socket;
  LocalLanCipher? _cipher;
  Timer? _heartbeatTimer;
  RawDatagramSocket? _discoverySocket;
  Timer? _pruneTimer;

  final Map<String, DiscoveredDesktop> _discovered =
      <String, DiscoveredDesktop>{};

  PairingConnectionState _state = PairingConnectionState.disconnected;
  PairingConnectionState get state => _state;

  PairingCredentials? _credentials;
  PairingCredentials? get credentials => _credentials;

  String? _connectedDesktopName;
  String? get connectedDesktopName => _connectedDesktopName;

  bool _disposed = false;
  Completer<bool>? _pendingCountSyncAck;

  Future<void> startDiscovery() async {
    stopDiscovery();
    try {
      _discoverySocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        kDefaultDiscoveryPort,
        reuseAddress: true,
      );
      _discoverySocket!.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _discoverySocket!.receive();
        if (datagram == null) return;
        final raw = utf8.decode(datagram.data, allowMalformed: true);
        final desktop = DiscoveredDesktop.fromBeacon(
          raw,
          datagram.address.address,
        );
        if (desktop != null) {
          _discovered[desktop.id] = desktop;
          onDiscoveredChanged(_discovered.values.toList());
        }
      });

      _pruneTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        final cutoff = DateTime.now().subtract(const Duration(seconds: 8));
        final before = _discovered.length;
        _discovered.removeWhere((_, d) => d.seenAt.isBefore(cutoff));
        if (_discovered.length != before) {
          onDiscoveredChanged(_discovered.values.toList());
        }
      });
    } catch (_) {
      // Discovery is best-effort; manual IP/PIN & QR pairing remain available.
    }
  }

  void stopDiscovery() {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _discoverySocket?.close();
    _discoverySocket = null;
  }

  Future<bool> connect({
    required PairingCredentials credentials,
    required String mobileDeviceName,
    bool isPro = false,
  }) async {
    await disconnect();
    _credentials = credentials;
    _setState(PairingConnectionState.connecting, null, null);

    try {
      final cipher = LocalLanCipher(credentials.sharedSecret);
      final wsUrl = 'ws://${credentials.host}:${credentials.port}/ws';
      final socket = await WebSocket.connect(
        wsUrl,
      ).timeout(const Duration(seconds: 6));

      _socket = socket;
      _cipher = cipher;

      final helloCompleter = Completer<bool>();

      socket.listen(
        (dynamic raw) {
          if (raw is! String) return;
          final payload = cipher.decryptJson(raw);
          if (payload == null) return;

          final type = payload['type']?.toString();
          if (type == ProtocolMessageType.helloAck) {
            _connectedDesktopName =
                (payload['deviceName'] ?? credentials.deviceName).toString();
            _setState(
              PairingConnectionState.connected,
              _connectedDesktopName,
              null,
            );
            onStatusMessage('Paired with $_connectedDesktopName');
            if (!helloCompleter.isCompleted) {
              helloCompleter.complete(true);
            }
          } else if (type == ProtocolMessageType.countSyncAck) {
            if (_pendingCountSyncAck != null &&
                !_pendingCountSyncAck!.isCompleted) {
              _pendingCountSyncAck!.complete(true);
            }
          }
        },
        onDone: () {
          if (!helloCompleter.isCompleted) {
            helloCompleter.complete(false);
          }
          _handleDisconnect('Desktop closed connection');
        },
        onError: (_) {
          if (!helloCompleter.isCompleted) {
            helloCompleter.complete(false);
          }
          _handleDisconnect('Connection error');
        },
      );

      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.hello,
          'deviceName': mobileDeviceName,
          'platform': Platform.operatingSystem,
          'isPro': isPro,
        }),
      );

      final paired = await helloCompleter.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );

      if (!paired) {
        await disconnect(error: 'Pairing handshake rejected (check PIN/key)');
        return false;
      }

      _heartbeatTimer = Timer.periodic(const Duration(seconds: 12), (_) {
        if (_socket != null && _cipher != null) {
          try {
            _socket!.add(
              _cipher!.encryptJson({
                'type': ProtocolMessageType.ping,
                'ts': DateTime.now().millisecondsSinceEpoch,
              }),
            );
          } catch (_) {}
        }
      });

      return true;
    } catch (e) {
      await disconnect(error: 'Could not reach ${credentials.host}:${credentials.port}');
      return false;
    }
  }

  bool sendScan(ScanRecord record, PostScanAction postAction) {
    if (_state != PairingConnectionState.connected ||
        _socket == null ||
        _cipher == null) {
      return false;
    }
    try {
      _socket!.add(
        _cipher!.encryptJson({
          'type': ProtocolMessageType.scan,
          'id': record.id,
          'rawValue': record.rawValue,
          'formattedValue': record.formattedValue,
          'format': record.format.name,
          'postAction': postAction.name,
          'gs1Fields': record.gs1Fields,
        }),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> syncInventoryList(InventoryList list) async {
    if (_state != PairingConnectionState.connected ||
        _socket == null ||
        _cipher == null) {
      return false;
    }
    try {
      _pendingCountSyncAck = Completer<bool>();
      _socket!.add(
        _cipher!.encryptJson({
          'type': ProtocolMessageType.countSync,
          'list': list.toJson(),
        }),
      );
      return await _pendingCountSyncAck!.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
    } catch (_) {
      return false;
    }
  }

  void _handleDisconnect(String? reason) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _socket = null;
    _cipher = null;
    _connectedDesktopName = null;
    if (_state != PairingConnectionState.disconnected) {
      _setState(PairingConnectionState.disconnected, null, reason);
    }
  }

  Future<void> disconnect({String? error}) async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
    _cipher = null;
    _connectedDesktopName = null;
    _setState(PairingConnectionState.disconnected, null, error);
  }

  void _setState(
    PairingConnectionState next,
    String? desktopName,
    String? error,
  ) {
    _state = next;
    if (!_disposed) {
      onStateChanged(next, desktopName, error);
    }
  }

  void dispose() {
    _disposed = true;
    stopDiscovery();
    disconnect();
  }
}
