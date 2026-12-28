import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:scanner_core/scanner_core.dart';

enum PairingConnectionState {
  disconnected('Disconnected'),
  connecting('Connecting...'),
  reconnecting('Reconnecting...'),
  connected('Paired (Encrypted)');

  const PairingConnectionState(this.label);

  final String label;
}

class _QueuedScan {
  const _QueuedScan({required this.record, required this.postAction});

  final ScanRecord record;
  final PostScanAction postAction;
}

class MobilePairingClient {
  MobilePairingClient({
    required this.onStateChanged,
    required this.onDiscoveredChanged,
    required this.onStatusMessage,
    this.onCredentialsUpdated,
  });

  final void Function(
    PairingConnectionState state,
    String? desktopName,
    String? error,
  )
  onStateChanged;
  final void Function(List<DiscoveredDesktop> desktops) onDiscoveredChanged;
  final void Function(String message) onStatusMessage;
  final void Function(PairingCredentials updated)? onCredentialsUpdated;

  WebSocket? _socket;
  LocalLanCipher? _cipher;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  RawDatagramSocket? _discoverySocket;
  Timer? _pruneTimer;

  final Map<String, DiscoveredDesktop> _discovered =
      <String, DiscoveredDesktop>{};
  final List<_QueuedScan> _pendingScans = <_QueuedScan>[];

  PairingConnectionState _state = PairingConnectionState.disconnected;
  PairingConnectionState get state => _state;

  PairingCredentials? _credentials;
  PairingCredentials? get credentials => _credentials;

  String? _connectedDesktopName;
  String? get connectedDesktopName => _connectedDesktopName;

  String _mobileDeviceName = 'Scanner Pro Phone';
  bool _isPro = false;
  bool _shouldAutoReconnect = false;
  bool _connectInFlight = false;
  int _reconnectAttempt = 0;
  DateTime? _lastPongAt;
  bool _disposed = false;
  Completer<bool>? _pendingCountSyncAck;

  bool get isAutoReconnecting => _shouldAutoReconnect;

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
          _maybeAutoHealHostFromBeacon(desktop);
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

