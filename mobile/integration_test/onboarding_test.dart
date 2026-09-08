// The question a new account is asked once.
//
// Signing in and signing up are the same action here — a phone number is the
// identity — so there is no separate sign-up form. This is where someone says
// which side of the marketplace they are on, and it must not be skippable, not
// be asked twice, and never offer a role that is a permission.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';
import 'package:kazi_mobile/src/features/auth/welcome_screen.dart';

String freshPhone() {
  final n = DateTime.now().microsecondsSinceEpoch % 100000000;
  return '7${n.toString().padLeft(8, '0')}';
}

Future<void> settle(WidgetTester t, {int seconds = 6}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<Finder> waitFor(WidgetTester t, List<String> labels, {int seconds = 15}) async {
  for (var i = 0; i < seconds * 5; i++) {
    for (final l in labels) {
      if (find.text(l).evaluate().isNotEmpty) return find.text(l);
    }
    await t.pump(const Duration(milliseconds: 200));
  }
  throw StateError('none of $labels appeared');
}

Future<void> signIn(WidgetTester tester, String phone) async {
  await tester.enterText(find.byType(TextField).first, phone);
  await tester.pump();
  final fields = find.byType(TextField);
  if (fields.evaluate().length > 1) {
    await tester.enterText(fields.at(1), 'New Person');
    await tester.pump();
  }
  await tester.tap(find.widgetWithText(FilledButton, 'Send me the code'));
  await settle(tester);

  final banner = tester.widget<Text>(find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? '').contains('Development mode')));
  final code = RegExp(r'(\d{4})').firstMatch(banner.data!)!.group(1)!;
  await tester.enterText(find.byType(TextField).first, code);
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Verify'));
  await settle(tester, seconds: 10);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async => TokenStore().clear());

  testWidgets('a new account is asked which side it is on, and only that',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, freshPhone());

    // Not the home screen: the question comes first.
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing,
        reason: 'the app should not be usable around the question');

    await waitFor(tester, ['I need something done', 'Nahitaji kazi ifanyike']);
    await waitFor(tester, ['I want to work', 'Nataka kufanya kazi']);

    // A role that is a permission must never be self-selectable.
    for (final forbidden in ['Admin', 'Administrator', 'Agent', 'Msimamizi', 'Wakala']) {
      expect(find.text(forbidden), findsNothing,
          reason: '"$forbidden" is granted, not chosen');
    }

    // Choosing to work leads to building a worker profile, not straight in.
    await tester.tap((await waitFor(tester, ['I want to work', 'Nataka kufanya kazi'])));
    await settle(tester, seconds: 12);
    await waitFor(tester, ['What do you do?', 'Unafanya nini?']);

    debugPrint('onboarding verified');
  });

  testWidgets('an existing account is never asked', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, '712345678');

    expect(find.byType(WelcomeScreen), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    debugPrint('returning account goes straight in');
  });
}
