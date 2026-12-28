import 'dart:io';

import 'package:flutter/services.dart';

class AndroidImeBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.scannerpro/android_ime',
  );

  bool get isAndroid => Platform.isAndroid;

  /// Registers a callback invoked when the user taps "Disconnect" on the
  /// Android foreground keep-alive notification.
  void setOnNotificationDisconnect(VoidCallback? callback) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onNotificationDisconnect') {
        callback?.call();
      }
    });
  }

  /// Starts the Android foreground service + Wi-Fi keep-alive lock so
  /// minimizing/backgrounding Scanner Pro does not drop the paired PC socket.
  Future<void> startConnectionKeepAlive({
    required String desktopName,
    required bool isReconnecting,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('startConnectionKeepAlive', {
        'desktopName': desktopName,
        'isReconnecting': isReconnecting,
      });
    } catch (_) {}
  }

  /// Stops the Android foreground keep-alive service (on explicit Disconnect).
  Future<void> stopConnectionKeepAlive() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopConnectionKeepAlive');
    } catch (_) {}
  }

  Future<void> openInputMethodSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openImeSettings');
    } catch (_) {}
  }

  Future<void> showInputMethodPicker() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('showImePicker');
    } catch (_) {}
  }

  /// Plays a crisp native scanner beep tone (Android `ToneGenerator`, system sound fallback elsewhere).
  Future<void> playScanBeep() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('playScanBeep');
        return;
      } catch (_) {}
    }
    try {
      await SystemSound.play(SystemSoundType.click);
    } catch (_) {}
  }

  /// Syncs the most recently scanned value and post-scan key action so the
  /// Android Scanner Pro Keyboard IME can inject it with one tap into any app.
  Future<void> syncLastScanToIme({
    required String value,
    required String postAction,
    required List<String> recentValues,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      final deduped = <String>{
        for (final v in recentValues)
          if (v.trim().isNotEmpty) v,
      }.take(10).toList();
      await _channel.invokeMethod<void>('syncLastScan', {
        'value': value,
        'postAction': postAction,
        'recent': deduped,
      });
    } catch (_) {}
  }

  /// Syncs sound/haptic feedback preferences to the Android IME keyboard.
  Future<void> syncFeedbackSettings({
    required bool beepEnabled,
    required bool vibrateEnabled,
    String? postAction,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('syncFeedbackSettings', {
        'beepEnabled': beepEnabled,
        'vibrateEnabled': vibrateEnabled,
        'postAction': ?postAction,
      });
    } catch (_) {}
  }

  /// Syncs Free/Pro entitlement and daily 50-scan quota to the Android IME keyboard.
  Future<void> syncEntitlement({
    required bool isPro,
    required int usedToday,
    required int dailyLimit,
    required String dateKey,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('syncEntitlement', {
        'isPro': isPro,
        'usedToday': usedToday,
        'dailyLimit': dailyLimit,
        'dateKey': dateKey,
      });
    } catch (_) {}
  }
}
