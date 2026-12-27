import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scanner_core/scanner_core.dart';

import '../state/desktop_controller.dart';
import '../widgets/bottom_padding.dart';

class DesktopHistoryView extends StatefulWidget {
  const DesktopHistoryView({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<DesktopHistoryView> createState() => _DesktopHistoryViewState();
}

class _DesktopHistoryViewState extends State<DesktopHistoryView> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _exportFile({required bool xlsx}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final ext = xlsx ? 'xlsx' : 'csv';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Export Scan History',
      fileName: 'scanner_pro_history.$ext',
      allowedExtensions: [ext],
      type: FileType.custom,
    );
    if (path == null) return;
    final file = File(path);
    if (xlsx) {
      await file.writeAsBytes(widget.controller.exportHistoryXlsx());
    } else {
      await file.writeAsString(widget.controller.exportHistoryCsv(), encoding: utf8);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Exported history to $path')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final lang = Localizations.localeOf(context).languageCode;
    final filtered = c.history.where((record) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return record.rawValue.toLowerCase().contains(q) ||
          record.formattedValue.toLowerCase().contains(q) ||
          record.format.label.toLowerCase().contains(q) ||
          (record.deviceName ?? '').toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  autocorrect: false,
                  keyboardType: TextInputType.text,
                  autofillHints: const [],
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  onSubmitted: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    labelText: 'Search history by barcode, format, or device',
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.clear_rounded),
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.tonalIcon(
                onPressed: c.history.isEmpty ? null : () => _exportFile(xlsx: true),
                icon: const Icon(Icons.table_view_rounded),
                label: const Text('Export .xlsx'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: c.history.isEmpty ? null : () => _exportFile(xlsx: false),
                icon: const Icon(Icons.download_rounded),
                label: const Text('CSV'),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Clear history',
                onPressed: c.history.isEmpty ? null : c.clearHistory,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No matching scans in history.'))
              : Scrollbar(
                  controller: _scrollController,
                  child: ListView.separated(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      24,
                      8,
                      24,
                      BottomPadding.of(context, minimum: 24),
                    ),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final record = filtered[index];
                      return ListTile(
                        title: SelectableText(
                          record.formattedValue.orPlaceholder(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        subtitle: Text(
                          '${record.format.label} · ${record.deviceName.orPlaceholder()} · ${record.timestamp.formattedDateTime(lang)}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Copy',
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: record.formattedValue),
                                );
                              },
                              icon: const Icon(Icons.copy_rounded, size: 18),
                            ),
                            IconButton(
                              tooltip: 'Re-type to active window',
                              onPressed: () => c.retypeRecord(record),
                              icon: const Icon(Icons.keyboard_return_rounded),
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
