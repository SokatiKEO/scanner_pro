import 'dart:io';

/// OS-specific helpers for startup registration, Windows Wi-Fi profile detection
/// (Public vs Private), and opening the localhost UI in the user's browser.
class SystemHelper {
  static const String _runRegKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String _runValueName = 'ScannerProAgent';

  String _cachedNetworkCategory = 'Unknown';
  DateTime? _networkCheckedAt;

  /// Returns `Private`, `Public`, `DomainAuthenticated`, or `Unknown` (cached 20s).
  Future<String> getWindowsNetworkCategory({bool forceRefresh = false}) async {
    if (!Platform.isWindows) return 'Private';
    final now = DateTime.now();
    if (!forceRefresh &&
        _networkCheckedAt != null &&
        now.difference(_networkCheckedAt!) < const Duration(seconds: 20)) {
      return _cachedNetworkCategory;
    }
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r"(Get-NetConnectionProfile | Where-Object { $_.IPv4Connectivity -ne 'Disconnected' } | Select-Object -First 1 -ExpandProperty NetworkCategory)",
      ]);
      final out = result.stdout.toString().trim();
      if (out.isNotEmpty) {
        _cachedNetworkCategory = out;
      }
    } catch (_) {
      // Best-effort check only
    }
    _networkCheckedAt = now;
    return _cachedNetworkCategory;
  }

  /// Launches an elevated PowerShell UAC prompt to switch active Public Wi-Fi profiles to Private.
  Future<bool> requestMakeNetworkPrivate() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'''Start-Process powershell -Verb RunAs -Wait -ArgumentList '-NoProfile -Command "Get-NetConnectionProfile | Where-Object { $_.NetworkCategory -eq ''Public'' } | Set-NetConnectionProfile -NetworkCategory Private"' ''',
      ]);
      await getWindowsNetworkCategory(forceRefresh: true);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Checks whether Scanner Pro Agent is registered to start with Windows.
  Future<bool> isStartWithWindowsEnabled() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await Process.run('reg', [
        'query',
        _runRegKey,
        '/v',
        _runValueName,
      ]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Adds or removes the HKCU Run registry key so the agent starts quietly at sign-in.
  Future<bool> setStartWithWindows(bool enabled) async {
    if (!Platform.isWindows) return false;
    try {
      if (enabled) {
        final exe = Platform.resolvedExecutable;
        final command = '"$exe" --no-browser';
        final res = await Process.run('reg', [
          'add',
          _runRegKey,
          '/v',
          _runValueName,
          '/t',
          'REG_SZ',
          '/d',
          command,
          '/f',
        ]);
        return res.exitCode == 0;
      } else {
        final res = await Process.run('reg', [
          'delete',
          _runRegKey,
          '/v',
          _runValueName,
          '/f',
        ]);
        return res.exitCode == 0;
      }
    } catch (_) {
      return false;
    }
  }

  /// Opens [url] in the user's default web browser.
  Future<void> openUrlInBrowser(String url) async {
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [url]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [url]);
      }
    } catch (_) {
      // User can still copy the printed localhost URL
    }
  }

  /// Returns a writable config directory for storing `state.json`.
  Directory getConfigDirectory() {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return Directory('$appData\\ScannerProAgent');
      }
    }
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
    return Directory('$home${Platform.pathSeparator}.scanner_pro_agent');
  }
}
