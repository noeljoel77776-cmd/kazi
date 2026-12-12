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

  factory Tokens.fromJson(Map<String, dynamic> j) => Tokens(
    access: j['access_token'] as String,
    refresh: j['refresh_token'] as String,
  );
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
    this.avatarUrl,
    this.identityStatus = 'approved',
    this.identityNote,
    this.intent,
    this.accountStatus = 'active',
    this.suspendedReason,
  });

  final String id;

  /// Null for an account made through Apple or Google with no number yet.
  final String? phone;
  final String fullName;
  final List<String> roles;
  final String locale;
  final bool phoneVerified;
  final String initials;

  /// Null until they have said why they are here. The app asks once.
  final DateTime? onboardedAt;

  /// Signed and short-lived, null when they have not set a picture.
  final String? avatarUrl;

  /// The registration check: unsubmitted, pending, approved or rejected.
  /// Anything but approved can look around but not hire or work.
  final String identityStatus;

  /// Why a registration was rejected, so the person can fix it.
  final String? identityNote;

  /// "hire" or "work", chosen at registration.
  final String? intent;

  /// "active" or "suspended". A suspended account is signed in read-only.
  final String accountStatus;

  /// Why KAZI suspended this account — shown to them in a banner.
  final String? suspendedReason;

  bool get isSuspended => accountStatus == 'suspended';

  bool get isWorker => roles.contains('worker');
  bool get isAgent => roles.contains('agent');
  bool get isAdmin => roles.contains('admin');

  /// Staff run KAZI; they never hire or work on it.
  bool get isStaff => isAgent || isAdmin;

  bool get isVerified => identityStatus == 'approved';
  bool get isPending => identityStatus == 'pending';

  /// A new or rejected account registers before anything else. Staff are
  /// verified by the administrator who made them.
  bool get mustRegister =>
      !isStaff &&
      (identityStatus == 'unsubmitted' || identityStatus == 'rejected');

  factory User.fromJson(Map<String, dynamic> j) => User(
    id: j['id'] as String,
    phone: j['phone'] as String?,
    fullName: j['full_name'] as String? ?? '',
    roles: (j['roles'] as List).cast<String>(),
    locale: j['locale'] as String? ?? 'en',
    phoneVerified: j['phone_verified'] as bool? ?? false,
    onboardedAt: j['onboarded_at'] == null
        ? null
        : DateTime.tryParse(j['onboarded_at'] as String),
    initials: j['initials'] as String? ?? '?',
    avatarUrl: j['avatar_url'] as String?,
    identityStatus: j['identity_status'] as String? ?? 'approved',
    identityNote: j['identity_note'] as String?,
    intent: j['intent'] as String?,
    accountStatus: j['status'] as String? ?? 'active',
    suspendedReason: j['suspended_reason'] as String?,
  );
}

/// The latest registration this account submitted.
class Registration {
  Registration({
    required this.id,
    required this.intent,
    required this.documentType,
    required this.status,
    required this.submittedAt,
    this.reviewNote,
    this.placeLabel,
  });

  final String id;
  final String intent;
  final String documentType;
  final String status;
  final DateTime submittedAt;
  final String? reviewNote;
  final String? placeLabel;

  factory Registration.fromJson(Map<String, dynamic> j) => Registration(
    id: j['id'] as String,
    intent: j['intent'] as String,
    documentType: j['document_type'] as String,
    status: j['status'] as String,
    submittedAt: DateTime.parse(j['submitted_at'] as String),
    reviewNote: j['review_note'] as String?,
    placeLabel: j['place_label'] as String?,
  );
}

/// An uploaded photo or document.
///
/// [url] is a path under the API root, signed and good for a few minutes. It
/// arrives fresh with every response that carries it, so it is rendered and
/// never cached to disk or persisted.
class Media {
  Media({
    required this.id,
    required this.kind,
    required this.contentType,
    required this.byteSize,
    required this.url,
  });

  final String id;
  final String kind;
  final String contentType;
  final int byteSize;
  final String url;

  bool get isPdf => contentType == 'application/pdf';

