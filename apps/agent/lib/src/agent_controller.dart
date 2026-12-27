import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:scanner_core/scanner_core.dart';

import 'lan_server.dart';
import 'native_wedge.dart';
import 'windows_system.dart';

class AgentScanLogEntry {
  const AgentScanLogEntry({
    required this.record,
    required this.typed,
    required this.intoWindow,
    required this.status,
  });

  final ScanRecord record;
  final bool typed;
  final String intoWindow;
  final String status;

  Map<String, dynamic> toJson() => {
    'id': record.id,
    'rawValue': record.rawValue,
    'formattedValue': record.formattedValue,
    'format': record.format.name,
    'formatLabel': record.format.label,
    'timestamp': record.timestamp.toUtc().toIso8601String(),
    'deviceName': record.deviceName ?? '',
    'postAction': record.postActionName,
    'typed': typed,
    'intoWindow': intoWindow,
    'status': status,
    'gs1Fields': record.gs1Fields,
  };

  factory AgentScanLogEntry.fromJson(Map<String, dynamic> json) {
    final record = ScanRecord(
      id: (json['id'] ?? '').toString(),
      rawValue: (json['rawValue'] ?? '').toString(),
      formattedValue: (json['formattedValue'] ?? json['rawValue'] ?? '')
          .toString(),
      format: ScannerBarcodeFormat.fromName(json['format']?.toString()),
      timestamp:
          DateTime.tryParse((json['timestamp'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      deviceName: json['deviceName']?.toString(),
      sentToDesktop: true,
      postActionName: (json['postAction'] ?? 'none').toString(),
      gs1Fields: json['gs1Fields'] is Map
          ? Map<String, String>.from(
              (json['gs1Fields'] as Map).map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              ),
            )
          : const <String, String>{},
    );
    return AgentScanLogEntry(
      record: record,
      typed: json['typed'] == true,
      intoWindow: (json['intoWindow'] ?? '').toString(),
      status: (json['status'] ?? (json['typed'] == true ? 'typed' : 'logged'))
          .toString(),
    );
  }
}

class KnownPhoneRecord {
  KnownPhoneRecord({
    required this.key,
    required this.deviceName,
    required this.platform,
    required this.lastAddress,
    required this.pairedAt,
    required this.lastUsedAt,
    required this.totalScans,
  });

  final String key;
  String deviceName;
  String platform;
  String lastAddress;
  final DateTime pairedAt;
  DateTime lastUsedAt;
  int totalScans;

  Map<String, dynamic> toJson({bool online = false, String? activeClientId}) =>
      {
        'key': key,
        'deviceName': deviceName,
        'platform': platform,
        'lastAddress': lastAddress,
        'pairedAt': pairedAt.toUtc().toIso8601String(),
        'lastUsedAt': lastUsedAt.toUtc().toIso8601String(),
        'totalScans': totalScans,
        'online': online,
        'activeClientId': activeClientId,
      };

  factory KnownPhoneRecord.fromJson(Map<String, dynamic> json) {
    return KnownPhoneRecord(
      key: (json['key'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? 'Phone').toString(),
      platform: (json['platform'] ?? 'mobile').toString(),
      lastAddress: (json['lastAddress'] ?? '').toString(),
      pairedAt:
          DateTime.tryParse((json['pairedAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      lastUsedAt:
          DateTime.tryParse((json['lastUsedAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      totalScans: (json['totalScans'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Core state coordinator for the ultra-lightweight Scan-to-PC agent.
class AgentController {
  AgentController({
    NativeKeyboardWedge? wedge,
    SystemHelper? system,
    Directory? storageDirectory,
    this.autoStartLan = true,
    this.onPausedChanged,
  }) : _wedge = wedge ?? NativeKeyboardWedge(),
       _system = system ?? SystemHelper(),
       _storageDir = storageDirectory {
    _lanServer = AgentLanServer(
      onScanReceived: _handleIncomingScan,
      onInventorySynced: _handleSyncedInventory,
      onPhoneConnected: _handlePhoneConnected,
      onClientsChanged: _handleClientsChanged,
      onLog: _appendLog,
    );
  }

  final NativeKeyboardWedge _wedge;
  final SystemHelper _system;
  final Directory? _storageDir;
  final bool autoStartLan;
  final void Function(bool paused)? onPausedChanged;
  final InventoryEngine _inventoryEngine = const InventoryEngine();
  late final AgentLanServer _lanServer;

  static const String agentVersion = '1.0.0';
  static const int maxHistoryEntries = 500;

  String _sharedSecret = PairingCredentials.generateSecretKey();
  String _pin = PairingCredentials.generatePin();
  String _deviceName = Platform.localHostname.isNotEmpty
      ? Platform.localHostname
      : 'Scanner Pro PC';
  int _wsPort = kDefaultWsPort;
  bool _paused = false;
  bool _beepOnScan = true;
  int _keyDelayMs = 0; // 0 = fast, 15 = slow for web apps / RDP
  String _postActionOverride = 'usePhone';
  bool _discoveryEnabled = true;
  bool _recordToActiveList = false;
  bool _startWithWindows = false;

  List<String> _availableIps = <String>['127.0.0.1'];
  String _selectedIp = '127.0.0.1';
  List<ConnectedPhone> _connectedClients = const <ConnectedPhone>[];
  final List<AgentScanLogEntry> _scanLog = <AgentScanLogEntry>[];
  final Map<String, KnownPhoneRecord> _knownPhones =
      <String, KnownPhoneRecord>{};
  final List<InventoryList> _lists = <InventoryList>[];
  String? _activeListId;
  final List<String> _activityLogs = <String>[];
  int _sessionTypedCount = 0;
  EntitlementState _entitlement = EntitlementState.initial();
  Timer? _persistDebounce;

  bool get lanRunning => _lanServer.isRunning;
  bool get isPaused => _paused;
  EntitlementState get entitlement => _entitlement.normalizedForDate();
  bool get isPro => entitlement.isEffectivePro;
  int get wsPort => _lanServer.boundPort;
  String get deviceName => _deviceName;
  String get selectedIp => _selectedIp;
  String get pin => _pin;
  String get sharedSecret => _sharedSecret;
  List<AgentScanLogEntry> get scanLog => List.unmodifiable(_scanLog);
  List<InventoryList> get lists => List.unmodifiable(_lists);
  List<ConnectedPhone> get connectedClients =>
      List.unmodifiable(_connectedClients);

  PairingCredentials get pairingCredentials => PairingCredentials(
    host: _selectedIp,
    port: wsPort,
    sharedSecret: _sharedSecret,
    pin: _pin,
    deviceName: _deviceName,
  );

  InventoryList? get activeList {
    if (_lists.isEmpty) return null;
    return _lists.firstWhere(
      (l) => l.id == _activeListId,
      orElse: () => _lists.first,
    );
  }

  File get _stateFile {
    final dir = _storageDir ?? _system.getConfigDirectory();
    return File('${dir.path}${Platform.pathSeparator}state.json');
  }

  Future<void> init({int? overrideWsPort}) async {
    await _loadState();
    if (overrideWsPort != null && overrideWsPort >= 0) {
      _wsPort = overrideWsPort;
    }
    _startWithWindows = await _system.isStartWithWindowsEnabled();
    await refreshIps();

    if (autoStartLan) {
      try {
        await _lanServer.start(
          sharedSecret: _sharedSecret,
          pin: _pin,
          deviceName: _deviceName,
          port: _wsPort,
          discoveryEnabled: _discoveryEnabled,
        );
      } catch (e) {
        _appendLog('Failed to start LAN server on port $_wsPort: $e');
      }
    }

    await _saveStateNow();
  }

  Future<void> refreshIps() async {
    _availableIps = await _lanServer.getLocalIpv4Addresses();
    if (!_availableIps.contains(_selectedIp)) {
      _selectedIp = _availableIps.first;
    }
  }

  Future<Map<String, dynamic>> buildStateSnapshot({
    bool refreshNetwork = false,
  }) async {
    final networkCategory = await _system.getWindowsNetworkCategory(
      forceRefresh: refreshNetwork,
    );

    final activeByKey = <String, ConnectedPhone>{};
    for (final client in _connectedClients) {
      activeByKey[_phoneKey(client.deviceName, client.platform)] = client;
    }

    final phonesJson = <Map<String, dynamic>>[];
    for (final record in _knownPhones.values) {
      final active = activeByKey[record.key];
      phonesJson.add(
        record.toJson(online: active != null, activeClientId: active?.id),
      );
    }
    phonesJson.sort((a, b) {
      final aOnline = a['online'] == true ? 1 : 0;
      final bOnline = b['online'] == true ? 1 : 0;
      if (aOnline != bOnline) return bOnline.compareTo(aOnline);
      return (b['lastUsedAt'] as String).compareTo(a['lastUsedAt'] as String);
    });

    final active = activeList;
    return {
      'version': agentVersion,
      'os': Platform.operatingSystem,
      'serverRunning': _lanServer.isRunning,
      'nativeWedgeSupported': _wedge.isSupported,
      'networkCategory': networkCategory,
      'selectedIp': _selectedIp,
      'availableIps': _availableIps,
      'wsPort': wsPort,
      'pin': _pin,
      'qrPayload': pairingCredentials.toQrPayload(),
      'sessionTypedCount': _sessionTypedCount,
      'connectedCount': _connectedClients.length,
      'entitlement': entitlement.toJson(),
      'settings': {
        'deviceName': _deviceName,
        'paused': _paused,
        'beepOnScan': _beepOnScan,
        'keyDelayMs': _keyDelayMs,
        'postActionOverride': _postActionOverride,
        'discoveryEnabled': _discoveryEnabled,
        'recordToActiveList': _recordToActiveList,
        'startWithWindows': _startWithWindows,
      },
      'phones': phonesJson,
      'log': _scanLog.take(200).map((e) => e.toJson()).toList(),
      'totalLogCount': _scanLog.length,
      'activeListId': active?.id,
      'lists': _lists
          .map(
            (l) => {
              'id': l.id,
              'name': l.name,
              'totalCounted': l.totalCounted,
              'totalExpected': l.totalExpected,
              'totalVariance': l.totalVariance,
              'shortCount': l.shortItemCount,
              'overCount': l.overItemCount,
              'matchedCount': l.matchedItemCount,
              'unexpectedCount': l.unexpectedItemCount,
              'itemCount': l.items.length,
              'updatedAt': l.updatedAt.toUtc().toIso8601String(),
              'items': l.sortedItems.take(200).map((i) => i.toJson()).toList(),
            },
          )
          .toList(),
      'activityLogs': _activityLogs.take(30).toList(),
    };
  }

  Future<bool> _handleIncomingScan(AgentIncomingScan event) async {
    final targetWindow = _wedge.getForegroundWindowTitle();
    final resolvedAction = _resolvePostAction(event.postAction);

    var typed = false;
    var status = 'paused';
    final currentEnt = entitlement;
    if (!currentEnt.canScan) {
      status = 'free limit';
      _appendLog(
        'Free daily limit (${currentEnt.effectiveDailyCap} scans) reached — unlock Pro on your phone.',
      );
    } else if (!_paused) {
      typed = await _wedge.typeText(
        text: event.record.formattedValue,
        postAction: resolvedAction,
        delayMs: _keyDelayMs,
      );
      if (typed) {
        _sessionTypedCount++;
        _entitlement = currentEnt.consumeScan();
        status = 'typed';
        if (_beepOnScan) {
          unawaited(_wedge.playScanBeep());
        }
      } else {
        status = 'failed';
      }
    }

    _scanLog.insert(
      0,
      AgentScanLogEntry(
        record: event.record,
        typed: typed,
        intoWindow: targetWindow,
        status: status,
      ),
    );
    if (_scanLog.length > maxHistoryEntries) {
      _scanLog.removeRange(maxHistoryEntries, _scanLog.length);
    }

    // Update known phone counter
    final matching = _knownPhones.values.where(
      (p) => p.deviceName == event.clientName,
    );
    for (final phone in matching) {
      phone.totalScans++;
      phone.lastUsedAt = DateTime.now();
      phone.lastAddress = event.remoteAddress;
    }

    if (_recordToActiveList && activeList != null) {
      final idx = _lists.indexWhere((l) => l.id == activeList!.id);
      if (idx != -1) {
        _lists[idx] = _inventoryEngine.recordScan(
          _lists[idx],
          event.record.rawValue,
          deviceName: event.clientName,
        );
      }
    }

    _schedulePersist();
    return typed;
  }

  Future<void> _handleSyncedInventory(
    InventoryList syncedList,
    String sourceDevice,
  ) async {
    final idx = _lists.indexWhere((l) => l.id == syncedList.id);
    if (idx != -1) {
      _lists[idx] = syncedList;
    } else {
      _lists.insert(0, syncedList);
      _activeListId = syncedList.id;
    }
    _appendLog(
      'Synced count "${syncedList.name}" (${syncedList.totalCounted} units) from $sourceDevice',
    );
    _schedulePersist();
  }

  void _handlePhoneConnected(ConnectedPhone phone) {
    final key = _phoneKey(phone.deviceName, phone.platform);
    final existing = _knownPhones[key];
    final now = DateTime.now();
    if (existing == null) {
      _knownPhones[key] = KnownPhoneRecord(
        key: key,
        deviceName: phone.deviceName,
        platform: phone.platform,
        lastAddress: phone.remoteAddress,
        pairedAt: now,
        lastUsedAt: now,
        totalScans: 0,
      );
    } else {
      existing.lastAddress = phone.remoteAddress;
      existing.lastUsedAt = now;
    }
    if (phone.isPro) {
      _entitlement = entitlement.copyWith(
        isPro: true,
        entitlementSource: 'paired_mobile_pro',
        proExpiresAt: now.add(const Duration(days: 30)),
      );
      _appendLog('Scanner Pro unlocked on this PC via ${phone.deviceName}');
    }
    _schedulePersist();
  }

  void _handleClientsChanged(List<ConnectedPhone> clients) {
    _connectedClients = clients;
  }

  PostScanAction _resolvePostAction(PostScanAction phoneAction) {
    switch (_postActionOverride) {
      case 'none':
        return PostScanAction.none;
      case 'enter':
        return PostScanAction.enter;
      case 'tab':
        return PostScanAction.tab;
      case 'tabThenEnter':
        return PostScanAction.tabThenEnter;
      case 'usePhone':
      default:
        return phoneAction;
    }
  }

  Future<void> updateSettings(Map<String, dynamic> patch) async {
    var configChanged = false;

    if (patch.containsKey('deviceName')) {
      final next = patch['deviceName'].toString().trim();
      if (next.isNotEmpty && next.length <= 40 && next != _deviceName) {
        _deviceName = next;
        configChanged = true;
      }
    }
    if (patch.containsKey('selectedIp')) {
      final ip = patch['selectedIp'].toString().trim();
      if (_availableIps.contains(ip)) {
        _selectedIp = ip;
      }
    }
    if (patch.containsKey('paused')) {
      final nextPaused = patch['paused'] == true;
      if (nextPaused != _paused) {
        _paused = nextPaused;
        onPausedChanged?.call(_paused);
      }
    }
    if (patch.containsKey('beepOnScan')) {
      _beepOnScan = patch['beepOnScan'] == true;
      if (_beepOnScan) {
        unawaited(_wedge.playScanBeep());
      }
    }
    if (patch.containsKey('keyDelayMs')) {
      final ms = (patch['keyDelayMs'] as num?)?.toInt() ?? 0;
      _keyDelayMs = ms.clamp(0, 100);
    }
    if (patch.containsKey('postActionOverride')) {
      final val = patch['postActionOverride'].toString();
      if (const [
        'usePhone',
        'none',
        'enter',
        'tab',
        'tabThenEnter',
      ].contains(val)) {
        _postActionOverride = val;
      }
    }
    if (patch.containsKey('discoveryEnabled')) {
      final next = patch['discoveryEnabled'] == true;
      if (next != _discoveryEnabled) {
        _discoveryEnabled = next;
        configChanged = true;
      }
    }
    if (patch.containsKey('recordToActiveList')) {
      _recordToActiveList = patch['recordToActiveList'] == true;
    }
    if (patch.containsKey('startWithWindows')) {
      final want = patch['startWithWindows'] == true;
      final ok = await _system.setStartWithWindows(want);
      if (ok) {
        _startWithWindows = want;
      } else {
        _startWithWindows = await _system.isStartWithWindowsEnabled();
      }
    }
    if (patch.containsKey('activeListId')) {
      final id = patch['activeListId'].toString();
      if (_lists.any((l) => l.id == id)) {
        _activeListId = id;
      }
    }

    if (configChanged) {
      _lanServer.updateConfig(
        sharedSecret: _sharedSecret,
        pin: _pin,
        deviceName: _deviceName,
        discoveryEnabled: _discoveryEnabled,
      );
    }
    _schedulePersist();
  }

  Future<void> rotatePairingCredentials() async {
    _sharedSecret = PairingCredentials.generateSecretKey();
    _pin = PairingCredentials.generatePin();
    _lanServer.updateConfig(
      sharedSecret: _sharedSecret,
      pin: _pin,
      deviceName: _deviceName,
      discoveryEnabled: _discoveryEnabled,
    );
    await _lanServer.disconnectAll();
    _appendLog('Rotated QR key and 6-digit PIN');
    await _saveStateNow();
  }

  Future<void> removePhone({String? activeClientId, String? key}) async {
    if (activeClientId != null && activeClientId.isNotEmpty) {
      await _lanServer.disconnectClient(activeClientId);
    }
    if (key != null && key.isNotEmpty) {
      _knownPhones.remove(key);
    }
    _schedulePersist();
  }

  Future<void> clearScanLog() async {
    _scanLog.clear();
    _schedulePersist();
  }

  /// Types a test barcode after [countdownSeconds] so the user can focus Excel/Notepad.
  Future<bool> runTestWedge({
    String sample = '012345678905',
    int countdownSeconds = 3,
  }) async {
    if (countdownSeconds > 0) {
      await Future<void>.delayed(Duration(seconds: countdownSeconds));
    }
    final targetWindow = _wedge.getForegroundWindowTitle();
    final action = _resolvePostAction(PostScanAction.enter);
    final ok = await _wedge.typeText(
      text: sample,
      postAction: action,
      delayMs: _keyDelayMs,
    );
    if (ok) {
      _sessionTypedCount++;
    }
    _scanLog.insert(
      0,
      AgentScanLogEntry(
        record: ScanRecord(
          id: 'test_${DateTime.now().millisecondsSinceEpoch}',
          rawValue: sample,
          formattedValue: sample,
          format: ScannerBarcodeFormat.ean13,
          timestamp: DateTime.now(),
          deviceName: 'Wedge Test',
          sentToDesktop: true,
          postActionName: action.name,
        ),
        typed: ok,
        intoWindow: targetWindow,
        status: ok ? 'test' : 'failed',
      ),
    );
    _schedulePersist();
    return ok;
  }

  int importExpectedStockCsv(String csvContent, {String? listId}) {
    final rows = _inventoryEngine.parseExpectedStockCsv(csvContent);
    if (rows.isEmpty) return 0;
    final target = listId != null
        ? _lists.firstWhere((l) => l.id == listId, orElse: () => activeList!)
        : activeList;
    if (target == null) return 0;
    final idx = _lists.indexWhere((l) => l.id == target.id);
    if (idx == -1) return 0;
    _lists[idx] = _inventoryEngine.applyExpectedStock(_lists[idx], rows);
    _appendLog('Imported ${rows.length} expected SKUs into "${target.name}"');
    _schedulePersist();
    return rows.length;
  }

  String exportScanLogCsv() {
    final sb = StringBuffer('Timestamp,Code,Typed,Phone,Into,Status\n');
    for (final entry in _scanLog) {
      String esc(String v) => '"${v.replaceAll('"', '""')}"';
      sb.writeln(
        [
          esc(entry.record.timestamp.toIso8601String()),
          esc(entry.record.rawValue),
          esc(entry.record.formattedValue),
          esc(entry.record.deviceName ?? ''),
          esc(entry.intoWindow),
          esc(entry.status),
        ].join(','),
      );
    }
    return sb.toString();
  }

  String exportInventoryCsv({String? listId, ExportPreset preset = ExportPreset.standard}) {
    final target = _resolveList(listId);
    if (target == null) return '';
    return _inventoryEngine.exportToCsv(target, preset: preset);
  }

  Uint8List exportInventoryXlsx({String? listId}) {
    final target = _resolveList(listId);
    if (target == null) return Uint8List(0);
    return _inventoryEngine.exportToXlsx(target);
  }

  Future<bool> requestMakeNetworkPrivate() =>
      _system.requestMakeNetworkPrivate();

  InventoryList? _resolveList(String? listId) {
    if (listId != null && listId.isNotEmpty) {
      for (final l in _lists) {
        if (l.id == listId) return l;
      }
    }
    return activeList;
  }

  String _phoneKey(String name, String platform) =>
      '${platform.toLowerCase()}::${name.trim().toLowerCase()}';

  void _appendLog(String msg) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    _activityLogs.insert(0, '[$ts] $msg');
    if (_activityLogs.length > 60) {
      _activityLogs.removeRange(60, _activityLogs.length);
    }
  }

  Future<void> _loadState() async {
    try {
      final file = _stateFile;
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, dynamic>) {
          _sharedSecret =
              (decoded['sharedSecret'] as String?)?.isNotEmpty == true
              ? decoded['sharedSecret'] as String
              : _sharedSecret;
          _pin = (decoded['pin'] as String?)?.isNotEmpty == true
              ? decoded['pin'] as String
              : _pin;
          if ((decoded['deviceName'] as String?)?.isNotEmpty == true) {
            _deviceName = decoded['deviceName'] as String;
          }
          _wsPort = (decoded['wsPort'] as num?)?.toInt() ?? _wsPort;
          _paused = decoded['paused'] == true;
          _beepOnScan = decoded['beepOnScan'] != false;
          _keyDelayMs = (decoded['keyDelayMs'] as num?)?.toInt() ?? 0;
          _postActionOverride =
              (decoded['postActionOverride'] as String?) ?? 'usePhone';
          _discoveryEnabled = decoded['discoveryEnabled'] != false;
          _recordToActiveList = decoded['recordToActiveList'] == true;
          if ((decoded['selectedIp'] as String?)?.isNotEmpty == true) {
            _selectedIp = decoded['selectedIp'] as String;
          }

          final rawEnt = decoded['entitlement'];
          if (rawEnt is Map) {
            _entitlement = EntitlementState.fromJson(
              Map<String, dynamic>.from(rawEnt),
            );
          }

          final rawLog = decoded['scanLog'];
          if (rawLog is List) {
            _scanLog
              ..clear()
              ..addAll(
                rawLog.whereType<Map>().map(
                  (m) => AgentScanLogEntry.fromJson(
                    Map<String, dynamic>.from(m),
                  ),
                ),
              );
          }

          final rawPhones = decoded['knownPhones'];
          if (rawPhones is List) {
            _knownPhones.clear();
            for (final item in rawPhones.whereType<Map>()) {
              final rec = KnownPhoneRecord.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (rec.key.isNotEmpty) {
                _knownPhones[rec.key] = rec;
              }
            }
          }

          final rawLists = decoded['lists'];
          if (rawLists is List) {
            _lists
              ..clear()
              ..addAll(
                rawLists.whereType<Map>().map(
                  (m) => InventoryList.fromJson(Map<String, dynamic>.from(m)),
                ),
              );
          }
          _activeListId = decoded['activeListId'] as String?;
        }
      }
    } catch (e) {
      _appendLog('Loaded fresh state (previous state unreadable: $e)');
    }

    if (_lists.isEmpty) {
      final now = DateTime.now();
      _lists.add(
        InventoryList(
          id: 'default_agent_list',
          name: 'Stock Count',
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    _activeListId ??= _lists.first.id;
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 300), _saveStateNow);
  }

  Future<void> _saveStateNow() async {
    try {
      final file = _stateFile;
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final payload = jsonEncode({
        'sharedSecret': _sharedSecret,
        'pin': _pin,
        'deviceName': _deviceName,
        'wsPort': _wsPort,
        'paused': _paused,
        'beepOnScan': _beepOnScan,
        'keyDelayMs': _keyDelayMs,
        'postActionOverride': _postActionOverride,
        'discoveryEnabled': _discoveryEnabled,
        'recordToActiveList': _recordToActiveList,
        'selectedIp': _selectedIp,
        'activeListId': _activeListId,
        'entitlement': entitlement.toJson(),
        'scanLog': _scanLog.take(maxHistoryEntries).map((e) => e.toJson()).toList(),
        'knownPhones': _knownPhones.values.map((e) => e.toJson()).toList(),
        'lists': _lists.map((e) => e.toJson()).toList(),
      });
      await file.writeAsString(payload);
    } catch (_) {
      // Non-fatal persistence error
    }
  }

  Future<void> dispose() async {
    _persistDebounce?.cancel();
    await _saveStateNow();
    await _lanServer.stop();
  }
}
