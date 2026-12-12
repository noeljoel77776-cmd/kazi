import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Base URL of the KAZI API.
///
/// Override at build time:
///   flutter run --dart-define=KAZI_API=https://api.kazi.co.tz/api/v1
///
/// The defaults point at a backend on the developer's machine — 10.0.2.2 is how
/// the Android emulator reaches the host.
String _defaultBase() {
  const fromEnv = String.fromEnvironment('KAZI_API');
  if (fromEnv.isNotEmpty) return fromEnv;
  // The Android emulator reaches the host machine at 10.0.2.2.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:4000/api/v1';
  }
  if (kIsWeb) return 'http://localhost:4000/api/v1';
  return 'http://127.0.0.1:4000/api/v1';
}

/// A 422's field errors in words a person can act on, instead of
/// "Request failed (422)". Unknown fields fall back to the server's message.
String _fieldErrors(List<dynamic> errors, {bool swahili = false}) {
  const plain = {
    'description': ('Describe the job.', 'Eleza kazi.'),
    'task': ('Give the job a short title.', 'Ipe kazi jina fupi.'),
    'estimated_duration': (
      'Say roughly how long it takes.',
      'Sema itachukua muda gani.',
    ),
    'budget_min': ('Enter the lowest price.', 'Weka bei ya chini.'),
    'budget_max': (
      'The highest price must be the same as or more than the lowest.',
      'Bei ya juu lazima iwe sawa au zaidi ya bei ya chini.',
    ),
    'service_slug': ('Choose the kind of work.', 'Chagua aina ya kazi.'),
    'scheduled_for': ('Choose when it should happen.', 'Chagua lini ifanyike.'),
    'amount': ('Enter your price.', 'Weka bei yako.'),
    'message': ('Write a short message.', 'Andika ujumbe mfupi.'),
    'body': ('Write a message.', 'Andika ujumbe.'),
  };
  String pick((String, String) p) => swahili ? p.$2 : p.$1;
  final lines = <String>{};
  for (final e in errors) {
    if (e is! Map) continue;
    final loc = (e['loc'] as List?)?.map((x) => '$x').toList() ?? const [];
    final field = loc.isEmpty ? '' : loc.last;
    final msg = '${e['msg'] ?? ''}';
    if (msg.contains('address_id') || msg.contains('lat and lng')) {
      lines.add(
        pick((
          'We could not tell where the job is. Turn on location or pick a saved address.',
          'Hatukuweza kujua kazi iko wapi. Washa location au chagua anwani uliyohifadhi.',
        )),
      );
    } else {
      final known = plain[field];
      lines.add(
        known != null ? pick(known) : msg.replaceFirst('Value error, ', ''),
      );
    }
  }
  return lines.isEmpty
      ? pick(('Some details are missing.', 'Baadhi ya taarifa hazipo.'))
      : lines.join(' ');
}

class ApiException implements Exception {
  ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class TokenStore {
  static const _access = 'kazi.access';
  static const _refresh = 'kazi.refresh';
  final _storage = const FlutterSecureStorage();

  Future<String?> get access => _storage.read(key: _access);
  Future<String?> get refresh => _storage.read(key: _refresh);

  Future<void> save(Tokens t) async {
    await _storage.write(key: _access, value: t.access);
    await _storage.write(key: _refresh, value: t.refresh);
  }

  Future<void> clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
  }
}

