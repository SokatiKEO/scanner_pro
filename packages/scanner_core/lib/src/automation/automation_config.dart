import 'package:intl/intl.dart';

import '../models/barcode_format.dart';

enum PostScanAction {
  none('None', ''),
  enter('Auto Enter', '\n'),
  tab('Auto Tab', '\t'),
  tabThenEnter('Tab + Enter', '\t\n');

  const PostScanAction(this.label, this.controlSuffix);

  final String label;
  final String controlSuffix;

  static PostScanAction fromName(String? value) {
    return PostScanAction.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PostScanAction.enter,
    );
  }
}

enum ScanMode {
  single('Single Scan'),
  continuous('Batch / Continuous');

  const ScanMode(this.label);

  final String label;
}

class AutomationConfig {
  const AutomationConfig({
    this.prefix = '',
    this.suffix = '',
    this.template = '{code}',
    this.postScanAction = PostScanAction.enter,
    this.scanMode = ScanMode.single,
    this.centrePickEnabled = true,
    this.duplicateGuardEnabled = true,
    this.duplicateGuardWindowMs = 2500,
    this.continuousCooldownMs = 900,
    this.parseGs1 = true,
    this.keystrokeDelayMs = 8,
    this.beepEnabled = true,
    this.vibrateEnabled = true,
  });

  final String prefix;
  final String suffix;
  final String template;
  final PostScanAction postScanAction;
  final ScanMode scanMode;
  final bool centrePickEnabled;
  final bool duplicateGuardEnabled;
  final int duplicateGuardWindowMs;
  final int continuousCooldownMs;
  final bool parseGs1;
  final int keystrokeDelayMs;
  final bool beepEnabled;
  final bool vibrateEnabled;

  AutomationConfig copyWith({
    String? prefix,
    String? suffix,
    String? template,
    PostScanAction? postScanAction,
    ScanMode? scanMode,
    bool? centrePickEnabled,
    bool? duplicateGuardEnabled,
    int? duplicateGuardWindowMs,
    int? continuousCooldownMs,
    bool? parseGs1,
    int? keystrokeDelayMs,
    bool? beepEnabled,
    bool? vibrateEnabled,
  }) {
    return AutomationConfig(
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
      template: template ?? this.template,
      postScanAction: postScanAction ?? this.postScanAction,
      scanMode: scanMode ?? this.scanMode,
      centrePickEnabled: centrePickEnabled ?? this.centrePickEnabled,
      duplicateGuardEnabled:
          duplicateGuardEnabled ?? this.duplicateGuardEnabled,
      duplicateGuardWindowMs:
          duplicateGuardWindowMs ?? this.duplicateGuardWindowMs,
      continuousCooldownMs: continuousCooldownMs ?? this.continuousCooldownMs,
      parseGs1: parseGs1 ?? this.parseGs1,
      keystrokeDelayMs: keystrokeDelayMs ?? this.keystrokeDelayMs,
      beepEnabled: beepEnabled ?? this.beepEnabled,
      vibrateEnabled: vibrateEnabled ?? this.vibrateEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'prefix': prefix,
    'suffix': suffix,
    'template': template,
    'postScanAction': postScanAction.name,
    'scanMode': scanMode.name,
    'centrePickEnabled': centrePickEnabled,
    'duplicateGuardEnabled': duplicateGuardEnabled,
    'duplicateGuardWindowMs': duplicateGuardWindowMs,
    'continuousCooldownMs': continuousCooldownMs,
    'parseGs1': parseGs1,
    'keystrokeDelayMs': keystrokeDelayMs,
    'beepEnabled': beepEnabled,
    'vibrateEnabled': vibrateEnabled,
  };

  factory AutomationConfig.fromJson(Map<String, dynamic> json) {
    return AutomationConfig(
      prefix: (json['prefix'] ?? '').toString(),
      suffix: (json['suffix'] ?? '').toString(),
      template: (json['template'] ?? '{code}').toString(),
      postScanAction: PostScanAction.fromName(
        json['postScanAction']?.toString(),
      ),
      scanMode: ScanMode.values.firstWhere(
        (e) => e.name == json['scanMode'],
        orElse: () => ScanMode.single,
      ),
      centrePickEnabled: json['centrePickEnabled'] != false,
      duplicateGuardEnabled: json['duplicateGuardEnabled'] != false,
      duplicateGuardWindowMs:
          (json['duplicateGuardWindowMs'] as num?)?.toInt() ?? 2500,
      continuousCooldownMs:
          (json['continuousCooldownMs'] as num?)?.toInt() ?? 900,
      parseGs1: json['parseGs1'] != false,
      keystrokeDelayMs: (json['keystrokeDelayMs'] as num?)?.toInt() ?? 8,
      beepEnabled: json['beepEnabled'] != false,
      vibrateEnabled: json['vibrateEnabled'] != false,
    );
  }
}

class FormattedScanResult {
  const FormattedScanResult({
    required this.rawValue,
    required this.formattedText,
    required this.gs1Fields,
    required this.postScanAction,
  });

  final String rawValue;
  final String formattedText;
  final Map<String, String> gs1Fields;
  final PostScanAction postScanAction;
}

class AutomationEngine {
  const AutomationEngine();

