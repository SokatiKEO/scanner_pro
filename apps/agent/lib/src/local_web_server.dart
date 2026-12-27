import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:scanner_core/scanner_core.dart';

import 'agent_controller.dart';
import 'logo_asset.dart';
import 'qr_svg.dart';
import 'web_ui.dart';

const int kDefaultUiPort = 45892;

/// Loopback-only (`127.0.0.1`) HTTP server serving the self-contained Web UI
/// and authenticated REST control endpoints for the Scan-to-PC agent.
class LocalWebServer {
  LocalWebServer({
    required this.controller,
    required this.onRequestShutdown,
    String? sessionToken,
  }) : sessionToken = sessionToken ?? _generateSessionToken();

  final AgentController controller;
  final Future<void> Function() onRequestShutdown;
  final String sessionToken;

  HttpServer? _server;

  int get port => _server?.port ?? kDefaultUiPort;
  bool get isRunning => _server != null;

  String get dashboardUrl => 'http://127.0.0.1:$port/#k=$sessionToken&tab=pair';

  static String _generateSessionToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> start({int preferredPort = kDefaultUiPort}) async {
    await stop();
    try {
      _server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        preferredPort,
      );
    } catch (_) {
      // Fall back to an OS-assigned free loopback port if default is busy.
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }

    _server!.listen(_handleRequest);
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    res.headers
      ..set('X-Frame-Options', 'DENY')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Cache-Control', 'no-store')
      ..set('Referrer-Policy', 'no-referrer');

    final path = req.uri.path;

    // Serve the self-contained single-page HTML dashboard
    if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..write(kAgentWebUiHtml);
      await res.close();
      return;
    }

    // Serve the embedded brand logo & browser favicon
    if (req.method == 'GET' && (path == '/logo.png' || path == '/favicon.ico')) {
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType('image', 'png')
        ..headers.set('Cache-Control', 'public, max-age=3600')
        ..add(kScannerProLogoPng);
      await res.close();
      return;
    }

    // All /local/* endpoints require the ephemeral session token
    if (path.startsWith('/local/')) {
      if (!_isAuthorized(req)) {
        res
          ..statusCode = HttpStatus.forbidden
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'Unauthorized local session token'}));
        await res.close();
        return;
      }

      try {
        await _routeLocalApi(req, res, path);
      } catch (e) {
        res
          ..statusCode = HttpStatus.internalServerError
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': e.toString()}));
        await res.close();
      }
      return;
    }

    res.statusCode = HttpStatus.notFound;
    await res.close();
  }

  Future<void> _routeLocalApi(
    HttpRequest req,
    HttpResponse res,
    String path,
  ) async {
    if (req.method == 'GET' && path == '/local/ping') {
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true, 'pid': pid}));
      await res.close();
      return;
    }

    if (req.method == 'GET' && path == '/local/state') {
      final refreshNet = req.uri.queryParameters['refreshNet'] == '1';
      final snapshot = await controller.buildStateSnapshot(
        refreshNetwork: refreshNet,
      );
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(snapshot));
      await res.close();
      return;
    }

    if (req.method == 'GET' && path == '/local/qr.svg') {
      final svg = renderQrSvg(controller.pairingCredentials.toQrPayload());
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType('image', 'svg+xml', charset: 'utf-8')
        ..write(svg);
      await res.close();
      return;
    }

    if (req.method == 'GET' && path == '/local/log.csv') {
      final csv = controller.exportScanLogCsv();
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType('text', 'csv', charset: 'utf-8')
        ..headers.set(
          'Content-Disposition',
          'attachment; filename="scanner_pro_log.csv"',
        )
        ..write(csv);
      await res.close();
      return;
    }

    if (req.method == 'GET' && path == '/local/inventory.csv') {
      final listId = req.uri.queryParameters['listId'];
      final presetName = req.uri.queryParameters['preset'] ?? 'standard';
      final preset = ExportPreset.values.firstWhere(
        (p) => p.name == presetName,
        orElse: () => ExportPreset.standard,
      );
      final csv = controller.exportInventoryCsv(listId: listId, preset: preset);
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType('text', 'csv', charset: 'utf-8')
        ..headers.set(
          'Content-Disposition',
          'attachment; filename="scanner_pro_inventory.csv"',
        )
        ..write(csv);
      await res.close();
      return;
    }

    if (req.method == 'GET' && path == '/local/inventory.xlsx') {
      final listId = req.uri.queryParameters['listId'];
      final bytes = controller.exportInventoryXlsx(listId: listId);
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType(
          'application',
          'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        )
        ..headers.set(
          'Content-Disposition',
          'attachment; filename="scanner_pro_inventory.xlsx"',
        )
        ..add(bytes);
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/settings') {
      final body = await _readJsonBody(req);
      await controller.updateSettings(body);
      final snapshot = await controller.buildStateSnapshot();
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(snapshot));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/refresh-ips') {
      await controller.refreshIps();
      final snapshot = await controller.buildStateSnapshot(refreshNetwork: true);
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(snapshot));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/rotate-code') {
      await controller.rotatePairingCredentials();
      final snapshot = await controller.buildStateSnapshot();
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(snapshot));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/remove-phone') {
      final body = await _readJsonBody(req);
      await controller.removePhone(
        activeClientId: body['activeClientId']?.toString(),
        key: body['key']?.toString(),
      );
      final snapshot = await controller.buildStateSnapshot();
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(snapshot));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/clear-log') {
      await controller.clearScanLog();
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true}));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/test-wedge') {
      final body = await _readJsonBody(req);
      final sample = (body['sample']?.toString().trim().isNotEmpty == true)
          ? body['sample'].toString().trim()
          : '012345678905';
      final delaySec = (body['countdownSeconds'] as num?)?.toInt() ?? 3;
      // Run asynchronously so the UI receives immediate confirmation while user focuses target window
      unawaited(
        controller.runTestWedge(
          sample: sample,
          countdownSeconds: delaySec.clamp(0, 10),
        ),
      );
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true, 'scheduledInSeconds': delaySec}));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/import-expected-csv') {
      final body = await _readJsonBody(req);
      final csv = (body['csv'] ?? '').toString();
      final listId = body['listId']?.toString();
      final count = controller.importExpectedStockCsv(csv, listId: listId);
      final snapshot = await controller.buildStateSnapshot();
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'imported': count, 'state': snapshot}));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/make-private') {
      final ok = await controller.requestMakeNetworkPrivate();
      final snapshot = await controller.buildStateSnapshot(refreshNetwork: true);
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': ok, 'state': snapshot}));
      await res.close();
      return;
    }

    if (req.method == 'POST' && path == '/local/quit') {
      res
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true}));
      await res.close();
      // Give the response a moment to flush before shutting down the process
      Timer(const Duration(milliseconds: 150), () {
        unawaited(onRequestShutdown());
      });
      return;
    }

    res.statusCode = HttpStatus.notFound;
    await res.close();
  }

  bool _isAuthorized(HttpRequest req) {
    final headerToken = req.headers.value('x-sp-local');
    final queryToken = req.uri.queryParameters['k'];
    final candidate = headerToken ?? queryToken ?? '';
    return _constantTimeEquals(candidate, sessionToken);
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length || a.isEmpty) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<Map<String, dynamic>> _readJsonBody(HttpRequest req) async {
    final raw = await utf8.decoder.bind(req).join();
    if (raw.trim().isEmpty) return const <String, dynamic>{};
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic>
        ? decoded
        : const <String, dynamic>{};
  }
}
