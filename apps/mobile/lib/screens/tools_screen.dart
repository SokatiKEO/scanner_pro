import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scanner_core/scanner_core.dart';

import '../state/mobile_controller.dart';
import '../widgets/bottom_padding.dart';
import '../widgets/pro_paywall_sheet.dart';

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key, required this.controller});

  final MobileController controller;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  final ScrollController _scrollController = ScrollController();

  late final TextEditingController _prefixController;
  late final TextEditingController _suffixController;
  late final TextEditingController _templateController;

  // Profit Calculator controllers
  final TextEditingController _unitCostController = TextEditingController(
    text: '12.50',
  );
  final TextEditingController _sellPriceController = TextEditingController(
    text: '29.99',
  );
  final TextEditingController _shippingController = TextEditingController(
    text: '3.50',
  );
  final TextEditingController _feePctController = TextEditingController(
    text: '13.25',
  );
  final TextEditingController _fixedFeeController = TextEditingController(
    text: '0.30',
  );
  final TextEditingController _qtyController = TextEditingController(text: '1');

  final AutomationEngine _automationEngine = const AutomationEngine();
  final ProfitCalculator _profitCalculator = const ProfitCalculator();

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.config;
    _prefixController = TextEditingController(text: cfg.prefix);
    _suffixController = TextEditingController(text: cfg.suffix);
    _templateController = TextEditingController(text: cfg.template);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _prefixController.dispose();
    _suffixController.dispose();
    _templateController.dispose();
    _unitCostController.dispose();
    _sellPriceController.dispose();
    _shippingController.dispose();
    _feePctController.dispose();
    _fixedFeeController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  Future<void> _saveAutomation() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await widget.controller.updateConfig(
      widget.controller.config.copyWith(
        prefix: _prefixController.text,
        suffix: _suffixController.text,
        template: _templateController.text.trim().isEmpty
            ? '{code}'
            : _templateController.text,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Automation rules saved')),
    );
  }

  double _parseDouble(TextEditingController c) =>
      double.tryParse(c.text.trim()) ?? 0.0;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final cfg = c.config;
    final theme = Theme.of(context);

    final preview = _automationEngine.apply(
      rawCode: '0012345678905',
      config: cfg.copyWith(
        prefix: _prefixController.text,
        suffix: _suffixController.text,
        template: _templateController.text.isEmpty
            ? '{code}'
            : _templateController.text,
      ),
      sequenceNumber: c.sequenceNumber + 1,
      format: ScannerBarcodeFormat.ean13,
    );

    final profit = _profitCalculator.calculate(
      unitCost: _parseDouble(_unitCostController),
      sellPrice: _parseDouble(_sellPriceController),
      shippingCost: _parseDouble(_shippingController),
      platformFeePercent: _parseDouble(_feePctController),
      fixedFee: _parseDouble(_fixedFeeController),
      quantity: int.tryParse(_qtyController.text.trim()) ?? 1,
    );

    return PrimaryScrollController(
      controller: _scrollController,
      child: Scaffold(
        appBar: AppBar(title: const Text('Automation & Profit Tools')),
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
                // Pro Upgrade / License Status Card
                Card(
                  color: c.isPro
                      ? theme.colorScheme.primaryContainer.withValues(
                          alpha: 0.28,
                        )
                      : null,
                  child: ListTile(
                    leading: Icon(
                      Icons.workspace_premium_rounded,
                      color: c.isPro
                          ? Colors.amberAccent
                          : theme.colorScheme.primary,
                    ),
                    title: Text(
                      c.isPro ? 'Scanner Pro Active' : 'Upgrade to Scanner Pro',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      c.isPro
                          ? 'Unlimited scans, ad-free, Excel export & PC auto-unlock active'
                          : '${c.entitlement.remainingToday} of ${c.entitlement.effectiveDailyCap} free scans left today · Remove ads & unlock unlimited',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => showProPaywallSheet(context, c),
                      child: Text(c.isPro ? 'Manage' : 'Go Pro'),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Automation & Formatting Rules Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.auto_fix_high_rounded,
                                color: theme.colorScheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              'Keystroke Automation & Templates',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<PostScanAction>(
                          initialValue: cfg.postScanAction,
                          decoration: const InputDecoration(
                            labelText: 'Post-Scan Action',
                          ),
                          items: PostScanAction.values
                              .map(
                                (a) => DropdownMenuItem(
                                  value: a,
                                  child: Text(a.label),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (v != null) {
                              c.updateConfig(cfg.copyWith(postScanAction: v));
                            }
                          },
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _prefixController,
                                autocorrect: false,
                                keyboardType: TextInputType.text,
                                autofillHints: const [],
                                textInputAction: TextInputAction.next,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Prefix',
                                  hintText: r'e.g. SKU- or \t',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _suffixController,
                                autocorrect: false,
                                keyboardType: TextInputType.text,
                                autofillHints: const [],
                                textInputAction: TextInputAction.next,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Suffix',
                                  hintText: r'e.g. \t or \n',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _templateController,
                          autocorrect: false,
                          keyboardType: TextInputType.text,
                          autofillHints: const [],
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => setState(() {}),
                          onFieldSubmitted: (_) => _saveAutomation(),
                          decoration: const InputDecoration(
                            labelText: 'Template ({code}, {date}, {time}, {n})',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Preview: ${preview.formattedText}  [${cfg.postScanAction.label}]',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Sound on Scan (Beep)'),
                          subtitle: const Text(
                            'Play a scanner beep when a barcode is captured or injected',
                          ),
                          value: cfg.beepEnabled,
                          onChanged: (v) async {
                            await c.updateConfig(cfg.copyWith(beepEnabled: v));
                            if (v) {
                              await c.imeBridge.playScanBeep();
                            }
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Haptic Vibration'),
                          subtitle: const Text(
                            'Vibrate on barcode scans and keyboard key presses',
                          ),
                          value: cfg.vibrateEnabled,
                          onChanged: (v) =>
                              c.updateConfig(cfg.copyWith(vibrateEnabled: v)),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Parse GS1 Barcodes'),
                          subtitle: const Text(
                            'Extract GTIN, Expiry Date, Batch/Lot, and Serial AIs',
                          ),
                          value: cfg.parseGs1,
                          onChanged: (v) =>
                              c.updateConfig(cfg.copyWith(parseGs1: v)),
                        ),
                        Text(
                          'Batch Scan Pause: ${cfg.continuousCooldownMs} ms',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Slider(
                          min: 200,
                          max: 3000,
                          divisions: 14,
                          value: cfg.continuousCooldownMs.toDouble(),
                          onChanged: (v) => c.updateConfig(
                            cfg.copyWith(continuousCooldownMs: v.round()),
                          ),
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _saveAutomation,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text('Save Automation Rules'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Built-in Profit Calculator
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.calculate_rounded,
                                color: theme.colorScheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              'Reseller Profit Calculator',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _moneyField(
                                controller: _unitCostController,
                                label: 'Buy Cost',
                                action: TextInputAction.next,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _moneyField(
                                controller: _sellPriceController,
                                label: 'Sell Price',
                                action: TextInputAction.next,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _moneyField(
                                controller: _shippingController,
                                label: 'Shipping',
                                action: TextInputAction.next,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _moneyField(
                                controller: _feePctController,
                                label: 'Fee % (eBay/Amz)',
                                action: TextInputAction.next,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _moneyField(
                                controller: _fixedFeeController,
                                label: 'Fixed Fee',
                                action: TextInputAction.next,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _qtyController,
                                autocorrect: false,
                                keyboardType: TextInputType.number,
                                autofillHints: const [],
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                textInputAction: TextInputAction.done,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Quantity',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: (profit.netProfit >= 0
                                    ? Colors.teal
                                    : Colors.red)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              _ProfitRow(
                                label: 'Net Profit',
                                value: profit.netProfit.humanizedCurrency('USD'),
                                highlight: true,
                                positive: profit.netProfit >= 0,
                              ),
                              const SizedBox(height: 6),
                              _ProfitRow(
                                label: 'Margin / ROI',
                                value:
                                    '${profit.marginPercent.toStringAsFixed(1)}%  ·  ${profit.roiPercent.toStringAsFixed(1)}% ROI',
                              ),
                              const SizedBox(height: 6),
                              _ProfitRow(
                                label: 'Total Fees',
                                value:
                                    profit.platformFees.humanizedCurrency('USD'),
                              ),
                              const SizedBox(height: 6),
                              _ProfitRow(
                                label: 'Break-Even Price',
                                value: profit.breakEvenPrice
                                    .humanizedCurrency('USD'),
                              ),
                            ],
                          ),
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

  Widget _moneyField({
    required TextEditingController controller,
    required String label,
    required TextInputAction action,
  }) {
    return TextFormField(
      controller: controller,
      autocorrect: false,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      autofillHints: const [],
      textInputAction: action,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(labelText: label),
    );
  }
}

class _ProfitRow extends StatelessWidget {
  const _ProfitRow({
    required this.label,
    required this.value,
    this.highlight = false,
    this.positive = true,
  });

  final String label;
  final String value;
  final bool highlight;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(label, style: theme.textTheme.bodyMedium),
        const Spacer(),
        Text(
          value,
          style: (highlight
                  ? theme.textTheme.titleMedium
                  : theme.textTheme.bodyMedium)
              ?.copyWith(
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
                color: highlight
                    ? (positive ? Colors.greenAccent : Colors.redAccent)
                    : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}
