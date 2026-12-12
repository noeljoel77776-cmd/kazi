// Becoming a worker from the app, driven against a running API.
//
// Nothing called the registration endpoints before this screen existed, and the
// endpoints themselves had never worked for a new worker: creating a profile
// raised MissingGreenlet, and skills and prices were deleted again as orphans
// the moment they were written. Every worker in the system came from the seed
// script. This covers the path a real person takes.

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';

/// A number nobody has used, so the account starts with no worker profile.
String freshPhone() {
  final n = DateTime.now().microsecondsSinceEpoch % 100000000;
  return '7${n.toString().padLeft(8, '0')}';
}

Future<void> settle(WidgetTester tester, {int seconds = 6}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> signIn(WidgetTester tester, String phone) async {
  await tester.enterText(find.byType(TextField).first, phone);
  await tester.pump();

  // The name field sits on the phone step and only matters for a new account.
  final fields = find.byType(TextField);
  if (fields.evaluate().length > 1) {
    await tester.enterText(fields.at(1), 'Signup Test App');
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
  await settle(tester, seconds: 8);
}

Finder either(List<String> labels) {
  for (final l in labels) {
    final f = find.text(l);
    if (f.evaluate().isNotEmpty) return f;
  }
  return find.text(labels.first);
}

/// Drags the list up until [finder] has been built, then leaves it on screen.
///
/// `scrollUntilVisible` cannot be used for these: it wants a finder matching
/// exactly one widget, and evaluating `.first` on something a lazy list has
/// not built yet throws before any scrolling happens.
Future<void> scrollTo(
  WidgetTester tester,
  Finder finder, {
  int maxDrags = 12,
}) async {
  for (var i = 0; i < maxDrags; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -320));
    await tester.pump(const Duration(milliseconds: 220));
  }
  if (finder.evaluate().isEmpty) {
    throw StateError('nothing matched after $maxDrags drags');
  }
}

/// Pumps until one of [labels] is on screen. The service list arrives from the
/// API after the screen builds, so anything that touches a chip has to wait
/// for it rather than assume the first frame is the final one.
Future<Finder> waitFor(
  WidgetTester tester,
  List<String> labels, {
  int seconds = 15,
}) async {
  for (var i = 0; i < seconds * 5; i++) {
    for (final l in labels) {
      if (find.text(l).evaluate().isNotEmpty) return find.text(l);
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
  throw StateError('none of $labels appeared within ${seconds}s');
}

final _http = Dio(
  BaseOptions(
    baseUrl: 'http://127.0.0.1:4000/api/v1',
    validateStatus: (_) => true,
  ),
);

Options _auth(String token) =>
    Options(headers: {'authorization': 'Bearer $token'});

Future<String> _adminToken() async =>
    (await _http.post(
          '/auth/password',
          data: {'email': 'neema@kazi.co.tz', 'password': 'kazi-admin-2026'},
        )).data['access_token']
        as String;

/// Does what a new person does with a camera and an administrator does with
/// the review queue: registers the account and approves it. The registration
/// screen itself is covered by onboarding_test; this test is about what comes
/// after. Returns the account id, for closing it at the end.
Future<String> _registerAndApprove(String phone) async {
  final start = await _http.post(
    '/auth/phone/start',
    data: {'phone': '+255$phone', 'full_name': 'Signup Test App'},
  );
  final token =
      (await _http.post(
            '/auth/phone/verify',
            data: {'phone': '+255$phone', 'code': start.data['dev_code']},
          )).data['access_token']
          as String;
  final png = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    ...List.filled(512, 0),
  ]);
  final media = await _http.post(
    '/media',
    options: _auth(token),
    data: FormData.fromMap({
      'kind': 'verification_document',
      'file': MultipartFile.fromBytes(png, filename: 'id.png'),
    }),
  );
  await _http.post(
    '/me/registration',
    options: _auth(token),
    data: {
      'intent': 'work',
      'document_type': 'national_id',
      'document_media_id': media.data['id'],
      'lat': -6.7719,
      'lng': 39.2652,
      'gps_lat': -6.772,
      'gps_lng': 39.265,
      'accuracy_m': 12,
    },
  );
  final me =
      (await _http.get('/auth/me', options: _auth(token))).data['id'] as String;
  final admin = await _adminToken();
  final queue =
      (await _http.get(
            '/admin/registrations',
            queryParameters: {'status': 'pending'},
            options: _auth(admin),
          )).data
          as List;
  final reg = queue.firstWhere((r) => r['user_id'] == me);
  await _http.post(
    '/admin/registrations/${reg['id']}/approve',
    options: _auth(admin),
  );
  return me;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async => TokenStore().clear());

  testWidgets('someone with no worker profile can register and go on duty', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: KaziApp()));
    await settle(tester);

    final phone = freshPhone();
    final accountId = await _registerAndApprove(phone);
    // Closed at the end whatever happens, so runs do not pile up test workers.
    addTearDown(() async {
      await _http.delete(
        '/admin/people/$accountId',
        options: _auth(await _adminToken()),
      );
    });

    await signIn(tester, phone);
    expect(find.byType(NavigationBar), findsOneWidget);

    // Account → Working. Offered to everyone: a customer today is a plausible
    // worker tomorrow.
    await tester.tap(either(['Akaunti', 'Account']).last);
    await settle(tester, seconds: 6);

    await scrollTo(tester, find.text('Work on KAZI'));
    final entry = await waitFor(tester, ['Fanya kazi KAZI', 'Work on KAZI']);
    expect(entry, findsOneWidget, reason: 'the way in has to be discoverable');
    await tester.tap(entry);
    await settle(tester, seconds: 6);

    // The registration form, not the manage view.
    await waitFor(tester, ['Unafanya nini?', 'What do you do?']);

    // Pick a skill and describe yourself; both are required to register.
    final skill = await waitFor(tester, ['Bustani', 'Gardening']);
    await tester.tap(skill.first);
    await tester.pump();

    // The headline field is below the fold, and a lazy list has not built it
    // yet — entering text into a widget that does not exist fails here rather
    // than in the app.
    await scrollTo(tester, find.byType(TextField));
    await tester.enterText(
      find.byType(TextField).first,
      'Gardener with my own mower',
    );
    await settle(tester, seconds: 3);

    // The submit button is at the end of a lazily built list, so it has to be
    // scrolled into existence before it can be inspected.
    await scrollTo(tester, find.byType(FilledButton));
    final submit = find.byType(FilledButton).first;
    expect(
      tester.widget<FilledButton>(submit).onPressed,
      isNotNull,
      reason: 'a skill and a headline are enough to register',
    );

    await tester.tap(submit);
    await settle(tester, seconds: 14);

    // Registered: the screen becomes the manage view, off duty by default.
    await waitFor(tester, ['Umepumzika', 'You are off duty']);
    expect(find.byType(Switch), findsOneWidget);

    // Going on duty is what puts them in the dispatch pool.
    await tester.tap(find.byType(Switch));
    await waitFor(tester, ['Upo tayari', 'You are available']);

    debugPrint('worker signup verified');
  });
}
