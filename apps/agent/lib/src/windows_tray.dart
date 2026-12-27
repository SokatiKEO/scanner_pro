import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'logo_asset.dart';

enum TrayMenuAction { openDashboard, togglePause, quit }

/// Native Windows System-Tray Icon (`Shell_NotifyIconW`) running in a dedicated
/// background isolate with its own Win32 message loop so it never blocks the
/// Dart HTTP/WebSocket event loop and requires zero Visual Studio C++ tooling.
class WindowsSystemTray {
  WindowsSystemTray({
    required this.iconDirectory,
    required this.onAction,
  });

  final Directory iconDirectory;
  final void Function(TrayMenuAction action) onAction;

  ReceivePort? _receivePort;
  Isolate? _isolate;
  int _hwnd = 0;

  static const int _wmApp = 0x8000;
  static const int _wmClose = 0x0010;
  static const int _wmSyncPaused = _wmApp + 2;

  bool get isRunning => _isolate != null;

  /// Starts the native system-tray icon on Windows (no-op on macOS/Linux).
  Future<void> start({bool initialPaused = false}) async {
    if (!Platform.isWindows || _isolate != null) return;

    // Extract embedded multi-resolution .ico so Shell_NotifyIconW shows the Scanner Pro logo
    String iconPath = '';
    try {
      if (!await iconDirectory.exists()) {
        await iconDirectory.create(recursive: true);
      }
      final icoFile = File('${iconDirectory.path}${Platform.pathSeparator}scanner_pro.ico');
      await icoFile.writeAsBytes(kScannerProIconIco, flush: true);
      iconPath = icoFile.path;
    } catch (_) {}

    final rx = ReceivePort();
    _receivePort = rx;
    final ready = Completer<void>();

    rx.listen((dynamic msg) {
      if (msg is List && msg.length == 2 && msg[0] == 'hwnd') {
        _hwnd = (msg[1] as int?) ?? 0;
        if (!ready.isCompleted) ready.complete();
      } else if (msg == 'open') {
        onAction(TrayMenuAction.openDashboard);
      } else if (msg == 'toggle_pause') {
        onAction(TrayMenuAction.togglePause);
      } else if (msg == 'quit') {
        onAction(TrayMenuAction.quit);
      } else if (msg == 'exit') {
        if (!ready.isCompleted) ready.complete();
      }
    });

    _isolate = await Isolate.spawn<_TrayIsolateConfig>(
      _trayIsolateMain,
      _TrayIsolateConfig(
        sendPort: rx.sendPort,
        iconPath: iconPath,
        initialPaused: initialPaused,
      ),
      debugName: 'scanner_pro_win32_tray',
    );

    await ready.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () {},
    );
  }

  /// Updates the tray icon's Pause/Resume menu label and tooltip.
  void setPaused(bool paused) {
    if (!Platform.isWindows || _hwnd == 0) return;
    _postMessage(_hwnd, _wmSyncPaused, paused ? 1 : 0, 0);
  }

  /// Removes the tray icon and terminates the Win32 message loop cleanly.
  Future<void> stop() async {
    if (!Platform.isWindows) return;
    final hwnd = _hwnd;
    _hwnd = 0;
    if (hwnd != 0) {
      _postMessage(hwnd, _wmClose, 0, 0);
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }

  static void _postMessage(int hwnd, int msg, int wParam, int lParam) {
    try {
      final user32 = ffi.DynamicLibrary.open('user32.dll');
      final postMsg = user32.lookupFunction<_PostMessageWNative, _PostMessageWDart>(
        'PostMessageW',
      );
      postMsg(hwnd, msg, wParam, lParam);
    } catch (_) {}
  }
}

class _TrayIsolateConfig {
  const _TrayIsolateConfig({
    required this.sendPort,
    required this.iconPath,
    required this.initialPaused,
  });

  final SendPort sendPort;
  final String iconPath;
  final bool initialPaused;
}

// -----------------------------------------------------------------------------
// Win32 FFI typedefs & tray isolate message loop (Windows x64)
// -----------------------------------------------------------------------------

typedef _WndProcNative =
    ffi.IntPtr Function(
      ffi.IntPtr hwnd,
      ffi.Uint32 msg,
      ffi.IntPtr wParam,
      ffi.IntPtr lParam,
    );

