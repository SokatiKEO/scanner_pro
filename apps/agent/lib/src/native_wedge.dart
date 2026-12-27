import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:scanner_core/scanner_core.dart';

/// Native OS keyboard wedge using direct Win32 `SendInput` FFI on Windows,
/// AppleScript/CGEvent fallback on macOS, and `xdotool` on Linux.
///
/// Requires zero Visual Studio / C++ toolchain to compile with `dart compile exe`.
class NativeKeyboardWedge {
  NativeKeyboardWedge() {
    if (Platform.isWindows) {
      _win32 = _Win32User32();
    }
  }

  _Win32User32? _win32;
  Future<void> _serialQueue = Future<void>.value();

  bool get isSupported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// Returns the title of the currently focused desktop window (for the scan log "Into" column).
  String getForegroundWindowTitle() {
    if (Platform.isWindows && _win32 != null) {
      return _win32!.getForegroundWindowTitle();
    }
    return '';
  }

  /// Plays a crisp scanner beep asynchronously without blocking keystroke injection.
  Future<void> playScanBeep() async {
    if (Platform.isWindows && _win32 != null) {
      _win32!.playBeepWav();
    } else if (Platform.isMacOS) {
      unawaited(
        Process.run('afplay', ['/System/Library/Sounds/Pop.aiff']).catchError(
          (_) => ProcessResult(0, 1, '', ''),
        ),
      );
    }
  }

  /// Injects [text] followed by [postAction] into the active desktop window.
  /// Concurrent calls are serialized so rapid scans never interleave characters.
  Future<bool> typeText({
    required String text,
    required PostScanAction postAction,
    int delayMs = 0,
  }) {
    final completer = Completer<bool>();
    _serialQueue = _serialQueue.then((_) async {
      try {
        final ok = await _typeNow(
          text: text,
          postAction: postAction,
          delayMs: delayMs,
        );
        completer.complete(ok);
      } catch (_) {
        completer.complete(false);
      }
    });
    return completer.future;
  }

  Future<bool> _typeNow({
    required String text,
    required PostScanAction postAction,
    int delayMs = 0,
  }) async {
    if (Platform.isWindows && _win32 != null) {
      return _typeWindows(text, postAction, delayMs);
    }
    if (Platform.isMacOS) {
      return _typeMacOs(text, postAction);
    }
    if (Platform.isLinux) {
      return _typeLinux(text, postAction, delayMs);
    }
    return false;
  }

