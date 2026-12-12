import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../state/providers.dart';

/// EN | SW, one tap, on the screens people first meet.
///
/// The language could only be changed from the bottom of the Account tab, so
/// someone who reads Swahili met sign-in and registration in English with no
/// way to change them. The choice is saved on the phone straight away and to
/// the account once signed in, so messages and SMS follow it too.
class LanguageToggle extends ConsumerWidget {
  const LanguageToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    Widget option(Lang value, String label, String spoken) {
      final on = lang == value;
      return Semantics(
        button: true,
        selected: on,
        label: spoken,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: on
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  persistLang(ref, value);
                },
          child: AnimatedContainer(
            duration: context.motion(KaziMotion.fast),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: on ? c.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              boxShadow: on ? context.kaziShadow : null,
            ),
            child: Text(
              label,
              style: sans(12.5, weight: 800, color: on ? c.ink : c.ink3),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const Key('language-toggle'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(Lang.en, 'EN', 'English'),
          option(Lang.sw, 'SW', 'Kiswahili'),
        ],
      ),
    );
  }
}
