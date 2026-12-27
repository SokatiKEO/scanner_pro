import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:scanner_core/scanner_core.dart';
import 'package:scanner_pro_agent/scanner_pro_agent.dart';
import 'package:test/test.dart';

class _FakeWedge extends NativeKeyboardWedge {
  final List<String> typed = <String>[];
  final List<PostScanAction> actions = <PostScanAction>[];
  String fakeWindowTitle = 'Book1 - Excel';

  @override
  String getForegroundWindowTitle() => fakeWindowTitle;

  @override
  Future<void> playScanBeep() async {}

  @override
  Future<bool> typeText({
    required String text,
    required PostScanAction postAction,
    int delayMs = 0,
  }) async {
    typed.add(text);
    actions.add(postAction);
    return true;
  }
}

void main() {
  group('Scanner Pro Agent', () {
    late Directory tempDir;
    late _FakeWedge fakeWedge;
    late AgentController controller;
    late LocalWebServer webServer;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('scanner_pro_agent_test_');
      fakeWedge = _FakeWedge();
      controller = AgentController(
        wedge: fakeWedge,
        storageDirectory: tempDir,
        autoStartLan: true,
      );
      await controller.init(overrideWsPort: 0);
      webServer = LocalWebServer(
        controller: controller,
        onRequestShutdown: () async {},
      );
      await webServer.start(preferredPort: 0);
    });

    tearDown(() async {
      await webServer.stop();
      await controller.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('generates valid offline SVG QR code', () {
      final svg = renderQrSvg(controller.pairingCredentials.toQrPayload());
      expect(svg, startsWith('<svg '));
      expect(svg, contains('<path d="'));
      expect(svg, endsWith('</svg>'));
    });

    test('enforces loopback session token and security headers', () async {
      final client = HttpClient();
      try {
        // Root HTML loads without token and includes X-Frame-Options: DENY
        final rootReq = await client.get('127.0.0.1', webServer.port, '/');
        final rootRes = await rootReq.close();
        expect(rootRes.statusCode, HttpStatus.ok);
        expect(rootRes.headers.value('x-frame-options'), 'DENY');
        await rootRes.drain<void>();

        // Embedded logo serves PNG cleanly
        final logoReq = await client.get(
          '127.0.0.1',
          webServer.port,
          '/logo.png',
        );
        final logoRes = await logoReq.close();
        expect(logoRes.statusCode, HttpStatus.ok);
        final logoBytes = await logoRes.fold<List<int>>(
          <int>[],
          (acc, chunk) => acc..addAll(chunk),
        );
        expect(logoBytes.take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);

        // Unauthenticated API call is rejected with 403
        final badReq = await client.get(
          '127.0.0.1',
          webServer.port,
          '/local/state',
        );
        final badRes = await badReq.close();
        expect(badRes.statusCode, HttpStatus.forbidden);
        await badRes.drain<void>();

        // Authenticated API call returns full state JSON
        final okReq = await client.get(
          '127.0.0.1',
          webServer.port,
          '/local/state',
        );
        okReq.headers.set('X-SP-Local', webServer.sessionToken);
        final okRes = await okReq.close();
        expect(okRes.statusCode, HttpStatus.ok);
        final body = jsonDecode(await utf8.decoder.bind(okRes).join())
            as Map<String, dynamic>;
        expect(body['serverRunning'], isTrue);
        expect(body['pin'], controller.pin);

        // QR SVG endpoint returns SVG
        final qrReq = await client.get(
          '127.0.0.1',
          webServer.port,
          '/local/qr.svg?k=${webServer.sessionToken}',
        );
        final qrRes = await qrReq.close();
        expect(qrRes.statusCode, HttpStatus.ok);
        final qrSvg = await utf8.decoder.bind(qrRes).join();
        expect(qrSvg, startsWith('<svg '));
      } finally {
        client.close();
      }
    });

    test('receives encrypted mobile scan over LAN WebSocket and injects wedge', () async {
      final creds = controller.pairingCredentials;
      final cipher = LocalLanCipher(creds.sharedSecret);
      final socket = await WebSocket.connect('ws://127.0.0.1:${creds.port}/ws');

      final helloAck = Completer<Map<String, dynamic>>();
      final scanAck = Completer<Map<String, dynamic>>();

      socket.listen((dynamic raw) {
        final msg = cipher.decryptJson(raw as String);
        if (msg == null) return;
        if (msg['type'] == ProtocolMessageType.helloAck &&
            !helloAck.isCompleted) {
          helloAck.complete(msg);
        } else if (msg['type'] == ProtocolMessageType.scanAck &&
            !scanAck.isCompleted) {
          scanAck.complete(msg);
        }
      });

      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.hello,
          'deviceName': 'Pixel Test Phone',
          'platform': 'android',
          'isPro': true,
        }),
      );
      final ack = await helloAck.future.timeout(const Duration(seconds: 3));
      expect(ack['status'], 'paired');
      expect(ack['pcPro'], isTrue);
      expect(controller.isPro, isTrue);

      socket.add(
        cipher.encryptJson({
          'type': ProtocolMessageType.scan,
          'id': 'scan-1',
          'rawValue': '0012345678905',
          'formattedValue': '0012345678905',
          'format': ScannerBarcodeFormat.ean13.name,
          'postAction': PostScanAction.enter.name,
        }),
      );
      final sAck = await scanAck.future.timeout(const Duration(seconds: 3));
      expect(sAck['typed'], isTrue);

      expect(fakeWedge.typed, ['0012345678905']);
      expect(fakeWedge.actions, [PostScanAction.enter]);
      expect(controller.scanLog.first.intoWindow, 'Book1 - Excel');
      expect(controller.scanLog.first.status, 'typed');

      final csv = controller.exportScanLogCsv();
      expect(csv, contains('0012345678905'));
      expect(csv, contains('Book1 - Excel'));

      await socket.close();
    });

    test('single-instance lock detects active loopback server and releases cleanly', () async {
      final lock = SingleInstanceLock(tempDir);
      expect(await lock.findExistingDashboardUrl(), isNull);

      await lock.writeActive(
        port: webServer.port,
        token: webServer.sessionToken,
        dashboardUrl: webServer.dashboardUrl,
      );

      final foundUrl = await lock.findExistingDashboardUrl();
      expect(foundUrl, webServer.dashboardUrl);

      await lock.release();
      expect(await lock.findExistingDashboardUrl(), isNull);
    });

    test('native FFI foreground window title helper runs cleanly', () {
      final nativeWedge = NativeKeyboardWedge();
      expect(nativeWedge.isSupported, isTrue);
      // Should not throw on Windows/macOS/Linux
      final title = nativeWedge.getForegroundWindowTitle();
      expect(title, isA<String>());
    });
  });
}