  factory Media.fromJson(Map<String, dynamic> j) => Media(
    id: j['id'] as String,
    kind: j['kind'] as String? ?? 'job_photo',
    contentType: j['content_type'] as String? ?? 'image/jpeg',
    byteSize: _int(j['byte_size']),
    url: j['url'] as String,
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
    this.avatarUrl,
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
    this.record,
    this.serviceRadiusKm,
  });

  final String id;
  final String userId;
  final String name;
  final String initials;
  final String headline;
  final String? bio;
  final String? verification;

  /// Signed and short-lived, null when they have not set a picture.
  final String? avatarUrl;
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

  /// Track record, on the worker's own profile page only.
  final WorkerRecord? record;

  /// How far they travel for work, in km — their own profile setting.
  final double? serviceRadiusKm;

  bool get isVerified => verification != null;

  factory Worker.fromJson(Map<String, dynamic> j) => Worker(
    id: j['id'] as String,
    userId: j['user_id'] as String,
    name: j['name'] as String,
    initials: j['initials'] as String? ?? '?',
    avatarUrl: j['avatar_url'] as String?,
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
    record: j['record'] == null
        ? null
        : WorkerRecord.fromJson(j['record'] as Map<String, dynamic>),
    serviceRadiusKm: j['service_radius_km'] == null
        ? null
        : _double(j['service_radius_km']),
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
    this.photos = const [],
    this.contactPhone,
    this.cancelReason,
    this.cancelledBy,
    this.groupId,
    this.groupTitle,
    this.groupPlaces,
    this.groupPlacesLeft,
    this.contactName,
    this.distanceKm,
    this.arriveBy,
    this.late = false,
    this.myRating,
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

  /// What the customer attached. Shown to anyone who can see the job — a
  /// worker deciding whether to bid needs to look at the leak before quoting.
  final List<Media> photos;

  /// The other party's number, present only once a worker is assigned and only
  /// for the two people on the job.
  final String? contactPhone;

  /// Once cancelled: why, and who — 'customer', 'worker' or 'staff'.
  final String? cancelReason;
  final String? cancelledBy;

  /// A place in a team request: the request, its title (on the customer's
  /// lists) and, on the job board, how many places the work has and has left.
  final String? groupId;
  final String? groupTitle;
  final int? groupPlaces;
  final int? groupPlacesLeft;
  final String? contactName;

  /// How far it is from the worker looking, on the job board only.
  final double? distanceKm;

  /// When the assigned worker should be there; null when nobody is coming.
  final DateTime? arriveBy;

  /// Past [arriveBy] and not there yet. Left long enough, the job is offered
  /// to someone else.
  final bool late;

  /// The stars this person gave the job; null until they rate it.
  final int? myRating;

  factory Job.fromJson(Map<String, dynamic> j) => Job(
    distanceKm: j['distance_km'] == null ? null : _double(j['distance_km']),
    arriveBy: j['arrive_by'] == null
        ? null
        : DateTime.tryParse(j['arrive_by'] as String),
    late: j['late'] as bool? ?? false,
    myRating: j['my_rating'] == null ? null : _int(j['my_rating']),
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
    photos: (j['photos'] as List? ?? [])
        .map((e) => Media.fromJson(e as Map<String, dynamic>))
        .toList(),
    contactPhone: j['contact_phone'] as String?,
    cancelReason: j['cancel_reason'] as String?,
    cancelledBy: j['cancelled_by'] as String?,
    groupId: j['group_id'] as String?,
    groupTitle: j['group_title'] as String?,
    groupPlaces: j['group_places'] == null ? null : _int(j['group_places']),
    groupPlacesLeft: j['group_places_left'] == null
        ? null
        : _int(j['group_places_left']),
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
    this.readAt,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String body;
  final DateTime createdAt;

  /// When the other side saw it; null until then.
  final DateTime? readAt;

  factory JobMessage.fromJson(Map<String, dynamic> j) => JobMessage(
    id: j['id'] as String,
    senderId: j['sender_id'] as String,
    senderName: j['sender_name'] as String? ?? '',
    body: j['body'] as String? ?? '',
    createdAt:
        DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
    readAt: j['read_at'] == null
        ? null
        : DateTime.tryParse(j['read_at'] as String),
  );
}

/// The conversation as the chat screen polls it.
class ChatState {
  const ChatState({this.messages = const [], this.typing = false});
  final List<JobMessage> messages;

  /// The other side is typing right now.
  final bool typing;
}

class BidTurn {
  BidTurn({required this.authorRole, required this.amount, required this.note});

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
    this.jobId = '',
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

  /// The place this offer is on — in a team request, offers move between
  /// places, so accepting goes through this rather than the screen's job.
  final String jobId;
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
    jobId: j['job_id'] as String? ?? '',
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
    counterAmount: j['counter_amount'] == null
        ? null
        : _int(j['counter_amount']),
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
    this.direct = false,
    this.windowSeconds = 45,
    this.task,
    this.description,
    this.serviceName,
    this.estimatedDuration,
    this.scheduledFor,
    this.customerName,
    this.customerSince,
    this.customerJobs = 0,
    this.area,
    this.photoCount = 0,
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

  /// A customer picked this worker by name: a hire request, not a job the
  /// dispatcher is passing round. It waits longer and says who is asking.
  final bool direct;

  /// The whole window, so the countdown bar has something to be a share of.
  final int windowSeconds;
  final String? task;
  final String? description;
  final String? serviceName;
  final String? estimatedDuration;
  final DateTime? scheduledFor;
  final String? customerName;
  final DateTime? customerSince;
  final int customerJobs;
  final String? area;
  final int photoCount;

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
    direct: j['direct'] as bool? ?? false,
    windowSeconds: j['window_seconds'] == null ? 45 : _int(j['window_seconds']),
    task: j['task'] as String?,
    description: j['description'] as String?,
    serviceName: j['service_name'] as String?,
    estimatedDuration: j['estimated_duration'] as String?,
    scheduledFor: j['scheduled_for'] == null
        ? null
        : DateTime.tryParse(j['scheduled_for'] as String),
    customerName: j['customer_name'] as String?,
    customerSince: j['customer_since'] == null
        ? null
        : DateTime.tryParse(j['customer_since'] as String),
    customerJobs: j['customer_jobs'] == null ? 0 : _int(j['customer_jobs']),
    area: j['area'] as String?,
    photoCount: j['photo_count'] == null ? 0 : _int(j['photo_count']),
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
  PaymentQuote({
    required this.amount,
    required this.platformFee,
    required this.total,
    this.plan,
  });
  final int amount;

  /// The customer's service fee on this job — zero on KAZI Plus.
  final int platformFee;
  final int total;

  /// The customer's monthly plan, when they have one.
  final String? plan;

  factory PaymentQuote.fromJson(Map<String, dynamic> j) => PaymentQuote(
    amount: _int(j['amount']),
    platformFee: _int(j['platform_fee']),
    total: _int(j['total']),
    plan: j['plan'] as String?,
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
  AppNotification({
    required this.id,
    required this.title,
    required this.body,
    this.data = const {},
    this.readAt,
    this.createdAt,
  });
  final String id;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final DateTime? readAt;
  final DateTime? createdAt;

  bool get unread => readAt == null;

  /// The job this is about, when there is one — tapping it opens that job.
  String? get jobId => data['job_id'] as String?;

  /// What kind of news this is, for the icon: the sender's own label when it
  /// set one, otherwise read from the words, which every alert has.
  String get kind {
    final k = data['kind'];
    if (k is String && k.isNotEmpty) return k;
    final t = '${title.toLowerCase()} ${body.toLowerCase()}';
    bool has(List<String> words) => words.any(t.contains);
    if (has(['paid', 'payment', 'payout', 'refund', 'malipo', 'imelipwa'])) {
      return 'money';
    }
    if (has(['message', 'ujumbe'])) return 'message';
    if (has([
      'cancel',
      'did not arrive',
      "didn't arrive",
      'suspend',
      'dispute',
      'ghairi',
    ])) {
      return 'problem';
    }
    if (has(['verified', 'approved', 'imethibitishwa', 'review', 'rated'])) {
      return 'trust';
    }
    if (has(['bid', 'offer', 'counter', 'price', 'bei'])) return 'price';
    if (has([
      'on the way',
      'arrived',
      'started',
      'completed',
      'accepted',
      'njiani',
    ])) {
      return 'progress';
    }
    if (has(['job', 'request', 'kazi', 'ombi'])) return 'job';
    return 'other';
  }

  AppNotification copyRead() => AppNotification(
    id: id,
    title: title,
    body: body,
    data: data,
    readAt: readAt ?? DateTime.now(),
    createdAt: createdAt,
  );

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    title: j['title'] as String,
    body: j['body'] as String,
    data: (j['data'] as Map?)?.cast<String, dynamic>() ?? const {},
    readAt: j['read_at'] == null
        ? null
        : DateTime.tryParse(j['read_at'] as String),
    createdAt: j['created_at'] == null
        ? null
        : DateTime.tryParse(j['created_at'] as String),
  );
}

/// A worker's request to be verified, as its owner sees it.
class VerificationRequest {
  VerificationRequest({
    required this.id,
    required this.level,
    required this.status,
    required this.reviewNotes,
    required this.documents,
    required this.submittedAt,
  });

  final String id;
  final String level;
  final String status;
  final String? reviewNotes;
  final List<Media> documents;
  final DateTime submittedAt;

  bool get isPending => status == 'pending';

  factory VerificationRequest.fromJson(Map<String, dynamic> j) =>
      VerificationRequest(
        id: j['id'] as String,
        level: j['level'] as String,
        status: j['status'] as String,
        reviewNotes: j['review_notes'] as String?,
        documents: (j['documents'] as List? ?? [])
            .map((e) => Media.fromJson(e as Map<String, dynamic>))
            .toList(),
        submittedAt: DateTime.parse(j['submitted_at'] as String),
      );
}

/// One conversation in the inbox: a job, the person on the other side of it,
/// and where the talk has got to.
class Conversation {
  Conversation({
    required this.jobId,
    required this.task,
    required this.status,
    required this.asWorker,
    required this.withName,
    required this.lastAt,
    this.withPhone,
    this.lastMessage,
    this.lastFromMe = false,
    this.unread = 0,
  });

  final String jobId;
  final String task;
  final String status;
  final bool asWorker;
  final String withName;
  final String? withPhone;
  final String? lastMessage;
  final bool lastFromMe;
  final DateTime lastAt;
  final int unread;

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
    jobId: j['job_id'] as String,
    task: j['task'] as String? ?? '',
    status: j['status'] as String? ?? '',
    asWorker: j['as_worker'] as bool? ?? false,
    withName: j['with_name'] as String? ?? '',
    withPhone: j['with_phone'] as String?,
    lastMessage: j['last_message'] as String?,
    lastFromMe: j['last_from_me'] as bool? ?? false,
    lastAt: DateTime.tryParse(j['last_at'] as String? ?? '') ?? DateTime.now(),
    unread: j['unread'] == null ? 0 : _int(j['unread']),
  );
}