typedef _DefWindowProcWNative =
    ffi.IntPtr Function(
      ffi.IntPtr hwnd,
      ffi.Uint32 msg,
      ffi.IntPtr wParam,
      ffi.IntPtr lParam,
    );
typedef _DefWindowProcWDart =
    int Function(int hwnd, int msg, int wParam, int lParam);

typedef _GetModuleHandleWNative = ffi.IntPtr Function(ffi.Pointer<Utf16> lpModuleName);
typedef _GetModuleHandleWDart = int Function(ffi.Pointer<Utf16> lpModuleName);

typedef _RegisterClassExWNative = ffi.Uint16 Function(ffi.Pointer<ffi.Uint8> lpwcx);
typedef _RegisterClassExWDart = int Function(ffi.Pointer<ffi.Uint8> lpwcx);

typedef _CreateWindowExWNative =
    ffi.IntPtr Function(
      ffi.Uint32 dwExStyle,
      ffi.Pointer<Utf16> lpClassName,
      ffi.Pointer<Utf16> lpWindowName,
      ffi.Uint32 dwStyle,
      ffi.Int32 x,
      ffi.Int32 y,
      ffi.Int32 nWidth,
      ffi.Int32 nHeight,
      ffi.IntPtr hWndParent,
      ffi.IntPtr hMenu,
      ffi.IntPtr hInstance,
      ffi.IntPtr lpParam,
    );
typedef _CreateWindowExWDart =
    int Function(
      int dwExStyle,
      ffi.Pointer<Utf16> lpClassName,
      ffi.Pointer<Utf16> lpWindowName,
      int dwStyle,
      int x,
      int y,
      int nWidth,
      int nHeight,
      int hWndParent,
      int hMenu,
      int hInstance,
      int lpParam,
    );

typedef _DestroyWindowNative = ffi.Int32 Function(ffi.IntPtr hwnd);
typedef _DestroyWindowDart = int Function(int hwnd);

typedef _PostQuitMessageNative = ffi.Void Function(ffi.Int32 exitCode);
typedef _PostQuitMessageDart = void Function(int exitCode);

typedef _PostMessageWNative =
    ffi.Int32 Function(
      ffi.IntPtr hwnd,
      ffi.Uint32 msg,
      ffi.IntPtr wParam,
      ffi.IntPtr lParam,
    );
typedef _PostMessageWDart = int Function(int hwnd, int msg, int wParam, int lParam);

typedef _GetMessageWNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8> lpMsg,
      ffi.IntPtr hwnd,
      ffi.Uint32 minFilter,
      ffi.Uint32 maxFilter,
    );
typedef _GetMessageWDart =
    int Function(ffi.Pointer<ffi.Uint8> lpMsg, int hwnd, int minFilter, int maxFilter);

typedef _TranslateMessageNative = ffi.Int32 Function(ffi.Pointer<ffi.Uint8> lpMsg);
typedef _TranslateMessageDart = int Function(ffi.Pointer<ffi.Uint8> lpMsg);

typedef _DispatchMessageWNative = ffi.IntPtr Function(ffi.Pointer<ffi.Uint8> lpMsg);
typedef _DispatchMessageWDart = int Function(ffi.Pointer<ffi.Uint8> lpMsg);

typedef _LoadImageWNative =
    ffi.IntPtr Function(
      ffi.IntPtr hInst,
      ffi.Pointer<Utf16> name,
      ffi.Uint32 type,
      ffi.Int32 cx,
      ffi.Int32 cy,
      ffi.Uint32 fuLoad,
    );
typedef _LoadImageWDart =
    int Function(
      int hInst,
      ffi.Pointer<Utf16> name,
      int type,
      int cx,
      int cy,
      int fuLoad,
    );

typedef _LoadIconWNative = ffi.IntPtr Function(ffi.IntPtr hInst, ffi.IntPtr iconName);
typedef _LoadIconWDart = int Function(int hInst, int iconName);

typedef _DestroyIconNative = ffi.Int32 Function(ffi.IntPtr hIcon);
typedef _DestroyIconDart = int Function(int hIcon);

typedef _ShellNotifyIconWNative =
    ffi.Int32 Function(ffi.Uint32 dwMessage, ffi.Pointer<ffi.Uint8> lpData);
typedef _ShellNotifyIconWDart =
    int Function(int dwMessage, ffi.Pointer<ffi.Uint8> lpData);

