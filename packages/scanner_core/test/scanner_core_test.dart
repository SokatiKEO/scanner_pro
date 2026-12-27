import 'package:scanner_core/scanner_core.dart';
import 'package:test/test.dart';

void main() {
  group('PairingCredentials & LocalLanCipher', () {
    test('round-trips pairing QR payload', () {
      final creds = PairingCredentials(
        host: '192.168.1.42',
        port: kDefaultWsPort,
        sharedSecret: PairingCredentials.generateSecretKey(),
        pin: PairingCredentials.generatePin(),
        deviceName: 'Warehouse-PC',
      );
      final parsed = PairingCredentials.tryParseQrPayload(creds.toQrPayload());
      expect(parsed, isNotNull);
      expect(parsed!.host, '192.168.1.42');
      expect(parsed.port, kDefaultWsPort);
      expect(parsed.sharedSecret, creds.sharedSecret);
      expect(parsed.pin, creds.pin);
      expect(parsed.deviceName, 'Warehouse-PC');
    });

    test('encrypts, authenticates, and rejects tampered ciphertext', () {
      final secret = PairingCredentials.generateSecretKey();
      final cipher = LocalLanCipher(secret);
      final envelope = cipher.encryptJson({
        'type': ProtocolMessageType.scan,
        'text': '0012345678905',
      });

      final decrypted = cipher.decryptJson(envelope);
      expect(decrypted, isNotNull);
      expect(decrypted!['text'], '0012345678905');

      // Tampering with ciphertext invalidates HMAC
      final tampered = envelope.replaceFirst('"c":"', '"c":"A');
      expect(cipher.decryptJson(tampered), isNull);

      // Wrong key cannot decrypt
      final otherCipher = LocalLanCipher(PairingCredentials.generateSecretKey());
      expect(otherCipher.decryptJson(envelope), isNull);
    });
  });

  group('AutomationEngine & DuplicateGuard', () {
    const engine = AutomationEngine();

    test('applies prefix, suffix, and dynamic placeholders', () {
      const config = AutomationConfig(
        prefix: 'SKU-',
        suffix: '-OK',
        template: '{code}|{date}|{time}|#{n}',
        postScanAction: PostScanAction.tab,
      );
      final result = engine.apply(
        rawCode: '0042000012345',
        config: config,
        sequenceNumber: 7,
        format: ScannerBarcodeFormat.ean13,
        timestamp: DateTime(2026, 12, 27, 9, 15, 30),
      );
      expect(result.formattedText, 'SKU-0042000012345|2026-12-27|09:15:30|#7-OK');
      expect(result.postScanAction, PostScanAction.tab);
    });

    test('parses GS1 parenthesized and FNC1 payloads', () {
      final paren = engine.parseGs1('(01)09506000134352(17)261231(10)BATCH99');
      expect(paren['GTIN (01)'], '09506000134352');
      expect(paren['Expiry Date (17)'], '261231');
      expect(paren['Batch/Lot (10)'], 'BATCH99');

      final raw = engine.parseGs1(']C101095060001343521726123110LOT7\x1D21SN123');
      expect(raw['GTIN (01)'], '09506000134352');
      expect(raw['Expiry Date (17)'], '261231');
      expect(raw['Batch/Lot (10)'], 'LOT7');
      expect(raw['Serial (21)'], 'SN123');
    });

    test('duplicate guard blocks repeated scans inside window', () {
      final guard = DuplicateGuard();
      final t0 = DateTime(2026, 12, 27, 10, 0, 0);
      expect(guard.shouldAllow('ABC', enabled: true, windowMs: 2000, now: t0), isTrue);
      expect(
        guard.shouldAllow(
          'ABC',
          enabled: true,
          windowMs: 2000,
          now: t0.add(const Duration(milliseconds: 500)),
        ),
        isFalse,
      );
      expect(
        guard.shouldAllow(
          'ABC',
          enabled: true,
          windowMs: 2000,
          now: t0.add(const Duration(milliseconds: 2500)),
        ),
        isTrue,
      );
    });
  });

  group('InventoryEngine', () {
    const engine = InventoryEngine();

    test('imports expected CSV, reconciles variance, merges devices, exports XLSX preserving leading zeros', () {
      final now = DateTime(2026, 12, 27, 12, 0);
      var listA = InventoryList(
        id: 'a',
        name: 'Aisle 1',
        createdAt: now,
        updatedAt: now,
      );
      final expectedRows = engine.parseExpectedStockCsv(
        'Barcode,Title,SKU,On Hand,Unit Cost\n'
        '0012345678905,USB-C Cable,CAB-01,5,4.50\n'
        '0098765432101,HDMI Adapter,ADP-02,2,12.00\n',
      );
      expect(expectedRows.length, 2);

      listA = engine.applyExpectedStock(listA, expectedRows, timestamp: now);
      listA = engine.recordScan(listA, '0012345678905', delta: 3, deviceName: 'Phone-1');
      listA = engine.recordScan(listA, '0098765432101', delta: 3, deviceName: 'Phone-1');

      var listB = InventoryList(
        id: 'b',
        name: 'Aisle 2',
        createdAt: now,
        updatedAt: now,
      );
      listB = engine.recordScan(listB, '0012345678905', delta: 2, deviceName: 'Phone-2');

      final merged = engine.mergeLists(
        id: 'merged',
        mergedName: 'Full Warehouse',
        sources: [listA, listB],
      );

      expect(merged.items['0012345678905']!.countedQty, 5);
      expect(merged.items['0012345678905']!.varianceStatus, VarianceStatus.matched);
      expect(merged.items['0012345678905']!.devices, containsAll(['Phone-1', 'Phone-2']));
      expect(merged.items['0098765432101']!.variance, 1);
      expect(merged.items['0098765432101']!.varianceStatus, VarianceStatus.over);
      expect(merged.totalValuation, closeTo(5 * 4.50 + 3 * 12.00, 0.001));

      final xlsxBytes = engine.exportToXlsx(merged);
      expect(xlsxBytes, isNotEmpty);
      // Verify round-trip read preserves leading zero barcode
      final reimported = engine.parseExpectedStockXlsx(xlsxBytes);
      expect(reimported.any((r) => r.barcode == '0012345678905'), isTrue);
    });
  });

  group('ProfitCalculator & Text Extensions', () {
    test('calculates profit, margin, ROI, and break-even', () {
      const calc = ProfitCalculator();
      final result = calc.calculate(
        unitCost: 10,
        sellPrice: 25,
        shippingCost: 2,
        platformFeePercent: 10,
        fixedFee: 0.30,
        quantity: 2,
      );
      expect(result.grossRevenue, 50);
      expect(result.platformFees, closeTo(5.60, 0.001));
      expect(result.netProfit, closeTo(20.40, 0.001));
      expect(result.marginPercent, closeTo(40.8, 0.01));
      expect(result.breakEvenPrice, closeTo(13.666, 0.01));
    });

    test('StringX treats null, empty, and literal "null" as unusable', () {
      String? missing;
      expect(missing.orPlaceholder(), '-');
      expect(''.orPlaceholder(), '-');
      expect('null'.orPlaceholder(), '-');
      expect('null'.isUsable, isFalse);
      expect('Scanner Pro'.isUsable, isTrue);
    });
  });
}
