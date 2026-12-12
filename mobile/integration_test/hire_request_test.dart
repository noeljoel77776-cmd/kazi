// A hire request, from the worker's side, driven against a running KAZI API.
//
// A customer picks the seeded gardener by name. The gardener's app must show
// it as a hire request — who is asking, the task, what they take home — and a
// decline must ask why and reach the customer.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kazi_mobile/src/app.dart';
import 'package:kazi_mobile/src/data/api_client.dart';

const gardenerPhone = '712000001';
const customerPhone = '712345678';
const task = 'Trim the hedge by the gate';

final _http = Dio(
  BaseOptions(
    baseUrl: 'http://127.0.0.1:4000/api/v1',
    validateStatus: (_) => true,
  ),
);

Future<String> tokenFor(String phone) async {
  final start = await _http.post(
    '/auth/phone/start',
    data: {'phone': '+255$phone'},
  );
  final verify = await _http.post(
    '/auth/phone/verify',
    data: {'phone': '+255$phone', 'code': start.data['dev_code']},
  );
  return verify.data['access_token'] as String;
}

/// The worker's account may be in either language.
Finder either(String en, String sw, {bool contains = false}) =>
    find.byWidgetPredicate((w) {
      if (w is! Text) return false;
      final t = w.data ?? '';
      return contains
          ? (t.contains(en) || t.contains(sw))
          : (t == en || t == sw);
    });

Options auth(String token) =>
    Options(headers: {'authorization': 'Bearer $token'});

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

  testWidgets(
    'a worker sees a hire request, with who is asking, and declines it with a reason',
    (tester) async {
      final worker = await tokenFor(gardenerPhone);
      final customer = await tokenFor(customerPhone);

      // Clear any request a previous run left behind, then ask the gardener.
      final mine = await _http.get(
        '/jobs',
        queryParameters: {'role': 'customer'},
        options: auth(customer),
      );
      for (final j in (mine.data as List)) {
        if (j['task'] == task &&
            !{'cancelled', 'paid', 'completed'}.contains(j['status'])) {
          await _http.post(
            '/jobs/${j['id']}/cancel',
            data: {'reason': 'Test cleanup'},
            options: auth(customer),
          );
        }
      }
      final me =
          (await _http.get('/workers/me', options: auth(worker))).data as Map;
      if (me['availability'] != 'available') {
        await _http.patch(
          '/workers/me/availability',
          data: {'availability': 'available'},
          options: auth(worker),
        );
      }
      final job = await _http.post(
        '/jobs',
        options: auth(customer),
        data: {
          'description':
              'The hedge has grown over the gate and the car cannot get in.',
          'service_slug': (me['skills'] as List).first['slug'],
          'task': task,
          'estimated_duration': '1–2 hours',
          'budget_min': 15000,
          'budget_max': 30000,
          'lat': -6.7712,
          'lng': 39.2655,
          'address_label': 'Home',
          'mode': 'bid',
          'scheduled_for': DateTime.now()
              .add(const Duration(hours: 3))
              .toUtc()
              .toIso8601String(),
          'preferred_worker_id': me['id'],
        },
      );
      expect(job.statusCode, 201, reason: '${job.data}');
      final jobId = job.data['id'] as String;

      try {
        await tester.pumpWidget(const ProviderScope(child: KaziApp()));
        await settle(tester);
        await signIn(tester, gardenerPhone);

        // The request comes up by itself, in a sheet over the home screen
        // (and is listed in the home inbox behind it), so it is on screen
        // twice: act on the sheet's copy, the one in front.
        final card = find.byKey(const Key('hire-request'));
        for (var i = 0; i < 20 && card.evaluate().isEmpty; i++) {
          await settle(tester, seconds: 1);
        }
        expect(card, findsWidgets, reason: 'the hire request should pop up');
        await settle(tester, seconds: 1);

        expect(
          either('Hire request from', 'Ombi la kazi kutoka', contains: true),
          findsWidgets,
        );
        expect(find.text(task), findsWidgets);
        expect(
          either('you take home', 'unachopata', contains: true),
          findsWidgets,
        );
        expect(either('Accept request', 'Kubali ombi'), findsWidgets);

        // Declining a request asks why before it goes.
        final decline = find.byKey(const Key('offer-decline')).last;
        await tester.tap(decline);
        await settle(tester, seconds: 1);
        final tooFar = either('Too far for me', 'Ni mbali sana');
        expect(tooFar, findsWidgets);
        await tester.tap(tooFar.last);
        await tester.pump();
        await tester.tap(find.byKey(const Key('offer-decline')).last);
        await settle(tester, seconds: 8);
        expect(
          card,
          findsNothing,
          reason: 'a declined request leaves the screen',
        );

        // The customer hears about it, with the reason.
        final notes = await _http.get(
          '/me/notifications',
          options: auth(customer),
        );
        final items = notes.data is Map
            ? notes.data['items'] as List
            : notes.data as List;
        expect(
          items
              .take(5)
              .any((n) => '${n['title']} ${n['body']}'.contains('Too far')),
          isTrue,
          reason: 'the customer should be told why',
        );
      } finally {
        await _http.post(
          '/jobs/$jobId/cancel',
          data: {'reason': 'Test cleanup'},
          options: auth(customer),
        );
      }
    },
  );
}