/// What a worker has made, and the jobs behind it.
class Earnings {
  Earnings({
    required this.week,
    required this.month,
    required this.allTime,
    required this.owed,
    required this.paidOut,
    required this.completedJobs,
    required this.jobs,
    this.payoutTo,
  });

  final int week;
  final int month;
  final int allTime;

  /// Earned but not yet sent to them.
  final int owed;
  final int paidOut;
  final int completedJobs;

  /// Where KAZI sends their money, e.g. "M-Pesa •••678"; null if not set.
  final String? payoutTo;
  final List<EarningRow> jobs;

  factory Earnings.fromJson(Map<String, dynamic> j) => Earnings(
    week: _int(j['earned_week']),
    month: _int(j['earned_month']),
    allTime: _int(j['earned_all']),
    owed: _int(j['owed']),
    paidOut: _int(j['paid_out']),
    completedJobs: _int(j['completed_jobs']),
    payoutTo: j['payout_to'] as String?,
    jobs: [
      for (final r in (j['jobs'] as List? ?? const []))
        EarningRow.fromJson(r as Map<String, dynamic>),
    ],
  );
}

class EarningRow {
  EarningRow({
    required this.jobId,
    required this.task,
    required this.price,
    required this.fee,
    required this.takeHome,
    required this.state,
    this.date,
  });

