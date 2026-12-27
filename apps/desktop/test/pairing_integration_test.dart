import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_core/scanner_core.dart';
import 'package:scanner_pro_desktop/services/desktop_server.dart';

void main() {
  test(
    'DesktopPairingServer completes encrypted LAN handshake, scan, and count sync',
    () async {
      final receivedScans = <IncomingScanEvent>[];
      final syncedLists = <InventoryList>[];
      final scanCompleter = Completer<void>();
      final syncCompleter = Completer<void>();

      final server = DesktopPairingServer(
        onScanReceived: (event) async {
          receivedScans.add(event);
          if (!scanCompleter.isCompleted) scanCompleter.complete();
        },
        onInventorySynced: (list, sourceDevice) async {
          syncedLists.add(list);
          if (!syncCompleter.isCompleted) syncCompleter.complete();
        },
        onClientsChanged: (_) {},
        onLog: (_) {},
      );

      final secret = PairingCredentials.generateSecretKey();
      final pin = PairingCredentials.generatePin();
      const testPort = 45992;

      await server.start(
        sharedSecret: secret,
        pin: pin,
        deviceName: 'Test-PC',
        port: testPort,
        discoveryEnabled: false,
      );

      final cipher = LocalLanCipher(secret);
      final socket = await WebSocket.connect('ws://127.0.0.1:$testPort/ws');

      final replies = <Map<String, dynamic>>[];
      final helloAckCompleter = Completer<Map<String, dynamic>>();
      final scanAckCompleter = Completer<Map<String, dynamic>>();
      final syncAckCompleter = Completer<Map<String, dynamic>>();

      socket.listen((dynamic raw) {
        final msg = cipher.decryptJson(raw.toString());
        if (msg == null) return;
        replies.add(msg);
        switch (msg['type']) {
          case ProtocolMessageType.helloAck:
            if (!helloAckCompleter.isCompleted) helloAckCompleter.complete(msg);
          case ProtocolMessageType.scanAck:
            if (!scanAckCompleter.isCompleted) scanAckCompleter.complete(msg);
          case ProtocolMessageType.countSyncAck:
            if (!syncAckCompleter.isCompleted) syncAckCompleter.complete(msg);
        }
      });

      // 1. Handshake
      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.hello,
          'deviceName': 'Test-Phone',
          'platform': 'android',
        }),
      );
      final helloAck = await helloAckCompleter.future.timeout(
        const Duration(seconds: 3),
      );
      expect(helloAck['deviceName'], 'Test-PC');
      expect(server.clients.length, 1);

      // 2. Encrypted Scan
      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.scan,
          'id': 's1',
          'rawValue': '0012345678905',
          'formattedValue': 'SKU-0012345678905',
          'format': ScannerBarcodeFormat.ean13.name,
          'postAction': PostScanAction.tab.name,
        }),
      );
      await scanCompleter.future.timeout(const Duration(seconds: 3));
      final scanAck = await scanAckCompleter.future.timeout(
        const Duration(seconds: 3),
      );
      expect(scanAck['id'], 's1');
      expect(receivedScans.single.record.formattedValue, 'SKU-0012345678905');
      expect(receivedScans.single.postAction, PostScanAction.tab);

      // 3. Encrypted Inventory Count Sync
      final now = DateTime.now();
      var list = InventoryList(
        id: 'sync_list_1',
        name: 'Mobile Aisle Count',
        createdAt: now,
        updatedAt: now,
      );
      list = const InventoryEngine().recordScan(
        list,
        '0012345678905',
        delta: 4,
        deviceName: 'Test-Phone',
      );
      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.countSync,
          'list': list.toJson(),
        }),
      );
      await syncCompleter.future.timeout(const Duration(seconds: 3));
      final syncAck = await syncAckCompleter.future.timeout(
        const Duration(seconds: 3),
      );
      expect(syncAck['listId'], 'sync_list_1');
      expect(syncedLists.single.totalCounted, 4);

      await socket.close();
      await server.stop();
    },
  );
}
