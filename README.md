# Scanner Pro

Local-first barcode/QR keyboard wedge, encrypted Scan-to-PC/Mac pairing suite, and inventory reconciliation platform (inspired by ScanKeys).

## Project Structure

- `packages/scanner_core` — Shared pure-Dart library:
  - Encrypted LAN pairing protocol (`PairingCredentials`, `LocalLanCipher` using SHA-256 CTR + HMAC-SHA256, UDP LAN auto-discovery beacon).
  - Automation & formatting engine (`{code}`, `{date}`, `{time}`, `{n}`, `{format}`, prefix/suffix, Auto-Enter/Tab, GS1 AI parser, duplicate guard).
  - Inventory reconciliation engine (expected-stock CSV/XLSX import, short/over variance, stock valuation, multi-device count merge, `.xlsx` export preserving leading zeros, Shopify/Veeqo/Google Sheets CSV presets).
  - Reseller profit calculator and formatting helpers.
- `apps/agent` (`scanner_pro_agent`) — **Ultra-lightweight Scan-to-PC Daemon** (zero Visual Studio C++ required):
  - Native compiled Dart background agent (`dart compile exe`) with direct Win32 `SendInput` FFI keyboard wedge + active window title capture (`GetForegroundWindow` / `GetWindowTextW`), macOS AppleScript, and Linux `xdotool`.
  - Encrypted LAN WebSocket server + UDP auto-discovery beacon (`scanner_core` protocol, 100% compatible with `apps/mobile`).
  - Self-contained, zero-CDN dark-themed localhost Web UI (`127.0.0.1:45892`) secured by an ephemeral session token (`#k=...`), offline SVG QR code, 6-digit PIN, Windows Public Wi-Fi detector, `Type slower` RDP/web-app delay toggle, live scan log (`Into` target window), and Inventory CSV/`.xlsx` export.
- `apps/desktop` (`scanner_pro_desktop`) — Full Flutter Windows / macOS / Linux Companion App:
  - Local encrypted WebSocket server + UDP LAN discovery beacon + Pairing QR Code & 6-digit PIN.
  - Native OS keyboard wedge keystroke injection:
    - **Windows:** Win32 `SendInput` (`KEYEVENTF_UNICODE` + `VK_RETURN` + `VK_TAB`) in `windows/runner/flutter_window.cpp`.
    - **macOS:** `CGEvent` Unicode + virtual key injection in `macos/Runner/MainFlutterWindow.swift`.
    - **Linux:** `xdotool` fallback.
  - Live Wedge Sandbox, searchable 500-scan history, and Inventory & Variance Hub with multi-device count merge.
- `apps/mobile` (`scanner_pro_mobile`) — Android / iOS Scanner App:
  - On-device barcode/QR scanner (`mobile_scanner`) supporting 13+ 1D/2D formats with **Centre Pick** targeting, **Batch/Continuous** mode, duplicate guard, torch, and tap-to-focus.
  - **Pair Tab:** Instant QR pairing, UDP LAN auto-discovery, manual IP + 6-digit PIN pairing.
  - **Android Barcode Keyboard (IME):** Native `ScannerProImeService` registered in `AndroidManifest.xml` with top-row Scan/Inject/Auto-Action controls and recent barcode strip.
  - Stock count lists with Desktop sync, expected-stock import, `.xlsx`/CSV share export, searchable history with GS1 tags, automation rules, and Profit Calculator.

## Quick Start

```powershell
# 1. Run shared core unit tests
cd packages/scanner_core
dart test

# 2. Run Ultra-Lightweight Scan-to-PC Agent (No Visual Studio required on Windows)
cd ../../apps/agent
dart pub get
dart run bin/scanner_pro_agent.dart
# Or compile standalone native executable:
# dart compile exe bin/scanner_pro_agent.dart -o build/scanner_pro_agent.exe

# 3. Run Flutter Desktop Companion (Windows - requires Visual Studio C++ Build Tools)
cd ../desktop
flutter run -d windows

# 4. Run Mobile Scanner (Android / iOS)
cd ../mobile
flutter run
```

> **Windows Note:** Building Flutter desktop plugins on Windows requires Windows Developer Mode enabled (`start ms-settings:developers`) so Flutter can create plugin symlinks.
