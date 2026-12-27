import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:scanner_core/scanner_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/desktop_server.dart';
import '../services/keyboard_wedge_service.dart';

enum PostActionOverride {
  usePhone('Follow Phone Setting'),
  none('Force None'),
  enter('Force Enter'),
  tab('Force Tab'),
  tabThenEnter('Force Tab + Enter');

  const PostActionOverride(this.label);

  final String label;

  PostScanAction resolve(PostScanAction phoneAction) {
    switch (this) {
      case PostActionOverride.usePhone:
        return phoneAction;
      case PostActionOverride.none:
        return PostScanAction.none;
      case PostActionOverride.enter:
        return PostScanAction.enter;
      case PostActionOverride.tab:
        return PostScanAction.tab;
      case PostActionOverride.tabThenEnter:
        return PostScanAction.tabThenEnter;
    }
  }
}

class DesktopController extends ChangeNotifier {
  DesktopController({
    KeyboardWedgeService? wedgeService,
    bool autoStartServer = true,
  }) : _wedgeService = wedgeService ?? KeyboardWedgeService(),
       _autoStartServer = autoStartServer {
    _server = DesktopPairingServer(
      onScanReceived: _handleIncomingScan,
      onInventorySynced: _handleSyncedInventory,
      onClientsChanged: _handleClientsChanged,
      onLog: _appendLog,
    );
  }

  final KeyboardWedgeService _wedgeService;
  final bool _autoStartServer;
  final InventoryEngine _inventoryEngine = const InventoryEngine();
  late final DesktopPairingServer _server;

  static const _prefsKeySecret = 'desktop_shared_secret';
  static const _prefsKeyPin = 'desktop_pin';
  static const _prefsKeyDeviceName = 'desktop_device_name';
  static const _prefsKeyPort = 'desktop_ws_port';
  static const _prefsKeyHistory = 'desktop_scan_history';
  static const _prefsKeyLists = 'desktop_inventory_lists';
  static const _prefsKeyCurrency = 'desktop_currency';

  bool _initialized = false;
  bool get initialized => _initialized;

  bool _nativeWedgeSupported = true;
  bool get nativeWedgeSupported => _nativeWedgeSupported;

  bool _wedgeEnabled = true;
  bool get wedgeEnabled => _wedgeEnabled;

  bool _discoveryEnabled = true;
  bool get discoveryEnabled => _discoveryEnabled;

  bool _recordIncomingToActiveList = false;
  bool get recordIncomingToActiveList => _recordIncomingToActiveList;

  int _keystrokeDelayMs = 6;
  int get keystrokeDelayMs => _keystrokeDelayMs;

  PostActionOverride _postActionOverride = PostActionOverride.usePhone;
  PostActionOverride get postActionOverride => _postActionOverride;

  String _deviceName = 'Scanner Pro Desktop';
  String get deviceName => _deviceName;

  String _currencyCode = 'USD';
  String get currencyCode => _currencyCode;

  int _port = kDefaultWsPort;
  int get port => _port;

  String _sharedSecret = PairingCredentials.generateSecretKey();
  String get sharedSecret => _sharedSecret;

  String _pin = PairingCredentials.generatePin();
  String get pin => _pin;

  List<String> _availableIps = <String>['127.0.0.1'];
  List<String> get availableIps => List.unmodifiable(_availableIps);

  String _selectedIp = '127.0.0.1';
  String get selectedIp => _selectedIp;

  bool get serverRunning => _server.isRunning;

  List<ConnectedMobileClient> _clients = const <ConnectedMobileClient>[];
  List<ConnectedMobileClient> get clients => _clients;

  final List<ScanRecord> _history = <ScanRecord>[];
  List<ScanRecord> get history => List.unmodifiable(_history);

  final List<InventoryList> _lists = <InventoryList>[];
  List<InventoryList> get lists => List.unmodifiable(_lists);

  String? _activeListId;
  InventoryList? get activeList {
    if (_lists.isEmpty) return null;
    return _lists.firstWhere(
      (l) => l.id == _activeListId,
      orElse: () => _lists.first,
    );
  }

  final List<String> _logs = <String>[];
  List<String> get logs => List.unmodifiable(_logs);

  int _sessionTypedCount = 0;
  int get sessionTypedCount => _sessionTypedCount;

  PairingCredentials get pairingCredentials => PairingCredentials(
    host: _selectedIp,
    port: _port,
    sharedSecret: _sharedSecret,
    pin: _pin,
    deviceName: _deviceName,
  );

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _sharedSecret =
        prefs.getString(_prefsKeySecret) ?? PairingCredentials.generateSecretKey();
    _pin = prefs.getString(_prefsKeyPin) ?? PairingCredentials.generatePin();
    _deviceName =
        prefs.getString(_prefsKeyDeviceName) ??
        (Platform.localHostname.isNotEmpty
            ? Platform.localHostname
            : 'Scanner Pro Desktop');
    _port = prefs.getInt(_prefsKeyPort) ?? kDefaultWsPort;
    _currencyCode = prefs.getString(_prefsKeyCurrency) ?? 'USD';