  final String jobId;
  final String task;
  final int price;
  final int fee;
  final int takeHome;

  /// owed, paid_out or refunded.
  final String state;
  final DateTime? date;

  factory EarningRow.fromJson(Map<String, dynamic> j) => EarningRow(
    jobId: j['job_id'] as String,
    task: j['task'] as String? ?? '',
    price: _int(j['price']),
    fee: _int(j['fee']),
    takeHome: _int(j['take_home']),
    state: j['state'] as String? ?? '',
    date: j['date'] == null ? null : DateTime.tryParse(j['date'] as String),
  );
}

/// One page of History, plus what the filter bar shows about all of it.
class HistoryPage {
  const HistoryPage({
    required this.items,
    required this.total,
    required this.counts,
    required this.value,
    required this.services,
    this.nextOffset,
  });

  final List<Job> items;

  /// Jobs matching every filter, not just the ones loaded.
  final int total;

  /// Per status chip ('all', 'done', 'cancelled', 'disputed').
  final Map<String, int> counts;

  /// What the matching, not-cancelled jobs came to.
  final int value;

  /// (slug, English, Swahili) of every service in this person's History.
  final List<(String, String, String)> services;
  final int? nextOffset;

  bool get hasMore => nextOffset != null;

  factory HistoryPage.fromJson(Map<String, dynamic> j) => HistoryPage(
    items: [
      for (final e in j['items'] as List)
        Job.fromJson(e as Map<String, dynamic>),
    ],
    total: (j['total'] as num).toInt(),
    counts: {
      for (final e in (j['counts'] as Map<String, dynamic>).entries)
        e.key: (e.value as num).toInt(),
    },
    value: (j['value'] as num).toInt(),
    services: [
      for (final e in j['services'] as List)
        (
          (e as Map<String, dynamic>)['slug'] as String,
          e['name_en'] as String,
          e['name_sw'] as String,
        ),
    ],
    nextOffset: (j['next_offset'] as num?)?.toInt(),
  );

