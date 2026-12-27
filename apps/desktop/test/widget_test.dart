import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:scanner_pro_desktop/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Scanner Pro Desktop renders pairing screen and simulator', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting();

    await tester.pumpWidget(
      const ScannerProDesktopApp(autoStartServer: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('Scanner Pro Desktop'), findsOneWidget);
    expect(find.text('Pair Mobile Scanner'), findsOneWidget);
    expect(find.text('Keyboard Wedge Controls'), findsOneWidget);
  });
}
