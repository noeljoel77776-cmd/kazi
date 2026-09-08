/// Response models mirroring the FastAPI schemas.
library;

int _int(dynamic v, [int fallback = 0]) =>
    v is int ? v : (v is num ? v.toInt() : fallback);
double _double(dynamic v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;

class Tokens {
  Tokens({required this.access, required this.refresh});
  final String access;
  final String refresh;

  factory Tokens.fromJson(Map<String, dynamic> j) =>
      Tokens(access: j['access_token'] as String, refresh: j['refresh_token'] as String);
}

class User {
  User({
    required this.id,
    required this.phone,
    required this.fullName,
    required this.roles,
    required this.locale,
    required this.phoneVerified,
    required this.initials,
    this.onboardedAt,
  });

  final String id;
  final String phone;
  final String fullName;
  final List<String> roles;
  final String locale;
  final bool phoneVerified;
  final String initials;

  /// Null until they have said why they are here. The app asks once.
  final DateTime? onboardedAt;

  bool get needsOnboarding => onboardedAt == null;

  bool get isWorker => roles.contains('worker');
  bool get isAgent => roles.contains('agent');
  bool get isAdmin => roles.contains('admin');

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as String,
        phone: j['phone'] as String,
        fullName: j['full_name'] as String,
        roles: (j['roles'] as List).cast<String>(),
        locale: j['locale'] as String? ?? 'en',
        phoneVerified: j['phone_verified'] as bool? ?? false,
        onboardedAt: j['onboarded_at'] == null
            ? null
            : DateTime.tryParse(j['onboarded_at'] as String),
        initials: j['initials'] as String? ?? '?',
      );
}

class Address {
  Address({
    required this.id,
    required this.label,
    required this.line1,
    required this.city,
    required this.lat,
    required this.lng,
    required this.isDefault,
  });

  final String id;
  final String label;
  final String line1;
  final String city;
  final double lat;
  final double lng;
  final bool isDefault;

  factory Address.fromJson(Map<String, dynamic> j) => Address(
        id: j['id'] as String,
        label: j['label'] as String,
        line1: j['line1'] as String,
        city: j['city'] as String? ?? 'Dar es Salaam',
        lat: _double(j['lat']),
        lng: _double(j['lng']),
        isDefault: j['is_default'] as bool? ?? false,
      );
}

/// A GPS position with a human-readable name.
class Place {
  Place({
    required this.label,
    required this.ward,
    required this.city,
    required this.lat,
    required this.lng,
    required this.resolved,
  });

  final String label;
  final String? ward;
  final String city;
  final double lat;
  final double lng;

  /// False when the geocoder was unreachable and [label] is coordinates.
  final bool resolved;

  factory Place.fromJson(Map<String, dynamic> j) => Place(
        label: j['label'] as String,
        ward: j['ward'] as String?,
        city: j['city'] as String? ?? 'Dar es Salaam',
        lat: _double(j['lat']),
        lng: _double(j['lng']),
        resolved: j['resolved'] as bool? ?? false,
      );
}

/// A common job within a service, with its typical time and price.
class ServiceTask {
  ServiceTask({
    required this.id,
    required this.nameEn,
    required this.nameSw,
    required this.typicalDuration,
    required this.priceMin,
    required this.priceMax,
  });

  final String id;
  final String nameEn;
  final String nameSw;
  final String typicalDuration;
  final int priceMin;
  final int priceMax;

  String name(bool swahili) => swahili ? nameSw : nameEn;

  factory ServiceTask.fromJson(Map<String, dynamic> j) => ServiceTask(
        id: j['id'] as String,
        nameEn: j['name_en'] as String,
        nameSw: j['name_sw'] as String,
        typicalDuration: j['typical_duration'] as String,
        priceMin: _int(j['price_min']),
        priceMax: _int(j['price_max']),
      );
}

