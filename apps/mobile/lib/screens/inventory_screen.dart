import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scanner_core/scanner_core.dart';
import 'package:share_plus/share_plus.dart';

import '../services/pairing_client.dart';
import '../state/mobile_controller.dart';
import '../widgets/bottom_padding.dart';
import '../widgets/pro_paywall_sheet.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key, required this.controller});

  final MobileController controller;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _createListDialog() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New Stock Count List'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          autocorrect: false,
          keyboardType: TextInputType.text,
          autofillHints: const [],
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(context).pop(v),
          decoration: const InputDecoration(
            labelText: 'List Name',
            hintText: 'e.g., Backroom Aisle B',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(ctrl.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.trim().isNotEmpty) {
      await widget.controller.createInventoryList(name);
    }
  }

  Future<void> _importExpected() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes ??
        (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return;
    final count = await widget.controller.importExpectedStockBytes(
      bytes: bytes,
      fileName: file.name,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? 'Imported ${count.humanizedCount()} expected items'
              : 'No valid Barcode column found',
        ),
      ),
    );
  }

  Future<void> _shareExport({
    required bool xlsx,
    ExportPreset preset = ExportPreset.standard,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!widget.controller.entitlement.canExport) {
      await showProPaywallSheet(
        context,
        widget.controller,
        reason:
            'Excel (.xlsx) & Shopify/Veeqo CSV export is a Scanner Pro feature.',
      );
      return;
    }
    final list = widget.controller.activeList;
    if (list == null) return;
    final dir = await getTemporaryDirectory();
    final safeName = list.name.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final ext = xlsx ? 'xlsx' : 'csv';
    final file = File('${dir.path}/$safeName.$ext');
    if (xlsx) {
      await file.writeAsBytes(widget.controller.exportActiveListXlsx());
    } else {
      await file.writeAsString(
        widget.controller.exportActiveListCsv(preset),
        encoding: utf8,
      );
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Scanner Pro Stock Count — ${list.name}',
      ),
    );
  }

  Future<void> _syncToDesktop() async {
    final ok = await widget.controller.syncActiveListToDesktop();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Stock list synced to Desktop Companion'
              : 'Connect to Desktop Companion in the Pair tab first',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final list = c.activeList;
    final isPaired = c.connectionState == PairingConnectionState.connected;

    return PrimaryScrollController(
      controller: _scrollController,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Inventory & Counts'),
          actions: [
            IconButton(
              tooltip: 'Sync to Paired Desktop',
              onPressed: isPaired ? _syncToDesktop : null,
              icon: const Icon(Icons.sync_rounded),
            ),
            IconButton(
              tooltip: 'New List',
              onPressed: _createListDialog,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: list?.id,
                      decoration: const InputDecoration(
                        labelText: 'Active Stock List',
                      ),
                      items: c.lists
                          .map(
                            (l) => DropdownMenuItem(
                              value: l.id,
                              child: Text(l.name.orPlaceholder()),
                            ),
                          )
                          .toList(),
                      onChanged: (id) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        if (id != null) c.selectList(id);
                      },
                    ),
                  ),
                ],
              ),
            ),
            // Edge-to-edge horizontal actions
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.upload_file_rounded, size: 18),
                    label: const Text('Import Expected'),
                    onPressed: _importExpected,
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.table_chart_rounded, size: 18),
                    label: const Text('Export .xlsx'),
                    onPressed: () => _shareExport(xlsx: true),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.shopping_bag_outlined, size: 18),
                    label: const Text('Shopify CSV'),
                    onPressed: () => _shareExport(
                      xlsx: false,
                      preset: ExportPreset.shopify,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: const Text('Veeqo CSV'),
                    onPressed: () => _shareExport(
                      xlsx: false,
                      preset: ExportPreset.veeqo,
                    ),
                  ),
                ],
              ),
            ),
            if (list != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 76,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _KpiChip(
                      label: 'Counted',
                      value: list.totalCounted.humanizedCount(),
                      color: Colors.cyanAccent,
                    ),
                    const SizedBox(width: 8),
                    _KpiChip(
                      label: 'Expected',
                      value: list.totalExpected.humanizedCount(),
                      color: Colors.blueGrey.shade200,
                    ),
                    const SizedBox(width: 8),
                    _KpiChip(
                      label: 'Variance',
                      value:
                          '${list.totalVariance > 0 ? '+' : ''}${list.totalVariance.humanizedCount()}',
                      color: list.totalVariance == 0
                          ? Colors.greenAccent
                          : list.totalVariance < 0
                          ? Colors.redAccent
                          : Colors.amberAccent,
                    ),
                    const SizedBox(width: 8),
                    _KpiChip(
                      label: 'Valuation',
                      value: list.totalValuation.humanizedCurrency(
                        list.currencyCode,
                      ),
                      color: Colors.tealAccent,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: list == null || list.items.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Switch Scan target to "Count into Stock List" or import an expected-stock sheet to begin counting.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : Scrollbar(
                      controller: _scrollController,
                      child: ListView.separated(
                        controller: _scrollController,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          16,
                          BottomPadding.of(context, minimum: 24),
                        ),
                        itemCount: list.sortedItems.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = list.sortedItems[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              item.productName.isUsable
                                  ? item.productName
                                  : item.barcode.orPlaceholder(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${item.barcode.orPlaceholder()}'
                              '${item.hasExpected ? ' · ${item.varianceStatus.label} (${item.variance > 0 ? '+' : ''}${item.variance})' : ''}',
                              style: const TextStyle(
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  onPressed: () =>
                                      c.adjustItemQty(item.barcode, -1),
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                  ),
                                ),
                                SizedBox(
                                  width: 44,
                                  child: Text(
                                    item.hasExpected
                                        ? '${item.countedQty}/${item.expectedQty}'
                                        : item.countedQty.humanizedCount(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      c.adjustItemQty(item.barcode, 1),
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiChip extends StatelessWidget {
  const _KpiChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 130,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