  /// This page followed by [next], keeping the newer page's totals.
  HistoryPage append(HistoryPage next) => HistoryPage(
    items: [
      ...items,
      for (final j in next.items)
        if (!items.any((have) => have.id == j.id)) j,
    ],
    total: next.total,
    counts: next.counts,
    value: next.value,
    services: next.services,
    nextOffset: next.nextOffset,
  );
}

/// A listed reason for cancelling a job (GET /jobs/{id}/cancel-reasons).
class CancelReason {
  const CancelReason({
    required this.code,
    required this.labelEn,
    required this.labelSw,
    required this.needsNote,
  });

  final String code;
  final String labelEn;
  final String labelSw;

  /// "Something else": a few words are required.
  final bool needsNote;

  factory CancelReason.fromJson(Map<String, dynamic> j) => CancelReason(
    code: j['code'] as String,
    labelEn: j['label_en'] as String,
    labelSw: j['label_sw'] as String,
    needsNote: j['needs_note'] as bool? ?? false,
  );
}

/// How many jobs a worker took, finished and did not finish, and how often
/// customers reported them — what a customer weighs before hiring.
class WorkerRecord {
  const WorkerRecord({
    required this.taken,
    required this.completed,
    required this.notCompleted,
    required this.cancelledByWorker,
    required this.noShows,
    required this.inProgress,
    required this.reports,
    required this.memberSince,
  });

  final int taken;
  final int completed;
  final int notCompleted;
  final int cancelledByWorker;
  final int noShows;
  final int inProgress;
  final int reports;
  final DateTime memberSince;

  factory WorkerRecord.fromJson(Map<String, dynamic> j) => WorkerRecord(
    taken: _int(j['taken']),
    completed: _int(j['completed']),
    notCompleted: _int(j['not_completed']),
    cancelledByWorker: _int(j['cancelled_by_worker']),
    noShows: _int(j['no_shows']),
    inProgress: _int(j['in_progress']),
    reports: _int(j['reports']),
    memberSince: DateTime.parse(j['member_since'] as String),
  );
}