class ApiClient {
  ApiClient({String? baseUrl, TokenStore? store})
    : tokens = store ?? TokenStore(),
      _dio = Dio(
        BaseOptions(
          baseUrl: baseUrl ?? _defaultBase(),
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          contentType: 'application/json',
          // Errors are turned into ApiException below, so let any status pass.
          validateStatus: (_) => true,
        ),
      ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          options.headers['accept-language'] = language?.call() ?? 'en';
          final token = await tokens.access;
          if (token != null) {
            options.headers['authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;
  final TokenStore tokens;

  /// Where the API lives, for the live-updates socket beside it.
  String get baseUrl => _dio.options.baseUrl;

  /// Makes sure the access token is fresh (refreshing it if it has expired),
  /// for connections that cannot refresh on their own, like the socket.
  Future<String?> freshAccessToken() async {
    try {
      await _send('GET', '/me/notifications/unread');
    } on ApiException {
      /* the token is whatever it is; the socket will say if it is refused */
    }
    return tokens.access;
  }

  /// Called when the refresh token is rejected, so the app can sign out.
  void Function()? onUnauthenticated;

  /// The language the app is showing ("en" or "sw"), sent with every request
  /// so the server answers errors in it.
  String Function()? language;

  /// The refresh in flight, shared by every request that hit a 401 meanwhile.
  ///
  /// Refresh tokens are single use. When an access token expired, the ten or
  /// so live polls all got 401 together and each refreshed with the same
  /// token: the first won, the rest were refused, and a refusal signs the
  /// person out — so coming back to the app after an hour logged them out.
  Future<bool>? _refreshing;

  Future<bool> _refresh() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final refresh = await tokens.refresh;
    if (refresh == null) return false;
    final Response<Map<String, dynamic>> res;
    try {
      res = await _dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': refresh},
        options: Options(headers: {'authorization': null}),
      );
    } on DioException {
      // Offline is not a refused token: keep the session, report no signal.
      throw _offline();
    }
    if (res.statusCode != 200 || res.data == null) {
      await tokens.clear();
      return false;
    }
    await tokens.save(Tokens.fromJson(res.data!));
    return true;
  }

  ApiException _offline() => ApiException(
    0,
    language?.call() == 'sw'
        ? 'Hakuna mtandao. Angalia muunganisho wako na ujaribu tena.'
        : 'No connection. Check your network and try again.',
  );

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool retry = true,
  }) async {
    final Response<dynamic> res;
    try {
      res = await _dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(method: method),
      );
    } on DioException {
      // No signal, a timeout, a dropped connection. Every caller and every
      // live poll handles ApiException; a raw DioException got past them and
      // ended the poll for good — the searching map froze at "0 reached, 0s"
      // after one blip on a weak mobile network.
      throw _offline();
    }

    final status = res.statusCode ?? 0;

    // One transparent refresh, then hand control back to the app.
    if (status == 401 && retry) {
      if (await _refresh()) {
        return _send(method, path, body: body, query: query, retry: false);
      }
      // The refresh token is gone or rejected. Clear the session so the router
      // sends the person to sign-in rather than leaving an error on screen.
      await tokens.clear();
      onUnauthenticated?.call();
      throw ApiException(401, 'Your session ended. Please sign in again.');
    }

    if (status >= 400) {
      final data = res.data;
      final detail = data is Map ? data['detail'] : null;
      throw ApiException(
        status,
        detail is String
            ? detail
            : detail is List
            ? _fieldErrors(detail, swahili: language?.call() == 'sw')
            : 'Request failed ($status)',
      );
    }
    return res.data;
  }

  Future<Map<String, dynamic>> _get(
    String p, [
    Map<String, dynamic>? q,
  ]) async => (await _send('GET', p, query: q)) as Map<String, dynamic>;

  Future<List<dynamic>> _getList(String p, [Map<String, dynamic>? q]) async =>
      (await _send('GET', p, query: q)) as List<dynamic>;

  Future<Map<String, dynamic>> _post(String p, [Object? body]) async =>
      (await _send('POST', p, body: body)) as Map<String, dynamic>;

  // ------------------------------------------------------------------ auth

  Future<String?> startPhone(String phone, {String? fullName}) async {
    final res = await _post('/auth/phone/start', {
      'phone': phone,
      if (fullName != null && fullName.isNotEmpty) 'full_name': fullName,
    });
    return res['dev_code'] as String?;
  }

  Future<Tokens> verifyPhone(String phone, String code) async {
    final res = await _post('/auth/phone/verify', {
      'phone': phone,
      'code': code,
    });
    final t = Tokens.fromJson(res);
    await tokens.save(t);
    return t;
  }

  /// Exchanges an Apple or Google identity token for a KAZI session.
  ///
  /// The provider token is verified server-side; nothing about the person is
  /// taken on the client's word.
  Future<Tokens> socialSignIn({
    required String provider,
    required String idToken,
    String? fullName,
  }) async {
    final res = await _post('/auth/social', {
      'provider': provider,
      'id_token': idToken,
      if (fullName != null && fullName.isNotEmpty) 'full_name': fullName,
    });
    final t = Tokens.fromJson(res);
    await tokens.save(t);
    return t;
  }

  Future<User> me() async => User.fromJson(await _get('/auth/me'));

  /// The latest registration, or null when they have never submitted one.
  Future<Registration?> myRegistration() async {
    final res = await _send('GET', '/me/registration');
    return res is Map<String, dynamic> ? Registration.fromJson(res) : null;
  }

  /// A citizenship document and the place they live, for an administrator to
  /// check. [gpsLat]/[gpsLng] are the phone's own fix: the server refuses a
  /// registration made with location off.
  Future<User> submitRegistration({
    required String intent,
    required String documentType,
    required String documentMediaId,
    String? documentNumber,
    required double lat,
    required double lng,
    required double gpsLat,
    required double gpsLng,
    double? accuracyM,
    String? placeLabel,
  }) async => User.fromJson(
    await _post('/me/registration', {
      'intent': intent,
      'document_type': documentType,
      'document_media_id': documentMediaId,
      if (documentNumber != null && documentNumber.trim().isNotEmpty)
        'document_number': documentNumber.trim(),
      'lat': lat,
      'lng': lng,
      'gps_lat': gpsLat,
      'gps_lng': gpsLng,
      if (accuracyM != null) 'accuracy_m': accuracyM,
      if (placeLabel != null) 'place_label': placeLabel,
    }),
  );

  /// This phone's push token, once registered for the signed-in account.
  String? _pushToken;

  Future<void> registerDevice(String token, String platform) async {
    await _send(
      'POST',
      '/me/devices',
      body: {'token': token, 'platform': platform},
    );
    _pushToken = token;
  }

  Future<void> logout() async {
    // First, while still signed in: stop this account's pushes to this phone.
    final push = _pushToken;
    if (push != null) {
      _pushToken = null;
      try {
        await _send('DELETE', '/me/devices/${Uri.encodeComponent(push)}');
      } on ApiException {
        // Offline: the next account to sign in here takes the token over.
      }
    }
    final refresh = await tokens.refresh;
    if (refresh != null) {
      try {
        await _send('POST', '/auth/logout', body: {'refresh_token': refresh});
      } on ApiException {
        // Already revoked — clearing locally is enough.
      }
    }
    await tokens.clear();
  }

  Future<User> updateMe(Map<String, dynamic> patch) async => User.fromJson(
    (await _send('PATCH', '/me', body: patch)) as Map<String, dynamic>,
  );

  // -------------------------------------------------------------- catalogue

  Future<List<Service>> services() async => (await _getList(
    '/services',
  )).map((e) => Service.fromJson(e as Map<String, dynamic>)).toList();

  // --------------------------------------------------------------------- geo

  /// Names a GPS position so the customer never types an address.
  Future<Place> reverseGeocode(double lat, double lng) async =>
      Place.fromJson(await _get('/geo/reverse', {'lat': lat, 'lng': lng}));

  // ----------------------------------------------------------------- workers

  Future<List<Worker>> workers({
    double? lat,
    double? lng,
    String? service,
    bool verifiedOnly = false,
    String? query,
    bool availableNow = false,
    double minRating = 0,
    double? maxKm,
    String sort = 'nearest',
    int limit = 50,
  }) async {
    final rows = await _getList('/workers', {
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (service != null) 'service': service,
      if (verifiedOnly) 'verified_only': true,
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (availableNow) 'available_now': true,
      if (minRating > 0) 'min_rating': minRating,
      if (maxKm != null) 'max_km': maxKm,
      'sort': sort,
      'limit': limit,
    });
    return rows.map((e) => Worker.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Worker> worker(String id) async =>
      Worker.fromJson(await _get('/workers/$id'));

  Future<List<Review>> workerReviews(String id) async => (await _getList(
    '/workers/$id/reviews',
  )).map((e) => Review.fromJson(e as Map<String, dynamic>)).toList();

  /// The caller's own worker profile, or null if they have not registered.
  Future<Worker?> myWorkerProfile() async {
    final raw = await _send('GET', '/workers/me');
    return raw == null ? null : Worker.fromJson(raw as Map<String, dynamic>);
  }

  /// Registers the caller as a worker, or updates the profile they have.
  ///
  /// This is the call that grants the worker role, so the session has to be
  /// restored afterwards or the app keeps treating them as a customer.
  Future<Worker> saveWorkerProfile({
    required String headline,
    String? bio,
    required double lat,
    required double lng,
    required double radiusKm,
    required List<String> serviceSlugs,
  }) async => Worker.fromJson(
    await _post('/workers/me/profile', {
      'headline': headline,
      if (bio != null && bio.isNotEmpty) 'bio': bio,
      'base_lat': lat,
      'base_lng': lng,
      'service_radius_km': radiusKm,
      'service_slugs': serviceSlugs,
    }),
  );

  /// Changes only what is passed: headline, about text, travel distance.
  Future<Worker> editWorkerProfile({
    String? headline,
    String? bio,
    double? radiusKm,
  }) async => Worker.fromJson(
    (await _send(
          'PATCH',
          '/workers/me/profile',
          body: {
            'headline': ?headline,
            'bio': ?bio,
            'service_radius_km': ?radiusKm,
          },
        ))
        as Map<String, dynamic>,
  );

  /// The full set of services they offer; new ones start unverified.
  Future<Worker> setSkills(List<String> serviceSlugs) async => Worker.fromJson(
    (await _send(
          'PUT',
          '/workers/me/skills',
          body: {'service_slugs': serviceSlugs},
        ))
        as Map<String, dynamic>,
  );

  /// One price line: what they charge for a named piece of work.
  Future<Worker> addPrice({
    required String serviceSlug,
    required String label,
    required int amount,
    String unit = 'job',
  }) async => Worker.fromJson(
    await _post('/workers/me/prices', {
      'service_slug': serviceSlug,
      'label': label,
      'amount': amount,
      'unit': unit,
    }),
  );

  /// Submits documents for an agent to review. Only references travel here;
  /// the documents themselves were uploaded by [uploadMedia] beforehand.
  Future<VerificationRequest> submitVerification({
    required String level,
    List<String> documentRefs = const [],
  }) async => VerificationRequest.fromJson(
    await _post('/workers/me/verification', {
      'level': level,
      'document_refs': documentRefs,
    }),
  );

  /// What this worker has submitted, and what became of it.
  Future<List<VerificationRequest>> myVerifications() async =>
      (await _getList('/workers/me/verification'))
          .map((e) => VerificationRequest.fromJson(e as Map<String, dynamic>))
          .toList();

  /// What this worker has earned, is owed and has been paid.
  Future<Earnings> earnings() async =>
      Earnings.fromJson(await _get('/workers/me/earnings'));

  Future<void> setAvailability(String availability) => _send(
    'PATCH',
    '/workers/me/availability',
    body: {'availability': availability},
  );

  Future<void> updateLocation(double lat, double lng) =>
      _send('PATCH', '/workers/me/location', body: {'lat': lat, 'lng': lng});

  // ----------------------------------------------------------------- media

  /// Absolute URL for a media path the API returned.
  ///
  /// The API returns paths because only the client knows which backend it is
  /// talking to. The signature is already in the path, so the result goes
  /// straight into an [Image.network] with no header of its own.
  String mediaUrl(String path) => '${_dio.options.baseUrl}$path';

  /// Uploads one file and returns the reference to submit with a job or a
  /// verification request.
  ///
  /// The declared MIME type is not sent: the server identifies the file from
  /// its bytes, and a header claiming otherwise is exactly what it is guarding
  /// against.
  Future<Media> uploadMedia(XFile file, String kind) async {
    final form = FormData.fromMap({
      'kind': kind,
      // Bytes, not a path: a browser has no file path to give.
      'file': MultipartFile.fromBytes(
        await file.readAsBytes(),
        filename: file.name,
      ),
    });
    final res = await _send('POST', '/media', body: form);
    return Media.fromJson(res as Map<String, dynamic>);
  }

  /// Discards an upload nothing references yet.
  Future<void> deleteMedia(String id) => _send('DELETE', '/media/$id');

  // ------------------------------------------------------- addresses/payment

  Future<List<Address>> addresses() async => (await _getList(
    '/me/addresses',
  )).map((e) => Address.fromJson(e as Map<String, dynamic>)).toList();

  Future<Address> createAddress({
    required String label,
    required String line1,
    required double lat,
    required double lng,
    bool isDefault = false,
  }) async => Address.fromJson(
    await _post('/me/addresses', {
      'label': label,
      'line1': line1,
      'city': 'Dar es Salaam',
      'lat': lat,
      'lng': lng,
      'is_default': isDefault,
    }),
  );

  Future<List<PaymentMethod>> paymentMethods() async => (await _getList(
    '/me/payment-methods',
  )).map((e) => PaymentMethod.fromJson(e as Map<String, dynamic>)).toList();

  /// Only a masked handle is sent; the full number never leaves the device.
  Future<PaymentMethod> addPaymentMethod(
    String msisdn, {
    bool isDefault = false,
    String network = 'Mobile money',
  }) async {
    final digits = msisdn.replaceAll(RegExp(r'\D'), '');
    return PaymentMethod.fromJson(
      await _post('/me/payment-methods', {
        'type': 'mobile_money',
        'label': network,
        'masked_ref': '•••${digits.substring(digits.length - 3)}',
        'is_default': isDefault,
      }),
    );
  }

  Future<void> makeDefaultPaymentMethod(String id) =>
      _send('POST', '/me/payment-methods/$id/default');

  Future<void> deletePaymentMethod(String id) =>
      _send('DELETE', '/me/payment-methods/$id');

  /// Newest first; pass the last id you have as [before] for the next page.
  Future<List<AppNotification>> notifications({
    String? before,
    int limit = 30,
  }) async => (await _getList('/me/notifications', {
    'limit': limit,
    'before': ?before,
  })).map((e) => AppNotification.fromJson(e as Map<String, dynamic>)).toList();

  /// How this person pays KAZI, and the monthly plan on offer.
  Future<Billing> billing() async =>
      Billing.fromJson(await _get('/me/billing'));

  Future<Billing> subscribe(
    String paymentMethodId, {
    String cycle = 'month',
  }) async => Billing.fromJson(
    await _post('/me/billing/subscribe', {
      'payment_method_id': paymentMethodId,
      'cycle': cycle,
    }),
  );

  Future<Billing> cancelPlan() async =>
      Billing.fromJson(await _post('/me/billing/cancel'));

  Future<Billing> resumePlan() async =>
      Billing.fromJson(await _post('/me/billing/resume'));

  /// What this customer has spent, and what they still owe.
  Future<Spending> spending() async =>
      Spending.fromJson(await _get('/me/spending'));

  /// The number on the bell.
  Future<int> unreadNotifications() async =>
      ((await _get('/me/notifications/unread'))['unread'] as num?)?.toInt() ??
      0;

  Future<void> markNotificationRead(String id) =>
      _send('POST', '/me/notifications/$id/read');

  Future<void> markAllNotificationsRead() =>
      _send('POST', '/me/notifications/read-all');

  // -------------------------------------------------------------------- jobs

  Future<AssistResult> assist(String description) async =>
      AssistResult.fromJson(
        await _post('/jobs/assist', {'description': description}),
      );

  Future<Job> createJob(Map<String, dynamic> body) async =>
      Job.fromJson(await _post('/jobs', body));

  Future<List<Job>> jobs({String role = 'customer', bool? active}) async {
    final rows = await _getList('/jobs', {
      'role': role,
      if (active != null) 'active': active,
    });
    return rows.map((e) => Job.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Finished jobs, filtered, sorted and paged by the server. [query] holds
  /// the filter's parameters (see HistoryFilter.params).
  Future<HistoryPage> jobHistory(
    Map<String, dynamic> query, {
    int offset = 0,
    int limit = 20,
  }) async => HistoryPage.fromJson(
    await _get('/jobs/history', {...query, 'offset': offset, 'limit': limit}),
  );

  /// Posts a request for several people; returns the request's id.
  Future<String> createTeamRequest(Map<String, dynamic> body) async =>
      (await _post('/team-requests', body))['id'] as String;

  Future<TeamRequest> teamRequest(String id) async =>
      TeamRequest.fromJson(await _get('/team-requests/$id'));

  /// "I have enough people": the open places close.
  Future<void> closeTeamRequest(String id) =>
      _send('POST', '/team-requests/$id/close', body: const {});

  /// Accepts an offer on whichever place it is on now.
  Future<void> acceptBidOn(String jobId, String bidId) =>
      _send('POST', '/jobs/$jobId/bids/$bidId/accept');

  Future<List<Job>> openJobs() async => (await _getList(
    '/jobs/open',
  )).map((e) => Job.fromJson(e as Map<String, dynamic>)).toList();

  Future<Job> job(String id) async => Job.fromJson(await _get('/jobs/$id'));

  Future<List<Worker>> matches(String jobId) async => (await _getList(
    '/jobs/$jobId/matches',
  )).map((e) => Worker.fromJson(e as Map<String, dynamic>)).toList();

  Future<BidSearch> bidSearch(String jobId) async =>
      BidSearch.fromJson(await _get('/jobs/$jobId/search'));

  /// [lat]/[lng] are the phone's position at the tap — required by the API
  /// for "arrived" and "in_progress", which must happen at the job.
  Future<Job> setStatus(
    String jobId,
    String status, {
    double? lat,
    double? lng,
  }) async => Job.fromJson(
    await _post('/jobs/$jobId/status', {
      'status': status,
      'lat': ?lat,
      'lng': ?lng,
    }),
  );

  /// Help, now: tells every member of KAZI staff who, which job and where.
  Future<void> sos(String jobId, {double? lat, double? lng}) =>
      _send('POST', '/jobs/$jobId/sos', body: {'lat': ?lat, 'lng': ?lng});

  /// The reasons this person may give for cancelling this job.
  Future<List<CancelReason>> cancelReasons(String jobId) async =>
      (await _getList(
        '/jobs/$jobId/cancel-reasons',
      )).map((e) => CancelReason.fromJson(e as Map<String, dynamic>)).toList();

  /// [reason] is a code from [cancelReasons]; [note] is required for "other".
  Future<Job> cancelJob(String jobId, String reason, {String? note}) async =>
      Job.fromJson(
        await _post('/jobs/$jobId/cancel', {
          'reason': reason,
          if (note != null && note.isNotEmpty) 'note': note,
        }),
      );

  Future<Job> assign(String jobId, String workerId) async =>
      Job.fromJson(await _post('/jobs/$jobId/assign/$workerId'));

  // ---------------------------------------------------------- dispatch offers

  /// Live offers waiting on this worker's answer.
  Future<List<Offer>> myOffers() async => (await _getList(
    '/jobs/offers/mine',
  )).map((e) => Offer.fromJson(e as Map<String, dynamic>)).toList();

  /// The offer currently out on a job, so the customer can watch it run.
  Future<Offer?> jobOffer(String jobId) async {
    final data = await _send('GET', '/jobs/$jobId/offer');
    if (data == null) return null;
    return Offer.fromJson(data as Map<String, dynamic>);
  }

  Future<Job> acceptOffer(String jobId) async =>
      Job.fromJson(await _post('/jobs/$jobId/offer/accept'));

  /// Passing moves the job straight to the next nearby worker.
  Future<Offer?> declineOffer(String jobId, {String? reason}) async {
    final data = await _send(
      'POST',
      '/jobs/$jobId/offer/decline',
      body: {'reason': reason},
    );
    if (data == null) return null;
    return Offer.fromJson(data as Map<String, dynamic>);
  }

  // -------------------------------------------------------------------- bids

  Future<List<Bid>> bids(String jobId) async => (await _getList(
    '/jobs/$jobId/bids',
  )).map((e) => Bid.fromJson(e as Map<String, dynamic>)).toList();

  Future<Bid> submitBid(
    String jobId, {
    required int amount,
    required String duration,
    required String message,
  }) async => Bid.fromJson(
    await _post('/jobs/$jobId/bids', {
      'amount': amount,
      'estimated_duration': duration,
      'message': message,
    }),
  );

  Future<Job> acceptBid(String jobId, String bidId) async =>
      Job.fromJson(await _post('/jobs/$jobId/bids/$bidId/accept'));

  /// Counter a bid. The customer counters the worker's price; the worker comes
  /// back with a revision. Either way the number on the table moves.
  /// The conversation on a job. Only the customer and the assigned worker can
  /// read or write it.
  Future<List<JobMessage>> jobMessages(String jobId) async => (await _getList(
    '/jobs/$jobId/messages',
  )).map((e) => JobMessage.fromJson(e as Map<String, dynamic>)).toList();

  /// Every conversation this account is in, newest first.
  Future<List<Conversation>> conversations() async => (await _getList(
    '/me/conversations',
  )).map((e) => Conversation.fromJson(e as Map<String, dynamic>)).toList();

  /// Messages and whether the other side is typing, in one request.
  Future<ChatState> chat(String jobId) async {
    final j = await _get('/jobs/$jobId/chat');
    return ChatState(
      messages: (j['messages'] as List)
          .map((e) => JobMessage.fromJson(e as Map<String, dynamic>))
          .toList(),
      typing: j['typing'] as bool? ?? false,
    );
  }

  /// The messages without marking them read: for a badge, not for reading.
  Future<List<JobMessage>> peekMessages(String jobId) async => (await _getList(
    '/jobs/$jobId/messages',
    {'peek': true},
  )).map((e) => JobMessage.fromJson(e as Map<String, dynamic>)).toList();

  /// Tells the other side this person is typing. Fire and forget.
  Future<void> typing(String jobId) => _send('POST', '/jobs/$jobId/typing');

  Future<JobMessage> sendJobMessage(String jobId, String body) async =>
      JobMessage.fromJson(await _post('/jobs/$jobId/messages', {'body': body}));

  Future<Bid> counterBid(
    String jobId,
    String bidId,
    int amount,
    String? note,
  ) async => Bid.fromJson(
    await _post('/jobs/$jobId/bids/$bidId/counter', {
      'amount': amount,
      if (note != null && note.isNotEmpty) 'note': note,
    }),
  );

  /// The worker's own live bids, for the inbox on their home screen.
  Future<List<MyBid>> myBids() async => (await _getList(
    '/jobs/bids/mine',
  )).map((e) => MyBid.fromJson(e as Map<String, dynamic>)).toList();

  /// Either side walks away: the worker withdraws, the customer declines.
  Future<Bid> withdrawBid(String jobId, String bidId) async =>
      Bid.fromJson(await _post('/jobs/$jobId/bids/$bidId/withdraw'));

  // ----------------------------------------------------------------- payment

  Future<PaymentQuote> quote(String jobId) async =>
      PaymentQuote.fromJson(await _get('/jobs/$jobId/payment/quote'));

  Future<Payment> pay(String jobId, String methodId) async => Payment.fromJson(
    await _post('/jobs/$jobId/payment', {'payment_method_id': methodId}),
  );

  // ------------------------------------------------------------------- trust

  /// Reports a person to the trust and safety team. A report is a message to
  /// an agent, never an automatic penalty.
  Future<void> report({
    required String subjectId,
    String? jobId,
    required String category,
    required String body,
  }) => _send(
    'POST',
    '/complaints',
    body: {
      'subject_id': subjectId,
      if (jobId != null) 'job_id': jobId,
      'category': category,
      'body': body,
    },
  );

  /// Opening a dispute freezes the job until an agent decides.
  Future<void> openDispute(String jobId, String reason) =>
      _send('POST', '/jobs/$jobId/disputes', body: {'reason': reason});

  // ----------------------------------------------------------------- reviews

  Future<Review> review(String jobId, Map<String, dynamic> body) async =>
      Review.fromJson(await _post('/jobs/$jobId/reviews', body));
}