typedef _CreatePopupMenuNative = ffi.IntPtr Function();
typedef _CreatePopupMenuDart = int Function();

typedef _AppendMenuWNative =
    ffi.Int32 Function(
      ffi.IntPtr hMenu,
      ffi.Uint32 uFlags,
      ffi.IntPtr uIDNewItem,
      ffi.Pointer<Utf16> lpNewItem,
    );
typedef _AppendMenuWDart =
    int Function(int hMenu, int uFlags, int uIDNewItem, ffi.Pointer<Utf16> lpNewItem);

typedef _SetMenuDefaultItemNative =
    ffi.Int32 Function(ffi.IntPtr hMenu, ffi.Uint32 uItem, ffi.Uint32 fByPos);
typedef _SetMenuDefaultItemDart = int Function(int hMenu, int uItem, int fByPos);

typedef _DestroyMenuNative = ffi.Int32 Function(ffi.IntPtr hMenu);
typedef _DestroyMenuDart = int Function(int hMenu);

typedef _SetForegroundWindowNative = ffi.Int32 Function(ffi.IntPtr hwnd);
typedef _SetForegroundWindowDart = int Function(int hwnd);

typedef _GetCursorPosNative = ffi.Int32 Function(ffi.Pointer<ffi.Int32> lpPoint);
typedef _GetCursorPosDart = int Function(ffi.Pointer<ffi.Int32> lpPoint);

typedef _TrackPopupMenuNative =
    ffi.Int32 Function(
      ffi.IntPtr hMenu,
      ffi.Uint32 uFlags,
      ffi.Int32 x,
      ffi.Int32 y,
      ffi.Int32 nReserved,
      ffi.IntPtr hWnd,
      ffi.IntPtr prcRect,
    );
typedef _TrackPopupMenuDart =
    int Function(
      int hMenu,
      int uFlags,
      int x,
      int y,
      int nReserved,
      int hWnd,
      int prcRect,
    );

