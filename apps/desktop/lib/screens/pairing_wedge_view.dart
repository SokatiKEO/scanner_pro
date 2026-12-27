import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:scanner_core/scanner_core.dart';

import '../state/desktop_controller.dart';
import '../widgets/bottom_padding.dart';

class PairingWedgeView extends StatefulWidget {
  const PairingWedgeView({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<PairingWedgeView> createState() => _PairingWedgeViewState();
}

class _PairingWedgeViewState extends State<PairingWedgeView> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _sandboxField1 = TextEditingController();
  final TextEditingController _sandboxField2 = TextEditingController();
  final TextEditingController _simBarcodeController = TextEditingController(
    text: '0012345678905',
  );

  @override
  void dispose() {
    _scrollController.dispose();
    _sandboxField1.dispose();
    _sandboxField2.dispose();
    _simBarcodeController.dispose();
    super.dispose();
  }

  void _triggerSimulatedScan() {
    final code = _simBarcodeController.text.trim();
    if (code.isEmpty) return;
    widget.controller.simulateIncomingScan(code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.controller;
    final creds = c.pairingCredentials;
    final lang = Localizations.localeOf(context).languageCode;

    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(
          top: 20,
          bottom: BottomPadding.of(context, minimum: 24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top KPI bar (horizontal scroll edge-to-edge, page has no horizontal padding)
            SizedBox(
              height: 114,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                children: [
                  _MetricCard(
                    label: 'LAN Receiver',
                    value: c.serverRunning ? 'Listening' : 'Offline',
                    sublabel: 'Port ${c.port}',
                    accent: c.serverRunning ? Colors.tealAccent : Colors.orange,
                  ),
                  const SizedBox(width: 12),
                  _MetricCard(
                    label: 'Paired Phones',
                    value: c.clients.length.humanizedCount(),
                    sublabel: c.clients.isEmpty
                        ? 'Waiting for scan'
                        : c.clients.first.deviceName.orPlaceholder(),
                    accent: Colors.cyanAccent,
                  ),
                  const SizedBox(width: 12),
                  _MetricCard(
                    label: 'Keyboard Wedge',
                    value: c.wedgeEnabled ? 'Active' : 'Paused',
                    sublabel: c.nativeWedgeSupported
                        ? 'OS keystroke inject'
                        : 'Clipboard fallback',
                    accent: c.wedgeEnabled ? Colors.greenAccent : Colors.amber,
                  ),
                  const SizedBox(width: 12),
                  _MetricCard(
                    label: 'Typed This Session',
                    value: c.sessionTypedCount.humanizedCount(),
                    sublabel: '${c.history.length.humanizedCount()} total stored',
                    accent: Colors.lightBlueAccent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Main 2-column content area
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 900;
                  final pairingCard = _buildPairingCard(theme, c, creds);
                  final wedgeCard = _buildWedgeControlCard(theme, c, lang);

                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 380, child: pairingCard),
                        const SizedBox(width: 20),
                        Expanded(child: wedgeCard),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      pairingCard,
                      const SizedBox(height: 20),
                      wedgeCard,
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 20),

            // Live Test Spreadsheet / Wedge Sandbox
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.grid_on_rounded, color: theme.colorScheme.primary),
                              const SizedBox(width: 10),
                              Text(
                                'Wedge Test Sandbox',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Focus either cell below & scan from your phone',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _sandboxField1,
                              autocorrect: false,
                              keyboardType: TextInputType.text,
                              autofillHints: const [],
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Cell A1 (Barcode / SKU)',
                                hintText: 'Click here, then scan on phone',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _sandboxField2,
                              autocorrect: false,
                              keyboardType: TextInputType.text,
                              autofillHints: const [],
                              textInputAction: TextInputAction.done,
                              decoration: const InputDecoration(
                                labelText: 'Cell B1 (Auto-Tab target)',
                                hintText: 'Next column target',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 200,
                            child: TextField(
                              controller: _simBarcodeController,
                              autocorrect: false,
                              keyboardType: TextInputType.text,
                              autofillHints: const [],
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _triggerSimulatedScan(),
                              decoration: const InputDecoration(
                                labelText: 'Simulate Scan',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: _triggerSimulatedScan,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Test Type'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPairingCard(
    ThemeData theme,
    DesktopController c,
    PairingCredentials creds,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.qr_code_2_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pair Mobile Scanner',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh LAN IPs',
                  onPressed: c.refreshNetworkInterfaces,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Scan this QR code in Scanner Pro Mobile to establish a local encrypted Wi-Fi link (zero cloud servers).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: QrImageView(
                  data: creds.toQrPayload(),
                  version: QrVersions.auto,
                  size: 210,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (c.availableIps.length > 1) ...[
              DropdownButtonFormField<String>(
                initialValue: c.selectedIp,
                decoration: const InputDecoration(
                  labelText: 'Network Interface (LAN IP)',
                ),
                items: c.availableIps
                    .map(
                      (ip) => DropdownMenuItem(value: ip, child: Text(ip)),
                    )
                    .toList(),
                onChanged: (val) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  if (val != null) c.selectIp(val);
                },
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.45,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  _KeyValueRow(
                    label: 'LAN Endpoint',
                    value: '${creds.host}:${creds.port}',
                  ),
                  const SizedBox(height: 6),
                  _KeyValueRow(
                    label: '6-Digit PIN',
                    value: creds.pin,
                    tabular: true,
                  ),
                  const SizedBox(height: 6),
                  const _KeyValueRow(
                    label: 'Encryption',
                    value: 'Local SHA-256 CTR + HMAC',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: creds.toQrPayload()));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Copied pairing URI to clipboard'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy URI'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: c.rotatePairingKey,
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: const Text('Rotate Key'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWedgeControlCard(
    ThemeData theme,
    DesktopController c,
    String lang,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.keyboard_alt_rounded, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Text(
                      'Keyboard Wedge Controls',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Switch(
                      value: c.wedgeEnabled,
                      onChanged: c.setWedgeEnabled,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 240,
                      child: DropdownButtonFormField<PostActionOverride>(
                        initialValue: c.postActionOverride,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Post-Scan Keystroke',
                        ),
                        items: PostActionOverride.values
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(
                                  e.label,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          FocusManager.instance.primaryFocus?.unfocus();
                          if (v != null) c.setPostActionOverride(v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Keystroke Delay: ${c.keystrokeDelayMs} ms',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Slider(
                            min: 0,
                            max: 40,
                            divisions: 20,
                            value: c.keystrokeDelayMs.toDouble(),
                            onChanged: (v) => c.setKeystrokeDelayMs(v.round()),
                          ),
                        ],
                      ),
                    ),
                    FilterChip(
                      selected: c.recordIncomingToActiveList,
                      label: const Text('Also tally in Active Stock List'),
                      onSelected: c.setRecordIncomingToActiveList,
                    ),
                  ],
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
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Text(
                      'Live Incoming Scans',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (c.clients.isNotEmpty)
                      Chip(
                        avatar: const Icon(
                          Icons.circle,
                          size: 10,
                          color: Colors.greenAccent,
                        ),
                        label: Text(
                          '${c.clients.length.humanizedCount()} paired',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (c.history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'No scans received yet. Scan the QR code with Scanner Pro Mobile or click "Test Type".',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  ...c.history.take(6).map((record) {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        child: Text(
                          record.format.category == '2D' ? '2D' : '1D',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      title: SelectableText(
                        record.formattedValue.orPlaceholder(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      subtitle: Text(
                        '${record.format.label} · ${record.deviceName.orPlaceholder()} · ${record.timestamp.formattedDayOrDate(lang)} ${record.timestamp.formattedTime}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Re-type to active window',
                        onPressed: () => c.retypeRecord(record),
                        icon: const Icon(Icons.keyboard_return_rounded),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.sublabel,
    required this.accent,
  });

  final String label;
  final String value;
  final String sublabel;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 210,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
            style: theme.textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({
    required this.label,
    required this.value,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        SelectableText(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
          ),
        ),
      ],
    );
  }
}