class Service {
  Service({
    required this.id,
    required this.slug,
    required this.nameEn,
    required this.nameSw,
    required this.iconPath,
    required this.basePrice,
    required this.tasks,
  });

  final String id;
  final String slug;
  final String nameEn;
  final String nameSw;
  final String iconPath;
  final int basePrice;
  final List<ServiceTask> tasks;

  String name(bool swahili) => swahili ? nameSw : nameEn;

  factory Service.fromJson(Map<String, dynamic> j) => Service(
        id: j['id'] as String,
        slug: j['slug'] as String,
        nameEn: j['name_en'] as String,
        nameSw: j['name_sw'] as String,
        iconPath: j['icon_path'] as String? ?? '',
        basePrice: _int(j['base_price']),
        tasks: (j['tasks'] as List? ?? [])
            .map((e) => ServiceTask.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class WorkerSkill {
  WorkerSkill({
    required this.slug,
    required this.nameEn,
    required this.nameSw,
    required this.verified,
  });

  /// The service this skill is for. The API has always sent it; the client
  /// dropped it, which left no way to price a skill from the app.
  final String slug;
  final String nameEn;
  final String nameSw;
  final bool verified;

  String name(bool swahili) => swahili ? nameSw : nameEn;

  factory WorkerSkill.fromJson(Map<String, dynamic> j) => WorkerSkill(
        slug: j['slug'] as String? ?? '',
        nameEn: j['name_en'] as String,
        nameSw: j['name_sw'] as String,
        verified: j['verified'] as bool? ?? false,
      );
}

class PriceItem {
  PriceItem({required this.label, required this.amount, required this.unit});
  final String label;
  final int amount;
  final String unit;

  factory PriceItem.fromJson(Map<String, dynamic> j) => PriceItem(
        label: j['label'] as String,
        amount: _int(j['amount']),
        unit: j['unit'] as String? ?? 'job',
      );
}

class Worker {
  Worker({
    required this.id,
    required this.userId,
    required this.name,
    required this.initials,
    required this.headline,
    required this.bio,
    required this.verification,
    required this.availability,
    this.presence = 'offline',
    required this.rating,
    required this.ratingCount,
    required this.completedJobs,
    required this.completionRate,
    required this.onTimeRate,
    required this.repeatCustomerRate,
    required this.skills,
    required this.priceItems,
    required this.lat,
    required this.lng,
    this.distanceKm,
    this.etaMinutes,
    this.quotedPrice,
  });

  final String id;
  final String userId;
  final String name;
  final String initials;
  final String headline;
  final String? bio;
  final String? verification;
  final String availability;

  /// Derived server-side: "active" means available *and* heard from in the
  /// last few minutes, which `availability` alone cannot tell you.
  final String presence;

  bool get isActiveNow => presence == 'active';
  bool get isOnAJob => presence == 'on_a_job';
  final double rating;
  final int ratingCount;
  final int completedJobs;
  final double completionRate;
  final double onTimeRate;
  final double repeatCustomerRate;
  final List<WorkerSkill> skills;
  final List<PriceItem> priceItems;
  final double lat;
  final double lng;
  final double? distanceKm;
  final int? etaMinutes;
  final int? quotedPrice;

  bool get isVerified => verification != null;

  factory Worker.fromJson(Map<String, dynamic> j) => Worker(
        id: j['id'] as String,
        userId: j['user_id'] as String,
        name: j['name'] as String,
        initials: j['initials'] as String? ?? '?',
        headline: j['headline'] as String? ?? '',
        bio: j['bio'] as String?,
        verification: j['verification'] as String?,
        availability: j['availability'] as String? ?? 'offline',
        presence: j['presence'] as String? ?? 'offline',
        rating: _double(j['rating']),
        ratingCount: _int(j['rating_count']),
        completedJobs: _int(j['completed_jobs']),
        completionRate: _double(j['completion_rate'], 1),
        onTimeRate: _double(j['on_time_rate'], 1),
        repeatCustomerRate: _double(j['repeat_customer_rate']),
        skills: (j['skills'] as List? ?? [])
            .map((e) => WorkerSkill.fromJson(e as Map<String, dynamic>))
            .toList(),
        priceItems: (j['price_items'] as List? ?? [])
            .map((e) => PriceItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        lat: _double(j['lat']),
        lng: _double(j['lng']),
        distanceKm: j['distance_km'] == null ? null : _double(j['distance_km']),
        etaMinutes: j['eta_minutes'] == null ? null : _int(j['eta_minutes']),
        quotedPrice: j['quoted_price'] == null ? null : _int(j['quoted_price']),
      );
}

class Job {
  Job({
    required this.id,
    required this.reference,
    required this.status,
    required this.mode,
    required this.description,
    required this.task,
    required this.service,
    required this.estimatedDuration,
    required this.budgetMin,
    required this.budgetMax,
    required this.agreedPrice,
    required this.scheduledFor,
    required this.address,
    required this.customerId,
    required this.customerName,
    required this.worker,
    required this.bidCount,
    this.contactPhone,
    this.contactName,
  });

  final String id;
  final String reference;
  final String status;
  final String mode;
  final String description;
  final String task;
  final Service service;
  final String estimatedDuration;
  final int budgetMin;
  final int budgetMax;
  final int? agreedPrice;
  final DateTime scheduledFor;
  final Address address;
  final String customerId;
  final String customerName;
  final Worker? worker;
  final int bidCount;

  /// The other party's number, present only once a worker is assigned and only
  /// for the two people on the job.
  final String? contactPhone;
  final String? contactName;

  factory Job.fromJson(Map<String, dynamic> j) => Job(
        id: j['id'] as String,
        reference: j['reference'] as String,
        status: j['status'] as String,
        mode: j['mode'] as String,
        description: j['description'] as String,
        task: j['task'] as String,
        service: Service.fromJson(j['service'] as Map<String, dynamic>),
        estimatedDuration: j['estimated_duration'] as String,
        budgetMin: _int(j['budget_min']),
        budgetMax: _int(j['budget_max']),
        agreedPrice: j['agreed_price'] == null ? null : _int(j['agreed_price']),
        scheduledFor: DateTime.parse(j['scheduled_for'] as String),
        address: Address.fromJson(j['address'] as Map<String, dynamic>),
        customerId: j['customer_id'] as String,
        customerName: j['customer_name'] as String? ?? '',
        worker: j['worker'] == null
            ? null
            : Worker.fromJson(j['worker'] as Map<String, dynamic>),
        bidCount: _int(j['bid_count']),
        contactPhone: j['contact_phone'] as String?,
        contactName: j['contact_name'] as String?,
      );
}

/// One turn in a bid negotiation: who moved, to what number, and why.
/// One of the worker's own live bids, as the inbox on their home screen shows
/// it. Carries just enough of the job to be recognisable in a list.
class MyBid {
  MyBid({
    required this.bidId,
    required this.jobId,
    required this.jobReference,
    required this.jobTask,
    required this.serviceNameEn,
    required this.serviceNameSw,
    required this.amount,
    required this.currentAmount,
    required this.rounds,
    required this.status,
    required this.yourMove,
  });

  final String bidId;
  final String jobId;
  final String jobReference;
  final String jobTask;
  final String serviceNameEn;
  final String serviceNameSw;
  final int amount;
  final int currentAmount;
  final int rounds;
  final String status;
  final bool yourMove;

  factory MyBid.fromJson(Map<String, dynamic> j) => MyBid(
        bidId: j['bid_id'] as String,
        jobId: j['job_id'] as String,
        jobReference: j['job_reference'] as String,
        jobTask: j['job_task'] as String,
        serviceNameEn: j['service_name_en'] as String? ?? '',
        serviceNameSw: j['service_name_sw'] as String? ?? '',
        amount: _int(j['amount']),
        currentAmount: _int(j['current_amount']),
        rounds: _int(j['rounds']),
        status: j['status'] as String? ?? 'submitted',
        yourMove: j['your_move'] as bool? ?? false,
      );
}

/// A line of the conversation between the customer and the assigned worker.
class JobMessage {
  JobMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.body,
    required this.createdAt,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String body;
  final DateTime createdAt;

  factory JobMessage.fromJson(Map<String, dynamic> j) => JobMessage(
        id: j['id'] as String,
        senderId: j['sender_id'] as String,
        senderName: j['sender_name'] as String? ?? '',
        body: j['body'] as String? ?? '',
        createdAt:
            DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
      );
}

class BidTurn {
  BidTurn({
    required this.authorRole,
    required this.amount,
    required this.note,
  });

  /// "customer" or "worker".
  final String authorRole;
  final int amount;
  final String? note;

  bool get fromWorker => authorRole == 'worker';

  factory BidTurn.fromJson(Map<String, dynamic> j) => BidTurn(
        authorRole: j['author_role'] as String? ?? 'worker',
        amount: _int(j['amount']),
        note: j['note'] as String?,
      );
}

class Bid {
  Bid({
    required this.id,
    required this.workerUserId,
    required this.workerName,
    required this.workerInitials,
    required this.workerRating,
    required this.workerCompletedJobs,
    required this.workerVerification,
    required this.amount,
    required this.estimatedDuration,
    required this.message,
    required this.bestMatch,
    required this.status,
    required this.currentAmount,
    required this.counterAmount,
    required this.counterNote,
    required this.rounds,
    required this.awaiting,
    required this.turns,
  });

  final String id;
  final String workerUserId;
  final String workerName;
  final String workerInitials;
  final double workerRating;
  final int workerCompletedJobs;
  final String? workerVerification;
  final int amount;
  final String estimatedDuration;
  final String message;
  final bool bestMatch;
  final String status;

  /// The live number — whatever the last side put on the table. Accepting
  /// settles on this, not on the worker's opening price.
  final int currentAmount;
  final int? counterAmount;
  final String? counterNote;
  final int rounds;

  /// Whose turn it is to move: "customer", "worker", or null once settled.
  final String? awaiting;
  final List<BidTurn> turns;

  bool get open =>
      status == 'submitted' || status == 'countered' || status == 'revised';
  bool get settled => awaiting == null;

  factory Bid.fromJson(Map<String, dynamic> j) => Bid(
        id: j['id'] as String,
        workerUserId: j['worker_user_id'] as String? ?? '',
        workerName: j['worker_name'] as String,
        workerInitials: j['worker_initials'] as String? ?? '?',
        workerRating: _double(j['worker_rating']),
        workerCompletedJobs: _int(j['worker_completed_jobs']),
        workerVerification: j['worker_verification'] as String?,
        amount: _int(j['amount']),
        estimatedDuration: j['estimated_duration'] as String,
        message: j['message'] as String,
        bestMatch: j['best_match'] as bool? ?? false,
        status: j['status'] as String? ?? 'submitted',
        currentAmount: _int(j['current_amount'] ?? j['amount']),
        counterAmount: j['counter_amount'] == null ? null : _int(j['counter_amount']),
        counterNote: j['counter_note'] as String?,
        rounds: _int(j['rounds']),
        awaiting: j['awaiting'] as String?,
        turns: ((j['messages'] as List?) ?? const [])
            .map((e) => BidTurn.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// One dispatch attempt: this job, offered to this worker, for this long.
/// Live state of the search behind a bidding job.
///
/// The customer's screen is a search in progress rather than a waiting room,
/// so it needs to show who has been reached and what has come back.
class BidSearch {
  BidSearch({
    required this.jobId,
    required this.searching,
    required this.invited,
    required this.bids,
    required this.elapsedSeconds,
    required this.candidates,
  });

  final String jobId;
  final bool searching;
  final int invited;
  final int bids;
  final int elapsedSeconds;
  final List<Worker> candidates;

  factory BidSearch.fromJson(Map<String, dynamic> j) => BidSearch(
        jobId: j['job_id'] as String,
        searching: j['searching'] as bool? ?? false,
        invited: j['invited'] as int? ?? 0,
        bids: j['bids'] as int? ?? 0,
        elapsedSeconds: j['elapsed_seconds'] as int? ?? 0,
        candidates: ((j['candidates'] as List?) ?? const [])
            .map((e) => Worker.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class Offer {
  Offer({
    required this.id,
    required this.jobId,
    required this.workerId,
    required this.workerName,
    required this.status,
    required this.rank,
    required this.quotedPrice,
    required this.distanceKm,
    required this.etaMinutes,
    required this.secondsRemaining,
  });

  final String id;
  final String jobId;
  final String workerId;
  final String workerName;
  final String status;
  final int rank;
  final int quotedPrice;
  final double distanceKm;
  final int etaMinutes;
  final int secondsRemaining;

  factory Offer.fromJson(Map<String, dynamic> j) => Offer(
        id: j['id'] as String,
        jobId: j['job_id'] as String,
        workerId: j['worker_id'] as String,
        workerName: j['worker_name'] as String? ?? '',
        status: j['status'] as String,
        rank: _int(j['rank']),
        quotedPrice: _int(j['quoted_price']),
        distanceKm: _double(j['distance_km']),
        etaMinutes: _int(j['eta_minutes']),
        secondsRemaining: _int(j['seconds_remaining']),
      );
}

class AssistResult {
  AssistResult({
    required this.category,
    required this.task,
    required this.duration,
    required this.priceMin,
    required this.priceMax,
    required this.notes,
    required this.source,
  });

  final String category;
  final String task;
  final String duration;
  final int priceMin;
  final int priceMax;
  final List<String> notes;
  final String source;

  factory AssistResult.fromJson(Map<String, dynamic> j) => AssistResult(
        category: j['category'] as String,
        task: j['task'] as String,
        duration: j['duration'] as String,
        priceMin: _int(j['price_min']),
        priceMax: _int(j['price_max']),
        notes: (j['notes'] as List? ?? []).cast<String>(),
        source: j['source'] as String? ?? 'model',
      );
}

class PaymentMethod {
  PaymentMethod({
    required this.id,
    required this.label,
    required this.maskedRef,
    required this.isDefault,
  });

  final String id;
  final String label;
  final String maskedRef;
  final bool isDefault;

  factory PaymentMethod.fromJson(Map<String, dynamic> j) => PaymentMethod(
        id: j['id'] as String,
        label: j['label'] as String,
        maskedRef: j['masked_ref'] as String,
        isDefault: j['is_default'] as bool? ?? false,
      );
}

class PaymentQuote {
  PaymentQuote({required this.amount, required this.platformFee, required this.total});
  final int amount;
  final int platformFee;
  final int total;

  factory PaymentQuote.fromJson(Map<String, dynamic> j) => PaymentQuote(
        amount: _int(j['amount']),
        platformFee: _int(j['platform_fee']),
        total: _int(j['total']),
      );
}

class Payment {
  Payment({required this.status, required this.failureReason});
  final String status;
  final String? failureReason;

  factory Payment.fromJson(Map<String, dynamic> j) => Payment(
        status: j['status'] as String,
        failureReason: j['failure_reason'] as String?,
      );
}

class Review {
  Review({
    required this.id,
    required this.authorName,
    required this.rating,
    required this.comment,
  });

  final String id;
  final String authorName;
  final int rating;
  final String? comment;

  factory Review.fromJson(Map<String, dynamic> j) => Review(
        id: j['id'] as String,
        authorName: j['author_name'] as String,
        rating: _int(j['rating']),
        comment: j['comment'] as String?,
      );
}

class AppNotification {
  AppNotification({required this.id, required this.title, required this.body});
  final String id;
  final String title;
  final String body;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
      );
}
