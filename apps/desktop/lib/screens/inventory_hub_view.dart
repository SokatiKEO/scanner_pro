import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:scanner_core/scanner_core.dart';

import '../state/desktop_controller.dart';
import '../widgets/bottom_padding.dart';

class InventoryHubView extends StatefulWidget {
  const InventoryHubView({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<InventoryHubView> createState() => _InventoryHubViewState();
}

class _InventoryHubViewState extends State<InventoryHubView> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _showNewListDialog() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final nameController = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New Stock Count List'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          autocorrect: false,
          keyboardType: TextInputType.text,
          autofillHints: const [],
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(context).pop(v),
          decoration: const InputDecoration(
            labelText: 'List Name',
            hintText: 'e.g., Storefront Audit Q4',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(nameController.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (created != null && created.trim().isNotEmpty) {
      await widget.controller.createInventoryList(created);
    }
  }

  Future<void> _importExpectedStock() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Expected Stock (Shopify, Square, Veeqo, Excel/CSV)',
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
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
              ? 'Imported ${count.humanizedCount()} expected SKUs for variance matching'
              : 'No valid Barcode column found in file',
        ),
      ),
    );
  }

  Future<void> _showMergeDialog() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final lists = widget.controller.lists;
    if (lists.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Need at least 2 stock lists to merge multi-device counts'),
        ),
      );
      return;
    }

    final selectedIds = <String>{lists[0].id, lists[1].id};
    final nameController = TextEditingController(text: 'Merged Team Count');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Merge Multi-Device Counts'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autocorrect: false,
                  keyboardType: TextInputType.text,
                  autofillHints: const [],
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Merged List Name',
                  ),
                ),
                const SizedBox(height: 12),
                ...lists.map((list) {
                  return CheckboxListTile(
                    value: selectedIds.contains(list.id),
                    title: Text(list.name.orPlaceholder()),
                    subtitle: Text(
                      '${list.totalCounted.humanizedCount()} units · ${list.items.length.humanizedCount()} SKUs',
                    ),
                    onChanged: (checked) {
                      setModalState(() {
                        if (checked == true) {
                          selectedIds.add(list.id);
                        } else {
                          selectedIds.remove(list.id);
                        }
                      });
                    },
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selectedIds.length >= 2
                  ? () => Navigator.of(context).pop(true)
                  : null,
              child: const Text('Merge'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await widget.controller.mergeSelectedLists(
        nameController.text,
        selectedIds.toList(),
      );
    }
    nameController.dispose();
  }

  Future<void> _exportList({
    required bool xlsx,
    ExportPreset preset = ExportPreset.standard,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final list = widget.controller.activeList;
    if (list == null) return;
    final ext = xlsx ? 'xlsx' : 'csv';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Export Inventory Count',
      fileName: '${list.name.replaceAll(' ', '_')}.$ext',
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (path == null) return;
    final file = File(path);
    if (xlsx) {
      await file.writeAsBytes(widget.controller.exportActiveListXlsx());
    } else {
      await file.writeAsString(
        widget.controller.exportActiveListCsv(preset),
        encoding: utf8,
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved export to $path')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final list = c.activeList;
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  initialValue: list?.id,
                  decoration: const InputDecoration(
                    labelText: 'Active Inventory List',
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
              FilledButton.tonalIcon(
                onPressed: _showNewListDialog,
                icon: const Icon(Icons.add_rounded),
                label: const Text('New List'),
              ),
              OutlinedButton.icon(
                onPressed: _importExpectedStock,
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('Import Expected'),
              ),
              OutlinedButton.icon(
                onPressed: _showMergeDialog,
                icon: const Icon(Icons.merge_type_rounded),
                label: const Text('Merge Counts'),
              ),
              FilledButton.icon(
                onPressed: list == null ? null : () => _exportList(xlsx: true),
                icon: const Icon(Icons.table_chart_rounded),
                label: const Text('Export .xlsx'),
              ),
              PopupMenuButton<ExportPreset>(
                tooltip: 'Export CSV preset',
                onSelected: (preset) => _exportList(xlsx: false, preset: preset),
                itemBuilder: (context) => ExportPreset.values
                    .map(
                      (p) => PopupMenuItem(
                        value: p,
                        child: Text('CSV: ${p.label}'),
                      ),
                    )
                    .toList(),
                child: const IgnorePointer(
                  child: OutlinedButton(
                    onPressed: null,
                    child: Text('CSV Presets ▾'),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (list != null)
          SizedBox(
            height: 82,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              children: [
                _SummaryPill(
                  label: 'Counted Units',
                  value: list.totalCounted.humanizedCount(),
                  color: Colors.cyanAccent,
                ),
                const SizedBox(width: 10),
                _SummaryPill(
                  label: 'Expected Units',
                  value: list.totalExpected.humanizedCount(),
                  color: Colors.blueGrey.shade200,
                ),
                const SizedBox(width: 10),
                _SummaryPill(
                  label: 'Net Variance',
                  value:
                      '${list.totalVariance > 0 ? '+' : ''}${list.totalVariance.humanizedCount()}',
                  color: list.totalVariance == 0
                      ? Colors.greenAccent
                      : list.totalVariance < 0
                      ? Colors.redAccent
                      : Colors.amberAccent,
                ),
                const SizedBox(width: 10),
                _SummaryPill(
                  label: 'Short / Over',
                  value:
                      '${list.shortItemCount.humanizedCount()} / ${list.overItemCount.humanizedCount()}',
                  color: Colors.orangeAccent,
                ),
                const SizedBox(width: 10),
                _SummaryPill(
                  label: 'Stock Valuation',
                  value: list.totalValuation.humanizedCurrency(list.currencyCode),
                  color: Colors.tealAccent,
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Expanded(
          child: list == null || list.items.isEmpty
              ? const Center(
                  child: Text(
                    'No counted items yet. Sync counts from paired phones or import an expected-stock sheet.',
                  ),
                )
              : Scrollbar(
                  controller: _scrollController,
                  child: ListView.separated(
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(
                      24,
                      4,
                      24,
                      BottomPadding.of(context, minimum: 24),
                    ),
                    itemCount: list.sortedItems.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = list.sortedItems[index];
                      final badgeColor = switch (item.varianceStatus) {
                        VarianceStatus.matched => Colors.greenAccent,
                        VarianceStatus.short => Colors.redAccent,
                        VarianceStatus.over => Colors.amberAccent,
                        VarianceStatus.unexpected => Colors.cyanAccent,
                      };
                      return ListTile(
                        title: Row(
                          children: [
                            SelectableText(
                              item.barcode.orPlaceholder(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (item.productName.isUsable)
                              Expanded(
                                child: Text(
                                  item.productName,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          'SKU: ${item.sku.orPlaceholder()} · Cost: ${item.unitCost.humanizedCurrency(list.currencyCode)} · Value: ${item.totalValuation.humanizedCurrency(list.currencyCode)}'
                          '${item.devices.isNotEmpty ? ' · Devices: ${item.devices.join(', ')}' : ''}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                item.hasExpected
                                    ? '${item.varianceStatus.label} (${item.variance > 0 ? '+' : ''}${item.variance})'
                                    : 'Counted',
                                style: TextStyle(
                                  color: badgeColor,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            IconButton(
                              onPressed: () => c.adjustItemQty(item.barcode, -1),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            SizedBox(
                              width: 54,
                              child: Text(
                                item.hasExpected
                                    ? '${item.countedQty}/${item.expectedQty}'
                                    : item.countedQty.humanizedCount(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => c.adjustItemQty(item.barcode, 1),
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
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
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
      width: 168,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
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
