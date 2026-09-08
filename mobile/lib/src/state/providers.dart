import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n.dart';
import '../core/location.dart';
import '../data/api_client.dart';
import '../data/models.dart';

final apiProvider = Provider<ApiClient>((ref) {
  final client = ApiClient();
  client.onUnauthenticated = () => ref.read(sessionProvider.notifier).forceSignOut();
  return client;
});

// --------------------------------------------------------------------- session

class SessionState {
  const SessionState({this.user, this.loading = true});
  final User? user;
  final bool loading;

  bool get signedIn => user != null;

  SessionState copyWith({User? user, bool? loading, bool clearUser = false}) => SessionState(
        user: clearUser ? null : (user ?? this.user),
        loading: loading ?? this.loading,
      );
}

class SessionNotifier extends StateNotifier<SessionState> {
  SessionNotifier(this._ref) : super(const SessionState()) {
    restore();
  }

  final Ref _ref;
  ApiClient get _api => _ref.read(apiProvider);

  /// Reads the stored tokens and resolves the account behind them.
  Future<void> restore() async {
    final token = await _api.tokens.access;
    if (token == null) {
      state = const SessionState(loading: false);
      return;
    }
    try {
      final user = await _api.me();
      state = SessionState(user: user, loading: false);
      _ref.read(langProvider.notifier).state = user.locale == 'sw' ? Lang.sw : Lang.en;
    } on ApiException {
      await _api.tokens.clear();
      state = const SessionState(loading: false);
    }
  }

  Future<void> signIn(String phone, String code) async {
    await _api.verifyPhone(phone, code);
    await restore();
  }

  /// Signs in with Apple or Google, then loads the account behind it.
  Future<void> signInWithProvider({
    required String provider,
    required String idToken,
    String? fullName,
  }) async {
    await _api.socialSignIn(
      provider: provider,
      idToken: idToken,
      fullName: fullName,
    );
    await restore();
  }

  Future<void> signOut() async {
    await _api.logout();
    state = const SessionState(loading: false);
  }

  /// Called when a refresh token is rejected mid-session.
  void forceSignOut() {
    state = const SessionState(loading: false);
  }
}

final sessionProvider =
    StateNotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

// ----------------------------------------------------------------- preferences

const _langKey = 'kazi.lang';
const _themeKey = 'kazi.theme';

final langProvider = StateProvider<Lang>((ref) => Lang.en);
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// Loads stored preferences once at startup and persists later changes.
Future<void> loadPreferences(WidgetRef ref) async {
  final prefs = await SharedPreferences.getInstance();
  final lang = prefs.getString(_langKey);
  final theme = prefs.getString(_themeKey);
  if (lang != null) {
    ref.read(langProvider.notifier).state = lang == 'sw' ? Lang.sw : Lang.en;
  }
  if (theme != null) {
    ref.read(themeModeProvider.notifier).state = switch (theme) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }
}

Future<void> persistLang(WidgetRef ref, Lang lang) async {
  ref.read(langProvider.notifier).state = lang;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_langKey, lang.name);
  // Keep the server copy in step so SMS and notifications use the same language.
  if (ref.read(sessionProvider).signedIn) {
    try {
      await ref.read(apiProvider).updateMe({'locale': lang.name});
    } on ApiException {
      // Preference is local-first; a failed sync is not worth interrupting for.
    }
  }
}

Future<void> persistThemeMode(WidgetRef ref, ThemeMode mode) async {
  ref.read(themeModeProvider.notifier).state = mode;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_themeKey, mode.name);
}

/// Identifies the signed-in account, or null when nobody is.
///
/// Every provider holding account data watches this. Riverpod caches a failure
/// as durably as a value, so a request made before sign-in — which the API
/// answers with 401 — used to keep replaying that error afterwards, leaving the
/// customer's own jobs missing with no way to retry. Depending on the account
/// key rebuilds them the moment the session changes, and stops one person's
/// data surviving into the next person's session.
final accountKeyProvider = Provider<String?>(
  (ref) => ref.watch(sessionProvider).user?.id,
);

// ----------------------------------------------------------------------- data

final servicesProvider = FutureProvider<List<Service>>(
  (ref) => ref.watch(apiProvider).services(),
);

