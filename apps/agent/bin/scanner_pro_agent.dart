import 'dart:async';
import 'dart:io';

import 'package:scanner_core/scanner_core.dart';
import 'package:scanner_pro_agent/scanner_pro_agent.dart';

Future<void> main(List<String> args) async {
  var openBrowser = true;
  int? wsPort;
  var uiPort = kDefaultUiPort;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--no-browser') {
      openBrowser = false;
    } else if (arg == '--port' && i + 1 < args.length) {
      wsPort = int.tryParse(args[++i]);
    } else if (arg == '--ui-port' && i + 1 < args.length) {
      uiPort = int.tryParse(args[++i]) ?? kDefaultUiPort;
    } else if (arg == '--help' || arg == '-h') {
      stdout.writeln('''
Scanner Pro Agent — Ultra-lightweight Scan-to-PC Daemon

Options:
  --no-browser       Start quietly without opening the localhost browser UI
  --port <PORT>      Override encrypted LAN WebSocket port (default: $kDefaultWsPort)
  --ui-port <PORT>   Override loopback UI HTTP port (default: $kDefaultUiPort)
  -h, --help         Show this help message
''');
      return;
    }
  }

  final system = SystemHelper();
  final configDir = system.getConfigDirectory();
  final singleInstance = SingleInstanceLock(configDir);

  // Single-instance check: if an agent is already running, open its dashboard and exit.
  final existingUrl = await singleInstance.findExistingDashboardUrl();
  if (existingUrl != null) {
    stdout.writeln('Scanner Pro Agent is already running: $existingUrl');
    if (openBrowser) {
      await system.openUrlInBrowser(existingUrl);
    }
    exit(0);
  }

  WindowsSystemTray? tray;
  late final AgentController controller;
  late final LocalWebServer webServer;
  final shutdownCompleter = Completer<void>();

  Future<void> shutdown() async {
    if (shutdownCompleter.isCompleted) return;
    stdout.writeln('Shutting down Scanner Pro Agent...');
    await tray?.stop();
    await singleInstance.release();
    await webServer.stop();
    await controller.dispose();
    shutdownCompleter.complete();
  }

  controller = AgentController(
    system: system,
    onPausedChanged: (paused) => tray?.setPaused(paused),
  );
  await controller.init(overrideWsPort: wsPort);

  webServer = LocalWebServer(
    controller: controller,
    onRequestShutdown: shutdown,
  );
  await webServer.start(preferredPort: uiPort);

  await singleInstance.writeActive(
    port: webServer.port,
    token: webServer.sessionToken,
    dashboardUrl: webServer.dashboardUrl,
  );

  // Start native Windows system-tray icon (left-click: Open Dashboard; right-click: Open / Pause / Quit)
  if (Platform.isWindows) {
    tray = WindowsSystemTray(
      iconDirectory: configDir,
      onAction: (action) {
        switch (action) {
          case TrayMenuAction.openDashboard:
            unawaited(system.openUrlInBrowser(webServer.dashboardUrl));
          case TrayMenuAction.togglePause:
            unawaited(controller.updateSettings({'paused': !controller.isPaused}));
          case TrayMenuAction.quit:
            unawaited(shutdown());
        }
      },
    );
    await tray.start(initialPaused: controller.isPaused);
  }

  stdout.writeln('Scanner Pro Agent v${AgentController.agentVersion}');
  stdout.writeln('  LAN receiver : ws://${controller.selectedIp}:${controller.wsPort}/ws');
  stdout.writeln('  Pairing PIN  : ${controller.pin}');
  stdout.writeln('  Local Web UI : ${webServer.dashboardUrl}');
  stdout.writeln('Running in system tray. Press Ctrl+C or right-click tray icon -> Quit.');

  if (openBrowser) {
    await system.openUrlInBrowser(webServer.dashboardUrl);
  }

  StreamSubscription<ProcessSignal>? sigIntSub;
  StreamSubscription<ProcessSignal>? sigTermSub;
  sigIntSub = ProcessSignal.sigint.watch().listen((_) => shutdown());
  if (!Platform.isWindows) {
    sigTermSub = ProcessSignal.sigterm.watch().listen((_) => shutdown());
  }

  await shutdownCompleter.future;
  await sigIntSub.cancel();
  await sigTermSub?.cancel();
  exit(0);
}
