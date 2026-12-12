// End-to-end check of the customer journey against a running KAZI API.
//
//   cd api && .venv/bin/python -m uvicorn app.main:app --port 4000
//   cd mobile && flutter test integration_test/customer_flow_test.dart -d <simulator>
//
// It signs in with the seeded customer, using the development code the API
// returns in place of an SMS, then asserts the home screen is populated from
// live data rather than fixtures.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';

const seededCustomer = '712345678';

Future<void> settle(WidgetTester tester, {int seconds = 6}) async {
  // pumpAndSettle times out against a live network, so pump on a fixed cadence.
  for (var i = 0; i < seconds * 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // Each run starts signed out.
    await TokenStore().clear();
  });

  testWidgets('a customer signs in and lands on a populated home screen', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    expect(find.text('Your phone number'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, seededCustomer);
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Send me the code'));
    await settle(tester);

    // The API returns the code directly outside production, and the screen
    // shows it so the flow can be driven without an SMS gateway.
    expect(find.text('Enter your code'), findsOneWidget);
    final banner = tester.widget<Text>(
      find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').contains('Development mode'),
      ),
    );
    final code = RegExp(r'(\d{4})').firstMatch(banner.data!)!.group(1)!;

    await tester.enterText(find.byType(TextField).first, code);
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Verify'));
    await settle(tester, seconds: 8);

    // Signed in: the greeting, the service catalogue and the bottom navigation
    // all come from the API.
    expect(find.textContaining('Fatma'), findsWidgets);
    expect(find.byType(NavigationBar), findsOneWidget);

    // The service catalogue and its prices come from the API, not fixtures.
    // The seeded customer's locale is Swahili, so assert on the price format
    // rather than an English service name.
    expect(find.textContaining('TSh'), findsWidgets);
  });
}
