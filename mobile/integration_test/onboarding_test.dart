// Registration, which every new account goes through first.
//
// Signing in and signing up are the same action here — a phone number is the
// identity. Before anything else a new account says which side of the
// marketplace it is on and sends a citizenship document and home location for
// review. It must not be skippable and never offer a role that is a permission.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';
import 'package:kazi_mobile/src/features/auth/register_screen.dart';

String freshPhone() {
  final n = DateTime.now().microsecondsSinceEpoch % 100000000;
  return '7${n.toString().padLeft(8, '0')}';
}

Future<void> settle(WidgetTester t, {int seconds = 6}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<Finder> waitFor(
  WidgetTester t,
  List<String> labels, {
  int seconds = 15,
}) async {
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

  final banner = tester.widget<Text>(
    find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? '').contains('Development mode'),
    ),
  );
  final code = RegExp(r'(\d{4})').firstMatch(banner.data!)!.group(1)!;
  await tester.enterText(find.byType(TextField).first, code);
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Verify'));
  await settle(tester, seconds: 10);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async => TokenStore().clear());

  testWidgets('a new account registers before it can use the app', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, freshPhone());
    // Close the throwaway account afterwards, so runs do not pile up.
    final token = await TokenStore().access;
    addTearDown(() async {
      final http = Dio(
        BaseOptions(
          baseUrl: 'http://127.0.0.1:4000/api/v1',
          validateStatus: (_) => true,
        ),
      );
      final me = (await http.get(
        '/auth/me',
        options: Options(headers: {'authorization': 'Bearer $token'}),
      )).data;
      final admin = (await http.post(
        '/auth/password',
        data: {'email': 'neema@kazi.co.tz', 'password': 'kazi-admin-2026'},
      )).data['access_token'];
      if (me is Map && me['id'] != null) {
        await http.delete(
          '/admin/people/${me['id']}',
          options: Options(headers: {'authorization': 'Bearer $admin'}),
        );
      }
    });

    // Not the home screen: registration comes first.
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(
      find.byType(NavigationBar),
      findsNothing,
      reason: 'the app should not be usable before registering',
    );

    await waitFor(tester, ['I need tasks done', 'Nahitaji kazi zifanyike']);
    await waitFor(tester, ['I want to work', 'Nataka kufanya kazi']);

    // A role that is a permission must never be self-selectable.
    for (final forbidden in [
      'Admin',
      'Administrator',
      'Agent',
      'Msimamizi',
      'Wakala',
    ]) {
      expect(
        find.text(forbidden),
        findsNothing,
        reason: '"$forbidden" is granted, not chosen',
      );
    }

    // Nothing chosen, nothing to continue with.
    final next = find.byKey(const Key('register-next'));
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.tap(find.byKey(const Key('intent-work')));
    await tester.pump();
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);

    // The name step comes next, then the document.
    await tester.tap(next);
    await settle(tester, seconds: 1);
    expect(find.byKey(const Key('register-name')), findsOneWidget);

    debugPrint('registration gate verified');
  });

  testWidgets('an approved account goes straight in', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    await signIn(tester, '712345678');

    expect(find.byType(RegisterScreen), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    debugPrint('returning account goes straight in');
  });
}
