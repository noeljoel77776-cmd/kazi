import 'dart:io';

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
  if (Platform.isAndroid) return 'http://10.0.2.2:4000/api/v1';
  return 'http://127.0.0.1:4000/api/v1';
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

  /// Called when the refresh token is rejected, so the app can sign out.
  void Function()? onUnauthenticated;

  Future<bool> _refresh() async {
    final refresh = await tokens.refresh;
    if (refresh == null) return false;
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/refresh',
      data: {'refresh_token': refresh},
      options: Options(headers: {'authorization': null}),
    );
    if (res.statusCode != 200 || res.data == null) {
      await tokens.clear();
      return false;
    }
    await tokens.save(Tokens.fromJson(res.data!));
    return true;
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool retry = true,
  }) async {
    final res = await _dio.request<dynamic>(
      path,
      data: body,
      queryParameters: query,
      options: Options(method: method),
    );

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
      final detail = data is Map && data['detail'] is String
          ? data['detail'] as String
          : 'Request failed ($status)';
      throw ApiException(status, detail);
    }
    return res.data;
  }

  Future<Map<String, dynamic>> _get(String p, [Map<String, dynamic>? q]) async =>
      (await _send('GET', p, query: q)) as Map<String, dynamic>;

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
    final res = await _post('/auth/phone/verify', {'phone': phone, 'code': code});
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

  /// Records why someone signed up. "hire" or "work".
  Future<User> chooseIntent(String intent) async =>
      User.fromJson(await _post('/me/onboarding', {'intent': intent}));

  Future<void> logout() async {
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

  Future<User> updateMe(Map<String, dynamic> patch) async =>
      User.fromJson((await _send('PATCH', '/me', body: patch)) as Map<String, dynamic>);

  // -------------------------------------------------------------- catalogue

  Future<List<Service>> services() async =>
      (await _getList('/services')).map((e) => Service.fromJson(e as Map<String, dynamic>)).toList();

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
  }) async {
    final rows = await _getList('/workers', {
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (service != null) 'service': service,
      if (verifiedOnly) 'verified_only': true,
    });
    return rows.map((e) => Worker.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Worker> worker(String id) async => Worker.fromJson(await _get('/workers/$id'));

  Future<List<Review>> workerReviews(String id) async =>
      (await _getList('/workers/$id/reviews'))
          .map((e) => Review.fromJson(e as Map<String, dynamic>))
          .toList();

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
  }) async =>
      Worker.fromJson(await _post('/workers/me/profile', {
        'headline': headline,
        if (bio != null && bio.isNotEmpty) 'bio': bio,
        'base_lat': lat,
        'base_lng': lng,
        'service_radius_km': radiusKm,
        'service_slugs': serviceSlugs,
      }));

  /// One price line: what they charge for a named piece of work.
  Future<Worker> addPrice({
    required String serviceSlug,
    required String label,
    required int amount,
    String unit = 'job',
  }) async =>
      Worker.fromJson(await _post('/workers/me/prices', {
        'service_slug': serviceSlug,
        'label': label,
        'amount': amount,
        'unit': unit,
      }));

  /// Submits documents for an agent to review. Only storage references travel;
  /// the documents themselves never pass through the client.
  Future<void> submitVerification({
    required String level,
    List<String> documentRefs = const [],
  }) =>
      _send('POST', '/workers/me/verification',
          body: {'level': level, 'document_refs': documentRefs});

  Future<void> setAvailability(String availability) =>
      _send('PATCH', '/workers/me/availability', body: {'availability': availability});

  Future<void> updateLocation(double lat, double lng) =>
      _send('PATCH', '/workers/me/location', body: {'lat': lat, 'lng': lng});

  // ------------------------------------------------------- addresses/payment

  Future<List<Address>> addresses() async =>
      (await _getList('/me/addresses'))
          .map((e) => Address.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<Address> createAddress({
    required String label,
    required String line1,
    required double lat,
    required double lng,
    bool isDefault = false,
  }) async =>
      Address.fromJson(await _post('/me/addresses', {
        'label': label,
        'line1': line1,
        'city': 'Dar es Salaam',
        'lat': lat,
        'lng': lng,
        'is_default': isDefault,
      }));

  Future<List<PaymentMethod>> paymentMethods() async =>
      (await _getList('/me/payment-methods'))
          .map((e) => PaymentMethod.fromJson(e as Map<String, dynamic>))
          .toList();

  /// Only a masked handle is sent; the full number never leaves the device.
  Future<PaymentMethod> addPaymentMethod(String msisdn, {bool isDefault = false}) async {
    final digits = msisdn.replaceAll(RegExp(r'\D'), '');
    return PaymentMethod.fromJson(await _post('/me/payment-methods', {
      'type': 'mobile_money',
      'label': 'Mobile money',
      'masked_ref': '•••${digits.substring(digits.length - 3)}',
      'is_default': isDefault,
    }));
  }

  Future<List<AppNotification>> notifications() async =>
      (await _getList('/me/notifications'))
          .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
          .toList();

  // -------------------------------------------------------------------- jobs

  Future<AssistResult> assist(String description) async =>
      AssistResult.fromJson(await _post('/jobs/assist', {'description': description}));

  Future<Job> createJob(Map<String, dynamic> body) async =>
      Job.fromJson(await _post('/jobs', body));

  Future<List<Job>> jobs({String role = 'customer', bool? active}) async {
    final rows = await _getList('/jobs', {
      'role': role,
      if (active != null) 'active': active,
    });
    return rows.map((e) => Job.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Job>> openJobs() async =>
      (await _getList('/jobs/open')).map((e) => Job.fromJson(e as Map<String, dynamic>)).toList();

  Future<Job> job(String id) async => Job.fromJson(await _get('/jobs/$id'));

  Future<List<Worker>> matches(String jobId) async =>
      (await _getList('/jobs/$jobId/matches'))
          .map((e) => Worker.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<BidSearch> bidSearch(String jobId) async =>
      BidSearch.fromJson(await _get('/jobs/$jobId/search'));

  Future<Job> setStatus(String jobId, String status) async =>
      Job.fromJson(await _post('/jobs/$jobId/status', {'status': status}));

  Future<Job> cancelJob(String jobId, String reason) async =>
      Job.fromJson(await _post('/jobs/$jobId/cancel', {'reason': reason}));

  Future<Job> assign(String jobId, String workerId) async =>
      Job.fromJson(await _post('/jobs/$jobId/assign/$workerId'));

  // ---------------------------------------------------------- dispatch offers

  /// Live offers waiting on this worker's answer.
  Future<List<Offer>> myOffers() async =>
      (await _getList('/jobs/offers/mine'))
          .map((e) => Offer.fromJson(e as Map<String, dynamic>))
          .toList();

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

  Future<List<Bid>> bids(String jobId) async =>
      (await _getList('/jobs/$jobId/bids')).map((e) => Bid.fromJson(e as Map<String, dynamic>)).toList();

  Future<Bid> submitBid(
    String jobId, {
    required int amount,
    required String duration,
    required String message,
  }) async =>
      Bid.fromJson(await _post('/jobs/$jobId/bids', {
        'amount': amount,
        'estimated_duration': duration,
        'message': message,
      }));

  Future<Job> acceptBid(String jobId, String bidId) async =>
      Job.fromJson(await _post('/jobs/$jobId/bids/$bidId/accept'));

  /// Counter a bid. The customer counters the worker's price; the worker comes
  /// back with a revision. Either way the number on the table moves.
  /// The conversation on a job. Only the customer and the assigned worker can
  /// read or write it.
  Future<List<JobMessage>> jobMessages(String jobId) async =>
      (await _getList('/jobs/$jobId/messages'))
          .map((e) => JobMessage.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<JobMessage> sendJobMessage(String jobId, String body) async =>
      JobMessage.fromJson(await _post('/jobs/$jobId/messages', {'body': body}));

  Future<Bid> counterBid(String jobId, String bidId, int amount, String? note) async =>
      Bid.fromJson(await _post('/jobs/$jobId/bids/$bidId/counter', {
        'amount': amount,
        if (note != null && note.isNotEmpty) 'note': note,
      }));

  /// The worker's own live bids, for the inbox on their home screen.
  Future<List<MyBid>> myBids() async => (await _getList('/jobs/bids/mine'))
      .map((e) => MyBid.fromJson(e as Map<String, dynamic>))
      .toList();

  /// Either side walks away: the worker withdraws, the customer declines.
  Future<Bid> withdrawBid(String jobId, String bidId) async =>
      Bid.fromJson(await _post('/jobs/$jobId/bids/$bidId/withdraw'));

  // ----------------------------------------------------------------- payment

  Future<PaymentQuote> quote(String jobId) async =>
      PaymentQuote.fromJson(await _get('/jobs/$jobId/payment/quote'));

  Future<Payment> pay(String jobId, String methodId) async =>
      Payment.fromJson(await _post('/jobs/$jobId/payment', {'payment_method_id': methodId}));

  // ------------------------------------------------------------------- trust

  /// Reports a person to the trust and safety team. A report is a message to
  /// an agent, never an automatic penalty.
  Future<void> report({
    required String subjectId,
    String? jobId,
    required String category,
    required String body,
  }) =>
      _send('POST', '/complaints', body: {
        'subject_id': subjectId,
        if (jobId != null) 'job_id': jobId,
        'category': category,
        'body': body,
      });

  /// Opening a dispute freezes the job until an agent decides.
  Future<void> openDispute(String jobId, String reason) =>
      _send('POST', '/jobs/$jobId/disputes', body: {'reason': reason});

  // ----------------------------------------------------------------- reviews

  Future<Review> review(String jobId, Map<String, dynamic> body) async =>
      Review.fromJson(await _post('/jobs/$jobId/reviews', body));
}
