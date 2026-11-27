import '../../core/utils/calendar_date.dart';
import '../../core/utils/display_copy.dart';
import '../../core/location/confirmed_location.dart';
import '../../core/booking/checkout_models.dart';
import '../../core/trust/trust_profile.dart';
import 'package:latlong2/latlong.dart';

enum UserRole { renter, owner, admin }

bool sameSavedPlace(UserAddress a, UserAddress b) {
  String normalize(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\s*,\s*'), ',');
  final x =
      [a.line1, a.line2, a.city, a.state, a.postcode].map(normalize).toList();
  final y =
      [b.line1, b.line2, b.city, b.state, b.postcode].map(normalize).toList();
  if (x.first.isEmpty ||
      List.generate(x.length, (i) => x[i] == y[i]).contains(false)) {
    return false;
  }
  if (a.latitude == null ||
      b.latitude == null ||
      a.longitude == null ||
      b.longitude == null) {
    return true;
  }
  return a.latitude!.toStringAsFixed(4) == b.latitude!.toStringAsFixed(4) &&
      a.longitude!.toStringAsFixed(4) == b.longitude!.toStringAsFixed(4);
}

List<UserAddress> uniqueSavedPlaces(Iterable<UserAddress> rows) {
  final result = <UserAddress>[];
  for (final row in rows) {
    if (!result.any((saved) => sameSavedPlace(saved, row))) result.add(row);
  }
  return result;
}

UserRole? _userRoleFromJson(dynamic value) {
  if (value is! String) return null;
  for (final role in UserRole.values) {
    if (role.name == value) return role;
  }
  return null;
}

class UserAddress {
  const UserAddress({
    required this.label,
    required this.line1,
    required this.city,
    required this.state,
    required this.postcode,
    this.id,
    this.latitude,
    this.longitude,
    this.line2 = '',
    this.isDefault = false,
    this.automatic = false,
  });

  final String label, line1, line2, city, state, postcode;
  final String? id;
  final double? latitude, longitude;
  ListingLocationSelection? get mapLocation => latitude == null ||
          longitude == null
      ? null
      : ListingLocationSelection(
          label: line1,
          addressLine1: line1,
          addressLine2: line2,
          point: LatLng(latitude!, longitude!),
          city: city,
          state: state,
          postcode: postcode);
  final bool isDefault;
  final bool automatic;

  factory UserAddress.fromJson(Map<String, dynamic> json) => UserAddress(
        id: json['_id'] as String?,
        latitude: (json['coordinates']?['latitude'] as num?)?.toDouble(),
        longitude: (json['coordinates']?['longitude'] as num?)?.toDouble(),
        label: json['label'] as String,
        line1: json['line1'] as String,
        line2: json['line2'] as String? ?? '',
        city: json['city'] as String,
        state: json['state'] as String,
        postcode: json['postcode'] as String,
        isDefault: json['isDefault'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        if (id != null) '_id': id,
        if (latitude != null && longitude != null)
          'coordinates': {'latitude': latitude, 'longitude': longitude},
        'label': label,
        'line1': line1,
        if (line2.isNotEmpty) 'line2': line2,
        'city': city,
        'state': state,
        'postcode': postcode,
        'isDefault': isDefault,
      };

  UserAddress copyWith({bool? isDefault}) => UserAddress(
        id: id,
        latitude: latitude,
        longitude: longitude,
        label: label,
        line1: line1,
        line2: line2,
        city: city,
        state: state,
        postcode: postcode,
        isDefault: isDefault ?? this.isDefault,
      );
}

class User {
  const User({
    required this.id,
    required this.email,
    required this.name,
    required this.roles,
    this.activeRole,
    this.trustScore = 0,
    this.trustProfile = const TrustProfile(),
    this.phone = '',
    this.verificationStatus = 'unverified',
    this.verificationTier = 'none',
    this.verificationReason = '',
    this.verificationDocumentType = '',
    this.verificationDocuments = const {},
    this.drivingEligibility = const DrivingEligibility(),
    this.addresses = const [],
    this.recentLocations = const [],
    this.language = 'en',
    this.pushNotifications = true,
    this.emailNotifications = true,
  });
  final String id, email, name, phone;
  final String verificationStatus, verificationTier, verificationReason;
  final String verificationDocumentType;
  final Map<String, String> verificationDocuments;
  final DrivingEligibility drivingEligibility;
  String get mykadStatus =>
      verificationDocuments['mykad'] ??
      (verificationDocumentType == 'mykad' ? verificationStatus : 'unverified');
  final Set<UserRole> roles;
  final UserRole? activeRole;
  final double trustScore;
  final TrustProfile trustProfile;
  User withTrustProfile(TrustProfile value) => User(
      id: id,
      email: email,
      name: name,
      roles: roles,
      activeRole: activeRole,
      trustScore: value.overall.application.score?.toDouble() ?? 50,
      trustProfile: value,
      phone: phone,
      verificationStatus: verificationStatus,
      verificationTier: verificationTier,
      verificationReason: verificationReason,
      verificationDocumentType: verificationDocumentType,
      verificationDocuments: verificationDocuments,
      drivingEligibility: drivingEligibility,
      addresses: addresses,
      recentLocations: recentLocations,
      language: language,
      pushNotifications: pushNotifications,
      emailNotifications: emailNotifications);
  final List<UserAddress> addresses;
  final List<UserAddress> recentLocations;
  List<UserAddress> get deliveryAddresses =>
      uniqueSavedPlaces([...addresses, ...recentLocations]);
  final String language;
  final bool pushNotifications, emailNotifications;

  factory User.fromJson(Map<String, dynamic> json) {
    final verification =
        json['verification'] as Map<String, dynamic>? ?? const {};
    final settings = json['settings'] as Map<String, dynamic>? ?? const {};
    return User(
      id: (json['authId'] ?? json['id'] ?? json['_id']) as String,
      email: json['email'] as String? ?? '',
      name: json['displayName'] as String? ?? json['name'] as String,
      roles: ((json['roles'] as List?) ?? const ['renter'])
          .map((role) => UserRole.values.byName(role as String))
          .toSet(),
      activeRole: _userRoleFromJson(json['activeRole']),
      trustScore: (json['trustScore'] as num?)?.toDouble() ?? 0,
      trustProfile: TrustProfile.fromJson(json['trustProfile']),
      phone: json['phone'] as String? ?? '',
      verificationStatus: verification['status'] as String? ?? 'unverified',
      verificationTier: verification['tier'] as String? ?? 'none',
      verificationReason: verification['reason'] as String? ?? '',
      verificationDocumentType: verification['documentType'] as String? ?? '',
      verificationDocuments: {
        for (final raw in verification['documents'] as List? ?? const [])
          if (raw is Map && raw['documentType'] is String)
            raw['documentType'] as String:
                raw['status'] as String? ?? 'unverified',
      },
      drivingEligibility: DrivingEligibility.fromJson(
        json['drivingEligibility'] as Map<String, dynamic>? ?? const {},
      ),
      addresses: ((json['addresses'] as List?) ?? const [])
          .map(
            (address) => UserAddress.fromJson(address as Map<String, dynamic>),
          )
          .toList(),
      language: settings['language'] as String? ?? 'en',
      recentLocations: [
        for (final raw in json['recentLocations'] as List? ?? const [])
          if (raw is Map && raw['location'] is Map)
            UserAddress(
                id: raw['publicId'] as String?,
                label: raw['label'] as String? ?? 'Recent location',
                automatic: true,
                line1: '${raw['location']['displayAddress'] ?? ''}',
                city: '${raw['location']['city'] ?? ''}',
                state: '${raw['location']['state'] ?? ''}',
                postcode: '${raw['location']['postcode'] ?? ''}',
                latitude: (raw['location']['coordinates']?['latitude'] as num?)
                    ?.toDouble(),
                longitude:
                    (raw['location']['coordinates']?['longitude'] as num?)
                        ?.toDouble())
      ],
      pushNotifications: settings['pushNotifications'] as bool? ?? true,
      emailNotifications: settings['emailNotifications'] as bool? ?? true,
    );
  }
}

class DrivingEligibility {
  const DrivingEligibility(
      {this.status = 'unverified',
      this.licenceClasses = const [],
      this.expiresAt,
      this.reviewNotes = '',
      this.identityMatch = 'unavailable',
      this.identityMatchConfirmed = false,
      this.classReviewConfirmed = false});
  final String status, reviewNotes, identityMatch;
  final List<String> licenceClasses;
  final DateTime? expiresAt;
  final bool identityMatchConfirmed, classReviewConfirmed;
  String get displayStatus => status == 'approved' &&
          (expiresAt == null ||
              licenceClasses.isEmpty ||
              !identityMatchConfirmed ||
              !classReviewConfirmed)
      ? 'resubmission_required'
      : status == 'approved' && expiresAt!.isBefore(DateTime.now())
          ? 'expired'
          : status;
  String get validUntil => expiresAt == null
      ? 'Not reviewed'
      : expiresAt!
          .toUtc()
          .add(const Duration(hours: 8))
          .toIso8601String()
          .substring(0, 10);
  factory DrivingEligibility.fromJson(Map<String, dynamic> json) =>
      DrivingEligibility(
        status: json['status'] as String? ?? 'unverified',
        licenceClasses:
            (json['licenceClasses'] as List? ?? const []).cast<String>(),
        expiresAt: DateTime.tryParse('${json['expiresAt'] ?? ''}'),
        reviewNotes: json['reviewNotes'] as String? ?? '',
        identityMatch: json['identityMatch'] as String? ?? 'unavailable',
        identityMatchConfirmed:
            json['identityMatchConfirmed'] as bool? ?? false,
        classReviewConfirmed: json['classReviewConfirmed'] as bool? ?? false,
      );
}

class Listing {
  const Listing({
    required this.id,
    required this.title,
    required this.category,
    required this.dailyPrice,
    this.subcategory = '',
    this.requiredLicenceClass = '',
    this.vehicleGrantRef,
    this.canDelete = false,
    this.deleteReason =
        'Refresh listing details to check deletion availability.',
    this.brand = '',
    this.productModel = '',
    this.isbn = '',
    this.edition = '',
    this.variant = '',
    this.packageType = '',
    this.canonicalProductId = '',
    this.catalogBrandId = '',
    this.productMatchType = 'manual_entry',
    this.catalogSource = '',
    this.priceOrigin = 'unknown',
    this.itemAgeYears,
    this.condition = 'Good',
    this.conditionRecorded = true,
    this.ownerName = 'RentHub Owner',
    this.ownerTrustScore = 50,
    this.ownerTrustProfile = const TrustRoleSummary(),
    this.location = 'Kuala Lumpur',
    this.latitude,
    this.longitude,
    this.state = '',
    this.locationDetails,
    this.locationPrecision = 'none',
    this.venueMode = 'flexible',
    this.verified = false,
    this.isService = false,
    this.rating = 4.5,
    this.description = '',
    this.status = 'active',
    this.ownerId = '',
    this.priceUnit = 'day',
    this.securityDeposit = 0,
    this.deliveryFee = 0,
    this.deliveryPricing,
    this.damageWaiverAvailable = false,
    this.damageWaiverFee = 0,
    this.fulfilmentMethods = const [],
    this.serviceDurationMinutes,
    this.promotionActive = false,
    this.promotionLabel = '',
    this.promotionDiscountPercent = 0,
    this.promotionalPrice,
    this.promotionStartsAt,
    this.promotionEndsAt,
    this.bundleTitle = '',
    this.bundleListingIds = const [],
    this.bundleDiscountPercent = 0,
    this.bundleActive = false,
    this.images = const [],
    this.recommendationReason = '',
    this.demonstration = false,
    this.recommendationAvailability = '',
    this.reviewCount = 0,
    this.ownerRating,
    this.recommendationAdapter = '',
    this.recommendationAvailable = true,
    this.recommendationScore,
    this.recommendationContentScore,
    this.recommendationCollaborativeScore,
    this.itemVerificationOutcome = '',
    this.itemVerificationReasons = const [],
    this.itemVerification = const {},
    this.itemVisionReview = const {},
  });
  final String? vehicleGrantRef;
  final bool canDelete;
  final String deleteReason;
  final bool conditionRecorded;
  bool get requiresVehicleGrant =>
      !isService &&
      category == 'Vehicles' &&
      ['cars', 'motorcycles'].contains(subcategory.trim().toLowerCase());
  final String id, title, category, condition, ownerName, location;
  final double? latitude, longitude;
  final String state, locationPrecision, venueMode;
  final ListingLocationSelection? locationDetails;
  final String subcategory, brand, productModel;
  final String priceOrigin;
  final String isbn, edition, variant, packageType;
  final String requiredLicenceClass;
  final String canonicalProductId,
      catalogBrandId,
      productMatchType,
      catalogSource;
  final double? itemAgeYears;
  final String description, status, ownerId, priceUnit;
  final double dailyPrice, rating, ownerTrustScore;
  final TrustRoleSummary ownerTrustProfile;
  final double securityDeposit, damageWaiverFee;
  final Map<String, dynamic>? deliveryPricing;
  final double deliveryFee;
  final bool verified, isService;
  final bool damageWaiverAvailable;
  final List<String> fulfilmentMethods;
  final int? serviceDurationMinutes;
  final bool promotionActive, bundleActive;
  final String promotionLabel, bundleTitle;
  final double promotionDiscountPercent, bundleDiscountPercent;
  final double? promotionalPrice;
  final DateTime? promotionStartsAt, promotionEndsAt;
  final List<String> bundleListingIds;
  final List<String> images;
  final String recommendationReason, recommendationAdapter;
  final String recommendationAvailability;
  final bool demonstration;
  final int reviewCount;
  final double? ownerRating;
  final bool recommendationAvailable;
  final String itemVerificationOutcome;
  final double? recommendationScore,
      recommendationContentScore,
      recommendationCollaborativeScore;
  final List<String> itemVerificationReasons;
  final Map<String, dynamic> itemVerification;
  final Map<String, dynamic> itemVisionReview;

  String get itemPhotoCheckLabel => switch (itemVerificationOutcome) {
        'approved' || 'approved_candidate' => 'No photo issues flagged',
        'warning' || 'rejected' || 'rescan_required' => 'Photos need attention',
        'manual_review' => 'Photos need review',
        'unavailable' => 'Photo check unavailable',
        _ => 'Photos not checked yet',
      };

  double get displayPrice => promotionalPrice ?? dailyPrice;

  factory Listing.fromJson(Map<String, dynamic> j) {
    final promotion = j['promotion'] as Map<String, dynamic>?;
    final bundle = j['bundleOffer'] as Map<String, dynamic>?;
    final promotionActive = j['promotionActive'] as bool? ?? false;
    final recommendation =
        j['recommendation'] as Map<String, dynamic>? ?? const {};
    final verification =
        j['itemVerification'] as Map<String, dynamic>? ?? const {};
    return Listing(
      id: j['publicId'] ?? j['id'] ?? j['_id'],
      title: displayCopy(j['title'] as String? ?? ''),
      requiredLicenceClass: j['requiredLicenceClass'] as String? ?? '',
      category: j['category'],
      subcategory: j['subcategory'] as String? ?? '',
      vehicleGrantRef: j['vehicleGrantRef'] as String?,
      canDelete: (j['deleteEligibility'] as Map?)?['allowed'] == true,
      deleteReason:
          (j['deleteEligibility'] as Map?)?['reason'] as String? ?? '',
      brand: j['brand'] as String? ?? '',
      productModel: j['productModel'] as String? ?? '',
      isbn: j['isbn'] as String? ?? '',
      edition: j['edition'] as String? ?? '',
      variant: j['variant'] as String? ?? '',
      packageType: j['packageType'] as String? ?? '',
      canonicalProductId: j['canonicalProductId'] as String? ?? '',
      catalogBrandId: j['catalogBrandId'] as String? ?? '',
      productMatchType: j['productMatchType'] as String? ?? 'manual_entry',
      catalogSource: j['catalogSource'] as String? ?? '',
      priceOrigin: j['priceProvenance'] is Map
          ? (j['priceProvenance']['origin'] as String? ?? 'unknown')
          : 'unknown',
      itemAgeYears: (j['itemAgeYears'] as num?)?.toDouble(),
      dailyPrice: (j['dailyPrice'] as num?)?.toDouble() ?? 0,
      condition: j['condition'] ?? (j['status'] == 'draft' ? '' : 'Good'),
      conditionRecorded: j['condition'] is String &&
          (j['condition'] as String).trim().isNotEmpty,
      ownerName: j['ownerName'] ?? 'RentHub Owner',
      ownerTrustScore: (j['ownerTrustScore'] as num?)?.toDouble() ?? 50,
      ownerTrustProfile: j['ownerTrustProfile'] is Map &&
              j['ownerTrustProfile']['version'] == 'renthub-trust-v1'
          ? TrustRoleSummary.fromJson(j['ownerTrustProfile'])
          : const TrustRoleSummary(),
      location: j['location'] ?? '',
      latitude: (j['coordinates']?['latitude'] as num?)?.toDouble(),
      longitude: (j['coordinates']?['longitude'] as num?)?.toDouble(),
      state: j['state'] as String? ?? '',
      locationPrecision: j['locationPrecision'] as String? ?? 'none',
      locationDetails: j['locationDetails'] is Map
          ? ListingLocationSelection.fromJson(
              Map<String, dynamic>.from(j['locationDetails']))
          : null,
      venueMode: j['serviceDetails']?['venueMode'] as String? ?? 'flexible',
      verified: j['verified'] ?? false,
      isService: j['isService'] ?? j['listingType'] == 'service',
      rating: (j['rating'] as num?)?.toDouble() ?? 4.5,
      description: j['description'] as String? ?? '',
      status: j['status'] as String? ?? 'active',
      ownerId: j['ownerId'] as String? ?? '',
      priceUnit: j['priceUnit'] as String? ?? 'day',
      securityDeposit: (j['securityDeposit'] as num?)?.toDouble() ?? 0,
      deliveryFee: (j['deliveryFee'] as num?)?.toDouble() ?? 0,
      damageWaiverAvailable: j['damageWaiverAvailable'] as bool? ?? false,
      deliveryPricing: j['deliveryPricing'] is Map
          ? Map<String, dynamic>.from(j['deliveryPricing'])
          : null,
      damageWaiverFee: (j['damageWaiverFee'] as num?)?.toDouble() ?? 0,
      fulfilmentMethods: ((j['fulfilmentMethods'] as List?) ?? const [])
          .map((item) => item as String)
          .toList(),
      serviceDurationMinutes: (j['serviceDetails']
          as Map<String, dynamic>?)?['durationMinutes'] as int?,
      promotionActive: promotionActive,
      promotionLabel: promotion?['label'] as String? ?? '',
      promotionDiscountPercent:
          (promotion?['discountPercent'] as num?)?.toDouble() ?? 0,
      promotionalPrice: promotionActive
          ? (j['effectiveDailyPrice'] as num?)?.toDouble()
          : null,
      promotionStartsAt: promotion?['startsAt'] == null
          ? null
          : DateTime.parse(promotion!['startsAt'] as String),
      promotionEndsAt: promotion?['endsAt'] == null
          ? null
          : DateTime.parse(promotion!['endsAt'] as String),
      bundleTitle: bundle?['title'] as String? ?? '',
      bundleListingIds: ((bundle?['listingIds'] as List?) ?? const [])
          .map((item) => item as String)
          .toList(),
      bundleDiscountPercent:
          (bundle?['discountPercent'] as num?)?.toDouble() ?? 0,
      bundleActive: bundle?['active'] as bool? ?? false,
      images: ((j['images'] as List?) ?? const [])
          .map((item) => item as String)
          .toList(),
      recommendationReason: recommendation['reason'] as String? ?? '',
      demonstration: j['sourceType'] == 'demo_seed',
      recommendationAvailability:
          recommendation['availabilityLabel'] as String? ?? '',
      reviewCount: (j['reviewCount'] as num?)?.toInt() ?? 0,
      ownerRating: (j['ownerRating'] as num?)?.toDouble(),
      recommendationAdapter: recommendation['adapter'] as String? ?? '',
      recommendationAvailable: recommendation['available'] as bool? ?? true,
      recommendationScore: (recommendation['score'] as num?)?.toDouble(),
      recommendationContentScore:
          (recommendation['content_score'] as num?)?.toDouble(),
      recommendationCollaborativeScore:
          (recommendation['collaborative_score'] as num?)?.toDouble(),
      itemVerificationOutcome: verification['outcome'] as String? ?? '',
      itemVerification: verification,
      itemVisionReview: j['itemVisionReview'] is Map
          ? Map<String, dynamic>.from(j['itemVisionReview'])
          : const {},
      itemVerificationReasons:
          (verification['reasons'] as List? ?? const []).cast<String>(),
    );
  }
}

class UnavailableRange {
  const UnavailableRange({
    required this.start,
    required this.end,
    required this.source,
    this.reason = '',
    this.allDay = true,
  });

  final DateTime start;
  final DateTime end;
  final String source;
  final String reason;
  final bool allDay;

  DateTime get startDay {
    final local = start.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  DateTime get exclusiveEndDay {
    final local = end.toLocal();
    final date = DateTime(local.year, local.month, local.day);
    final hasTime = local.hour != 0 ||
        local.minute != 0 ||
        local.second != 0 ||
        local.millisecond != 0 ||
        local.microsecond != 0;
    return !allDay && hasTime ? date.add(const Duration(days: 1)) : date;
  }

  DateTime get displayEndDay =>
      exclusiveEndDay.subtract(const Duration(days: 1));

  bool overlaps(DateTime selectedStart, DateTime selectedEnd) {
    final startDate = DateTime(
      selectedStart.year,
      selectedStart.month,
      selectedStart.day,
    );
    final endExclusive = DateTime(
      selectedEnd.year,
      selectedEnd.month,
      selectedEnd.day + 1,
    );
    return startDay.isBefore(endExclusive) &&
        exclusiveEndDay.isAfter(startDate);
  }

  factory UnavailableRange.fromJson(Map<String, dynamic> json) {
    final allDay = json['allDay'] as bool? ?? true;
    return UnavailableRange(
      start: allDay
          ? parseApiCalendarDate(json['start'] as String)
          : DateTime.parse(json['start'] as String),
      end: allDay
          ? parseApiCalendarDate(json['end'] as String)
          : DateTime.parse(json['end'] as String),
      source: json['source'] as String? ?? 'owner_blackout',
      reason: json['reason'] as String? ?? '',
      allDay: allDay,
    );
  }
}

class ListingAvailability {
  const ListingAvailability({
    required this.listingId,
    required this.unavailableRanges,
    this.nextAvailableDate,
  });

  final String listingId;
  final List<UnavailableRange> unavailableRanges;
  final DateTime? nextAvailableDate;

  bool isDayAvailable(DateTime day) =>
      !unavailableRanges.any((range) => range.overlaps(day, day));

  /// This is calendar-day availability, not service appointment-time validation.
  bool isRangeAvailable(DateTime start, DateTime end) {
    final firstDay = calendarDate(start);
    final lastDay = calendarDate(end);
    return !lastDay.isBefore(firstDay) &&
        !unavailableRanges.any((range) => range.overlaps(firstDay, lastDay));
  }

  UnavailableRange? rangeContaining(DateTime day) {
    for (final range in unavailableRanges) {
      if (range.overlaps(day, day)) return range;
    }
    return null;
  }

  factory ListingAvailability.fromJson(Map<String, dynamic> json) =>
      ListingAvailability(
        listingId: json['listingId'] as String,
        unavailableRanges: ((json['unavailableRanges'] as List?) ?? const [])
            .map(
              (item) => UnavailableRange.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList(),
        nextAvailableDate: json['nextAvailableDate'] == null
            ? null
            : DateTime.parse(json['nextAvailableDate'] as String),
      );
}

class Booking {
  const Booking({
    required this.id,
    required this.listingId,
    required this.start,
    required this.end,
    this.pickupTime,
    this.returnTime,
    required this.status,
    this.listingTitle = '',
    this.listingType = 'physical',
    this.renterName = '',
    this.ownerId = '',
    this.ownerName = '',
    this.renterId = '',
    this.charges,
    this.deliveryPricingSnapshot,
    this.extensionCharges = const [],
    this.expiresAt,
    this.paymentDueAt,
    this.serverClockOffset = Duration.zero,
    this.paymentStatus = 'unpaid',
    this.total = 0,
    this.fulfilmentMethod,
    this.serviceVenue,
    this.pickupLocation,
    this.serviceLocation,
    this.deliveryLocation,
    this.agreementVersion = '',
    this.agreementAcceptedAt,
  });
  final String id, listingId, status;
  final String? pickupTime, returnTime;
  final String listingTitle, listingType, renterName, ownerId, paymentStatus;
  final String ownerName, renterId;
  final BookingCharges? charges;
  final Map<String, dynamic>? deliveryPricingSnapshot;
  final List<RentalExtension> extensionCharges;
  final DateTime? expiresAt, paymentDueAt;
  final Duration serverClockOffset;
  DateTime get serverAdjustedNow =>
      DateTime.now().toUtc().add(serverClockOffset);
  bool get awaitingPayment => status == 'pending' && paymentStatus == 'unpaid';
  bool get paymentWindowExpired =>
      awaitingPayment &&
      paymentDueAt != null &&
      !paymentDueAt!.isAfter(serverAdjustedNow);
  bool get canContinuePayment =>
      awaitingPayment && !paymentWindowExpired && !isPastDecisionDeadline;
  final String? fulfilmentMethod, serviceVenue;
  final ListingLocationSelection? pickupLocation,
      serviceLocation,
      deliveryLocation;
  final String agreementVersion;
  final DateTime? agreementAcceptedAt;
  final double total;
  final DateTime start, end;

  bool get isPastDecisionDeadline =>
      status == 'pending' &&
      expiresAt != null &&
      !expiresAt!.isAfter(serverAdjustedNow);

  String get displayStatus =>
      isPastDecisionDeadline || paymentWindowExpired ? 'expired' : status;

  factory Booking.fromJson(Map<String, dynamic> json) {
    final listingType = json['listingType'] as String? ?? 'physical';
    final startValue = (json['startDate'] ?? json['start']) as String;
    final endValue = (json['endDate'] ?? json['end']) as String;
    return Booking(
      id: (json['publicId'] ?? json['id'] ?? json['_id']) as String,
      listingId: json['listingId'] as String,
      start: listingType == 'physical'
          ? parseApiCalendarDate(startValue)
          : DateTime.parse(startValue),
      end: listingType == 'physical'
          ? parseApiCalendarDate(endValue)
          : DateTime.parse(endValue),
      status: json['status'] as String,
      listingTitle: displayCopy(json['listingTitle'] as String? ?? ''),
      listingType: listingType,
      pickupTime: json['pickupTime'] as String?,
      returnTime: json['returnTime'] as String?,
      renterName: json['renterName'] as String? ?? '',
      ownerId: json['ownerId'] as String? ?? '',
      ownerName: json['ownerName'] as String? ?? '',
      renterId: json['renterId'] as String? ?? '',
      charges: json['pricing'] is Map &&
              (json['pricing'] as Map).containsKey('baseAmount')
          ? BookingCharges.fromJson(Map<String, dynamic>.from(json['pricing']))
          : null,
      deliveryPricingSnapshot: json['deliveryPricingSnapshot'] is Map
          ? Map<String, dynamic>.from(json['deliveryPricingSnapshot'])
          : null,
      extensionCharges: (json['extensionCharges'] as List? ?? const [])
          .map((entry) =>
              RentalExtension.fromJson(Map<String, dynamic>.from(entry as Map)))
          .toList(),
      expiresAt: json['expiresAt'] is String
          ? DateTime.parse(json['expiresAt'])
          : null,
      paymentDueAt: DateTime.tryParse(json['paymentDueAt'] as String? ?? ''),
      serverClockOffset: json['serverNow'] is String &&
              DateTime.tryParse(json['serverNow'] as String) != null
          ? DateTime.parse(json['serverNow'] as String)
              .toUtc()
              .difference(DateTime.now().toUtc())
          : Duration.zero,
      pickupLocation: json['pickupLocationSnapshot'] is Map
          ? ListingLocationSelection.fromJson(
              Map<String, dynamic>.from(json['pickupLocationSnapshot']))
          : null,
      serviceLocation: json['serviceLocation'] is Map
          ? ListingLocationSelection.fromJson(
              Map<String, dynamic>.from(json['serviceLocation']))
          : null,
      deliveryLocation: json['deliveryLocation'] is Map
          ? ListingLocationSelection.fromJson(
              Map<String, dynamic>.from(json['deliveryLocation']))
          : null,
      paymentStatus: json['paymentStatus'] as String? ?? 'unpaid',
      total: ((json['pricing'] as Map<String, dynamic>?)?['total'] as num?)
              ?.toDouble() ??
          (json['total'] as num?)?.toDouble() ??
          0,
      fulfilmentMethod: json['fulfilmentMethod'] as String?,
      serviceVenue: json['serviceVenue'] as String?,
      agreementVersion:
          (json['agreement'] as Map<String, dynamic>?)?['version'] as String? ??
              '',
      agreementAcceptedAt:
          (json['agreement'] as Map<String, dynamic>?)?['acceptedAt'] == null
              ? null
              : DateTime.parse(
                  (json['agreement'] as Map<String, dynamic>)['acceptedAt']
                      as String,
                ),
    );
  }

  Booking copyWith({String? status}) => Booking(
        id: id,
        listingId: listingId,
        start: start,
        end: end,
        status: status ?? this.status,
        listingTitle: listingTitle,
        listingType: listingType,
        renterName: renterName,
        ownerId: ownerId,
        ownerName: ownerName,
        renterId: renterId,
        charges: charges,
        deliveryPricingSnapshot: deliveryPricingSnapshot,
        extensionCharges: extensionCharges,
        expiresAt: expiresAt,
        paymentDueAt: paymentDueAt,
        serverClockOffset: serverClockOffset,
        paymentStatus: paymentStatus,
        total: total,
        fulfilmentMethod: fulfilmentMethod,
        serviceVenue: serviceVenue,
        pickupLocation: pickupLocation,
        serviceLocation: serviceLocation,
        deliveryLocation: deliveryLocation,
        agreementVersion: agreementVersion,
        agreementAcceptedAt: agreementAcceptedAt,
      );
}

class RentalConditionRecord {
  const RentalConditionRecord(
      {required this.condition,
      this.notes = '',
      this.photos = const [],
      this.version,
      this.handoverId = '',
      this.receiptStatus = '',
      this.acceptedAt,
      this.acknowledgedAt,
      this.reviewNeededAt,
      this.recordedAt});
  final String condition, notes;
  final int? version;
  final String handoverId, receiptStatus;
  final DateTime? acceptedAt, acknowledgedAt, reviewNeededAt;
  final List<String> photos;
  final DateTime? recordedAt;
  factory RentalConditionRecord.fromJson(Map<String, dynamic> json) =>
      RentalConditionRecord(
          condition: json['condition'] as String? ?? '',
          notes: json['notes'] as String? ?? '',
          version: (json['version'] as num?)?.toInt(),
          handoverId: json['handoverId'] as String? ?? '',
          receiptStatus: json['receiptStatus'] as String? ?? '',
          acceptedAt: DateTime.tryParse(json['acceptedAt'] as String? ?? ''),
          acknowledgedAt:
              DateTime.tryParse(json['acknowledgedAt'] as String? ?? ''),
          reviewNeededAt:
              DateTime.tryParse(json['reviewNeededAt'] as String? ?? ''),
          photos: (json['evidence'] as List? ?? const [])
              .whereType<String>()
              .toList(),
          recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? ''));
}

class Rental {
  const Rental(
    this.id,
    this.status, {
    this.bookingId = '',
    this.listingId = '',
    this.listingType = 'physical',
    this.renterId = '',
    this.ownerId = '',
    this.start,
    this.end,
    this.pickupTime,
    this.returnTime,
    this.expiryReason = '',
    this.nonCollectionConfirmedAt,
    this.overdueReturn,
    this.overdueNeedsAttention = false,
    this.overdueSince,
    this.extensionStatus = 'none',
    this.extension,
    this.handover,
    this.returnSubmission,
    this.returnAllowed,
    this.blockchainStatus = 'unavailable',
    this.contractAddress = '',
    this.blockchainTransactionHash = '',
    this.blockchainDeploymentHash = '',
    this.blockchainState = '',
    this.blockchainNetwork = '',
    this.blockchainSignatureHashes = const [],
    this.blockchainError = '',
  });
  final String id, status, bookingId, listingId, listingType, renterId, ownerId;
  final String? pickupTime, returnTime;
  final DateTime? start, end;
  final String extensionStatus, expiryReason;
  final DateTime? nonCollectionConfirmedAt;
  bool get canConfirmNotCollected =>
      listingType == 'physical' &&
      status == 'scheduled' &&
      handover?.version == 2 &&
      handover?.receiptStatus == 'pending' &&
      hasSubmittedHandover &&
      handover!.handoverId.isNotEmpty &&
      start != null &&
      calendarDate(start!).isBefore(malaysiaCalendarToday());
  final RentalExtension? extension;
  final RentalConditionRecord? handover, returnSubmission;
  final bool? returnAllowed;
  bool get canSubmitReturn =>
      listingType == 'physical' &&
      ['active', 'overdue', 'disputed'].contains(status) &&
      returnSubmission?.recordedAt == null &&
      !awaitingReceipt &&
      (returnAllowed ?? ['active', 'overdue'].contains(status));
  final bool? overdueReturn;
  final bool overdueNeedsAttention;
  final DateTime? overdueSince;
  bool get hasOverdueReturn =>
      listingType == 'physical' &&
      returnSubmission?.recordedAt == null &&
      ['active', 'overdue', 'disputed'].contains(status) &&
      (overdueReturn ?? status == 'overdue');
  final String blockchainStatus, contractAddress, blockchainTransactionHash;
  final String blockchainDeploymentHash, blockchainState, blockchainNetwork;
  final List<String> blockchainSignatureHashes;
  final String blockchainError;

  bool get awaitingReceipt =>
      listingType == 'physical' &&
      handover?.version == 2 &&
      handover?.receiptStatus != 'acknowledged';
  bool get hasSubmittedHandover =>
      listingType == 'physical' && handover?.recordedAt != null;

  /// A status change must not discard protected evidence or overdue metadata.
  Rental withStatus(String value) => Rental(id, value,
      bookingId: bookingId,
      listingId: listingId,
      listingType: listingType,
      renterId: renterId,
      ownerId: ownerId,
      start: start,
      end: end,
      pickupTime: pickupTime,
      returnTime: returnTime,
      expiryReason: expiryReason,
      nonCollectionConfirmedAt: nonCollectionConfirmedAt,
      overdueReturn: overdueReturn ?? (status == 'overdue' ? true : null),
      overdueNeedsAttention: overdueNeedsAttention,
      overdueSince: overdueSince,
      extensionStatus: extensionStatus,
      extension: extension,
      handover: handover,
      returnSubmission: returnSubmission,
      returnAllowed: returnAllowed,
      blockchainStatus: blockchainStatus,
      contractAddress: contractAddress,
      blockchainTransactionHash: blockchainTransactionHash,
      blockchainDeploymentHash: blockchainDeploymentHash,
      blockchainState: blockchainState,
      blockchainNetwork: blockchainNetwork,
      blockchainSignatureHashes: blockchainSignatureHashes,
      blockchainError: blockchainError);

  factory Rental.fromJson(Map<String, dynamic> json) {
    final blockchain = json['blockchain'] as Map<String, dynamic>? ?? const {};
    final listingType = json['listingType'] as String? ?? 'physical';
    return Rental(
      (json['publicId'] ?? json['id'] ?? json['_id']) as String,
      json['status'] as String,
      bookingId: json['bookingId'] as String? ?? '',
      listingId: json['listingId'] as String? ?? '',
      listingType: listingType,
      pickupTime: json['pickupTime'] as String?,
      returnTime: json['returnTime'] as String?,
      renterId: json['renterId'] as String? ?? '',
      ownerId: json['ownerId'] as String? ?? '',
      start: json['startDate'] == null
          ? null
          : listingType == 'physical'
              ? parseApiCalendarDate(json['startDate'] as String)
              : DateTime.parse(json['startDate'] as String),
      end: json['endDate'] == null
          ? null
          : listingType == 'physical'
              ? parseApiCalendarDate(json['endDate'] as String)
              : DateTime.parse(json['endDate'] as String),
      extensionStatus:
          (json['extension'] as Map<String, dynamic>?)?['status'] as String? ??
              'none',
      expiryReason: json['expiryReason'] as String? ?? '',
      nonCollectionConfirmedAt: json['nonCollectionConfirmation'] is Map
          ? DateTime.tryParse(
              '${json['nonCollectionConfirmation']['confirmedAt']}')
          : null,
      overdueReturn: json['overdueInfo'] is Map
          ? json['overdueInfo']['isOverdue'] == true
          : null,
      overdueNeedsAttention: json['overdueInfo'] is Map &&
          json['overdueInfo']['needsAttention'] == true,
      overdueSince:
          json['overdueInfo'] is Map && json['overdueInfo']['since'] is String
              ? DateTime.tryParse(json['overdueInfo']['since'] as String)
              : null,
      extension: json['extension'] is Map<String, dynamic>
          ? RentalExtension.fromJson(json['extension'] as Map<String, dynamic>)
          : null,
      handover: json['handover'] is Map
          ? RentalConditionRecord.fromJson(
              Map<String, dynamic>.from(json['handover'] as Map))
          : null,
      returnSubmission: json['returnSubmission'] is Map
          ? RentalConditionRecord.fromJson(
              Map<String, dynamic>.from(json['returnSubmission'] as Map))
          : null,
      returnAllowed: json['returnAllowed'] as bool?,
      blockchainStatus: blockchain['status'] as String? ?? 'unavailable',
      contractAddress: blockchain['contractAddress'] as String? ??
          json['contractAddress'] as String? ??
          '',
      blockchainTransactionHash: blockchain['lastTransactionHash'] as String? ??
          json['transactionHash'] as String? ??
          '',
      blockchainDeploymentHash:
          blockchain['deploymentTransactionHash'] as String? ?? '',
      blockchainState: blockchain['contractState'] as String? ?? '',
      blockchainNetwork: blockchain['network'] as String? ?? '',
      blockchainSignatureHashes:
          (blockchain['signatureTransactionHashes'] as List? ?? const [])
              .cast<String>(),
      blockchainError: blockchain['error'] as String? ?? '',
    );
  }
}

class RentalExtension {
  const RentalExtension(
      {required this.id,
      required this.amount,
      required this.dailyRate,
      required this.extraDays,
      required this.paymentStatus,
      this.end,
      this.expiresAt});
  final String id, paymentStatus;
  final double amount, dailyRate;
  final int extraDays;
  final DateTime? end, expiresAt;
  bool get payable =>
      id.isNotEmpty &&
      amount.isFinite &&
      amount > 0 &&
      dailyRate.isFinite &&
      dailyRate > 0 &&
      extraDays >= 1 &&
      extraDays <= 365 &&
      end != null &&
      (amount * 100).isFinite &&
      (dailyRate * extraDays * 100).isFinite &&
      (amount * 100 - (dailyRate * extraDays * 100).round()).abs() < 0.000001 &&
      paymentStatus == 'unpaid' &&
      expiresAt != null &&
      expiresAt!.isAfter(DateTime.now());
  factory RentalExtension.fromJson(Map<String, dynamic> json) =>
      RentalExtension(
        id: json['id'] as String? ?? '',
        amount: (json['amount'] as num? ?? 0).toDouble(),
        dailyRate: (json['dailyRate'] as num? ?? 0).toDouble(),
        extraDays: json['extraDays'] is num &&
                (json['extraDays'] as num).isFinite &&
                (json['extraDays'] as num) % 1 == 0
            ? (json['extraDays'] as num).toInt()
            : 0,
        paymentStatus: json['paymentStatus'] as String? ?? 'unpaid',
        end: json['requestedEndDate'] is String
            ? parseApiCalendarDate(json['requestedEndDate'] as String)
            : null,
        expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      );
}

class Transaction {
  const Transaction(
    this.id,
    this.amount,
    this.status, {
    this.type = '',
    this.bookingId = '',
    this.rewardReversal = false,
    this.createdAt,
  });
  final String id, status, type, bookingId;
  final double amount;
  final bool rewardReversal;
  final DateTime? createdAt;

  factory Transaction.fromJson(Map<String, dynamic> json) => Transaction(
        (json['publicId'] ?? json['id'] ?? json['_id']) as String,
        (json['amount'] as num).toDouble(),
        json['status'] as String,
        type: json['type'] as String? ?? '',
        bookingId: json['bookingId'] as String? ?? '',
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
        rewardReversal: json['metadata'] is Map &&
            '${json['metadata']['rewardReversal']}' == 'true',
      );
}

class MessageAttachment {
  const MessageAttachment({
    required this.kind,
    required this.url,
    required this.contentType,
    required this.filename,
    required this.size,
  });

  final String kind, url, contentType, filename;
  final int size;

  factory MessageAttachment.fromJson(Map<String, dynamic> json) =>
      MessageAttachment(
        kind: json['kind'] as String,
        url: json['contentUrl'] as String,
        contentType: json['contentType'] as String,
        filename: json['filename'] as String,
        size: (json['size'] as num).toInt(),
      );
}

class Message {
  const Message(
    this.id,
    this.threadId,
    this.text,
    this.senderId, {
    this.recipientId = '',
    this.readAt,
    this.createdAt,
    this.attachment,
    this.location,
    this.editedAt,
    this.recalledAt,
    this.revision = 0,
    this.deletedForMe = false,
    this.listingTitle = '',
    this.listingId = '',
  });
  final String id, threadId, text, senderId, recipientId;
  final String listingId, listingTitle;
  final DateTime? readAt, createdAt;
  final MessageAttachment? attachment;
  final MessageLocation? location;
  final DateTime? editedAt, recalledAt;
  final int revision;
  final bool deletedForMe;
  bool get canChange =>
      recalledAt == null &&
      createdAt != null &&
      DateTime.now().difference(createdAt!).inSeconds <= 900;

  factory Message.fromJson(Map<String, dynamic> json) => Message(
        (json['publicId'] ?? json['id'] ?? json['_id']) as String,
        json['threadId'] as String,
        json['text'] as String,
        json['senderId'] as String,
        recipientId: json['recipientId'] as String? ?? '',
        readAt: json['readAt'] == null
            ? null
            : DateTime.parse(json['readAt'] as String),
        createdAt: json['createdAt'] == null
            ? null
            : DateTime.parse(json['createdAt'] as String),
        attachment: json['attachment'] == null
            ? null
            : MessageAttachment.fromJson(
                Map<String, dynamic>.from(json['attachment'] as Map),
              ),
        location: json['location'] is Map
            ? MessageLocation.fromJson(
                Map<String, dynamic>.from(json['location']))
            : null,
        editedAt: DateTime.tryParse('${json['editedAt'] ?? ''}'),
        recalledAt: DateTime.tryParse('${json['recalledAt'] ?? ''}'),
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        deletedForMe: json['deletedForMe'] == true,
        listingId: json['listingContext'] is Map
            ? json['listingContext']['listingId'] as String? ?? ''
            : '',
        listingTitle: json['listingContext'] is Map
            ? displayCopy(json['listingContext']['title'] as String? ?? '')
            : '',
      );
}

class MessageLocation {
  const MessageLocation(this.latitude, this.longitude, this.label);
  final double latitude, longitude;
  final String label;
  factory MessageLocation.fromJson(Map<String, dynamic> row) {
    final lat = row['latitude'], lon = row['longitude'];
    if (lat is! num ||
        lon is! num ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180 ||
        row['label'] is! String) {
      throw const FormatException('Invalid shared location');
    }
    return MessageLocation(lat.toDouble(), lon.toDouble(), row['label']);
  }
  Map<String, dynamic> toJson() =>
      {'latitude': latitude, 'longitude': longitude, 'label': label};
}

class Conversation {
  const Conversation({
    required this.id,
    required this.bookingId,
    required this.listingTitle,
    required this.otherParticipantName,
    required this.unreadCount,
    required this.lastMessageText,
    this.lastMessageAt,
    this.otherParticipantId = '',
    this.threadIds = const [],
    this.bookingCount = 1,
    this.kind = 'booking',
  });

  final String id, bookingId, listingTitle, otherParticipantName;
  final int unreadCount;
  final String lastMessageText;
  final DateTime? lastMessageAt;
  final String otherParticipantId;
  final List<String> threadIds;
  final int bookingCount;
  final String kind;
  bool get isListingEnquiry => kind == 'listing_enquiry';

  factory Conversation.fromJson(Map<String, dynamic> json) {
    final other = json['otherParticipant'] as Map<String, dynamic>? ?? const {};
    return Conversation(
      id: (json['publicId'] ?? json['id'] ?? json['_id']) as String,
      bookingId: json['bookingId'] as String? ?? '',
      listingTitle: displayCopy(json['listingTitle'] as String),
      otherParticipantName: other['displayName'] as String? ?? 'RentHub user',
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      lastMessageText: json['lastMessageText'] as String? ?? '',
      otherParticipantId: other['id'] as String? ?? '',
      threadIds:
          ((json['threadIds'] as List?) ?? [json['publicId'] ?? json['id']])
              .whereType<String>()
              .toList(),
      bookingCount: (json['bookingCount'] as num?)?.toInt() ??
          (json['bookingId'] == null ? 0 : 1),
      kind: json['kind'] as String? ?? 'booking',
      lastMessageAt: json['lastMessageAt'] == null
          ? null
          : DateTime.parse(json['lastMessageAt'] as String),
    );
  }
}

class RentHubNotification {
  const RentHubNotification({
    required this.id,
    required this.category,
    required this.title,
    required this.body,
    required this.entityId,
    required this.read,
    this.createdAt,
    this.entityType = '',
    this.type = '',
  });

  final String id, category, title, body, entityId, entityType, type;
  final bool read;
  final DateTime? createdAt;

  factory RentHubNotification.fromJson(Map<String, dynamic> json) =>
      RentHubNotification(
        id: (json['publicId'] ?? json['id'] ?? json['_id']) as String,
        category: json['category'] as String,
        title: displayCopy(json['title'] as String),
        body: displayCopy(json['body'] as String),
        entityId: json['entityId'] as String,
        entityType: json['entityType'] as String? ?? '',
        type: json['type'] as String? ?? '',
        read: json['read'] as bool? ?? json['readAt'] != null,
        createdAt: json['createdAt'] == null
            ? null
            : DateTime.parse(json['createdAt'] as String),
      );
}

class Review {
  const Review(
    this.id,
    this.rating,
    this.text, {
    this.rentalId = '',
    this.listingId = '',
    this.listingTitle = '',
    this.authorId = '',
    this.authorName = '',
    this.authorRole = '',
    this.subjectRole = '',
    this.subjectId = '',
    this.subjectName = '',
    this.status = 'published',
    this.canEdit = false,
    this.flagged = false,
    this.createdAt,
  });
  final String id, text, rentalId, listingId, listingTitle;
  final String authorId, authorName, subjectId, subjectName, status;
  final String authorRole, subjectRole;
  final int rating;
  final bool canEdit, flagged;
  final DateTime? createdAt;

  factory Review.fromJson(Map<String, dynamic> json) => Review(
        (json['publicId'] ?? json['id'] ?? json['_id']) as String,
        (json['overallRating'] ?? json['rating'] as num).toInt(),
        json['text'] as String,
        rentalId: json['rentalId'] as String? ?? '',
        listingId: json['listingId'] as String? ?? '',
        listingTitle: displayCopy(json['listingTitle'] as String? ?? ''),
        authorId: json['authorId'] as String? ?? '',
        authorName: json['authorName'] as String? ?? 'RentHub user',
        authorRole: json['authorRole'] as String? ?? '',
        subjectRole: json['subjectRole'] as String? ?? '',
        subjectId: json['subjectId'] as String? ?? '',
        subjectName: json['subjectName'] as String? ?? 'RentHub user',
        status: json['status'] as String? ?? 'published',
        canEdit: json['canEdit'] as bool? ?? false,
        flagged: (json['flag'] as Map<String, dynamic>?)?['flaggedAt'] != null,
        createdAt: json['createdAt'] == null
            ? null
            : DateTime.parse(json['createdAt'] as String),
      );
}

class Dispute {
  const Dispute(
    this.id,
    this.status,
    this.reason, {
    this.rentalId = '',
    this.bookingId = '',
    this.listingId = '',
    this.listingTitle = '',
    this.listingType = 'physical',
    this.category = 'other',
    this.description = '',
    this.evidence = const [],
    this.raisedByName = '',
    this.respondentName = '',
    this.responses = const [],
    this.adminNote = '',
    this.outcome,
    this.renterAmount = 0,
    this.ownerAmount = 0,
    this.blockchainReference,
    this.blockchainStatus = 'unavailable',
    this.damageWaiverCovered,
    this.damageWaiverClaimLimit,
  });

  final String id, status, reason, rentalId, bookingId, listingId;
  final String listingTitle, listingType, category, description;
  final bool? damageWaiverCovered;
  final double? damageWaiverClaimLimit;
  final List<String> evidence;
  final String raisedByName, respondentName, adminNote;
  final List<DisputeResponse> responses;
  final String? outcome, blockchainReference;
  final String blockchainStatus;
  final double renterAmount, ownerAmount;

  bool get closed => status == 'resolved' || status == 'dismissed';

  factory Dispute.fromJson(Map<String, dynamic> json) {
    final resolution = json['resolution'] as Map<String, dynamic>? ?? const {};
    return Dispute(
      (json['publicId'] ?? json['id'] ?? json['_id']) as String,
      json['status'] as String,
      json['summary'] as String? ?? json['reason'] as String? ?? '',
      rentalId: json['rentalId'] as String? ?? '',
      bookingId: json['bookingId'] as String? ?? '',
      listingId: json['listingId'] as String? ?? '',
      listingTitle: displayCopy(json['listingTitle'] as String? ?? ''),
      listingType: json['listingType'] as String? ?? 'physical',
      category: json['category'] as String? ?? 'other',
      damageWaiverCovered: json['damageWaiverCovered'] as bool?,
      damageWaiverClaimLimit:
          (json['damageWaiverClaimLimit'] as num?)?.toDouble(),
      description: json['description'] as String? ?? '',
      evidence: (json['evidence'] as List? ?? const []).cast<String>(),
      raisedByName: json['raisedByName'] as String? ?? '',
      respondentName: json['respondentName'] as String? ?? '',
      responses: (json['responses'] as List? ?? const [])
          .map((item) => DisputeResponse.fromJson(item as Map<String, dynamic>))
          .toList(),
      adminNote: json['adminNote'] as String? ?? '',
      outcome: resolution['outcome'] as String?,
      renterAmount: (resolution['renterAmount'] as num?)?.toDouble() ?? 0,
      ownerAmount: (resolution['ownerAmount'] as num?)?.toDouble() ?? 0,
      blockchainReference: resolution['blockchainReference'] as String?,
      blockchainStatus:
          resolution['blockchainStatus'] as String? ?? 'unavailable',
    );
  }
}

class DisputeResponse {
  const DisputeResponse({
    required this.userId,
    required this.role,
    required this.text,
    required this.evidence,
    this.submittedAt,
  });

  final String userId, role, text;
  final List<String> evidence;
  final DateTime? submittedAt;

  factory DisputeResponse.fromJson(Map<String, dynamic> json) =>
      DisputeResponse(
        userId: json['userId'] as String? ?? '',
        role: json['role'] as String? ?? '',
        text: json['text'] as String? ?? '',
        evidence: (json['evidence'] as List? ?? const []).cast<String>(),
        submittedAt: json['submittedAt'] == null
            ? null
            : DateTime.parse(json['submittedAt'] as String),
      );
}

class InsuranceClaim {
  const InsuranceClaim({
    required this.id,
    required this.disputeId,
    required this.rentalId,
    required this.listingTitle,
    required this.description,
    required this.amountRequested,
    required this.status,
    this.approvedAmount = 0,
    this.decisionReason = '',
    this.payoutStatus = 'unavailable',
    this.claimLimit,
  });

  final String id, disputeId, rentalId, listingTitle, description, status;
  final double amountRequested, approvedAmount;
  final double? claimLimit;
  final String decisionReason;
  final String payoutStatus;

  factory InsuranceClaim.fromJson(Map<String, dynamic> json) {
    final decision = json['decision'] as Map<String, dynamic>? ?? const {};
    return InsuranceClaim(
      id: (json['publicId'] ?? json['id'] ?? json['_id']) as String,
      disputeId: json['disputeId'] as String,
      rentalId: json['rentalId'] as String,
      listingTitle: displayCopy(json['listingTitle'] as String? ?? ''),
      description: json['description'] as String? ?? '',
      amountRequested: (json['amountRequested'] as num).toDouble(),
      claimLimit: (json['claimLimit'] as num?)?.toDouble(),
      status: json['status'] as String,
      approvedAmount: (decision['approvedAmount'] as num?)?.toDouble() ?? 0,
      decisionReason: decision['reason'] as String? ?? '',
      payoutStatus: decision['payoutStatus'] as String? ?? 'unavailable',
    );
  }
}

class Reward {
  const Reward(
    this.points,
    this.referralCode, {
    this.totalEarned = 0,
    this.totalRedeemed = 0,
    this.ledger = const [],
    this.redemptionOptions = const [],
    this.referral,
    this.rules = const LoyaltyRules(),
    this.canApplyReferral = false,
  });
  final int points;
  final String referralCode;
  final int totalEarned, totalRedeemed;
  final List<RewardLedgerEntry> ledger;
  final List<RedemptionOption> redemptionOptions;
  final ReferralStatus? referral;
  final LoyaltyRules rules;
  final bool canApplyReferral;

  factory Reward.fromJson(Map<String, dynamic> json) => Reward(
        (json['points'] as num?)?.toInt() ?? 0,
        json['referralCode'] as String? ?? '',
        totalEarned: (json['totalEarned'] as num?)?.toInt() ?? 0,
        totalRedeemed: (json['totalRedeemed'] as num?)?.toInt() ?? 0,
        ledger: (json['ledger'] as List? ?? const [])
            .map((item) =>
                RewardLedgerEntry.fromJson(item as Map<String, dynamic>))
            .toList(),
        redemptionOptions: (json['redemptionOptions'] as List? ?? const [])
            .map((item) =>
                RedemptionOption.fromJson(item as Map<String, dynamic>))
            .toList(),
        referral: json['referral'] == null
            ? null
            : ReferralStatus.fromJson(
                json['referral'] as Map<String, dynamic>,
              ),
        rules: LoyaltyRules.fromJson(
          json['rules'] as Map<String, dynamic>? ?? const {},
        ),
        canApplyReferral: json['canApplyReferral'] as bool? ?? false,
      );
}

class RewardLedgerEntry {
  const RewardLedgerEntry({
    required this.id,
    required this.type,
    required this.points,
    required this.balanceAfter,
    required this.description,
    this.rewardCode,
    this.discountAmount,
    this.createdAt,
  });

  final String id, type, description;
  final int points, balanceAfter;
  final String? rewardCode;
  final double? discountAmount;
  final DateTime? createdAt;

  factory RewardLedgerEntry.fromJson(Map<String, dynamic> json) {
    final reward = json['reward'] as Map<String, dynamic>? ?? const {};
    return RewardLedgerEntry(
      id: (json['publicId'] ?? json['id'] ?? json['_id']) as String,
      type: json['type'] as String,
      points: (json['points'] as num).toInt(),
      balanceAfter: (json['balanceAfter'] as num).toInt(),
      description: json['description'] as String,
      rewardCode: reward['code'] as String?,
      discountAmount: (reward['discountAmount'] as num?)?.toDouble(),
      createdAt: json['createdAt'] == null
          ? null
          : DateTime.parse(json['createdAt'] as String),
    );
  }
}

class RedemptionOption {
  const RedemptionOption({
    required this.points,
    required this.discountAmount,
  });

  final int points;
  final double discountAmount;

  factory RedemptionOption.fromJson(Map<String, dynamic> json) =>
      RedemptionOption(
        points: (json['points'] as num).toInt(),
        discountAmount: (json['discountAmount'] as num).toDouble(),
      );
}

class ReferralStatus {
  const ReferralStatus({
    required this.id,
    required this.code,
    required this.status,
    this.rewardAmount = 0,
    this.appliedAt,
    this.rewardedAt,
    this.qualifyingCompletedAt,
    this.qualifyingBookingId,
    this.completionTrigger = 'first_completed_booking',
    this.progressState = 'waiting_for_booking',
    this.nextAction = 'none',
    this.nextActionMessage = '',
  });

  final String id, code, status;
  final double rewardAmount;
  final DateTime? appliedAt, rewardedAt, qualifyingCompletedAt;
  final String? qualifyingBookingId;
  final String completionTrigger, progressState, nextAction, nextActionMessage;

  factory ReferralStatus.fromJson(Map<String, dynamic> json) => ReferralStatus(
        id: (json['publicId'] ?? json['id'] ?? json['_id']) as String,
        code: json['referralCode'] as String,
        status: json['status'] as String,
        rewardAmount: (json['refereeRewardAmount'] as num?)?.toDouble() ?? 0,
        appliedAt: json['appliedAt'] == null
            ? null
            : DateTime.parse(json['appliedAt'] as String),
        rewardedAt: json['rewardedAt'] == null
            ? null
            : DateTime.parse(json['rewardedAt'] as String),
        qualifyingCompletedAt: json['qualifyingCompletedAt'] == null
            ? null
            : DateTime.parse(json['qualifyingCompletedAt'] as String),
        qualifyingBookingId: json['qualifyingBookingId'] as String?,
        completionTrigger:
            json['completionTrigger'] as String? ?? 'first_completed_booking',
        progressState:
            json['progressState'] as String? ?? 'waiting_for_booking',
        nextAction: json['nextAction'] as String? ?? 'none',
        nextActionMessage: json['nextActionMessage'] as String? ?? '',
      );
}

class LoyaltyRules {
  const LoyaltyRules({
    this.enabled = true,
    this.physicalCompletionPoints = 120,
    this.serviceCompletionPoints = 100,
    this.referralRewardPoints = 250,
    this.refereeDiscountAmount = 5,
  });

  final bool enabled;
  final int physicalCompletionPoints, serviceCompletionPoints;
  final int referralRewardPoints;
  final double refereeDiscountAmount;

  factory LoyaltyRules.fromJson(Map<String, dynamic> json) => LoyaltyRules(
        enabled: json['enabled'] as bool? ?? true,
        physicalCompletionPoints:
            (json['physicalCompletionPoints'] as num?)?.toInt() ?? 120,
        serviceCompletionPoints:
            (json['serviceCompletionPoints'] as num?)?.toInt() ?? 100,
        referralRewardPoints:
            (json['referralRewardPoints'] as num?)?.toInt() ?? 250,
        refereeDiscountAmount:
            (json['refereeDiscountAmount'] as num?)?.toDouble() ?? 5,
      );
}

class VerificationResult {
  const VerificationResult(this.accepted, this.confidence);
  final bool accepted;
  final double confidence;
}

class SmartContractRecord {
  const SmartContractRecord(this.address, this.transactionHash);
  final String? address, transactionHash;
}
