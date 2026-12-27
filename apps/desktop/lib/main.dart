import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'screens/history_view.dart';
import 'screens/inventory_hub_view.dart';
import 'screens/pairing_wedge_view.dart';
import 'screens/settings_view.dart';
import 'state/desktop_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  runApp(const ScannerProDesktopApp());
}

class ScannerProDesktopApp extends StatefulWidget {
  const ScannerProDesktopApp({super.key, this.autoStartServer = true});

  final bool autoStartServer;

  @override
  State<ScannerProDesktopApp> createState() => _ScannerProDesktopAppState();
}

class _ScannerProDesktopAppState extends State<ScannerProDesktopApp> {
  late final DesktopController _controller;

  @override
  void initState() {
    super.initState();
    _controller = DesktopController(autoStartServer: widget.autoStartServer);
    _controller.init();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Scanner Pro Desktop',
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
      home: _DesktopShell(controller: _controller),
    );
  }
}

class _DesktopShell extends StatefulWidget {
  const _DesktopShell({required this.controller});

  final DesktopController controller;

  @override
  State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<_DesktopShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        return Scaffold(
          appBar: AppBar(
            title: const Row(
              children: [
                Icon(Icons.qr_code_scanner_rounded),
                SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Scanner Pro Desktop',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Chip(
                  avatar: Icon(
                    Icons.circle,
                    size: 10,
                    color: c.clients.isNotEmpty
                        ? Colors.greenAccent
                        : Colors.cyanAccent,
                  ),
                  label: Text(
                    c.clients.isNotEmpty
                        ? '${c.clients.length} Paired'
                        : 'LAN Ready · PIN ${c.pin}',
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Row(
            children: [
              NavigationRail(
                selectedIndex: _selectedIndex,
                extended: MediaQuery.sizeOf(context).width >= 1080,
                onDestinationSelected: (i) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _selectedIndex = i);
                },
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.devices_rounded),
                    label: Text('Pair & Wedge'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.history_rounded),
                    label: Text('History'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.inventory_2_rounded),
                    label: Text('Inventory'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_rounded),
                    label: Text('Settings'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: IndexedStack(
                  index: _selectedIndex,
                  children: [
                    PairingWedgeView(controller: c),
                    DesktopHistoryView(controller: c),
                    InventoryHubView(controller: c),
                    DesktopSettingsView(controller: c),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
