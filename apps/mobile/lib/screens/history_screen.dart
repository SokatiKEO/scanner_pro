import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scanner_core/scanner_core.dart';
import 'package:share_plus/share_plus.dart';

import '../services/pairing_client.dart';
import '../state/mobile_controller.dart';
import '../widgets/bottom_padding.dart';
import '../widgets/pro_paywall_sheet.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.controller});

  final MobileController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _exportHistory({required bool xlsx}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!widget.controller.entitlement.canExport) {
      await showProPaywallSheet(
        context,
        widget.controller,
        reason: 'Excel (.xlsx) & CSV scan log export is a Scanner Pro feature.',
      );
      return;
    }
    final dir = await getTemporaryDirectory();
    final ext = xlsx ? 'xlsx' : 'csv';
    final file = File('${dir.path}/scanner_pro_history.$ext');
    if (xlsx) {
      await file.writeAsBytes(widget.controller.exportHistoryXlsx());
    } else {
      await file.writeAsString(
        widget.controller.exportHistoryCsv(),
        encoding: utf8,
      );
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Scanner Pro Scan History',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final lang = Localizations.localeOf(context).languageCode;
    final isPaired = c.connectionState == PairingConnectionState.connected;

    final filtered = c.history.where((record) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return record.rawValue.toLowerCase().contains(q) ||
          record.formattedValue.toLowerCase().contains(q) ||
          record.format.label.toLowerCase().contains(q);
    }).toList();

    return PrimaryScrollController(
      controller: _scrollController,
      child: Scaffold(
        appBar: AppBar(
          title: Text('History (${c.history.length.humanizedCount()})'),
          actions: [
            IconButton(
              tooltip: 'Export .xlsx',
              onPressed: c.history.isEmpty
                  ? null
                  : () => _exportHistory(xlsx: true),
              icon: const Icon(Icons.table_chart_rounded),
            ),
            IconButton(
              tooltip: 'Clear History',
              onPressed: c.history.isEmpty ? null : c.clearHistory,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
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
                  labelText: 'Search scanned barcodes',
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
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('No scan history yet.'))
                  : Scrollbar(
                      controller: _scrollController,
                      child: ListView.separated(
                        controller: _scrollController,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          16,
                          BottomPadding.of(context, minimum: 24),
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final record = filtered[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              record.formattedValue.orPlaceholder(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${record.format.label} · ${record.timestamp.formattedDayOrDate(lang)} ${record.timestamp.formattedTime}',
                                ),
                                if (record.gs1Fields.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: record.gs1Fields.entries
                                          .map(
                                            (e) => Chip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text(
                                                '${e.key}: ${e.value}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Copy',
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: record.formattedValue,
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.copy_rounded, size: 18),
                                ),
                                if (isPaired)
                                  IconButton(
                                    tooltip: 'Resend to PC',
                                    onPressed: () =>
                                        c.resendScanToDesktop(record),
                                    icon: const Icon(Icons.send_rounded, size: 18),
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
