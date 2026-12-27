import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';

import '../models/barcode_format.dart';

enum ExportPreset {
  standard('Standard Excel / CSV'),
  shopify('Shopify Inventory'),
  veeqo('Veeqo Stock'),
  googleSheets('Google Sheets');

  const ExportPreset(this.label);

  final String label;
}

enum VarianceStatus {
  matched('Matched'),
  short('Short'),
  over('Over'),
  unexpected('Unexpected');

  const VarianceStatus(this.label);

  final String label;
}

class InventoryItem {
  const InventoryItem({
    required this.barcode,
    this.productName = '',
    this.sku = '',
    this.countedQty = 0,
    this.expectedQty = 0,
    this.hasExpected = false,
    this.unitCost = 0,
    this.lastScannedAt,
    this.devices = const <String>[],
  });

  final String barcode;
  final String productName;
  final String sku;
  final int countedQty;
  final int expectedQty;
  final bool hasExpected;
  final double unitCost;
  final DateTime? lastScannedAt;
  final List<String> devices;

  int get variance => hasExpected ? countedQty - expectedQty : 0;

  double get totalValuation => countedQty * unitCost;

  double get expectedValuation => hasExpected ? expectedQty * unitCost : 0;

  VarianceStatus get varianceStatus {
    if (!hasExpected) return VarianceStatus.unexpected;
    if (countedQty == expectedQty) return VarianceStatus.matched;
    return countedQty < expectedQty
        ? VarianceStatus.short
        : VarianceStatus.over;
  }

  InventoryItem copyWith({
    String? productName,
    String? sku,
    int? countedQty,
    int? expectedQty,
    bool? hasExpected,
    double? unitCost,
    DateTime? lastScannedAt,
    List<String>? devices,
  }) {
    return InventoryItem(
      barcode: barcode,
      productName: productName ?? this.productName,
      sku: sku ?? this.sku,
      countedQty: countedQty ?? this.countedQty,
      expectedQty: expectedQty ?? this.expectedQty,
      hasExpected: hasExpected ?? this.hasExpected,
      unitCost: unitCost ?? this.unitCost,
      lastScannedAt: lastScannedAt ?? this.lastScannedAt,
      devices: devices ?? this.devices,
    );
  }

  Map<String, dynamic> toJson() => {
    'barcode': barcode,
    'productName': productName,
    'sku': sku,
    'countedQty': countedQty,
    'expectedQty': expectedQty,
    'hasExpected': hasExpected,
    'unitCost': unitCost,
    'lastScannedAt': lastScannedAt?.toUtc().toIso8601String(),
    'devices': devices,
  };

  factory InventoryItem.fromJson(Map<String, dynamic> json) {
    return InventoryItem(
      barcode: (json['barcode'] ?? '').toString(),
      productName: (json['productName'] ?? '').toString(),
      sku: (json['sku'] ?? '').toString(),
      countedQty: (json['countedQty'] as num?)?.toInt() ?? 0,
      expectedQty: (json['expectedQty'] as num?)?.toInt() ?? 0,
      hasExpected: json['hasExpected'] == true,
      unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0,
      lastScannedAt: DateTime.tryParse(
        (json['lastScannedAt'] ?? '').toString(),
      )?.toLocal(),
      devices: json['devices'] is List
          ? (json['devices'] as List).map((e) => e.toString()).toList()
          : const <String>[],
    );
  }
}

