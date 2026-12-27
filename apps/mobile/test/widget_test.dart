import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:scanner_pro_mobile/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Scanner Pro Mobile renders scan and navigation shell', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting();

    await tester.pumpWidget(
      const ScannerProMobileApp(
        enableLiveCamera: false,
        enableDiscovery: false,
        enableMonetization: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Scanner Pro'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
    expect(find.text('Inventory'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Tools'), findsOneWidget);
  });
}