final addressesProvider = FutureProvider<List<Address>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).addresses();
});

/// The customer's default saved address, when they have one.
final homeAddressProvider = Provider<Address?>((ref) {
  final addresses = ref.watch(addressesProvider).valueOrNull ?? const <Address>[];
  if (addresses.isEmpty) return null;
  return addresses.firstWhere((a) => a.isDefault, orElse: () => addresses.first);
});

/// Where to search from.
///
/// The device's own position comes first — the question this app answers is
/// "who is near me right now" — then a saved address, then the city centre.
final customerLocationProvider = FutureProvider<ResolvedLocation>((ref) async {
  ref.watch(accountKeyProvider);
  final fromDevice = await deviceLocation();
  if (fromDevice != null) {
    return ResolvedLocation(fromDevice, LocationSource.device);
  }

  final saved = ref.watch(homeAddressProvider);
  if (saved != null) {
    return ResolvedLocation(
      (lat: saved.lat, lng: saved.lng),
      LocationSource.savedAddress,
    );
  }
  return const ResolvedLocation(darCentre, LocationSource.fallback);
});

final activeJobsProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).jobs(active: true);
});

/// Everything finished, from both sides of the marketplace.
///
/// One account can hire and be hired, and the history tab only ever asked for
/// the customer side — so a worker's completed jobs appeared nowhere, which is
/// why they were being left in "Assigned to me".
final jobHistoryProvider = FutureProvider<List<Job>>((ref) async {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  final asCustomer = await api.jobs(active: false);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) return asCustomer;

  final asWorker = await api.jobs(role: 'worker', active: false);
  final byId = {for (final j in asCustomer) j.id: j};
  for (final j in asWorker) {
    byId[j.id] = j;
  }
  return byId.values.toList();
});

final nearbyWorkersProvider = FutureProvider<List<Worker>>((ref) async {
  ref.watch(accountKeyProvider);
  final location = await ref.watch(customerLocationProvider.future);
  return ref
      .watch(apiProvider)
      .workers(lat: location.coords.lat, lng: location.coords.lng);
});

/// The customer's position, named. Mirrors how a ride-hailing app fills in a
/// pickup point: the phone knows where you are, so the field fills itself.
final currentPlaceProvider = FutureProvider<Place>((ref) async {
  ref.watch(accountKeyProvider);
  final location = await ref.watch(customerLocationProvider.future);
  try {
    return await ref
        .watch(apiProvider)
        .reverseGeocode(location.coords.lat, location.coords.lng);
  } on ApiException {
    return Place(
      label:
          '${location.coords.lat.toStringAsFixed(4)}, ${location.coords.lng.toStringAsFixed(4)}',
      ward: null,
      city: 'Dar es Salaam',
      lat: location.coords.lat,
      lng: location.coords.lng,
      resolved: false,
    );
  }
});

final jobProvider = FutureProvider.family<Job, String>((ref, id) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).job(id);
});

final bidsProvider = FutureProvider.family<List<Bid>, String>((ref, jobId) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).bids(jobId);
});

final matchesProvider = FutureProvider.family<List<Worker>, String>((ref, jobId) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).matches(jobId);
});

final workerProvider = FutureProvider.family<Worker, String>(
  (ref, id) => ref.watch(apiProvider).worker(id),
);

final workerReviewsProvider = FutureProvider.family<List<Review>, String>(
  (ref, id) => ref.watch(apiProvider).workerReviews(id),
);

final paymentMethodsProvider = FutureProvider<List<PaymentMethod>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).paymentMethods();
});

final notificationsProvider = FutureProvider<List<AppNotification>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).notifications();
});

/// Offers waiting on this worker, polled while the app is open.
///
/// An offer expires in well under a minute, so a stale list is worse than no
/// list — it is refreshed on a short interval rather than on navigation.
final myOffersProvider = StreamProvider<List<Offer>>((ref) async* {
  final api = ref.watch(apiProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) {
    yield const [];
    return;
  }
  while (true) {
    try {
      yield await api.myOffers();
    } on ApiException {
      yield const [];
    }
    await Future<void>.delayed(const Duration(seconds: 5));
  }
});