  /// If our paired desktop changed its LAN IP via DHCP while we are reconnecting,
  /// automatically update the saved host from the UDP beacon and reconnect now.
  void _maybeAutoHealHostFromBeacon(DiscoveredDesktop desktop) {
    if (!_shouldAutoReconnect || _credentials == null || _disposed) return;
    if (_state == PairingConnectionState.connected || _connectInFlight) return;

    final sameDesktop =
        desktop.deviceName.toLowerCase() ==
            _credentials!.deviceName.toLowerCase() ||
        desktop.host == _credentials!.host;
    if (!sameDesktop) return;

    if (desktop.host != _credentials!.host ||
        desktop.port != _credentials!.port) {
      _credentials = PairingCredentials(
        host: desktop.host,
        port: desktop.port,
        sharedSecret: _credentials!.sharedSecret,
        pin: _credentials!.pin,
        deviceName: desktop.deviceName,
        protocolVersion: _credentials!.protocolVersion,
      );
      onCredentialsUpdated?.call(_credentials!);
    }

    // Trigger immediate reconnect instead of waiting out the backoff timer
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    _attemptReconnect();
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
    bool autoReconnect = true,
  }) async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    _credentials = credentials;
    _mobileDeviceName = mobileDeviceName;
    _isPro = isPro;
    _shouldAutoReconnect = autoReconnect;

    return _openConnection(isReconnect: false);
  }

  /// Called when the app returns to foreground or network recovers.
  /// Immediately verifies the active socket or reconnects without waiting for backoff.
  Future<void> ensureConnected({bool? isPro}) async {
    if (isPro != null) {
      _isPro = isPro;
    }
    if (_disposed || !_shouldAutoReconnect || _credentials == null) return;

    if (_state == PairingConnectionState.connected && _socket != null) {
      // Probe live socket; if write fails, trigger immediate reconnect
      final ok = _sendPing();
      if (!ok) {
        _handleConnectionDrop('Connection lost while in background');
      }
      return;
    }

    if (_connectInFlight) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    await _openConnection(isReconnect: true);
  }

  Future<bool> _openConnection({required bool isReconnect}) async {
    final creds = _credentials;
    if (_disposed || creds == null) return false;
    if (_connectInFlight) return false;
    _connectInFlight = true;

    _closeActiveSocketOnly();
    _setState(
      isReconnect
          ? PairingConnectionState.reconnecting
          : PairingConnectionState.connecting,
      null,
      null,
    );

    try {
      final cipher = LocalLanCipher(creds.sharedSecret);
      final wsUrl = 'ws://${creds.host}:${creds.port}/ws';
      final socket = await WebSocket.connect(
        wsUrl,
      ).timeout(const Duration(seconds: 5));
      socket.pingInterval = const Duration(seconds: 10);

      if (_disposed || !_shouldAutoReconnect) {
        await socket.close();
        _connectInFlight = false;
        return false;
      }

      _socket = socket;
      _cipher = cipher;
      _lastPongAt = DateTime.now();

      final helloCompleter = Completer<bool>();
      var authRejected = false;

      socket.listen(
        (dynamic raw) {
          if (raw is! String) return;
          final payload = cipher.decryptJson(raw);
          if (payload == null) return;

          _lastPongAt = DateTime.now();
          final type = payload['type']?.toString();
          if (type == ProtocolMessageType.helloAck) {
            _reconnectAttempt = 0;
            _connectedDesktopName =
                (payload['deviceName'] ?? creds.deviceName).toString();
            _setState(
              PairingConnectionState.connected,
              _connectedDesktopName,
              null,
            );
            onStatusMessage('Paired with $_connectedDesktopName');
            if (!helloCompleter.isCompleted) {
              helloCompleter.complete(true);
            }
            _flushPendingScans();
          } else if (type == ProtocolMessageType.pong) {
            _lastPongAt = DateTime.now();
          } else if (type == ProtocolMessageType.countSyncAck) {
            if (_pendingCountSyncAck != null &&
                !_pendingCountSyncAck!.isCompleted) {
              _pendingCountSyncAck!.complete(true);
            }
          }
        },
        onDone: () {
          if (socket.closeCode == WebSocketStatus.policyViolation) {
            authRejected = true;
          }
          if (!helloCompleter.isCompleted) {
            helloCompleter.complete(false);
          }
          if (_socket == socket) {
            if (authRejected) {
              _shouldAutoReconnect = false;
              _closeActiveSocketOnly();
              _setState(
                PairingConnectionState.disconnected,
                null,
                'Pairing key rotated on Desktop — scan QR again',
              );
            } else {
              _handleConnectionDrop('Desktop connection paused — reconnecting');
            }
          }
        },
        onError: (_) {
          if (!helloCompleter.isCompleted) {
            helloCompleter.complete(false);
          }
          if (_socket == socket) {
            _handleConnectionDrop('Connection interrupted — reconnecting');
          }
        },
      );

      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.hello,
          'deviceName': _mobileDeviceName,
          'platform': Platform.operatingSystem,
          'isPro': _isPro,
        }),
      );

      final paired = await helloCompleter.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );

      if (!paired) {
        _connectInFlight = false;
        if (authRejected) {
          _shouldAutoReconnect = false;
          _closeActiveSocketOnly();
          _setState(
            PairingConnectionState.disconnected,
            null,
            'Pairing handshake rejected (check PIN/key)',
          );
          return false;
        }
        _handleConnectionDrop('Waiting for Desktop at ${creds.host}:${creds.port}');
        return false;
      }

      _startHeartbeat();
      _connectInFlight = false;
      return true;
    } catch (_) {
      _connectInFlight = false;
      if (_shouldAutoReconnect && !_disposed) {
        _handleConnectionDrop('Waiting for ${creds.host}:${creds.port}...');
      } else {
        _closeActiveSocketOnly();
        _setState(
          PairingConnectionState.disconnected,
          null,
          'Could not reach ${creds.host}:${creds.port}',
        );
      }
      return false;
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_socket == null || _cipher == null) return;
      final last = _lastPongAt;
      if (last != null &&
          DateTime.now().difference(last) > const Duration(seconds: 26)) {
        _handleConnectionDrop('Connection timed out — reconnecting');
        return;
      }
      if (!_sendPing()) {
        _handleConnectionDrop('Connection lost — reconnecting');
      }
    });
  }

  bool _sendPing() {
    if (_socket == null || _cipher == null) return false;
    try {
      _socket!.add(
        _cipher!.encryptJson({
          'type': ProtocolMessageType.ping,
          'ts': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _handleConnectionDrop(String reason) {
    _closeActiveSocketOnly();
    if (_disposed) return;

    if (!_shouldAutoReconnect || _credentials == null) {
      _setState(PairingConnectionState.disconnected, null, reason);
      return;
    }

    _setState(PairingConnectionState.reconnecting, null, reason);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || !_shouldAutoReconnect || _credentials == null) return;
    if (_reconnectTimer?.isActive == true) return;

    final delaySeconds = math.min(15, 1 << math.min(_reconnectAttempt, 4));
    _reconnectAttempt++;

    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      _reconnectTimer = null;
      _attemptReconnect();
    });
  }

  void _attemptReconnect() {
    if (_disposed || !_shouldAutoReconnect || _credentials == null) return;
    if (_state == PairingConnectionState.connected || _connectInFlight) return;
    _openConnection(isReconnect: true);
  }

  bool sendScan(ScanRecord record, PostScanAction postAction) {
    if (_state == PairingConnectionState.connected &&
        _socket != null &&
        _cipher != null) {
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
        _enqueueScan(record, postAction);
        _handleConnectionDrop('Reconnecting to send scan...');
        return false;
      }
    }

    if (_shouldAutoReconnect && _credentials != null) {
      _enqueueScan(record, postAction);
      ensureConnected();
    }
    return false;
  }

  void _enqueueScan(ScanRecord record, PostScanAction postAction) {
    _pendingScans.add(_QueuedScan(record: record, postAction: postAction));
    if (_pendingScans.length > 20) {
      _pendingScans.removeAt(0);
    }
  }

  void _flushPendingScans() {
    if (_pendingScans.isEmpty ||
        _state != PairingConnectionState.connected ||
        _socket == null ||
        _cipher == null) {
      return;
    }
    final queued = List<_QueuedScan>.from(_pendingScans);
    _pendingScans.clear();
    for (final item in queued) {
      sendScan(item.record, item.postAction);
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

  void _closeActiveSocketOnly() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final sock = _socket;
    _socket = null;
    _cipher = null;
    _connectedDesktopName = null;
    if (sock != null) {
      try {
        sock.close();
      } catch (_) {}
    }
  }

  Future<void> disconnect({bool userInitiated = true, String? error}) async {
    if (userInitiated) {
      _shouldAutoReconnect = false;
      _pendingScans.clear();
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final sock = _socket;
    _socket = null;
    _cipher = null;
    _connectedDesktopName = null;
    try {
      await sock?.close();
    } catch (_) {}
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
    _shouldAutoReconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    stopDiscovery();
    disconnect(userInitiated: true);
  }
}