void _trayIsolateMain(_TrayIsolateConfig config) {
  if (ffi.sizeOf<ffi.IntPtr>() != 8) {
    config.sendPort.send('exit');
    return;
  }

  final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
  final user32 = ffi.DynamicLibrary.open('user32.dll');
  final shell32 = ffi.DynamicLibrary.open('shell32.dll');

  final getModuleHandleW = kernel32
      .lookupFunction<_GetModuleHandleWNative, _GetModuleHandleWDart>('GetModuleHandleW');
  final defWindowProcW = user32
      .lookupFunction<_DefWindowProcWNative, _DefWindowProcWDart>('DefWindowProcW');
  final registerClassExW = user32
      .lookupFunction<_RegisterClassExWNative, _RegisterClassExWDart>('RegisterClassExW');
  final createWindowExW = user32
      .lookupFunction<_CreateWindowExWNative, _CreateWindowExWDart>('CreateWindowExW');
  final destroyWindow = user32
      .lookupFunction<_DestroyWindowNative, _DestroyWindowDart>('DestroyWindow');
  final postQuitMessage = user32
      .lookupFunction<_PostQuitMessageNative, _PostQuitMessageDart>('PostQuitMessage');
  final getMessageW = user32
      .lookupFunction<_GetMessageWNative, _GetMessageWDart>('GetMessageW');
  final translateMessage = user32
      .lookupFunction<_TranslateMessageNative, _TranslateMessageDart>('TranslateMessage');
  final dispatchMessageW = user32
      .lookupFunction<_DispatchMessageWNative, _DispatchMessageWDart>('DispatchMessageW');
  final loadImageW = user32
      .lookupFunction<_LoadImageWNative, _LoadImageWDart>('LoadImageW');
  final loadIconW = user32
      .lookupFunction<_LoadIconWNative, _LoadIconWDart>('LoadIconW');
  final destroyIcon = user32
      .lookupFunction<_DestroyIconNative, _DestroyIconDart>('DestroyIcon');
  final shellNotifyIconW = shell32
      .lookupFunction<_ShellNotifyIconWNative, _ShellNotifyIconWDart>('Shell_NotifyIconW');
  final createPopupMenu = user32
      .lookupFunction<_CreatePopupMenuNative, _CreatePopupMenuDart>('CreatePopupMenu');
  final appendMenuW = user32
      .lookupFunction<_AppendMenuWNative, _AppendMenuWDart>('AppendMenuW');
  final setMenuDefaultItem = user32
      .lookupFunction<_SetMenuDefaultItemNative, _SetMenuDefaultItemDart>('SetMenuDefaultItem');
  final destroyMenu = user32
      .lookupFunction<_DestroyMenuNative, _DestroyMenuDart>('DestroyMenu');
  final setForegroundWindow = user32
      .lookupFunction<_SetForegroundWindowNative, _SetForegroundWindowDart>('SetForegroundWindow');
  final getCursorPos = user32
      .lookupFunction<_GetCursorPosNative, _GetCursorPosDart>('GetCursorPos');
  final trackPopupMenu = user32
      .lookupFunction<_TrackPopupMenuNative, _TrackPopupMenuDart>('TrackPopupMenu');

  const wmDestroy = 0x0002;
  const wmClose = 0x0010;
  const wmApp = 0x8000;
  const wmTrayIcon = wmApp + 1;
  const wmSyncPaused = wmApp + 2;
  const wmLButtonUp = 0x0202;
  const wmLButtonDblClk = 0x0203;
  const wmRButtonUp = 0x0205;

  const nimAdd = 0x00000000;
  const nimModify = 0x00000001;
  const nimDelete = 0x00000002;
  const nifMessage = 0x00000001;
  const nifIcon = 0x00000002;
  const nifTip = 0x00000004;

  const imageIcon = 1;
  const lrLoadFromFile = 0x0010;
  const lrDefaultSize = 0x0040;
  const idiApplication = 32512;

  const mfString = 0x00000000;
  const mfSeparator = 0x00000800;
  const tpmRightButton = 0x0002;
  const tpmNoNotify = 0x0080;
  const tpmReturnCmd = 0x0100;

  const cmdOpen = 1001;
  const cmdTogglePause = 1002;
  const cmdQuit = 1003;

  var isPaused = config.initialPaused;
  var customIconLoaded = false;
  var hIcon = 0;

  if (config.iconPath.isNotEmpty) {
    final pathPtr = config.iconPath.toNativeUtf16();
    try {
      hIcon = loadImageW(0, pathPtr, imageIcon, 0, 0, lrLoadFromFile | lrDefaultSize);
      customIconLoaded = hIcon != 0;
    } finally {
      calloc.free(pathPtr);
    }
  }
  if (hIcon == 0) {
    hIcon = loadIconW(0, idiApplication);
  }

  // NOTIFYICONDATAW (976 bytes on Windows x64)
  const nidSize = 976;
  final nidPtr = calloc<ffi.Uint8>(nidSize);

  void writeNidTip(String tip) {
    final bytes = nidPtr.asTypedList(nidSize);
    final bd = ByteData.sublistView(bytes);
    final units = tip.codeUnits;
    final count = units.length < 127 ? units.length : 127;
    for (var i = 0; i < 128; i++) {
      bd.setUint16(40 + i * 2, i < count ? units[i] : 0, Endian.host);
    }
  }

  void showContextMenu(int hwnd) {
    final hMenu = createPopupMenu();
    if (hMenu == 0) return;

    final openLbl = 'Open Dashboard'.toNativeUtf16();
    final pauseLbl = (isPaused ? 'Resume Typing' : 'Pause Typing').toNativeUtf16();
    final quitLbl = 'Quit Scanner Pro'.toNativeUtf16();
    final pt = calloc<ffi.Int32>(2);

    try {
      appendMenuW(hMenu, mfString, cmdOpen, openLbl);
      appendMenuW(hMenu, mfString, cmdTogglePause, pauseLbl);
      appendMenuW(hMenu, mfSeparator, 0, ffi.nullptr);
      appendMenuW(hMenu, mfString, cmdQuit, quitLbl);
      setMenuDefaultItem(hMenu, cmdOpen, 0);

      setForegroundWindow(hwnd);
      getCursorPos(pt);
      final cmd = trackPopupMenu(
        hMenu,
        tpmReturnCmd | tpmRightButton | tpmNoNotify,
        pt[0],
        pt[1],
        0,
        hwnd,
        0,
      );

      if (cmd == cmdOpen) {
        config.sendPort.send('open');
      } else if (cmd == cmdTogglePause) {
        config.sendPort.send('toggle_pause');
      } else if (cmd == cmdQuit) {
        config.sendPort.send('quit');
      }
    } finally {
      calloc.free(openLbl);
      calloc.free(pauseLbl);
      calloc.free(quitLbl);
      calloc.free(pt);
      destroyMenu(hMenu);
    }
  }

  late final ffi.NativeCallable<_WndProcNative> wndProcCallable;
  wndProcCallable = ffi.NativeCallable<_WndProcNative>.isolateLocal(
    (int hwnd, int msg, int wParam, int lParam) {
      if (msg == wmTrayIcon) {
        final event = lParam & 0xFFFF;
        if (event == wmLButtonUp || event == wmLButtonDblClk) {
          config.sendPort.send('open');
          return 0;
        }
        if (event == wmRButtonUp) {
          showContextMenu(hwnd);
          return 0;
        }
      } else if (msg == wmSyncPaused) {
        isPaused = wParam != 0;
        writeNidTip(
          isPaused
              ? 'Scanner Pro — Typing Paused'
              : 'Scanner Pro — Ready on LAN',
        );
        shellNotifyIconW(nimModify, nidPtr);
        return 0;
      } else if (msg == wmClose) {
        shellNotifyIconW(nimDelete, nidPtr);
        destroyWindow(hwnd);
        return 0;
      } else if (msg == wmDestroy) {
        shellNotifyIconW(nimDelete, nidPtr);
        postQuitMessage(0);
        return 0;
      }
      return defWindowProcW(hwnd, msg, wParam, lParam);
    },
    exceptionalReturn: 0,
  );

  final hInstance = getModuleHandleW(ffi.nullptr);
  final className = 'ScannerProTrayWindowClass'.toNativeUtf16();
  final windowTitle = 'Scanner Pro Agent'.toNativeUtf16();

  // WNDCLASSEXW (80 bytes on Windows x64)
  final wcx = calloc<ffi.Uint8>(80);
  try {
    final bd = ByteData.sublistView(wcx.asTypedList(80));
    bd.setUint32(0, 80, Endian.host); // cbSize
    bd.setUint64(8, wndProcCallable.nativeFunction.address, Endian.host); // lpfnWndProc
    bd.setUint64(24, hInstance, Endian.host); // hInstance
    bd.setUint64(32, hIcon, Endian.host); // hIcon
    bd.setUint64(64, className.address, Endian.host); // lpszClassName
    bd.setUint64(72, hIcon, Endian.host); // hIconSm
    registerClassExW(wcx);
  } finally {
    calloc.free(wcx);
  }

  final hwnd = createWindowExW(
    0,
    className,
    windowTitle,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    hInstance,
    0,
  );

  calloc.free(className);
  calloc.free(windowTitle);

  if (hwnd == 0) {
    calloc.free(nidPtr);
    if (customIconLoaded) destroyIcon(hIcon);
    wndProcCallable.close();
    config.sendPort.send('exit');
    return;
  }

  // Populate NOTIFYICONDATAW and add tray icon
  final nidBd = ByteData.sublistView(nidPtr.asTypedList(nidSize));
  nidBd.setUint32(0, nidSize, Endian.host); // cbSize
  nidBd.setUint64(8, hwnd, Endian.host); // hWnd
  nidBd.setUint32(16, 1, Endian.host); // uID
  nidBd.setUint32(20, nifMessage | nifIcon | nifTip, Endian.host); // uFlags
  nidBd.setUint32(24, wmTrayIcon, Endian.host); // uCallbackMessage
  nidBd.setUint64(32, hIcon, Endian.host); // hIcon
  writeNidTip(
    isPaused ? 'Scanner Pro — Typing Paused' : 'Scanner Pro — Ready on LAN',
  );

  shellNotifyIconW(nimAdd, nidPtr);
  config.sendPort.send(<Object>['hwnd', hwnd]);

  // Win32 message loop (48 bytes MSG struct on x64)
  final msgPtr = calloc<ffi.Uint8>(48);
  try {
    while (getMessageW(msgPtr, 0, 0, 0) > 0) {
      translateMessage(msgPtr);
      dispatchMessageW(msgPtr);
    }
  } finally {
    shellNotifyIconW(nimDelete, nidPtr);
    calloc.free(msgPtr);
    calloc.free(nidPtr);
    if (customIconLoaded) destroyIcon(hIcon);
    wndProcCallable.close();
    config.sendPort.send('exit');
  }
}
