enum ScannerBarcodeFormat {
  ean13('EAN-13', '1D Retail'),
  ean8('EAN-8', '1D Retail'),
  upcA('UPC-A', '1D Retail'),
  upcE('UPC-E', '1D Retail'),
  isbn('ISBN', '1D Retail'),
  code128('Code 128', '1D Logistics'),
  code39('Code 39', '1D Logistics'),
  code93('Code 93', '1D Logistics'),
  codabar('Codabar', '1D Logistics'),
  itf('ITF', '1D Logistics'),
  qrCode('QR Code', '2D'),
  dataMatrix('Data Matrix', '2D'),
  pdf417('PDF417', '2D'),
  aztec('Aztec', '2D'),
  gs1('GS1', 'GS1'),
  unknown('Unknown', 'Other');

  const ScannerBarcodeFormat(this.label, this.category);

  final String label;
  final String category;

  static ScannerBarcodeFormat fromName(String? value) {
    if (value == null || value.isEmpty) return ScannerBarcodeFormat.unknown;
    final normalized = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final format in ScannerBarcodeFormat.values) {
      final candidate = format.name.toLowerCase();
      final labelNorm = format.label.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]'),
        '',
      );
      if (normalized == candidate || normalized == labelNorm) {
        return format;
      }
    }
    return ScannerBarcodeFormat.unknown;
  }
}

class ScanRecord {
  const ScanRecord({
    required this.id,
    required this.rawValue,
    required this.formattedValue,
    required this.format,
    required this.timestamp,
    this.deviceName,
    this.sentToDesktop = false,
    this.postActionName = 'enter',
    this.gs1Fields = const <String, String>{},
  });

  final String id;
  final String rawValue;
  final String formattedValue;
  final ScannerBarcodeFormat format;
  final DateTime timestamp;
  final String? deviceName;
  final bool sentToDesktop;
  final String postActionName;
  final Map<String, String> gs1Fields;

  ScanRecord copyWith({
    bool? sentToDesktop,
    String? deviceName,
  }) {
    return ScanRecord(
      id: id,
      rawValue: rawValue,
      formattedValue: formattedValue,
      format: format,
      timestamp: timestamp,
      deviceName: deviceName ?? this.deviceName,
      sentToDesktop: sentToDesktop ?? this.sentToDesktop,
      postActionName: postActionName,
      gs1Fields: gs1Fields,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'rawValue': rawValue,
    'formattedValue': formattedValue,
    'format': format.name,
    'timestamp': timestamp.toUtc().toIso8601String(),
    'deviceName': deviceName,
    'sentToDesktop': sentToDesktop,
    'postActionName': postActionName,
    'gs1Fields': gs1Fields,
  };

  factory ScanRecord.fromJson(Map<String, dynamic> json) {
    return ScanRecord(
      id: (json['id'] ?? '').toString(),
      rawValue: (json['rawValue'] ?? '').toString(),
      formattedValue: (json['formattedValue'] ?? json['rawValue'] ?? '')
          .toString(),
      format: ScannerBarcodeFormat.fromName(json['format']?.toString()),
      timestamp:
          DateTime.tryParse((json['timestamp'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      deviceName: json['deviceName']?.toString(),
      sentToDesktop: json['sentToDesktop'] == true,
      postActionName: (json['postActionName'] ?? 'enter').toString(),
      gs1Fields: json['gs1Fields'] is Map
          ? Map<String, String>.from(
              (json['gs1Fields'] as Map).map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              ),
            )
          : const <String, String>{},
    );
  }
}