  /// Applies prefix, suffix, dynamic placeholders ({code}, {date}, {time}, {n}, {format}),
  /// and optional GS1 parsing to a scanned barcode string.
  FormattedScanResult apply({
    required String rawCode,
    required AutomationConfig config,
    required int sequenceNumber,
    ScannerBarcodeFormat format = ScannerBarcodeFormat.unknown,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? DateTime.now();
    final gs1 = config.parseGs1 ? parseGs1(rawCode) : const <String, String>{};
    final effectiveTemplate = config.template.trim().isEmpty
        ? '{code}'
        : config.template;

    final expanded = effectiveTemplate
        .replaceAll('{code}', rawCode)
        .replaceAll('{date}', DateFormat('yyyy-MM-dd').format(now))
        .replaceAll('{time}', DateFormat('HH:mm:ss').format(now))
        .replaceAll('{n}', sequenceNumber.toString())
        .replaceAll('{format}', format.label)
        .replaceAll(r'\t', '\t')
        .replaceAll(r'\n', '\n');

    final prefix = config.prefix
        .replaceAll(r'\t', '\t')
        .replaceAll(r'\n', '\n');
    final suffix = config.suffix
        .replaceAll(r'\t', '\t')
        .replaceAll(r'\n', '\n');

    return FormattedScanResult(
      rawValue: rawCode,
      formattedText: '$prefix$expanded$suffix',
      gs1Fields: gs1,
      postScanAction: config.postScanAction,
    );
  }

  /// Parses common GS1-128 / GS1 DataMatrix Application Identifiers from either
  /// human-readable parenthesized strings like `(01)09506000134352(17)261231(10)ABC123`
  /// or FNC1/GS (`\x1D`) delimited raw payloads.
  Map<String, String> parseGs1(String raw) {
    final result = <String, String>{};
    if (raw.isEmpty) return result;

    // Parenthesized GS1 format: (01)12345678901234(17)270101(10)LOT42
    final parenRegex = RegExp(r'\((\d{2,4})\)([^\(]+)');
    final parenMatches = parenRegex.allMatches(raw).toList();
    if (parenMatches.isNotEmpty) {
      for (final match in parenMatches) {
        final ai = match.group(1)!;
        final val = match.group(2)!.trim();
        result[_aiLabel(ai)] = val;
      }
      return result;
    }

    // Raw GS1 with optional ]C1 / ]d2 symbology identifier or FNC1 (\x1D)
    var cleaned = raw;
    final hasSymbologyPrefix =
        cleaned.startsWith(']C1') ||
        cleaned.startsWith(']d2') ||
        cleaned.startsWith(']e0') ||
        cleaned.startsWith(']Q3');
    if (hasSymbologyPrefix) {
      cleaned = cleaned.substring(3);
    }
    final hasGroupSeparator = cleaned.contains('\x1D');
    if (!hasSymbologyPrefix &&
        !hasGroupSeparator &&
        !(cleaned.startsWith('01') && cleaned.length >= 20)) {
      return result;
    }

    var cursor = 0;
    const fixedLengths = <String, int>{
      '00': 18,
      '01': 14,
      '02': 14,
      '11': 6,
      '13': 6,
      '15': 6,
      '17': 6,
    };
    const variableAis = <String>{'10', '21', '30', '37'};

    while (cursor + 2 <= cleaned.length) {
      if (cleaned[cursor] == '\x1D') {
        cursor++;
        continue;
      }
      final ai = cleaned.substring(cursor, cursor + 2);
      if (fixedLengths.containsKey(ai)) {
        final len = fixedLengths[ai]!;
        if (cursor + 2 + len <= cleaned.length) {
          result[_aiLabel(ai)] = cleaned.substring(cursor + 2, cursor + 2 + len);
          cursor += 2 + len;
          continue;
        }
        break;
      } else if (variableAis.contains(ai)) {
        final nextGs = cleaned.indexOf('\x1D', cursor + 2);
        final end = nextGs == -1 ? cleaned.length : nextGs;
        result[_aiLabel(ai)] = cleaned.substring(cursor + 2, end);
        cursor = nextGs == -1 ? cleaned.length : nextGs + 1;
        continue;
      } else {
        break;
      }
    }

    return result;
  }

  String _aiLabel(String ai) {
    switch (ai) {
      case '00':
        return 'SSCC (00)';
      case '01':
        return 'GTIN (01)';
      case '02':
        return 'Content GTIN (02)';
      case '10':
        return 'Batch/Lot (10)';
      case '11':
        return 'Prod Date (11)';
      case '13':
        return 'Pack Date (13)';
      case '15':
        return 'Best Before (15)';
      case '17':
        return 'Expiry Date (17)';
      case '21':
        return 'Serial (21)';
      case '30':
        return 'Count (30)';
      case '37':
        return 'Units (37)';
      default:
        return 'AI ($ai)';
    }
  }
}

class DuplicateGuard {
  final Map<String, DateTime> _lastSeen = <String, DateTime>{};

  bool shouldAllow(
    String code, {
    required bool enabled,
    required int windowMs,
    DateTime? now,
  }) {
    if (!enabled) return true;
    final current = now ?? DateTime.now();
    final previous = _lastSeen[code];
    if (previous != null &&
        current.difference(previous).inMilliseconds < windowMs) {
      return false;
    }
    _lastSeen[code] = current;
    return true;
  }

  void clear() => _lastSeen.clear();
}