/// Statuses where a worker is on their way to, or at, a job.
const _travellingStatuses = {
  'worker_selected',
  'worker_en_route',
  'arrived',
  'in_progress',
};

/// Publishes a worker's position while they are on a job.
///
/// Nothing sent it before, so the customer's tracking map drew a line from the
/// worker's registered base that could never move. Only while there is live
/// work: a marketplace app that reports someone's position all day is a
/// tracking device, and the battery cost is not repaid by anything.
final workerLocationPublisherProvider = StreamProvider<DateTime?>((ref) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) {
    yield null;
    return;
  }

  while (true) {
    final jobs = ref.read(workerJobsProvider).valueOrNull ?? const <Job>[];
    final onAJob = jobs.any((j) => _travellingStatuses.contains(j.status));
    // Also while simply available: it is what makes "Active now" true rather
    // than a switch someone left on, and it keeps the position the matching
    // engine ranks on from going stale.
    final available =
        ref.read(myWorkerProfileProvider).valueOrNull?.availability == 'available';
    if (onAJob || available) {
      final fix = await deviceLocation();
      if (fix != null) {
        try {
          await api.updateLocation(fix.lat, fix.lng);
          yield DateTime.now();
        } on ApiException {
          // A missed position is not worth surfacing; the next one is due in
          // fifteen seconds.
        }
      }
    }
    await Future<void>.delayed(const Duration(seconds: 15));
  }
});

/// The conversation on a job, polled while it is open.
///
/// Polling rather than a socket: the exchange is a handful of short messages
/// around one appointment, and a connection held open for that costs more than
/// it saves.
final jobMessagesProvider =
    StreamProvider.family<List<JobMessage>, String>((ref, jobId) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  while (true) {
    try {
      yield await api.jobMessages(jobId);
    } on ApiException {
      yield const [];
    }
    await Future<void>.delayed(const Duration(seconds: 5));
  }
});

/// A job re-read on a timer, for the screens that watch someone move.
final trackedJobProvider = StreamProvider.family<Job?, String>((ref, jobId) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  while (true) {
    try {
      yield await api.job(jobId);
    } on ApiException {
      yield null;
    }
    await Future<void>.delayed(const Duration(seconds: 10));
  }
});

/// The caller's own worker profile, or null if they are not a worker yet.
///
/// Null is an ordinary answer, not an error: "have you registered to work" is
/// the question the account screen asks on every load.
final myWorkerProfileProvider = FutureProvider<Worker?>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).myWorkerProfile();
});

/// The worker's own live bids, polled so a counter-offer surfaces without them
/// hunting for the job again on the open board.
final myBidsProvider = StreamProvider<List<MyBid>>((ref) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) {
    yield const [];
    return;
  }
  while (true) {
    try {
      yield await api.myBids();
    } on ApiException {
      yield const [];
    }
    await Future<void>.delayed(const Duration(seconds: 10));
  }
});

/// Live search state for a bidding job, polled while the customer watches.
///
/// Each poll also widens the invitation server-side, so workers who have just
/// come free are reached without the customer touching anything.
final bidSearchProvider = StreamProvider.family<BidSearch?, String>((ref, jobId) async* {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  while (true) {
    try {
      yield await api.bidSearch(jobId);
    } on ApiException {
      yield null;
    }
    await Future<void>.delayed(const Duration(seconds: 6));
  }
});

/// The offer currently out on a job the customer is watching.
final jobOfferProvider = StreamProvider.family<Offer?, String>((ref, jobId) async* {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  while (true) {
    try {
      yield await api.jobOffer(jobId);
    } on ApiException {
      yield null;
    }
    await Future<void>.delayed(const Duration(seconds: 5));
  }
});

final openJobsProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).openJobs();
});

/// Work the worker currently holds.
///
/// Unfiltered this returned every job they had ever been assigned, so
/// "Assigned to me" filled up with cancelled and paid ones and the work they
/// actually had to do was buried among them.
final workerJobsProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).jobs(role: 'worker', active: true);
});

/// Work the worker has finished or lost.
final workerHistoryProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).jobs(role: 'worker', active: false);
});
