// The motion layer.
//
// Two things are worth pinning: that the animations actually progress, and
// that every one of them collapses to nothing when the person has asked their
// phone to reduce motion. The second matters more — movement makes some people
// ill, so an animation that ignores the setting is a defect, and it is exactly
// the kind of thing that rots silently because nothing looks wrong.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazi_mobile/src/core/theme.dart';
import 'package:kazi_mobile/src/widgets/common.dart';

/// Wraps a widget in the app's theme, optionally with reduced motion on.
Widget host(Widget child, {bool reduceMotion = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduceMotion),
  child: MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: Center(child: child)),
  ),
);

Decoration? decorationOf(WidgetTester tester) {
  final container = tester.widget<Container>(
    find.descendant(
      of: find.byType(LoadingBlock),
      matching: find.byType(Container),
    ),
  );
  return container.decoration;
}

void main() {
  group('LoadingBlock', () {
    testWidgets('sweeps a highlight across itself', (tester) async {
      await tester.pumpWidget(host(const LoadingBlock()));
      await tester.pump();

      final first = decorationOf(tester) as BoxDecoration;
      expect(
        first.gradient,
        isNotNull,
        reason: 'it should shimmer, not sit flat',
      );

      await tester.pump(const Duration(milliseconds: 300));
      final later = decorationOf(tester) as BoxDecoration;

      expect(
        later.gradient,
        isNot(equals(first.gradient)),
        reason: 'the highlight should have moved between frames',
      );
    });

    testWidgets('sits still when motion is reduced', (tester) async {
      await tester.pumpWidget(host(const LoadingBlock(), reduceMotion: true));
      await tester.pump();

      final first = decorationOf(tester) as BoxDecoration;
      expect(first.gradient, isNull, reason: 'no sweep when motion is reduced');

      await tester.pump(const Duration(milliseconds: 400));
      expect((decorationOf(tester) as BoxDecoration).gradient, isNull);
    });
  });

  group('KaziReveal', () {
    testWidgets('fades its child in', (tester) async {
      await tester.pumpWidget(
        host(const KaziReveal(child: Text('nearest worker'))),
      );
      await tester.pump();

      double opacity() => tester
          .widget<FadeTransition>(
            find.descendant(
              of: find.byType(KaziReveal),
              matching: find.byType(FadeTransition),
            ),
          )
          .opacity
          .value;

      expect(opacity(), 0, reason: 'it starts hidden');
      await tester.pump(const Duration(milliseconds: 110));
      final mid = opacity();
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1), reason: 'still travelling');

      await tester.pumpAndSettle();
      expect(opacity(), 1, reason: 'it must end fully visible');
    });

    testWidgets('later items in a list start later', (tester) async {
      await tester.pumpWidget(
        host(
          const Column(
            children: [
              KaziReveal(index: 0, child: Text('first')),
              KaziReveal(index: 4, child: Text('fifth')),
            ],
          ),
        ),
      );
      // Two pumps: the first lets the staggered timers fire, the second lets
      // the controllers they started actually advance.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));

      final fades = tester
          .widgetList<FadeTransition>(
            find.descendant(
              of: find.byType(KaziReveal),
              matching: find.byType(FadeTransition),
            ),
          )
          .toList();
      expect(
        fades.first.opacity.value,
        greaterThan(fades.last.opacity.value),
        reason: 'the stagger is what shows the list has an order',
      );

      await tester.pumpAndSettle();
      for (final f in tester.widgetList<FadeTransition>(
        find.descendant(
          of: find.byType(KaziReveal),
          matching: find.byType(FadeTransition),
        ),
      )) {
        expect(f.opacity.value, 1, reason: 'nothing may be left half-shown');
      }
    });

    testWidgets('renders its child outright when motion is reduced', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const KaziReveal(index: 3, child: Text('nearest worker')),
          reduceMotion: true,
        ),
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(KaziReveal),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      // And immediately, without waiting out a stagger it never ran.
      expect(find.text('nearest worker'), findsOneWidget);
    });
  });

  group('KaziAnimatedAmount', () {
    testWidgets('counts to a new price rather than snapping', (tester) async {
      Widget at(int amount) =>
          host(KaziAnimatedAmount(amount: amount, style: const TextStyle()));

      await tester.pumpWidget(at(24000));
      await tester.pump();
      expect(
        find.text('TSh 24,000'),
        findsOneWidget,
        reason: 'the first value should not animate up from zero',
      );

      // The customer counters.
      await tester.pumpWidget(at(17000));
      await tester.pump(const Duration(milliseconds: 150));

      final shown = tester.widget<Text>(find.byType(Text)).data!;
      expect(shown, isNot('TSh 24,000'));
      expect(shown, isNot('TSh 17,000'), reason: 'it should be mid-count');

      await tester.pumpAndSettle();
      expect(find.text('TSh 17,000'), findsOneWidget);
    });

    testWidgets('shows the new price at once when motion is reduced', (
      tester,
    ) async {
      Widget at(int amount) => host(
        KaziAnimatedAmount(amount: amount, style: const TextStyle()),
        reduceMotion: true,
      );

      await tester.pumpWidget(at(24000));
      await tester.pump();
      await tester.pumpWidget(at(17000));
      await tester.pump();

      expect(find.text('TSh 17,000'), findsOneWidget);
    });
  });
}
