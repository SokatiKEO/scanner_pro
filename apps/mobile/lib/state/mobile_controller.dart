import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:scanner_core/scanner_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ad_service.dart';
import '../services/android_ime_bridge.dart';
import '../services/entitlement_service.dart';
import '../services/pairing_client.dart';

enum ScanTargetDestination {
  desktop('Send to PC / Mac'),
  inventory('Count into Stock List'),
  both('PC + Stock List');

  const ScanTargetDestination(this.label);

  final String label;
}

class MobileController extends ChangeNotifier {
  MobileController({
    bool enableDiscovery = true,
    bool enableMonetization = true,
  }) : _enableDiscovery = enableDiscovery,
       _enableMonetization = enableMonetization {
    _entitlementService.onProStatusChanged = _handleRevenueCatProChanged;
    _imeBridge.setOnNotificationDisconnect(() {
      disconnectDesktop();
    });
    _pairingClient = MobilePairingClient(
      onStateChanged: (state, desktopName, error) {
        _connectionState = state;
        _pairedDesktopName = desktopName;
        _lastPairingError = error;
        _syncKeepAliveService(state, desktopName);
        notifyListeners();
      },
      onDiscoveredChanged: (desktops) {
        _discoveredDesktops = desktops;
        notifyListeners();
      },
      onStatusMessage: (msg) {
        _statusBanner = msg;
        notifyListeners();
      },
      onCredentialsUpdated: (updated) {
        _savedCredentials = updated;
        _persistSavedCredentials(updated);
        notifyListeners();
      },
    );
  }

  final bool _enableDiscovery;
  final bool _enableMonetization;
  final AutomationEngine _automationEngine = const AutomationEngine();
  final DuplicateGuard _duplicateGuard = DuplicateGuard();
  final InventoryEngine _inventoryEngine = const InventoryEngine();
  final AndroidImeBridge _imeBridge = AndroidImeBridge();
  final EntitlementService _entitlementService = EntitlementService();
  final AdService _adService = AdService();
  late final MobilePairingClient _pairingClient;

  static const _prefsConfig = 'mobile_automation_config';
  static const _prefsHistory = 'mobile_scan_history';
  static const _prefsLists = 'mobile_inventory_lists';
  static const _prefsDeviceName = 'mobile_device_name';
  static const _prefsLastCreds = 'mobile_last_creds';
  static const _prefsAutoReconnect = 'mobile_auto_reconnect';
  static const _prefsEntitlement = 'mobile_entitlement_state';

  bool _autoReconnectEnabled = false;
  bool get autoReconnectEnabled => _autoReconnectEnabled;

  EntitlementState _entitlement = EntitlementState.initial();
  EntitlementState get entitlement => _entitlement.normalizedForDate();
  bool get isPro => entitlement.isEffectivePro;
  bool get shouldShowAds => _enableMonetization && entitlement.shouldShowAds;
  List<Package> get availableProPackages =>
      _entitlementService.availablePackages;

  bool _lastScanBlockedByQuota = false;
  bool get lastScanBlockedByQuota => _lastScanBlockedByQuota;

  AutomationConfig _config = const AutomationConfig();
  AutomationConfig get config => _config;

  ScanTargetDestination _destination = ScanTargetDestination.desktop;
  ScanTargetDestination get destination => _destination;

  PairingConnectionState _connectionState = PairingConnectionState.disconnected;
  PairingConnectionState get connectionState => _connectionState;

  String? _pairedDesktopName;
  String? get pairedDesktopName => _pairedDesktopName;

  String? _lastPairingError;
  String? get lastPairingError => _lastPairingError;

  String? _statusBanner;
  String? get statusBanner => _statusBanner;

  List<DiscoveredDesktop> _discoveredDesktops = const <DiscoveredDesktop>[];
  List<DiscoveredDesktop> get discoveredDesktops => _discoveredDesktops;

  PairingCredentials? _savedCredentials;
  PairingCredentials? get savedCredentials => _savedCredentials;

  String _deviceName = 'Scanner Pro Phone';
  String get deviceName => _deviceName;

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

  int _sequenceNumber = 0;
  int get sequenceNumber => _sequenceNumber;

  DateTime? _lastContinuousScanAt;
  bool _duplicateBlockedFlash = false;
  bool get duplicateBlockedFlash => _duplicateBlockedFlash;

  AndroidImeBridge get imeBridge => _imeBridge;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _deviceName =
        prefs.getString(_prefsDeviceName) ??
        (Platform.isIOS ? 'iPhone Scanner' : 'Android Scanner');

