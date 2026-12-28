import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scanner_core/scanner_core.dart';

import '../services/pairing_client.dart';
import '../state/mobile_controller.dart';
import '../widgets/bottom_padding.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({
    super.key,
    required this.controller,
    required this.onGoToScanQr,
  });

  final MobileController controller;
  final VoidCallback onGoToScanQr;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: kDefaultWsPort.toString(),
  );
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _deviceNameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.savedCredentials;
    if (saved != null) {
      _hostController.text = saved.host;
      _portController.text = saved.port.toString();
      _pinController.text = saved.pin;
    }
    _deviceNameController.text = widget.controller.deviceName;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _pinController.dispose();
    _deviceNameController.dispose();
    super.dispose();
  }

  Future<void> _submitManualPair() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? kDefaultWsPort;
    final pin = _pinController.text.trim();
    if (host.isEmpty || pin.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter your Desktop LAN IP and 6-digit pairing PIN'),
        ),
      );
      return;
    }
    await widget.controller.updateDeviceName(_deviceNameController.text);
    final ok = await widget.controller.pairManually(
      host: host,
      port: port,
      pin: pin,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Paired with Desktop over encrypted LAN'
              : widget.controller.lastPairingError.orPlaceholder(
                  'Connection failed',
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final theme = Theme.of(context);
    final connected = c.connectionState == PairingConnectionState.connected;
    final reconnecting =
        c.connectionState == PairingConnectionState.reconnecting ||
        c.connectionState == PairingConnectionState.connecting;

    return PrimaryScrollController(
      controller: _scrollController,
      child: Scaffold(
        appBar: AppBar(title: const Text('Pair PC & Keyboard Wedge')),
        body: Scrollbar(
          controller: _scrollController,
          child: SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              BottomPadding.of(context, minimum: 24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Connection Status Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              connected
                                  ? Icons.link_rounded
                                  : reconnecting
                                  ? Icons.sync_rounded
                                  : Icons.link_off_rounded,
                              color: connected
                                  ? Colors.greenAccent
                                  : reconnecting
                                  ? Colors.amberAccent
                                  : Colors.orangeAccent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.connectionState.label,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    connected
                                        ? 'Desktop: ${c.pairedDesktopName.orPlaceholder()} · Background keep-alive active'
                                        : c.lastPairingError.isUsable
                                        ? c.lastPairingError!
                                        : 'Scan the QR code in Scanner Pro Desktop',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: widget.onGoToScanQr,
                                icon: const Icon(Icons.qr_code_scanner_rounded),
                                label: const Text('Scan Desktop QR'),
                              ),
                            ),
                            if (connected || reconnecting) ...[
                              const SizedBox(width: 10),
                              OutlinedButton(
                                onPressed: c.disconnectDesktop,
                                child: Text(
                                  connected ? 'Disconnect' : 'Stop',
                                ),
                              ),
                            ] else if (c.savedCredentials != null) ...[
                              const SizedBox(width: 10),
                              OutlinedButton(
                                onPressed: () =>
                                    c.pairWithCredentials(c.savedCredentials!),
                                child: const Text('Reconnect'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Discovered Desktops on local Wi-Fi
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.wifi_find_rounded,
                                color: theme.colorScheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              'Nearby Desktops (Auto-Discovery)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (c.discoveredDesktops.isEmpty)
                          Text(
                            'Listening on local Wi-Fi for Scanner Pro Desktop companions...',
                            style: theme.textTheme.bodySmall,
                          )
                        else
                          ...c.discoveredDesktops.map((desktop) {
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                _hostController.text = desktop.host;
                                _portController.text = desktop.port.toString();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Selected ${desktop.deviceName}. Enter the 6-digit PIN or scan its QR code.',
                                    ),
                                  ),
                                );
                              },
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.computer_rounded),
                                title: Text(desktop.deviceName.orPlaceholder()),
                                subtitle: Text(
                                  '${desktop.host}:${desktop.port} · ${desktop.platform}',
                                ),
                                trailing: const Text('Use IP'),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Manual Pairing Form
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Manual LAN Pairing',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _deviceNameController,
                          autocorrect: false,
                          keyboardType: TextInputType.text,
                          autofillHints: const [],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'This Phone Name',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _hostController,
                                autocorrect: false,
                                keyboardType: TextInputType.url,
                                autofillHints: const [],
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Desktop IP Address',
                                  hintText: '192.168.1.42',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _portController,
                                autocorrect: false,
                                keyboardType: TextInputType.number,
                                autofillHints: const [],
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Port',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _pinController,
                          autocorrect: false,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          maxLength: 6,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submitManualPair(),
                          decoration: const InputDecoration(
                            labelText: '6-Digit Desktop PIN',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _submitManualPair,
                            icon: const Icon(Icons.lock_outline_rounded),
                            label: const Text('Pair Over Local Wi-Fi'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Android Barcode Keyboard Wedge Setup
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.keyboard_rounded,
                                color: theme.colorScheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              'Android Barcode Keyboard (IME)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Type scanned barcodes directly into any Android app (Sheets, Shopify, POS, Browser) using Scanner Pro Keyboard with a top-row Scan key and recent barcode strip.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed:
                                    c.imeBridge.openInputMethodSettings,
                                icon: const Icon(Icons.settings_rounded),
                                label: const Text('1. Enable Keyboard'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: c.imeBridge.showInputMethodPicker,
                                icon: const Icon(Icons.swap_horiz_rounded),
                                label: const Text('2. Switch Input'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