/// What a customer has spent on KAZI, and what they still owe.
class Spending {
  const Spending({
    required this.total,
    required this.thisMonth,
    required this.lastMonth,
    required this.jobsPaid,
    required this.average,
    required this.refunded,
    required this.byService,
    required this.byMonth,
    required this.toPay,
    required this.toPayTotal,
    required this.recent,
  });

  final int total;
  final int thisMonth;
  final int lastMonth;
  final int jobsPaid;
  final int average;
  final int refunded;

  /// (slug, English, Swahili, total, jobs), biggest first.
  final List<(String, String, String, int, int)> byService;

  /// ("2026-10", total), oldest first, six months.
  final List<(String, int)> byMonth;

  /// (job id, task, amount): finished, waiting for this customer to pay.
  final List<(String, String, int)> toPay;
  final int toPayTotal;

  /// (job id, task, service en, service sw, amount, status, date).
  final List<(String, String, String, String, int, String, DateTime)> recent;

  factory Spending.fromJson(Map<String, dynamic> j) => Spending(
    total: _int(j['total']),
    thisMonth: _int(j['this_month']),
    lastMonth: _int(j['last_month']),
    jobsPaid: _int(j['jobs_paid']),
    average: _int(j['average']),
    refunded: _int(j['refunded']),
    byService: [
      for (final e in (j['by_service'] as List).cast<Map<String, dynamic>>())
        (
          e['slug'] as String,
          e['name_en'] as String,
          e['name_sw'] as String,
          _int(e['total']),
          _int(e['jobs']),
        ),
    ],
    byMonth: [
      for (final e in (j['by_month'] as List).cast<Map<String, dynamic>>())
        (e['month'] as String, _int(e['total'])),
    ],
    toPay: [
      for (final e in (j['to_pay'] as List).cast<Map<String, dynamic>>())
        (e['job_id'] as String, e['task'] as String, _int(e['amount'])),
    ],
    toPayTotal: _int(j['to_pay_total']),
    recent: [
      for (final e in (j['recent'] as List).cast<Map<String, dynamic>>())
        (
          e['job_id'] as String,
          e['task'] as String,
          e['service_en'] as String,
          e['service_sw'] as String,
          _int(e['amount']),
          e['status'] as String,
          DateTime.parse(e['date'] as String),
        ),
    ],
  );
}

/// One place in a team request: who holds it, and where it is up to.
class TeamSlot {
  const TeamSlot({
    required this.jobId,
    required this.status,
    this.agreedPrice,
    this.worker,
  });

  final String jobId;
  final String status;
  final int? agreedPrice;
  final Worker? worker;

  bool get open => status == 'bidding' || status == 'matching';

  factory TeamSlot.fromJson(Map<String, dynamic> j) => TeamSlot(
    jobId: j['job_id'] as String,
    status: j['status'] as String,
    agreedPrice: j['agreed_price'] == null ? null : _int(j['agreed_price']),
    worker: j['worker'] == null
        ? null
        : Worker.fromJson(j['worker'] as Map<String, dynamic>),
  );
}

/// One kind of work in a team request.
class TeamRole {
  const TeamRole({
    required this.task,
    required this.serviceSlug,
    required this.serviceEn,
    required this.serviceSw,
    required this.budgetMin,
    required this.budgetMax,
    required this.places,
    required this.filled,
    required this.slots,
    required this.offers,
  });

  final String task;
  final String serviceSlug;
  final String serviceEn;
  final String serviceSw;
  final int budgetMin;
  final int budgetMax;
  final int places;
  final int filled;
  final List<TeamSlot> slots;
  final List<Bid> offers;

  factory TeamRole.fromJson(Map<String, dynamic> j) => TeamRole(
    task: j['task'] as String,
    serviceSlug: j['service_slug'] as String,
    serviceEn: j['service_en'] as String,
    serviceSw: j['service_sw'] as String,
    budgetMin: _int(j['budget_min']),
    budgetMax: _int(j['budget_max']),
    places: _int(j['places']),
    filled: _int(j['filled']),
    slots: [
      for (final e in j['slots'] as List)
        TeamSlot.fromJson(e as Map<String, dynamic>),
    ],
    offers: [
      for (final e in j['offers'] as List)
        Bid.fromJson(e as Map<String, dynamic>),
    ],
  );
}

