import 'dart:io';

import 'package:flutter/services.dart';
import 'package:scanner_core/scanner_core.dart';

class KeyboardWedgeService {
  static const MethodChannel _channel = MethodChannel(
    'com.scannerpro/keyboard_wedge',
  );

  Future<bool> isNativeWedgeSupported() async {
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      return supported == true;
    } on MissingPluginException {
      return Platform.isLinux;
    } catch (_) {
      return false;
    }
  }

  Future<bool> typeText({
    required String text,
    required PostScanAction postAction,
    int delayMs = 6,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('typeText', {
        'text': text,
        'postAction': postAction.name,
        'delayMs': delayMs,
      });
      return result == true;
    } on MissingPluginException {
      if (Platform.isLinux) {
        return _typeLinuxXdotool(text, postAction, delayMs);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _typeLinuxXdotool(
    String text,
    PostScanAction postAction,
    int delayMs,
  ) async {
    try {
      if (text.isNotEmpty) {
        await Process.run('xdotool', [
          'type',
          '--delay',
          delayMs.toString(),
          '--',
          text,
        ]);
      }
      switch (postAction) {
        case PostScanAction.enter:
          await Process.run('xdotool', ['key', 'Return']);
        case PostScanAction.tab:
          await Process.run('xdotool', ['key', 'Tab']);
        case PostScanAction.tabThenEnter:
          await Process.run('xdotool', ['key', 'Tab', 'Return']);
        case PostScanAction.none:
          break;
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
