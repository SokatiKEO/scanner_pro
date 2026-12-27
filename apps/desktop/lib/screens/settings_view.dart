import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/desktop_controller.dart';
import '../widgets/bottom_padding.dart';

class DesktopSettingsView extends StatefulWidget {
  const DesktopSettingsView({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<DesktopSettingsView> createState() => _DesktopSettingsViewState();
}

class _DesktopSettingsViewState extends State<DesktopSettingsView> {
  final ScrollController _scrollController = ScrollController();
  late final TextEditingController _deviceNameController;
  late final TextEditingController _portController;
  late bool _discoveryEnabled;
  late String _currencyCode;

  @override
  void initState() {
    super.initState();
    _deviceNameController = TextEditingController(
      text: widget.controller.deviceName,
    );
    _portController = TextEditingController(
      text: widget.controller.port.toString(),
    );
    _discoveryEnabled = widget.controller.discoveryEnabled;
    _currencyCode = widget.controller.currencyCode;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _deviceNameController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final port = int.tryParse(_portController.text.trim()) ?? widget.controller.port;
    await widget.controller.updateServerSettings(
      deviceName: _deviceNameController.text,
      port: port.clamp(1024, 65535),
      discoveryEnabled: _discoveryEnabled,
      currencyCode: _currencyCode,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Desktop settings saved')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final theme = Theme.of(context);

    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          24,
          20,
          24,
          BottomPadding.of(context, minimum: 24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Companion Server Configuration',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _deviceNameController,
                      autocorrect: false,
                      keyboardType: TextInputType.text,
                      autofillHints: const [],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Desktop Device Name',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _portController,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      autofillHints: const [],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _save(),
                      decoration: const InputDecoration(
                        labelText: 'WebSocket Port',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _currencyCode,
                      decoration: const InputDecoration(
                        labelText: 'Valuation Currency',
                      ),
                      items: const ['USD', 'EUR', 'GBP', 'AUD', 'CAD', 'JPY', 'THB']
                          .map(
                            (code) => DropdownMenuItem(
                              value: code,
                              child: Text(code),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        if (v != null) setState(() => _currencyCode = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Broadcast LAN Auto-Discovery Beacon'),
                      subtitle: const Text(
                        'Allows Scanner Pro Mobile on the same Wi-Fi to detect this PC automatically',
                      ),
                      value: _discoveryEnabled,
                      onChanged: (v) => setState(() => _discoveryEnabled = v),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Save Settings'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Activity Log',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (c.logs.isEmpty)
                      const Text('No events recorded.')
                    else
                      ...c.logs.take(15).map(
                        (line) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: SelectableText(
                            line,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
