import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_core/scanner_core.dart';
import 'package:scanner_pro_mobile/services/pairing_client.dart';

void main() {
  test(
    'MobilePairingClient auto-reconnects after unexpected drop and flushes queued scans',
    () async {
      final secret = PairingCredentials.generateSecretKey();
      final cipher = LocalLanCipher(secret);
      final receivedScans = <String>[];
      var connectionCount = 0;
      WebSocket? activeServerSocket;
      final firstConnected = Completer<void>();
      final secondConnected = Completer<void>();
      final scanDelivered = Completer<void>();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path != '/ws') return;
        final socket = await WebSocketTransformer.upgrade(request);
        activeServerSocket = socket;
        socket.listen((dynamic raw) {
          final msg = cipher.decryptJson(raw.toString());
          if (msg == null) return;
          final type = msg['type']?.toString();
          if (type == ProtocolMessageType.hello) {
            connectionCount++;
            socket.add(
              cipher.encryptJson({
                'type': ProtocolMessageType.helloAck,
                'deviceName': 'Test-PC',
                'status': 'paired',
              }),
            );
            if (connectionCount == 1 && !firstConnected.isCompleted) {
              firstConnected.complete();
            } else if (connectionCount == 2 && !secondConnected.isCompleted) {
              secondConnected.complete();
            }
          } else if (type == ProtocolMessageType.scan) {
            receivedScans.add(msg['formattedValue'].toString());
            if (!scanDelivered.isCompleted) {
              scanDelivered.complete();
            }
          }
        });
      });

      final states = <PairingConnectionState>[];
      final client = MobilePairingClient(
        onStateChanged: (state, _, _) => states.add(state),
        onDiscoveredChanged: (_) {},
        onStatusMessage: (_) {},
      );

      final creds = PairingCredentials(
        host: '127.0.0.1',
        port: server.port,
        sharedSecret: secret,
        pin: '123456',
        deviceName: 'Test-PC',
      );

      final connected = await client.connect(
        credentials: creds,
        mobileDeviceName: 'Test-Phone',
      );
      expect(connected, isTrue);
      await firstConnected.future.timeout(const Duration(seconds: 3));

      // Simulate unexpected socket drop (e.g., background/network blip)
      await activeServerSocket!.close();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(states, contains(PairingConnectionState.reconnecting));

      // Queue a scan while reconnecting
      final scanRecord = ScanRecord(
        id: 'queued_1',
        rawValue: '0012345678905',
        formattedValue: '0012345678905',
        format: ScannerBarcodeFormat.ean13,
        timestamp: DateTime.now(),
      );
      client.sendScan(scanRecord, PostScanAction.enter);

      // Should automatically reconnect and flush the queued scan
      await secondConnected.future.timeout(const Duration(seconds: 5));
      await scanDelivered.future.timeout(const Duration(seconds: 5));
      expect(client.state, PairingConnectionState.connected);
      expect(receivedScans, ['0012345678905']);

      // Explicit user disconnect stops auto-reconnect
      await client.disconnect(userInitiated: true);
      expect(client.state, PairingConnectionState.disconnected);
      expect(client.isAutoReconnecting, isFalse);

      client.dispose();
      await server.close(force: true);
    },
  );
}
