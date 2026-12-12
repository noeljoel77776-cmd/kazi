// Where a worker finds work, driven against a running API.
//
// This screen existed but could not be found: it sat behind a third chip
// labelled "My work", and a worker opening the Jobs tab landed on "Active" —
// which lists jobs they posted as a customer. A worker who has never hired
// anyone saw an empty list telling them to post a job, with the open board one
// tab away. This pins the fix: the worker's tab leads, and it is named for
// what they came to do.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';

/// Seeded gardener. The open board is filtered to a worker's own skills.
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

/// Finds the first of several labels that is present, in either language.
Finder either(List<String> labels) {
  for (final l in labels) {
    final f = find.text(l);
    if (f.evaluate().isNotEmpty) return f;
  }
  return find.text(labels.first);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async => TokenStore().clear());

  testWidgets('a worker opens Jobs and lands on nearby work they can take', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, gardenerPhone);
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.tap(either(['Kazi', 'Jobs']).last);
    await settle(tester, seconds: 10);

    // The worker's tab exists and is named for finding work.
    final findWork = either(['Find work', 'Pata kazi']);
    expect(
      findWork,
      findsOneWidget,
      reason: '"My work" read as work already assigned',
    );

    // And it is what they land on, without tapping anything. Selection is
    // asserted through semantics rather than colour, which is also how a
    // screen reader learns which chip is active.
    expect(
      // A tristate, not a bool: unset means "not a selectable thing".
      tester.getSemantics(findWork).flagsCollection.isSelected.name,
      'isTrue',
      reason: 'the worker tab should be selected before anything is tapped',
    );

    // The board itself: open jobs nearby, matched to this worker's skills.
    expect(
      either(['Open jobs near you', 'Kazi zinazopatikana karibu']),
      findsOneWidget,
      reason: 'the open board should be on screen straight away',
    );

    // A gardening job is posted by scripts/bid_search_e2e.sh, so the board is
    // not empty — the point of the screen is visible, not just its heading.
    expect(
      find.textContaining('Garden'),
      findsWidgets,
      reason: 'run scripts/bid_search_e2e.sh first so the board has a job',
    );

    // "Assigned to me" asked for every job the worker had ever been given,
    // so it filled with cancelled and paid ones — 40 of them against the
    // seeded data — and any live assignment was buried among them.
    for (final dead in [
      'Cancelled',
      'Imesitishwa',
      'Paid',
      'Imelipwa',
      'Completed',
      'Imekamilika',
    ]) {
      expect(
        find.text(dead),
        findsNothing,
        reason: 'a finished job does not belong on the work board',
      );
    }

    debugPrint('worker board verified');
  });
}