    final configRaw = prefs.getString(_prefsConfig);
    if (configRaw != null && configRaw.isNotEmpty) {
      try {
        _config = AutomationConfig.fromJson(
          Map<String, dynamic>.from(jsonDecode(configRaw) as Map),
        );
      } catch (_) {}
    }

    final histRaw = prefs.getString(_prefsHistory);
    if (histRaw != null && histRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(histRaw);
        if (decoded is List) {
          _history
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map((m) => ScanRecord.fromJson(Map<String, dynamic>.from(m))),
            );
          _sequenceNumber = _history.length;
        }
      } catch (_) {}
    }

    final listsRaw = prefs.getString(_prefsLists);
    if (listsRaw != null && listsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(listsRaw);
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
          id: 'mobile_default_list',
          name: 'Daily Stock Count',
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    _activeListId = _lists.first.id;

    final credsRaw = prefs.getString(_prefsLastCreds);
    if (credsRaw != null && credsRaw.isNotEmpty) {
      try {
        _savedCredentials = PairingCredentials.fromJson(
          Map<String, dynamic>.from(jsonDecode(credsRaw) as Map),
        );
      } catch (_) {}
    }
    _autoReconnectEnabled = prefs.getBool(_prefsAutoReconnect) ?? false;

    final entRaw = prefs.getString(_prefsEntitlement);
    if (entRaw != null && entRaw.isNotEmpty) {
      try {
        _entitlement = EntitlementState.fromJson(
          Map<String, dynamic>.from(jsonDecode(entRaw) as Map),
        );
      } catch (_) {}
    }

    if (_enableMonetization) {
      final rcPro = await _entitlementService.init();
      if (rcPro) {
        _entitlement = entitlement.copyWith(
          isPro: true,
          entitlementSource: 'revenuecat',
        );
        await _persistEntitlement();
      }
      // Show AdMob App Open video ad once on cold launch for Free-tier users
      if (!isPro) {
        _adService.showLaunchAppOpenAdIfEligible(isPro: false);
      }
    }

    if (_enableDiscovery) {
      await _pairingClient.startDiscovery();
    }

    // Automatically restore the last paired PC connection on app launch
    // unless the user explicitly tapped Disconnect.
    if (_enableDiscovery && _autoReconnectEnabled && _savedCredentials != null) {
      unawaited(
        pairWithCredentials(_savedCredentials!, persistAutoReconnect: true),
      );
    }

    await _imeBridge.syncFeedbackSettings(
      beepEnabled: _config.beepEnabled,
      vibrateEnabled: _config.vibrateEnabled,
      postAction: _config.postScanAction.name,
    );
    await _syncEntitlementToIme();

    notifyListeners();
  }

  /// Processes a scanned barcode or QR code.
  /// Returns true if accepted, false if blocked by duplicate guard or cooldown,
  /// or triggers instant Desktop pairing when a `scannerpro://pair?...` QR is scanned.
  Future<bool> handleScannedCode({
    required String rawValue,
    required ScannerBarcodeFormat format,
    bool bypassCooldown = false,
  }) async {
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) return false;

    // Instant pairing if the user scans the Desktop Companion QR code
    final pairingCreds = PairingCredentials.tryParseQrPayload(trimmed);
    if (pairingCreds != null) {
      final paired = await pairWithCredentials(pairingCreds);
      return paired;
    }

    final now = DateTime.now();
    _lastScanBlockedByQuota = false;

    // Enforce 50 free scans/day quota (Pro is unlimited)
    final currentEnt = entitlement;
    if (!currentEnt.canScan) {
      _lastScanBlockedByQuota = true;
      _statusBanner =
          'Daily free limit (${currentEnt.effectiveDailyCap} scans) reached — Upgrade to Pro';
      notifyListeners();
      return false;
    }

    if (!bypassCooldown) {
      final cooldownMs = _config.scanMode == ScanMode.continuous
          ? _config.continuousCooldownMs
          : 1100;
      if (_lastContinuousScanAt != null &&
          now.difference(_lastContinuousScanAt!).inMilliseconds < cooldownMs) {
        return false;
      }
      if (!_duplicateGuard.shouldAllow(
        trimmed,
        enabled: _config.duplicateGuardEnabled,
        windowMs: _config.duplicateGuardWindowMs,
        now: now,
      )) {
        _duplicateBlockedFlash = true;
        _statusBanner = 'Duplicate guard blocked repeat of $trimmed';
        notifyListeners();
        Future<void>.delayed(const Duration(milliseconds: 900), () {
          _duplicateBlockedFlash = false;
          notifyListeners();
        });
        return false;
      }
      _lastContinuousScanAt = now;
    }

    _sequenceNumber++;
    final formatted = _automationEngine.apply(
      rawCode: trimmed,
      config: _config,
      sequenceNumber: _sequenceNumber,
      format: format,
      timestamp: now,
    );

    var record = ScanRecord(
      id: 'scan_${now.microsecondsSinceEpoch}',
      rawValue: trimmed,
      formattedValue: formatted.formattedText,
      format: format,
      timestamp: now,
      deviceName: _deviceName,
      postActionName: formatted.postScanAction.name,
      gs1Fields: formatted.gs1Fields,
    );

    if (_destination == ScanTargetDestination.desktop ||
        _destination == ScanTargetDestination.both) {
      final sent = _pairingClient.sendScan(record, formatted.postScanAction);
      record = record.copyWith(sentToDesktop: sent);
    }

    if (_destination == ScanTargetDestination.inventory ||
        _destination == ScanTargetDestination.both) {
      final current = activeList;
      if (current != null) {
        final idx = _lists.indexWhere((l) => l.id == current.id);
        if (idx != -1) {
          _lists[idx] = _inventoryEngine.recordScan(
            current,
            trimmed,
            deviceName: _deviceName,
            timestamp: now,
          );
          await _persistLists();
        }
      }
    }

    _history.insert(0, record);
    if (_history.length > 500) {
      _history.removeRange(500, _history.length);
    }

    await _imeBridge.syncLastScanToIme(
      value: record.formattedValue,
      postAction: formatted.postScanAction.name,
      recentValues: _history.take(20).map((e) => e.formattedValue).toList(),
    );

    if (_config.beepEnabled) {
      await _imeBridge.playScanBeep();
    }

    _statusBanner = record.sentToDesktop
        ? 'Sent "${record.formattedValue}" to ${_pairedDesktopName.orPlaceholder()}'
        : 'Captured "${record.formattedValue}"';

    _entitlement = entitlement.consumeScan(now);
    await _persistEntitlement();
    await _syncEntitlementToIme();

    await _persistHistory();
    notifyListeners();
    return true;
  }

  Future<void> onAppResumed() async {
    if (_disposed) return;
    if (_autoReconnectEnabled && _savedCredentials != null) {
      if (_connectionState == PairingConnectionState.disconnected) {
        await pairWithCredentials(
          _savedCredentials!,
          persistAutoReconnect: true,
        );
      } else {
        await _pairingClient.ensureConnected(isPro: isPro);
      }
    }
  }

  void _syncKeepAliveService(
    PairingConnectionState state,
    String? desktopName,
  ) {
    if (state == PairingConnectionState.connected ||
        state == PairingConnectionState.reconnecting) {
      _imeBridge.startConnectionKeepAlive(
        desktopName:
            desktopName ??
            _savedCredentials?.deviceName ??
            'Scanner Pro PC',
        isReconnecting: state == PairingConnectionState.reconnecting,
      );
    } else if (state == PairingConnectionState.disconnected &&
        !_pairingClient.isAutoReconnecting) {
      _imeBridge.stopConnectionKeepAlive();
    }
  }

  Future<void> _persistSavedCredentials(PairingCredentials creds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsLastCreds, jsonEncode(creds.toJson()));
  }

  Future<bool> pairWithCredentials(
    PairingCredentials creds, {
    bool persistAutoReconnect = true,
  }) async {
    _savedCredentials = creds;
    if (persistAutoReconnect) {
      _autoReconnectEnabled = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsLastCreds, jsonEncode(creds.toJson()));
      await prefs.setBool(_prefsAutoReconnect, true);
    }
    final ok = await _pairingClient.connect(
      credentials: creds,
      mobileDeviceName: _deviceName,
      isPro: isPro,
      autoReconnect: true,
    );
    notifyListeners();
    return ok;
  }

  Future<bool> pairManually({
    required String host,
    required int port,
    required String pin,
    String deviceName = 'Desktop Companion',
  }) async {
    final creds = PairingCredentials(
      host: host.trim(),
      port: port,
      sharedSecret: PairingCredentials.deriveKeyFromPin(pin.trim()),
      pin: pin.trim(),
      deviceName: deviceName,
    );
    return pairWithCredentials(creds);
  }

  Future<void> disconnectDesktop() async {
    _autoReconnectEnabled = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsAutoReconnect, false);
    await _pairingClient.disconnect(userInitiated: true);
    await _imeBridge.stopConnectionKeepAlive();
    notifyListeners();
  }

  bool resendScanToDesktop(ScanRecord record) {
    final sent = _pairingClient.sendScan(
      record,
      PostScanAction.fromName(record.postActionName),
    );
    if (sent) {
      _statusBanner = 'Re-sent "${record.formattedValue}" to Desktop';
      notifyListeners();
    }
    return sent;
  }

  Future<bool> syncActiveListToDesktop() async {
    final current = activeList;
    if (current == null) return false;
    final ok = await _pairingClient.syncInventoryList(current);
    _statusBanner = ok
        ? 'Synced "${current.name}" to ${_pairedDesktopName.orPlaceholder()}'
        : 'Pair with Desktop first to sync stock counts';
    notifyListeners();
    return ok;
  }

  void setDestination(ScanTargetDestination dest) {
    _destination = dest;
    notifyListeners();
  }

  Future<void> updateConfig(AutomationConfig next) async {
    _config = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsConfig, jsonEncode(_config.toJson()));
    await _imeBridge.syncFeedbackSettings(
      beepEnabled: _config.beepEnabled,
      vibrateEnabled: _config.vibrateEnabled,
      postAction: _config.postScanAction.name,
    );
    notifyListeners();
  }

  Future<void> updateDeviceName(String name) async {
    _deviceName = name.trim().isEmpty ? 'Scanner Pro Phone' : name.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsDeviceName, _deviceName);
    notifyListeners();
  }

  Future<ProPurchaseOutcome> purchaseProPackage(Package package) async {
    final res = await _entitlementService.purchasePackage(package);
    if (res.isPro) {
      await _applyProStatus(true, source: 'revenuecat');
    }
    return res;
  }

  Future<ProPurchaseOutcome> restoreProPurchases() async {
    final res = await _entitlementService.restorePurchases();
    if (res.isPro) {
      await _applyProStatus(true, source: 'revenuecat');
    }
    return res;
  }

  Future<void> setDebugProOverride(bool pro) async {
    if (!kDebugMode) return;
    await _applyProStatus(pro, source: pro ? 'debug' : 'free');
  }

  void _handleRevenueCatProChanged(bool pro) {
    if (pro != isPro) {
      _applyProStatus(pro, source: pro ? 'revenuecat' : 'free');
    }
  }

  Future<void> _applyProStatus(bool pro, {required String source}) async {
    _entitlement = entitlement.copyWith(
      isPro: pro,
      entitlementSource: source,
      clearExpiry: true,
    );
    await _persistEntitlement();
    await _syncEntitlementToIme();
    // Re-handshake with connected PC Agent so PC unlocks Pro immediately
    if (pro &&
        _connectionState == PairingConnectionState.connected &&
        _savedCredentials != null) {
      await pairWithCredentials(_savedCredentials!);
    }
    notifyListeners();
  }

  Future<void> _persistEntitlement() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsEntitlement, jsonEncode(_entitlement.toJson()));
  }

  Future<void> _syncEntitlementToIme() async {
    final ent = entitlement;
    await _imeBridge.syncEntitlement(
      isPro: ent.isEffectivePro,
      usedToday: ent.usedToday,
      dailyLimit: ent.effectiveDailyCap,
      dateKey: ent.dateKey,
    );
  }

  Future<void> clearHistory() async {
    _history.clear();
    _duplicateGuard.clear();
    await _persistHistory();
    notifyListeners();
  }

  // --- Inventory Management ---

  void selectList(String listId) {
    _activeListId = listId;
    notifyListeners();
  }

  Future<void> createInventoryList(String name) async {
    final now = DateTime.now();
    final list = InventoryList(
      id: 'mlist_${now.microsecondsSinceEpoch}',
      name: name.trim(),
      createdAt: now,
      updatedAt: now,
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
    notifyListeners();
    return rows.length;
  }

  Future<void> mergeLists(String mergedName, List<String> sourceIds) async {
    final sources = _lists.where((l) => sourceIds.contains(l.id)).toList();
    if (sources.length < 2) return;
    final merged = _inventoryEngine.mergeLists(
      id: 'mmerged_${DateTime.now().microsecondsSinceEpoch}',
      mergedName: mergedName.trim().isEmpty ? 'Merged Count' : mergedName.trim(),
      sources: sources,
    );
    _lists.insert(0, merged);
    _activeListId = merged.id;
    await _persistLists();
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

  Future<void> _persistHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsHistory,
      jsonEncode(_history.take(500).map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistLists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsLists,
      jsonEncode(_lists.map((e) => e.toJson()).toList()),
    );
  }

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
    _imeBridge.setOnNotificationDisconnect(null);
    _imeBridge.stopConnectionKeepAlive();
    _adService.dispose();
    _pairingClient.dispose();
    super.dispose();
  }
}
