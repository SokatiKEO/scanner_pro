import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../state/mobile_controller.dart';
import 'bottom_padding.dart';

Future<void> showProPaywallSheet(
  BuildContext context,
  MobileController controller, {
  String? reason,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _ProPaywallSheet(
      controller: controller,
      reason: reason,
    ),
  );
}

class _ProPaywallSheet extends StatefulWidget {
  const _ProPaywallSheet({
    required this.controller,
    this.reason,
  });

  final MobileController controller;
  final String? reason;

  @override
  State<_ProPaywallSheet> createState() => _ProPaywallSheetState();
}

class _ProPaywallSheetState extends State<_ProPaywallSheet> {
  final ScrollController _scrollController = ScrollController();
  bool _busy = false;
  String? _feedback;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _buyPackage(Package pkg) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    final res = await widget.controller.purchaseProPackage(pkg);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _feedback = res.message;
    });
    if (res.isPro) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    final res = await widget.controller.restoreProPurchases();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _feedback = res.message;
    });
    if (res.isPro) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final ent = c.entitlement;
    final theme = Theme.of(context);
    final packages = c.availableProPackages;

    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          BottomPadding.of(context, minimum: 24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.workspace_premium_rounded,
                  color: theme.colorScheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Unlock Scanner Pro',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        ent.isEffectivePro
                            ? 'Pro is active on this device & paired PCs'
                            : '${ent.remainingToday} of ${ent.effectiveDailyCap} free scans left today',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.reason != null && widget.reason!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(
                    alpha: 0.35,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(widget.reason!),
              ),
            ],
            const SizedBox(height: 16),
            _benefitRow(Icons.all_inclusive_rounded, 'Unlimited daily scans (Mobile, Keyboard & PC)'),
            _benefitRow(Icons.block_rounded, '100% Ad-Free (no launch video or banners)'),
            _benefitRow(Icons.burst_mode_rounded, 'Batch / Continuous rapid scanning'),
            _benefitRow(Icons.auto_fix_high_rounded, 'Prefix, Suffix, Templates & GS1 AI parsing'),
            _benefitRow(Icons.table_chart_rounded, 'Excel (.xlsx) & CSV export preserving leading zeros'),
            _benefitRow(Icons.computer_rounded, 'Auto-unlocks Scanner Pro PC Agent over Wi-Fi'),
            const SizedBox(height: 16),
            if (packages.isNotEmpty)
              ...packages.map((pkg) {
                final isLifetime = pkg.packageType == PackageType.lifetime;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 16,
                      ),
                    ),
                    onPressed: _busy ? null : () => _buyPackage(pkg),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isLifetime
                              ? 'Pro Lifetime (Best Value)'
                              : pkg.storeProduct.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          pkg.storeProduct.priceString,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              })
            else ...[
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => setState(
                          () => _feedback =
                              'Add your RevenueCat Android API key in monetization_config.dart to enable live Play Store checkout.',
                        ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text(
                  'Unlock Pro Lifetime — \$14.99 (One-Time)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => setState(
                          () => _feedback =
                              'Add your RevenueCat Android API key in monetization_config.dart to enable live Play Store checkout.',
                        ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('Or Subscribe — \$3.99 / month'),
              ),
            ],
            if (_feedback != null) ...[
              const SizedBox(height: 10),
              Text(
                _feedback!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.secondary,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : _restore,
              child: const Text('Restore Purchases'),
            ),
            if (kDebugMode) ...[
              const Divider(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Debug: Simulate Pro Unlocked'),
                subtitle: const Text(
                  'Testing only — automatically stripped in release builds',
                ),
                value: ent.isEffectivePro,
                onChanged: (v) async {
                  await c.setDebugProOverride(v);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _benefitRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.cyanAccent),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