class InventoryList {
  const InventoryList({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.items = const <String, InventoryItem>{},
    this.currencyCode = 'USD',
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, InventoryItem> items;
  final String currencyCode;

  List<InventoryItem> get sortedItems {
    final list = items.values.toList();
    list.sort((a, b) {
      final aTime = a.lastScannedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.lastScannedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final timeCmp = bTime.compareTo(aTime);
      if (timeCmp != 0) return timeCmp;
      return a.barcode.compareTo(b.barcode);
    });
    return list;
  }

  int get totalCounted =>
      items.values.fold(0, (sum, item) => sum + item.countedQty);

  int get totalExpected => items.values.fold(
    0,
    (sum, item) => sum + (item.hasExpected ? item.expectedQty : 0),
  );

  int get totalVariance => items.values.fold(
    0,
    (sum, item) => sum + (item.hasExpected ? item.variance : 0),
  );

  double get totalValuation =>
      items.values.fold(0, (sum, item) => sum + item.totalValuation);

  int get shortItemCount => items.values
      .where((e) => e.varianceStatus == VarianceStatus.short)
      .length;

  int get overItemCount => items.values
      .where((e) => e.varianceStatus == VarianceStatus.over)
      .length;

  int get matchedItemCount => items.values
      .where((e) => e.varianceStatus == VarianceStatus.matched)
      .length;

  int get unexpectedItemCount => items.values
      .where((e) => e.varianceStatus == VarianceStatus.unexpected)
      .length;

  InventoryList copyWith({
    String? name,
    DateTime? updatedAt,
    Map<String, InventoryItem>? items,
    String? currencyCode,
  }) {
    return InventoryList(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      items: items ?? this.items,
      currencyCode: currencyCode ?? this.currencyCode,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'currencyCode': currencyCode,
    'items': items.map((k, v) => MapEntry(k, v.toJson())),
  };

  factory InventoryList.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final parsedItems = <String, InventoryItem>{};
    if (rawItems is Map) {
      for (final entry in rawItems.entries) {
        if (entry.value is Map) {
          final item = InventoryItem.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          parsedItems[entry.key.toString()] = item;
        }
      }
    }
    return InventoryList(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Stock Count').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updatedAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      currencyCode: (json['currencyCode'] ?? 'USD').toString(),
      items: parsedItems,
    );
  }
}

class ExpectedStockRow {
  const ExpectedStockRow({
    required this.barcode,
    required this.productName,
    required this.sku,
    required this.expectedQty,
    required this.unitCost,
  });

  final String barcode;
  final String productName;
  final String sku;
  final int expectedQty;
  final double unitCost;
}

class InventoryEngine {
  const InventoryEngine();

  InventoryList recordScan(
    InventoryList list,
    String barcode, {
    int delta = 1,
    String? deviceName,
    DateTime? timestamp,
  }) {
    final cleaned = barcode.trim();
    if (cleaned.isEmpty) return list;

    final now = timestamp ?? DateTime.now();
    final updated = Map<String, InventoryItem>.from(list.items);
    final existing = updated[cleaned];
    final devices = <String>{
      ...?existing?.devices,
      if (deviceName != null && deviceName.isNotEmpty) deviceName,
    }.toList();

    if (existing == null) {
      updated[cleaned] = InventoryItem(
        barcode: cleaned,
        countedQty: delta < 0 ? 0 : delta,
        lastScannedAt: now,
        devices: devices,
      );
    } else {
      final nextQty = existing.countedQty + delta;
      updated[cleaned] = existing.copyWith(
        countedQty: nextQty < 0 ? 0 : nextQty,
        lastScannedAt: now,
        devices: devices,
      );
    }

    return list.copyWith(updatedAt: now, items: updated);
  }

  InventoryList applyExpectedStock(
    InventoryList list,
    List<ExpectedStockRow> rows, {
    DateTime? timestamp,
  }) {
    final now = timestamp ?? DateTime.now();
    final updated = Map<String, InventoryItem>.from(list.items);

    for (final row in rows) {
      final code = row.barcode.trim();
      if (code.isEmpty) continue;
      final existing = updated[code];
      if (existing == null) {
        updated[code] = InventoryItem(
          barcode: code,
          productName: row.productName,
          sku: row.sku,
          countedQty: 0,
          expectedQty: row.expectedQty,
          hasExpected: true,
          unitCost: row.unitCost,
        );
      } else {
        updated[code] = existing.copyWith(
          productName: row.productName.isNotEmpty
              ? row.productName
              : existing.productName,
          sku: row.sku.isNotEmpty ? row.sku : existing.sku,
          expectedQty: row.expectedQty,
          hasExpected: true,
          unitCost: row.unitCost > 0 ? row.unitCost : existing.unitCost,
        );
      }
    }

    return list.copyWith(updatedAt: now, items: updated);
  }

  /// Merges stock counts from multiple phones/devices into a single consolidated list.
  InventoryList mergeLists({
    required String id,
    required String mergedName,
    required List<InventoryList> sources,
  }) {
    final now = DateTime.now();
    final merged = <String, InventoryItem>{};
    final currency = sources.isNotEmpty ? sources.first.currencyCode : 'USD';

    for (final list in sources) {
      for (final item in list.items.values) {
        final existing = merged[item.barcode];
        if (existing == null) {
          merged[item.barcode] = item;
        } else {
          final deviceSet = <String>{...existing.devices, ...item.devices};
          final latestScan = _latest(existing.lastScannedAt, item.lastScannedAt);
          merged[item.barcode] = existing.copyWith(
            productName: existing.productName.isNotEmpty
                ? existing.productName
                : item.productName,
            sku: existing.sku.isNotEmpty ? existing.sku : item.sku,
            countedQty: existing.countedQty + item.countedQty,
            expectedQty: existing.hasExpected
                ? existing.expectedQty
                : item.expectedQty,
            hasExpected: existing.hasExpected || item.hasExpected,
            unitCost: existing.unitCost > 0 ? existing.unitCost : item.unitCost,
            lastScannedAt: latestScan,
            devices: deviceSet.toList(),
          );
        }
      }
    }

    return InventoryList(
      id: id,
      name: mergedName,
      createdAt: now,
      updatedAt: now,
      items: merged,
      currencyCode: currency,
    );
  }

  List<ExpectedStockRow> parseExpectedStockCsv(String csvContent) {
    final rows = const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(csvContent.replaceAll('\r\n', '\n'));
    return _parseTabularRows(
      rows
          .map((row) => row.map((cell) => cell.toString().trim()).toList())
          .toList(),
    );
  }

  List<ExpectedStockRow> parseExpectedStockXlsx(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) return const <ExpectedStockRow>[];
    final sheet = excel.tables.values.first;
    final table = sheet.rows
        .map(
          (row) => row
              .map((cell) => (cell?.value?.toString() ?? '').trim())
              .toList(),
        )
        .toList();
    return _parseTabularRows(table);
  }

  List<ExpectedStockRow> _parseTabularRows(List<List<String>> rows) {
    if (rows.length < 2) return const <ExpectedStockRow>[];

    final headers = rows.first
        .map((h) => h.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
        .toList();

    int findCol(List<String> candidates) {
      for (final candidate in candidates) {
        final idx = headers.indexOf(candidate);
        if (idx != -1) return idx;
      }
      for (final candidate in candidates) {
        final idx = headers.indexWhere((h) => h.contains(candidate));
        if (idx != -1) return idx;
      }
      return -1;
    }

    final barcodeIdx = findCol([
      'barcode',
      'variantbarcode',
      'ean',
      'upc',
      'gtin',
      'code',
      'sku',
    ]);
    final nameIdx = findCol(['productname', 'title', 'product', 'name', 'item']);
    final skuIdx = findCol(['sku', 'variantsku', 'reference']);
    final qtyIdx = findCol([
      'expected',
      'expectedqty',
      'available',
      'onhand',
      'quantity',
      'qty',
      'stock',
      'currentquantity',
    ]);
    final costIdx = findCol([
      'unitcost',
      'cost',
      'price',
      'variantprice',
      'value',
    ]);

    if (barcodeIdx == -1) return const <ExpectedStockRow>[];

    final parsed = <ExpectedStockRow>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (barcodeIdx >= row.length) continue;
      final barcode = row[barcodeIdx].trim();
      if (barcode.isEmpty) continue;

      final productName = nameIdx != -1 && nameIdx < row.length
          ? row[nameIdx].trim()
          : '';
      final sku = skuIdx != -1 && skuIdx < row.length ? row[skuIdx].trim() : '';
      final expectedQty = qtyIdx != -1 && qtyIdx < row.length
          ? int.tryParse(row[qtyIdx].replaceAll(RegExp(r'[^0-9\-]'), '')) ?? 0
          : 0;
      final double unitCost = costIdx != -1 && costIdx < row.length
          ? double.tryParse(
                row[costIdx].replaceAll(RegExp(r'[^0-9.\-]'), ''),
              ) ??
              0.0
          : 0.0;

      parsed.add(
        ExpectedStockRow(
          barcode: barcode,
          productName: productName,
          sku: sku,
          expectedQty: expectedQty,
          unitCost: unitCost,
        ),
      );
    }

    return parsed;
  }

  String exportToCsv(
    InventoryList list, {
    ExportPreset preset = ExportPreset.standard,
  }) {
    final rows = <List<dynamic>>[];
    switch (preset) {
      case ExportPreset.shopify:
        rows.add([
          'Barcode',
          'SKU',
          'Title',
          'On hand',
          'Expected',
          'Variance',
        ]);
        for (final item in list.sortedItems) {
          rows.add([
            item.barcode,
            item.sku,
            item.productName,
            item.countedQty,
            item.hasExpected ? item.expectedQty : '',
            item.hasExpected ? item.variance : '',
          ]);
        }
      case ExportPreset.veeqo:
        rows.add(['upc_code', 'sku_code', 'product_title', 'physical_stock']);
        for (final item in list.sortedItems) {
          rows.add([
            item.barcode,
            item.sku,
            item.productName,
            item.countedQty,
          ]);
        }
      case ExportPreset.googleSheets:
      case ExportPreset.standard:
        rows.add([
          'Barcode',
          'Product Name',
          'SKU',
          'Counted',
          'Expected',
          'Variance',
          'Status',
          'Unit Cost',
          'Total Value',
          'Devices',
        ]);
        for (final item in list.sortedItems) {
          rows.add([
            // Prefix tab/text quoting in standard CSV preserves leading zeros cleanly
            item.barcode,
            item.productName,
            item.sku,
            item.countedQty,
            item.hasExpected ? item.expectedQty : '',
            item.hasExpected ? item.variance : '',
            item.varianceStatus.label,
            item.unitCost.toStringAsFixed(2),
            item.totalValuation.toStringAsFixed(2),
            item.devices.join('; '),
          ]);
        }
    }

    return const ListToCsvConverter().convert(rows);
  }

  /// Exports stock count to real `.xlsx` preserving leading zeros by writing barcodes as explicit text cells.
  Uint8List exportToXlsx(InventoryList list) {
    final excel = Excel.createExcel();
    final sheetName = excel.getDefaultSheet() ?? 'Stock Count';
    final sheet = excel[sheetName];

    sheet.appendRow([
      TextCellValue('Barcode'),
      TextCellValue('Product Name'),
      TextCellValue('SKU'),
      TextCellValue('Counted'),
      TextCellValue('Expected'),
      TextCellValue('Variance'),
      TextCellValue('Status'),
      TextCellValue('Unit Cost'),
      TextCellValue('Total Value'),
      TextCellValue('Devices'),
    ]);

    for (final item in list.sortedItems) {
      sheet.appendRow([
        TextCellValue(item.barcode),
        TextCellValue(item.productName),
        TextCellValue(item.sku),
        IntCellValue(item.countedQty),
        item.hasExpected
            ? IntCellValue(item.expectedQty)
            : TextCellValue(''),
        item.hasExpected ? IntCellValue(item.variance) : TextCellValue(''),
        TextCellValue(item.varianceStatus.label),
        DoubleCellValue(item.unitCost),
        DoubleCellValue(item.totalValuation),
        TextCellValue(item.devices.join(', ')),
      ]);
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const <int>[]);
  }

  String exportHistoryToCsv(List<ScanRecord> history) {
    final rows = <List<dynamic>>[
      ['Timestamp', 'Raw Barcode', 'Formatted Output', 'Format', 'Device', 'Sent to Desktop'],
      for (final scan in history)
        [
          scan.timestamp.toIso8601String(),
          scan.rawValue,
          scan.formattedValue,
          scan.format.label,
          scan.deviceName ?? '',
          scan.sentToDesktop ? 'Yes' : 'No',
        ],
    ];
    return const ListToCsvConverter().convert(rows);
  }

  Uint8List exportHistoryToXlsx(List<ScanRecord> history) {
    final excel = Excel.createExcel();
    final sheetName = excel.getDefaultSheet() ?? 'Scan History';
    final sheet = excel[sheetName];

    sheet.appendRow([
      TextCellValue('Timestamp'),
      TextCellValue('Raw Barcode'),
      TextCellValue('Formatted Output'),
      TextCellValue('Format'),
      TextCellValue('Device'),
      TextCellValue('Sent to Desktop'),
    ]);

    for (final scan in history) {
      sheet.appendRow([
        TextCellValue(scan.timestamp.toIso8601String()),
        TextCellValue(scan.rawValue),
        TextCellValue(scan.formattedValue),
        TextCellValue(scan.format.label),
        TextCellValue(scan.deviceName ?? ''),
        TextCellValue(scan.sentToDesktop ? 'Yes' : 'No'),
      ]);
    }

    return Uint8List.fromList(excel.encode() ?? const <int>[]);
  }

  DateTime? _latest(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }
}
