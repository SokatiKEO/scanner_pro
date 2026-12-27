import 'dart:convert';
import 'dart:io';

/// Lightweight cross-platform single-instance lock backed by `instance.json`
/// plus an authenticated loopback `/local/ping` liveness check.
///
/// If an existing agent instance is alive, launching the `.exe` again returns
/// its existing dashboard URL so the caller can open it and exit immediately.
class SingleInstanceLock {
  SingleInstanceLock(Directory configDir)
    : _lockFile = File('${configDir.path}${Platform.pathSeparator}instance.json');

  final File _lockFile;

  /// Checks whether another instance is already running and reachable.
  /// Returns the existing dashboard URL if alive, or `null` if no active instance exists.
  Future<String?> findExistingDashboardUrl() async {
    try {
      if (!await _lockFile.exists()) return null;
      final decoded = jsonDecode(await _lockFile.readAsString());
      if (decoded is! Map<String, dynamic>) return null;

      final port = (decoded['port'] as num?)?.toInt();
      final token = decoded['token']?.toString() ?? '';
      final url = decoded['url']?.toString() ?? '';
      if (port == null || port <= 0 || token.isEmpty || url.isEmpty) {
        return null;
      }

      final client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 600);
      try {
        final req = await client
            .get('127.0.0.1', port, '/local/ping')
            .timeout(const Duration(milliseconds: 800));
        req.headers.set('X-SP-Local', token);
        final res = await req.close().timeout(const Duration(milliseconds: 800));
        await res.drain<void>();
        if (res.statusCode == HttpStatus.ok) {
          return url;
        }
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      // Stale lock file from a previous crash — safe to replace.
    }
    return null;
  }

  /// Writes the active instance metadata once the local loopback UI server is listening.
  Future<void> writeActive({
    required int port,
    required String token,
    required String dashboardUrl,
  }) async {
    try {
      if (!await _lockFile.parent.exists()) {
        await _lockFile.parent.create(recursive: true);
      }
      await _lockFile.writeAsString(
        jsonEncode({
          'pid': pid,
          'port': port,
          'token': token,
          'url': dashboardUrl,
          'startedAt': DateTime.now().toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  /// Removes `instance.json` on clean shutdown (only if owned by this PID).
  Future<void> release() async {
    try {
      if (!await _lockFile.exists()) return;
      final decoded = jsonDecode(await _lockFile.readAsString());
      if (decoded is Map && decoded['pid'] == pid) {
        await _lockFile.delete();
      }
    } catch (_) {}
  }
}