/// A customer's request for several people at once.
class TeamRequest {
  const TeamRequest({
    required this.id,
    required this.reference,
    required this.title,
    required this.description,
    required this.address,
    required this.places,
    required this.filled,
    required this.open,
    required this.cancelled,
    required this.roles,
  });

  final String id;
  final String reference;
  final String title;
  final String description;
  final String? address;
  final int places;
  final int filled;
  final int open;
  final int cancelled;
  final List<TeamRole> roles;

  factory TeamRequest.fromJson(Map<String, dynamic> j) => TeamRequest(
    id: j['id'] as String,
    reference: j['reference'] as String,
    title: j['title'] as String,
    description: j['description'] as String,
    address: j['address'] as String?,
    places: _int(j['places']),
    filled: _int(j['filled']),
    open: _int(j['open']),
    cancelled: _int(j['cancelled']),
    roles: [
      for (final e in j['roles'] as List)
        TeamRole.fromJson(e as Map<String, dynamic>),
    ],
  );
}

/// How someone pays KAZI: per job, or a monthly plan.
class Billing {
  const Billing({
    required this.role,
    required this.feeRate,
    required this.planCode,
    required this.planName,
    required this.planPrice,
    required this.weekPrice,
    required this.breakEven,
    required this.trialDays,
    required this.feesLast30Days,
    this.current,
    required this.charges,
  });

  /// "customer" (offered KAZI Plus) or "worker" (offered KAZI Pro).
  final String role;
  final double feeRate;
  final String planCode;
  final String planName;

  /// The monthly price; [weekPrice] by the week.
  final int planPrice;
  final int weekPrice;

  /// Earn (worker) or spend (customer) more than this a month and the monthly
  /// plan costs less than the fees.
  final int breakEven;

  /// Free days on this person's first plan; 0 when they have had one.
  final int trialDays;

  /// What they gave KAZI in fees over the last 30 days.
  final int feesLast30Days;
  final BillingPlan? current;

  /// (amount, "paid" | "failed", date), newest first.
  final List<(int, String, DateTime)> charges;

  bool get subscribed => current != null;

  factory Billing.fromJson(Map<String, dynamic> j) {
    final plan = j['plan'] as Map<String, dynamic>;
    return Billing(
      role: j['role'] as String,
      feeRate: _double(j['fee_rate']),
      planCode: plan['code'] as String,
      planName: plan['name'] as String,
      planPrice: _int(plan['price']),
      weekPrice: _int((plan['prices'] as Map?)?['week'] ?? plan['price']),
      breakEven: _int(plan['break_even'] ?? 0),
      trialDays: _int(j['trial_days'] ?? 0),
      feesLast30Days: _int(j['fees_last_30_days'] ?? 0),
      current: j['current'] == null
          ? null
          : BillingPlan.fromJson(j['current'] as Map<String, dynamic>),
      charges: [
        for (final c in (j['charges'] as List).cast<Map<String, dynamic>>())
          (
            _int(c['amount']),
            c['status'] as String,
            DateTime.parse(c['date'] as String),
          ),
      ],
    );
  }
}

class BillingPlan {
  const BillingPlan({
    required this.name,
    required this.price,
    required this.autoRenew,
    required this.renewsOrEndsAt,
    this.cycle = 'month',
    this.trial = false,
  });

  final String name;
  final int price;

  /// "week" or "month".
  final String cycle;

  /// In the free first period — nothing charged yet.
  final bool trial;
  final bool autoRenew;
  final DateTime renewsOrEndsAt;

  factory BillingPlan.fromJson(Map<String, dynamic> j) => BillingPlan(
    name: j['name'] as String,
    price: _int(j['price']),
    autoRenew: j['auto_renew'] as bool? ?? true,
    renewsOrEndsAt: DateTime.parse(j['renews_or_ends_at'] as String),
    cycle: j['cycle'] as String? ?? 'month',
    trial: j['trial'] as bool? ?? false,
  );
}
