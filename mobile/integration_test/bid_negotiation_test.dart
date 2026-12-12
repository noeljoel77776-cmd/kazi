// The worker's half of a bid negotiation, driven against a running API.
//
// The customer counters through the API, then this signs in as that worker and
// checks the app shows them the counter and lets them answer it. Until the
// authorization fix behind this, the API accepted a worker's counter-offer on a
// bid it refused to show them, so this screen could not exist.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';
import 'package:kazi_mobile/src/features/jobs/bid_card.dart';

/// Seeded gardener who bids in scripts/negotiation_e2e.sh.
const gardenerPhone = '712000001';

Future<void> settle(WidgetTester tester, {int seconds = 6}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> signIn(WidgetTester tester, String phone) async {
  await tester.enterText(find.byType(TextField).first, phone);
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Send me the code'));
  await settle(tester);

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
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async => TokenStore().clear());

  testWidgets('a worker sees the customer\'s counter and can answer it', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, gardenerPhone);
    expect(find.byType(NavigationBar), findsOneWidget);

    // The inbox is the route: a countered bid is not on the worker's own job
    // list, and on the open board it looks like any other unanswered job.
    await settle(tester, seconds: 12);
    var waiting = find.text('Waiting on you');
    if (waiting.evaluate().isEmpty) waiting = find.text('Inakusubiri');
    expect(
      waiting,
      findsWidgets,
      reason: 'run scripts/negotiation_pending.sh first',
    );
    await tester.tap(waiting.first);
    await settle(tester, seconds: 10);

    // Their half of the negotiation, not the bid form again.
    expect(find.byType(WorkerBidStatus), findsOneWidget);
    expect(
      [
        'On the table',
        'Bei iliyopo',
      ].any((t) => find.text(t).evaluate().isNotEmpty),
      isTrue,
      reason: 'the live number should be labelled',
    );

    // Taking the customer's number is one tap away (it confirms first).
    expect(
      find.byKey(const Key('bid-accept-counter')),
      findsOneWidget,
      reason: 'a worker can accept the customer\'s counter',
    );

    // And a way to move: the counter form opens with the current number in it.
    var change = find.text('Counter');
    if (change.evaluate().isEmpty) change = find.text('Toa bei nyingine');
    expect(
      change,
      findsOneWidget,
      reason: 'it is the worker\'s turn to answer',
    );

    await tester.tap(change);
    await settle(tester, seconds: 3);

    expect(
      [
        'Your offer (TSh)',
        'Bei yako (TSh)',
      ].any((t) => find.text(t).evaluate().isNotEmpty),
      isTrue,
      reason: 'the revise form should open',
    );

    debugPrint('worker negotiation verified');
  });
}