    await prefs.setString(_prefsKeySecret, _sharedSecret);
    await prefs.setString(_prefsKeyPin, _pin);

    _loadHistory(prefs);
    _loadLists(prefs);

    _nativeWedgeSupported = await _wedgeService.isNativeWedgeSupported();
    _availableIps = await _server.getLocalIpv4Addresses();
    _selectedIp = _availableIps.first;

    if (_autoStartServer) {
      try {
        await _server.start(
          sharedSecret: _sharedSecret,
          pin: _pin,
          deviceName: _deviceName,
          port: _port,
          discoveryEnabled: _discoveryEnabled,
        );
      } catch (e) {
        _appendLog('Failed to start LAN server on port $_port: $e');
      }
    }

    _initialized = true;
    notifyListeners();
  }

  void _loadHistory(SharedPreferences prefs) {
    final raw = prefs.getString(_prefsKeyHistory);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _history
          ..clear()
          ..addAll(
            decoded
                .whereType<Map>()
                .map((m) => ScanRecord.fromJson(Map<String, dynamic>.from(m))),
          );
      }
    } catch (_) {}
  }

  void _loadLists(SharedPreferences prefs) {
    final raw = prefs.getString(_prefsKeyLists);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _lists
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map(
                    (m) => InventoryList.fromJson(Map<String, dynamic>.from(m)),
                  ),
            );
        }
      } catch (_) {}
    }
    if (_lists.isEmpty) {
      final now = DateTime.now();
      _lists.add(
        InventoryList(
          id: 'default_desktop_list',
          name: 'Main Warehouse Count',
          createdAt: now,
          updatedAt: now,
          currencyCode: _currencyCode,
        ),
      );
    }
    _activeListId = _lists.first.id;
  }

  Future<void> _persistHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = _history.take(500).map((e) => e.toJson()).toList();
    await prefs.setString(_prefsKeyHistory, jsonEncode(trimmed));
  }

  Future<void> _persistLists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKeyLists,
      jsonEncode(_lists.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _handleIncomingScan(IncomingScanEvent event) async {
    _history.insert(0, event.record);
    if (_history.length > 500) {
      _history.removeRange(500, _history.length);
    }

    final resolvedAction = _postActionOverride.resolve(event.postAction);
    if (_wedgeEnabled) {
      final ok = await _wedgeService.typeText(
        text: event.record.formattedValue,
        postAction: resolvedAction,
        delayMs: _keystrokeDelayMs,
      );
      if (ok) {
        _sessionTypedCount++;
      }
    }

    if (_recordIncomingToActiveList && activeList != null) {
      final idx = _lists.indexWhere((l) => l.id == activeList!.id);
      if (idx != -1) {
        _lists[idx] = _inventoryEngine.recordScan(
          _lists[idx],
          event.record.rawValue,
          deviceName: event.clientName,
        );
        await _persistLists();
      }
    }

    await _persistHistory();
    notifyListeners();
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
    await _persistLists();
    notifyListeners();
  }

  void _handleClientsChanged(List<ConnectedMobileClient> updated) {
    _clients = updated;
    notifyListeners();
  }

  void _appendLog(String msg) {
    final ts = DateTime.now().formattedTime;
    _logs.insert(0, '[$ts] $msg');
    if (_logs.length > 100) {
      _logs.removeRange(100, _logs.length);
    }
    notifyListeners();
  }

  Future<void> simulateIncomingScan(
    String barcode, {
    ScannerBarcodeFormat format = ScannerBarcodeFormat.ean13,
  }) async {
    final record = ScanRecord(
      id: 'sim_${DateTime.now().microsecondsSinceEpoch}',
      rawValue: barcode,
      formattedValue: barcode,
      format: format,
      timestamp: DateTime.now(),
      deviceName: 'Desktop Simulator',
      sentToDesktop: true,
    );
    await _handleIncomingScan(
      IncomingScanEvent(
        record: record,
        postAction: PostScanAction.enter,
        clientName: 'Desktop Simulator',
      ),
    );
  }

  Future<void> retypeRecord(ScanRecord record) async {
    final resolvedAction = _postActionOverride.resolve(
      PostScanAction.fromName(record.postActionName),
    );
    final ok = await _wedgeService.typeText(
      text: record.formattedValue,
      postAction: resolvedAction,
      delayMs: _keystrokeDelayMs,
    );
    if (ok) {
      _sessionTypedCount++;
      _appendLog('Re-typed "${record.formattedValue}" to active window');
      notifyListeners();
    }
  }

  void setWedgeEnabled(bool value) {
    _wedgeEnabled = value;
    notifyListeners();
  }

  void setRecordIncomingToActiveList(bool value) {
    _recordIncomingToActiveList = value;
    notifyListeners();
  }

  void setKeystrokeDelayMs(int value) {
    _keystrokeDelayMs = value.clamp(0, 50);
    notifyListeners();
  }

  void setPostActionOverride(PostActionOverride value) {
    _postActionOverride = value;
    notifyListeners();
  }

  void selectIp(String ip) {
    _selectedIp = ip;
    notifyListeners();
  }

  Future<void> refreshNetworkInterfaces() async {
    _availableIps = await _server.getLocalIpv4Addresses();
    if (!_availableIps.contains(_selectedIp)) {
      _selectedIp = _availableIps.first;
    }
    notifyListeners();
  }

  Future<void> rotatePairingKey() async {
    _sharedSecret = PairingCredentials.generateSecretKey();
    _pin = PairingCredentials.generatePin();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKeySecret, _sharedSecret);
    await prefs.setString(_prefsKeyPin, _pin);
    await _server.disconnectAll();
    _server.updateConfig(
      sharedSecret: _sharedSecret,
      pin: _pin,
      deviceName: _deviceName,
      discoveryEnabled: _discoveryEnabled,
    );
    _appendLog('Rotated local encryption key & PIN ($_pin)');
    notifyListeners();
  }

  Future<void> updateServerSettings({
    required String deviceName,
    required int port,
    required bool discoveryEnabled,
    required String currencyCode,
  }) async {
    final portChanged = port != _port;
    _deviceName = deviceName.trim().isEmpty
        ? 'Scanner Pro Desktop'
        : deviceName.trim();
    _port = port;
    _discoveryEnabled = discoveryEnabled;
    _currencyCode = currencyCode;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKeyDeviceName, _deviceName);
    await prefs.setInt(_prefsKeyPort, _port);
    await prefs.setString(_prefsKeyCurrency, _currencyCode);

    if (portChanged && _autoStartServer) {
      await _server.start(
        sharedSecret: _sharedSecret,
        pin: _pin,
        deviceName: _deviceName,
        port: _port,
        discoveryEnabled: _discoveryEnabled,
      );
    } else {
      _server.updateConfig(
        sharedSecret: _sharedSecret,
        pin: _pin,
        deviceName: _deviceName,
        discoveryEnabled: _discoveryEnabled,
      );
    }
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _history.clear();
    await _persistHistory();
    notifyListeners();
  }

  // --- Inventory Hub actions ---

  void selectList(String listId) {
    _activeListId = listId;
    notifyListeners();
  }

  Future<void> createInventoryList(String name) async {
    final now = DateTime.now();
    final list = InventoryList(
      id: 'list_${now.microsecondsSinceEpoch}',
      name: name.trim(),
      createdAt: now,
      updatedAt: now,
      currencyCode: _currencyCode,
    );
    _lists.insert(0, list);
    _activeListId = list.id;
    await _persistLists();
    notifyListeners();
  }

  Future<void> adjustItemQty(String barcode, int delta) async {
    final current = activeList;
    if (current == null) return;
    final idx = _lists.indexWhere((l) => l.id == current.id);
    if (idx == -1) return;
    _lists[idx] = _inventoryEngine.recordScan(
      current,
      barcode,
      delta: delta,
      deviceName: _deviceName,
    );
    await _persistLists();
    notifyListeners();
  }

  Future<int> importExpectedStockBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final current = activeList;
    if (current == null) return 0;
    final lower = fileName.toLowerCase();
    final rows = lower.endsWith('.xlsx')
        ? _inventoryEngine.parseExpectedStockXlsx(bytes)
        : _inventoryEngine.parseExpectedStockCsv(utf8.decode(bytes));
    if (rows.isEmpty) return 0;

    final idx = _lists.indexWhere((l) => l.id == current.id);
    if (idx == -1) return 0;
    _lists[idx] = _inventoryEngine.applyExpectedStock(current, rows);
    await _persistLists();
    _appendLog('Imported ${rows.length} expected SKUs into "${current.name}"');
    notifyListeners();
    return rows.length;
  }

  Future<void> mergeSelectedLists(
    String mergedName,
    List<String> sourceIds,
  ) async {
    final selected = _lists.where((l) => sourceIds.contains(l.id)).toList();
    if (selected.length < 2) return;
    final merged = _inventoryEngine.mergeLists(
      id: 'merged_${DateTime.now().microsecondsSinceEpoch}',
      mergedName: mergedName.trim().isEmpty ? 'Merged Count' : mergedName.trim(),
      sources: selected,
    );
    _lists.insert(0, merged);
    _activeListId = merged.id;
    await _persistLists();
    _appendLog(
      'Merged ${selected.length} lists into "${merged.name}" (${merged.totalCounted} units)',
    );
    notifyListeners();
  }

  Uint8List exportActiveListXlsx() {
    final current = activeList;
    if (current == null) return Uint8List(0);
    return _inventoryEngine.exportToXlsx(current);
  }

  String exportActiveListCsv(ExportPreset preset) {
    final current = activeList;
    if (current == null) return '';
    return _inventoryEngine.exportToCsv(current, preset: preset);
  }

  Uint8List exportHistoryXlsx() => _inventoryEngine.exportHistoryToXlsx(_history);

  String exportHistoryCsv() => _inventoryEngine.exportHistoryToCsv(_history);

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _server.stop();
    super.dispose();
  }
}
