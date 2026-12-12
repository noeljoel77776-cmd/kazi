// The customer's view while KAZI looks for someone, driven against a running API.
//
// The screen this covers used to collapse to a bare "Waiting for bids" heading
// whenever no worker had been matched yet — the exact moment the customer most
// needs to see that a search is running. This checks the map, the live status
// strip and the reached/offers counters all render on a job taking bids.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';
import 'package:kazi_mobile/src/features/jobs/searching_map.dart';
import 'package:kazi_mobile/src/widgets/kazi_map.dart';

/// Seeded customer with a saved address in Mikocheni.
const customerPhone = '712345678';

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

  testWidgets('a job taking bids shows a live search, not an empty screen', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, customerPhone);
    expect(find.byType(NavigationBar), findsOneWidget);

    // Open the job that scripts/bid_search_e2e.sh left taking bids. The
    // account's language decides the label, so accept either.
    var card = find.textContaining('Taking bids');
    if (card.evaluate().isEmpty) card = find.textContaining('Inapokea bei');
    expect(
      card,
      findsWidgets,
      reason: 'run scripts/bid_search_e2e.sh first so a bidding job exists',
    );
    await tester.tap(card.first);
    await settle(tester, seconds: 10);

    // The map renders whether or not anyone has been found yet.
    expect(find.byType(SearchingMap), findsOneWidget);
    expect(find.byType(KaziMap), findsOneWidget);

    // The live strip says what is happening right now, in either language.
    const stripCopy = [
      'online nearby',
      'karibu mtandaoni',
      'No one available yet',
      'Hakuna mtu bado',
      'Searching nearby',
      'Inatafuta karibu',
    ];
    expect(
      stripCopy.any((t) => find.textContaining(t).evaluate().isNotEmpty),
      isTrue,
      reason: 'the status strip should report the search',
    );

    // And the counters are present, so waiting has visible progress.
    for (final pair in [
      ['reached', 'wamefikiwa'],
      ['offers back', 'bei zimefika', 'offer back', 'bei imefika'],
      ['searching', 'inatafuta'],
    ]) {
      expect(
        pair.any((t) => find.text(t).evaluate().isNotEmpty),
        isTrue,
        reason: 'counter "${pair.first}" should render',
      );
    }

    // The ranked match list leads with exactly one filled action. Four
    // identical solid buttons gave the customer nothing to choose between.
    final hireLabel = find.text('Ajiri').evaluate().isNotEmpty
        ? 'Ajiri'
        : 'Hire';
    expect(
      find.widgetWithText(FilledButton, hireLabel),
      findsOneWidget,
      reason: 'only the best match should carry a filled Hire',
    );
    expect(
      find.widgetWithText(OutlinedButton, hireLabel),
      findsWidgets,
      reason: 'the remaining matches should offer an outlined Hire',
    );

    debugPrint('bid search screen verified');
  });
}