  Future<bool> _typeWindows(
    String text,
    PostScanAction postAction,
    int delayMs,
  ) async {
    final win32 = _win32!;
    final delay = delayMs > 0 ? Duration(milliseconds: delayMs) : null;

    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit == 0x0A) {
        // '\n'
        win32.sendVirtualKey(_Win32User32.vkReturn);
      } else if (unit == 0x0D) {
        // '\r'
        continue;
      } else if (unit == 0x09) {
        // '\t'
        win32.sendVirtualKey(_Win32User32.vkTab);
      } else {
        win32.sendUnicodeUnit(unit);
      }
      if (delay != null) {
        await Future<void>.delayed(delay);
      }
    }

    switch (postAction) {
      case PostScanAction.enter:
        if (delay != null) await Future<void>.delayed(delay);
        win32.sendVirtualKey(_Win32User32.vkReturn);
      case PostScanAction.tab:
        if (delay != null) await Future<void>.delayed(delay);
        win32.sendVirtualKey(_Win32User32.vkTab);
      case PostScanAction.tabThenEnter:
        if (delay != null) await Future<void>.delayed(delay);
        win32.sendVirtualKey(_Win32User32.vkTab);
        if (delay != null) await Future<void>.delayed(delay);
        win32.sendVirtualKey(_Win32User32.vkReturn);
      case PostScanAction.none:
        break;
    }

    return true;
  }

  Future<bool> _typeMacOs(String text, PostScanAction postAction) async {
    try {
      final escaped = text.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
      final script = StringBuffer('tell application "System Events"\n');
      if (escaped.isNotEmpty) {
        script.writeln('  keystroke "$escaped"');
      }
      switch (postAction) {
        case PostScanAction.enter:
          script.writeln('  key code 36');
        case PostScanAction.tab:
          script.writeln('  key code 48');
        case PostScanAction.tabThenEnter:
          script.writeln('  key code 48');
          script.writeln('  key code 36');
        case PostScanAction.none:
          break;
      }
      script.writeln('end tell');
      final res = await Process.run('osascript', ['-e', script.toString()]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _typeLinux(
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

typedef _SendInputNative =
    ffi.Uint32 Function(
      ffi.Uint32 cInputs,
      ffi.Pointer<ffi.Uint8> pInputs,
      ffi.Int32 cbSize,
    );
typedef _SendInputDart =
    int Function(int cInputs, ffi.Pointer<ffi.Uint8> pInputs, int cbSize);

typedef _GetForegroundWindowNative = ffi.IntPtr Function();
typedef _GetForegroundWindowDart = int Function();

typedef _GetWindowTextWNative =
    ffi.Int32 Function(
      ffi.IntPtr hWnd,
      ffi.Pointer<ffi.Uint16> lpString,
      ffi.Int32 nMaxCount,
    );
typedef _GetWindowTextWDart =
    int Function(int hWnd, ffi.Pointer<ffi.Uint16> lpString, int nMaxCount);

typedef _PlaySoundWNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8> pszSound,
      ffi.IntPtr hmod,
      ffi.Uint32 fdwSound,
    );
typedef _PlaySoundWDart =
    int Function(ffi.Pointer<ffi.Uint8> pszSound, int hmod, int fdwSound);

class _Win32User32 {
  _Win32User32() {
    final user32 = ffi.DynamicLibrary.open('user32.dll');
    _sendInput = user32.lookupFunction<_SendInputNative, _SendInputDart>(
      'SendInput',
    );
    _getForegroundWindow = user32
        .lookupFunction<_GetForegroundWindowNative, _GetForegroundWindowDart>(
          'GetForegroundWindow',
        );
    _getWindowTextW = user32
        .lookupFunction<_GetWindowTextWNative, _GetWindowTextWDart>(
          'GetWindowTextW',
        );
    _is64Bit = ffi.sizeOf<ffi.IntPtr>() == 8;
    _inputSize = _is64Bit ? 40 : 28;
    _kiOffset = _is64Bit ? 8 : 4;
    try {
      final winmm = ffi.DynamicLibrary.open('winmm.dll');
      _playSoundW = winmm.lookupFunction<_PlaySoundWNative, _PlaySoundWDart>(
        'PlaySoundW',
      );
      _beepWavPtr = _buildBeepWavBuffer();
    } catch (_) {}
  }

  static const int inputKeyboard = 1;
  static const int keyEventfKeyUp = 0x0002;
  static const int keyEventfUnicode = 0x0004;
  static const int vkTab = 0x09;
  static const int vkReturn = 0x0D;
  static const int sndAsync = 0x0001;
  static const int sndNoDefault = 0x0002;
  static const int sndMemory = 0x0004;

  late final _SendInputDart _sendInput;
  late final _GetForegroundWindowDart _getForegroundWindow;
  late final _GetWindowTextWDart _getWindowTextW;
  _PlaySoundWDart? _playSoundW;
  ffi.Pointer<ffi.Uint8>? _beepWavPtr;
  late final bool _is64Bit;
  late final int _inputSize;
  late final int _kiOffset;

  void playBeepWav() {
    final fn = _playSoundW;
    final ptr = _beepWavPtr;
    if (fn == null || ptr == null) return;
    fn(ptr, 0, sndMemory | sndAsync | sndNoDefault);
  }

  static ffi.Pointer<ffi.Uint8> _buildBeepWavBuffer() {
    const sampleRate = 44100;
    const durationMs = 80;
    const freqHz = 2400.0;
    final numSamples = (sampleRate * durationMs) ~/ 1000;
    final fadeSamples = (sampleRate * 5) ~/ 1000;
    final dataBytes = numSamples * 2;
    final totalBytes = 44 + dataBytes;

    final ptr = calloc<ffi.Uint8>(totalBytes);
    final bytes = ptr.asTypedList(totalBytes);
    final bd = ByteData.sublistView(bytes);

    // RIFF/WAVE header (PCM 16-bit mono 44.1 kHz)
    bytes.setRange(0, 4, 'RIFF'.codeUnits);
    bd.setUint32(4, totalBytes - 8, Endian.little);
    bytes.setRange(8, 12, 'WAVE'.codeUnits);
    bytes.setRange(12, 16, 'fmt '.codeUnits);
    bd.setUint32(16, 16, Endian.little); // PCM chunk size
    bd.setUint16(20, 1, Endian.little); // AudioFormat = PCM
    bd.setUint16(22, 1, Endian.little); // NumChannels = 1
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
    bd.setUint16(32, 2, Endian.little); // BlockAlign
    bd.setUint16(34, 16, Endian.little); // BitsPerSample
    bytes.setRange(36, 40, 'data'.codeUnits);
    bd.setUint32(40, dataBytes, Endian.little);

    for (var i = 0; i < numSamples; i++) {
      final env = i < fadeSamples
          ? i / fadeSamples
          : (i > numSamples - fadeSamples
                ? (numSamples - i) / fadeSamples
                : 1.0);
      final v = (math.sin(2.0 * math.pi * freqHz * i / sampleRate) * env * 0.65 * 32767)
          .round()
          .clamp(-32768, 32767);
      bd.setInt16(44 + i * 2, v, Endian.little);
    }
    return ptr;
  }

  void sendVirtualKey(int vk) {
    _sendPair(wVk: vk, wScan: 0, downFlags: 0, upFlags: keyEventfKeyUp);
  }

  void sendUnicodeUnit(int codeUnit) {
    _sendPair(
      wVk: 0,
      wScan: codeUnit & 0xFFFF,
      downFlags: keyEventfUnicode,
      upFlags: keyEventfUnicode | keyEventfKeyUp,
    );
  }

  void _sendPair({
    required int wVk,
    required int wScan,
    required int downFlags,
    required int upFlags,
  }) {
    final totalBytes = _inputSize * 2;
    final ptr = calloc<ffi.Uint8>(totalBytes);
    try {
      final bytes = ptr.asTypedList(totalBytes);
      final bd = ByteData.sublistView(bytes);

      // Event 0: key down
      bd.setUint32(0, inputKeyboard, Endian.host);
      bd.setUint16(_kiOffset, wVk, Endian.host);
      bd.setUint16(_kiOffset + 2, wScan, Endian.host);
      bd.setUint32(_kiOffset + 4, downFlags, Endian.host);

      // Event 1: key up
      final second = _inputSize;
      bd.setUint32(second, inputKeyboard, Endian.host);
      bd.setUint16(second + _kiOffset, wVk, Endian.host);
      bd.setUint16(second + _kiOffset + 2, wScan, Endian.host);
      bd.setUint32(second + _kiOffset + 4, upFlags, Endian.host);

      _sendInput(2, ptr, _inputSize);
    } finally {
      calloc.free(ptr);
    }
  }

  String getForegroundWindowTitle() {
    final hwnd = _getForegroundWindow();
    if (hwnd == 0) return '';
    const maxChars = 256;
    final buf = calloc<ffi.Uint16>(maxChars);
    try {
      final len = _getWindowTextW(hwnd, buf, maxChars);
      if (len <= 0) return '';
      return String.fromCharCodes(buf.asTypedList(len));
    } finally {
      calloc.free(buf);
    }
  }
}
