import 'dart:async';

import 'package:flutter/widgets.dart';

/// Whether the app is on screen. Set by [KaziApp] from the platform lifecycle.
///
/// Every live screen polls the API. Without this the polls kept running while
/// the app sat in the background — a dozen requests a minute that nobody could
/// see, paid for in battery and mobile data.
final appForeground = ValueNotifier<bool>(true);

/// True while the live-updates socket is connected (see state/realtime.dart).
///
/// With it up, the server says the moment something changes and polls become
/// a slow safety net: six times the interval, at least half a minute.
final realtimeLive = ValueNotifier<bool>(false);

/// Waits [every], then — if the app is in the background — until it is back.
///
/// Polls call this between requests, so they go quiet when the app is hidden
/// and fire straight away when it returns rather than up to a full interval
/// later.
Future<void> nextPoll(Duration every) async {
  final live = realtimeLive.value;
  final wait = live
      ? Duration(seconds: (every.inSeconds * 6).clamp(30, 120))
      : every;
  await Future<void>.delayed(wait);
  if (appForeground.value) return;
  final back = Completer<void>();
  void listener() {
    if (appForeground.value && !back.isCompleted) back.complete();
  }

  appForeground.addListener(listener);
  try {
    await back.future;
  } finally {
    appForeground.removeListener(listener);
  }
}
