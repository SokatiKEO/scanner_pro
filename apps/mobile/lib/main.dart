import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'screens/history_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/pair_screen.dart';
import 'screens/scan_screen.dart';
import 'screens/tools_screen.dart';
import 'services/ad_service.dart';
import 'state/mobile_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  runApp(const ScannerProMobileApp());
}

class ScannerProMobileApp extends StatefulWidget {
  const ScannerProMobileApp({
    super.key,
    this.enableLiveCamera = true,
    this.enableDiscovery = true,
    this.enableMonetization = true,
  });

  final bool enableLiveCamera;
  final bool enableDiscovery;
  final bool enableMonetization;

  @override
  State<ScannerProMobileApp> createState() => _ScannerProMobileAppState();
}

class _ScannerProMobileAppState extends State<ScannerProMobileApp>
    with WidgetsBindingObserver {
  late final MobileController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileController(
      enableDiscovery: widget.enableDiscovery,
      enableMonetization: widget.enableMonetization,
    );
    _controller.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Scanner Pro',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF00C2D1),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      home: _MobileShell(
        controller: _controller,
        enableLiveCamera: widget.enableLiveCamera,
        enableAds: widget.enableMonetization,
      ),
    );
  }
}

class _MobileShell extends StatefulWidget {
  const _MobileShell({
    required this.controller,
    required this.enableLiveCamera,
    required this.enableAds,
  });

  final MobileController controller;
  final bool enableLiveCamera;
  final bool enableAds;

  @override
  State<_MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<_MobileShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        return Scaffold(
          body: IndexedStack(
            index: _selectedIndex,
            children: [
              ScanScreen(
                controller: c,
                enableLiveCamera: widget.enableLiveCamera,
                onRequestPairTab: () => setState(() => _selectedIndex = 1),
              ),
              PairScreen(
                controller: c,
                onGoToScanQr: () => setState(() => _selectedIndex = 0),
              ),
              InventoryScreen(controller: c),
              HistoryScreen(controller: c),
              ToolsScreen(controller: c),
            ],
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AdBannerStrip(
                showAd: c.shouldShowAds,
                enabled: widget.enableAds,
              ),
              NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (i) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _selectedIndex = i);
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.qr_code_scanner_rounded),
                    label: 'Scan',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.devices_rounded),
                    label: 'Pair',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.inventory_2_rounded),
                    label: 'Inventory',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.history_rounded),
                    label: 'History',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.tune_rounded),
                    label: 'Tools',
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
