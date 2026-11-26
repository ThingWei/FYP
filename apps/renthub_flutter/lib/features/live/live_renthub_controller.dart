import '../../core/booking/booking_list_filters.dart';
import '../../core/booking/dispute_eligibility.dart' as dispute_policy;
import '../../core/network/user_facing_error.dart';
import '../../core/discovery/discovery_state.dart';
import '../../core/booking/checkout_models.dart';
import 'dart:async';
import 'dart:convert';
import '../../core/network/listing_photo_cache.dart';

import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';

import '../../core/network/api_client.dart';
import '../../core/network/idempotency_key.dart';
import '../../core/network/socket_service.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../core/utils/calendar_date.dart';
import '../../shared/models/domain_models.dart';
import '../../core/recommendations/recommendation_models.dart';
import '../../core/location/confirmed_location.dart';
import 'live_catalog_page.dart';
import 'admin_record_models.dart';
import '../../core/trust/trust_profile.dart';
import 'user_record_pagination.dart';

class BookingWorkspaceState {
  List<Booking> bookings = [];
  List<Rental> rentals = [];
  bool loading = false;
  bool loaded = false;
  Object? error;
  int generation = 0;

  void clear() {
    generation++;
    bookings = [];
    rentals = [];
    loading = false;
    loaded = false;
    error = null;
  }
}

class LiveRentHubController extends ChangeNotifier {
  LiveRentHubController(
    this.api, {
    this.socketUrl = 'http://localhost:3000',
    this.pushNotifications,
  });

  final ApiClient api;
  late final listingPhotos = ListingPhotoCache(downloadPhoto);
  final String socketUrl;
  final PushNotificationService? pushNotifications;
  final _realtimeMessages = StreamController<Message>.broadcast();
  SocketService? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  StreamSubscription<dynamic>? _notificationSubscription;
  String? _socketUserId;

  bool loading = false;
  String? error;
  Object? lastError;
  String get errorTitle => UserFacingError.from(lastError).title;
  bool get sessionExpired =>
      lastError is ApiException &&
      (lastError as ApiException).status == 401 &&
      (lastError as ApiException).code != 'INVALID_CREDENTIALS';
  User? _profile;
  User? get profile => _profile;
  set profile(User? value) {
    if (_profile?.id != value?.id) {
      listingPhotos.clear();
      _accountGeneration++;
      _workspaceGeneration++;
      renterWorkspace.clear();
      ownerWorkspace.clear();
      adminWorkspace.clear();
      adminRecordPages.clear();
      userRecordPages.clear();
      bookingFilters.clear();
      marketplaceViews.clear();
      conversations = [];
      caseConversations = [];
      caseInboxSearch = '';
      ownerListingFilters.clear();
      notifications = [];
      _notificationUnread = null;
      _navigationActivity = null;
      _notificationUnreadRequest++;
      rewardEntries = [];
      ownerActivitySummary = {};
      ownerOrderRecords = [];
      ownerOverdueRecords = [];
      _rentalRevisions.clear();
      listingReviewPages.clear();
      reviews = [];
      receivedReviews = [];
      disputes = [];
      claims = [];
      savedListings = [];
      comparisonListings = [];
      ownerListings = [];
      loyalty = null;
      adminSummary = {};
      technologyHealth = {};
      adminHealthError = null;
      adminHealthLoading = false;
      _adminHealthRequest++;
      platformSettings = {};
      loyaltyConfig = {};
      _pagedAdminMode = false;
      loading = false;
      error = null;
      lastError = null;
      _socketSubscription?.cancel();
      _notificationSubscription?.cancel();
      _socket?.dispose();
      _socketUserId = null;
    }
    _profile = value;
  }

  int _accountGeneration = 0;
  int get accountGeneration => _accountGeneration;
  final Map<String, String> _refundAttemptKeys = {};
  int _workspaceGeneration = 0;
  final renterWorkspace = BookingWorkspaceState();
  final ownerWorkspace = BookingWorkspaceState();
  final adminWorkspace = BookingWorkspaceState();
  final userRecordPages = <String, UserRecordPage>{};
  final bookingFilters = <String, BookingListFilters>{};
  BookingListFilters filtersForBookings(String key) =>
      bookingFilters[key] ?? const BookingListFilters();

  Future<void> filterBookings(String key, BookingListFilters filters) async {
    if (!const ['renter-bookings', 'owner-bookings'].contains(key)) {
      throw ArgumentError('Invalid booking collection');
    }
    bookingFilters[key] = filters;
    final workspace =
        key == 'owner-bookings' ? ownerWorkspace : renterWorkspace;
    workspace.generation++;
    workspace.loading = false;
    workspace.error = null;
    workspace.bookings = [];
    final page = userRecordPages.putIfAbsent(key, UserRecordPage.new);
    page.generation++;
    page.page = 1;
    page.loaded = false;
    page.total = null;
    page.hasMore = false;
    await loadUserRecords(key, page: 1);
  }

  List<Booking> bookingPageRecords({required bool owner}) {
    final key = owner ? 'owner-bookings' : 'renter-bookings';
    final state = userRecordPages[key];
    final rows = owner ? ownerBookings : renterBookings;
    return state?.loaded == true
        ? rows.where((row) => state!.recordIds.contains(row.id)).toList()
        : rows;
  }

  final marketplaceViews = <String, MarketplaceViewState>{};
  Map<String, dynamic> ownerActivitySummary = {};
  String notificationCategory = 'all';
  void rememberUserPage(String key, dynamic data) {
    if (key == 'owner-bookings' &&
        data is ApiItems &&
        data.meta['summary'] is Map) {
      ownerActivitySummary = Map<String, dynamic>.from(data.meta['summary']);
    }
    final state = userRecordPages.putIfAbsent(key, UserRecordPage.new);
    state.accept(data, requestedPage: state.page, requestedLimit: state.limit);
  }

  List<T> userPageModels<T>(
      String key, dynamic data, T Function(Map<String, dynamic>) parse) {
    final state = userRecordPages[key];
    if (state != null &&
        (state.loading ||
            data is ApiItems && data.meta['page'] != state.page)) {
      final current = switch (key) {
        'renter-bookings' => renterWorkspace.bookings,
        'owner-bookings' => ownerWorkspace.bookings,
        'renter-rentals' => renterWorkspace.rentals,
        'owner-rentals' => ownerWorkspace.rentals,
        'owner-overdue' => ownerOverdueRecords,
        'owner-listings' => ownerListings,
        'conversations' => conversations,
        'case-conversations' => caseConversations,
        'reviews' => reviews,
        'received-reviews' => receivedReviews,
        'disputes' => disputes,
        'claims' => claims,
        _ => <dynamic>[]
      };
      return current.cast<T>();
    }
    rememberUserPage(key, data);
    return _models(data, parse);
  }

  String userRecordPath(String key, String path) {
    final state = userRecordPages[key];
    final query = {
      if (state != null && state.page != 1) 'page': '${state.page}',
      if (state != null && state.limit != 20) 'limit': '${state.limit}',
      if (key.endsWith('-bookings')) ...filtersForBookings(key).parameters,
      if (key == 'owner-listings') ...ownerListingFilters
    };
    return '$path${query.isEmpty ? '' : '?${Uri(queryParameters: query).query}'}';
  }

  Future<void> loadUserRecords(String key, {int? page, int? limit}) async {
    final state = userRecordPages.putIfAbsent(key, UserRecordPage.new);
    if (state.loading && page == null && limit == null) return;
    final bookingWorkspace = key.endsWith('-bookings')
        ? (key == 'owner-bookings' ? ownerWorkspace : renterWorkspace)
        : null;
    if (bookingWorkspace != null) {
      final workspace = bookingWorkspace;
      workspace.generation++;
      workspace.loading = true;
      workspace.error = null;
    }
    final account = _accountGeneration, request = ++state.generation;
    final nextPage = page ?? state.page, nextLimit = limit ?? state.limit;
    final path = switch (key) {
      'renter-bookings' => '/bookings/mine',
      'owner-bookings' => '/bookings/owner',
      'renter-rentals' => '/rentals/mine',
      'owner-rentals' => '/rentals/owner',
      'owner-overdue' => '/rentals/owner',
      'owner-listings' => '/listings/owner/mine',
      'conversations' => '/messages/threads',
      'case-conversations' => '/messages/cases',
      'notifications' => '/messages/notifications',
      'reviews' => '/reviews/mine',
      'received-reviews' => '/reviews/received',
      'disputes' => '/disputes/mine',
      'claims' => '/disputes/claims/mine',
      'points' => '/rewards/entries',
      _ => key.startsWith('listing-reviews:')
          ? '/reviews/listing/${Uri.encodeComponent(key.substring(16))}'
          : throw ArgumentError('Unknown record collection'),
    };
    final query = <String, String>{
      if (key == 'case-conversations' && caseInboxSearch.isNotEmpty)
        'search': caseInboxSearch,
      if (key == 'owner-overdue') 'attention': 'overdue',
      if (nextPage != 1) 'page': '$nextPage',
      if (nextLimit != 20) 'limit': '$nextLimit',
      if (key.endsWith('-bookings')) ...filtersForBookings(key).parameters,
      if (key == 'owner-listings') ...ownerListingFilters,
      if (key == 'notifications' && notificationCategory != 'all')
        'category': notificationCategory
    };
    state.loading = true;
    state.error = null;
    notifyListeners();
    try {
      final data = await api.request('GET',
          '$path${query.isEmpty ? '' : '?${Uri(queryParameters: query).query}'}');
      if (!_sameAccount(account) || request != state.generation) return;
      if (data is! List) throw const FormatException('Invalid record page');
      List<Rental>? associated;
      if (key.endsWith('-bookings')) {
        final ids = data
            .map((r) => r is Map ? r['publicId'] ?? r['id'] : null)
            .whereType<String>()
            .toList();
        if (ids.isEmpty) {
          associated = [];
        } else if (ids.every((id) =>
            RegExp(r'^RH-(?:BKG|SVC)-\d{4}-[A-Z0-9]+$', caseSensitive: false)
                .hasMatch(id))) {
          final result = await api.request(
              'GET',
              '/rentals/${key.startsWith('owner') ? 'owner' : 'mine'}?${Uri(queryParameters: {
                    'bookingIds': ids.join(','),
                    'limit': '100'
                  }).query}');
          if (!_sameAccount(account) || request != state.generation) return;
          associated = _models(result, Rental.fromJson);
        }
      }
      final total = data is ApiItems ? data.meta['total'] : null;
      if (data.isEmpty && nextPage > 1 && total is num) {
        state.loading = false;
        return loadUserRecords(key,
            page: ((total.toInt() - 1) ~/ nextLimit + 1).clamp(1, nextPage - 1),
            limit: nextLimit);
      }
      switch (key) {
        case 'renter-bookings':
          renterWorkspace.bookings = _models(data, Booking.fromJson);
          if (associated != null) {
            renterWorkspace.rentals =
                mergeRentalCache(renterWorkspace.rentals, associated);
          }
        case 'owner-bookings':
          ownerWorkspace.bookings = _models(data, Booking.fromJson);
          if (associated != null) {
            ownerWorkspace.rentals =
                mergeRentalCache(ownerWorkspace.rentals, associated);
          }
        case 'renter-rentals':
          renterWorkspace.rentals = _models(data, Rental.fromJson);
        case 'owner-rentals':
          ownerOrderRecords = _models(data, Rental.fromJson);
          ownerWorkspace.rentals =
              mergeRentalCache(ownerWorkspace.rentals, ownerOrderRecords);
        case 'owner-overdue':
          ownerOverdueRecords = _models(data, Rental.fromJson);
          ownerWorkspace.rentals =
              mergeRentalCache(ownerWorkspace.rentals, ownerOverdueRecords);
        case 'owner-listings':
          ownerListings = _models(data, Listing.fromJson);
        case 'conversations':
          conversations = _models(data, Conversation.fromJson);
        case 'case-conversations':
          caseConversations =
              data.map((row) => Map<String, dynamic>.from(row as Map)).toList();
        case 'notifications':
          notifications = _models(data, RentHubNotification.fromJson);
          _acceptNotificationUnread(data);
        case 'reviews':
          reviews = _models(data, Review.fromJson);
        case 'received-reviews':
          receivedReviews = _models(data, Review.fromJson);
        case 'disputes':
          disputes = _models(data, Dispute.fromJson);
        case 'claims':
          claims = _models(data, InsuranceClaim.fromJson);
        case 'points':
          rewardEntries = _models(data, RewardLedgerEntry.fromJson);
        default:
          if (key.startsWith('listing-reviews:')) {
            listingReviewPages[key.substring(16)] =
                _models(data, Review.fromJson);
          }
      }
      if (bookingWorkspace != null) bookingWorkspace.loaded = true;
      state.accept(data, requestedPage: nextPage, requestedLimit: nextLimit);
      if (key == 'owner-bookings' &&
          data is ApiItems &&
          data.meta['summary'] is Map) {
        ownerActivitySummary = Map<String, dynamic>.from(data.meta['summary']);
      }
    } catch (e) {
      if (_sameAccount(account) && request == state.generation) {
        state.error = e;
        if (bookingWorkspace != null) bookingWorkspace.error = e;
      }
    } finally {
      if (_sameAccount(account) && request == state.generation) {
        state.loading = false;
        if (bookingWorkspace != null) bookingWorkspace.loading = false;
        notifyListeners();
      }
    }
  }

  final Map<String, AdminRecordPageState> adminRecordPages = {};
  Map<String, dynamic> adminSummary = {};
  bool _pagedAdminMode = false;
  int adminRecordRevision = 0;
  bool adminHealthLoading = false;
  Object? adminHealthError;
  int _ownTrustRequest = 0;
  Future<TrustProfile> loadTrustProfile(String userId) async {
    final account = _accountGeneration;
    final accountId = profile?.id;
    final own = profile?.id == userId;
    final request = own ? ++_ownTrustRequest : 0;
    final data = await api.request(
        'GET',
        own
            ? '/users/me/trust'
            : '/users/${Uri.encodeComponent(userId)}/trust');
    final result = TrustProfile.fromJson(data);
    if (!result.supported) {
      throw ApiException(502, 'Trust summary is unavailable',
          code: 'INVALID_RESPONSE');
    }
    if (_sameAccount(account) &&
        own &&
        profile?.id == accountId &&
        request == _ownTrustRequest &&
        profile != null) {
      profile = profile!.withTrustProfile(result);
      notifyListeners();
    }
    return result;
  }

  Future<void> _refreshTrustIfSupported() async {
    if (profile?.trustProfile.supported != true ||
        profile!.roles.contains(UserRole.admin)) {
      return;
    }
    try {
      await loadTrustProfile(profile!.id);
    } catch (_) {/* The original operation already succeeded. */}
  }

  int _adminHealthRequest = 0;

  Future<void> loadAdminOverview() {
    _pagedAdminMode = true;
    return _loadWorkspace(UserRole.admin, (current) async {
      final result = await api.request('GET', '/admin/dashboard-summary');
      if (current()) adminSummary = Map<String, dynamic>.from(result as Map);
    });
  }

  Future<void> refreshAdminHealth() async {
    final account = _accountGeneration, request = ++_adminHealthRequest;
    adminHealthLoading = true;
    adminHealthError = null;
    notifyListeners();
    try {
      final result = await api.request('GET', '/admin/technology-health');
      if (_sameAccount(account) && request == _adminHealthRequest) {
        technologyHealth = Map<String, dynamic>.from(result as Map);
      }
    } catch (error) {
      if (_sameAccount(account) && request == _adminHealthRequest) {
        adminHealthError = error;
      }
    } finally {
      if (_sameAccount(account) && request == _adminHealthRequest) {
        adminHealthLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadAdminSettings() async {
    final account = _accountGeneration;
    final result = await Future.wait([
      api.request('GET', '/admin/settings'),
      api.request('GET', '/rewards/admin/config')
    ]);
    if (!_sameAccount(account)) return;
    platformSettings = Map<String, dynamic>.from(result[0] as Map);
    loyaltyConfig = Map<String, dynamic>.from(result[1] as Map);
    notifyListeners();
  }

  User? _authenticatedUser;
  UserRole? _sessionRole;

  /// Bound to authentication by the app provider, including logout/account changes.
  void syncSession(User? user) {
    if (identical(user, _authenticatedUser) && profile?.id == user?.id) return;
    _authenticatedUser = user;
    if (_sessionRole != user?.activeRole) _workspaceGeneration++;
    _sessionRole = user?.activeRole;
    profile = user;
  }

  bool _sameAccount(int generation) =>
      !_disposed && generation == _accountGeneration;

  bool canManageBooking(Booking booking) =>
      profile != null &&
      booking.ownerId == profile!.id &&
      booking.renterId != profile!.id;

  List<Booking> get renterBookings => List.unmodifiable(renterWorkspace.bookings
      .where((item) => profile != null && item.renterId == profile!.id));
  List<Booking> get ownerBookings =>
      List.unmodifiable(ownerWorkspace.bookings.where(canManageBooking));
  List<Rental> get renterRentals => List.unmodifiable(renterWorkspace.rentals
      .where((item) => profile != null && item.renterId == profile!.id));
  List<Rental> get ownerRentals =>
      List.unmodifiable(ownerWorkspace.rentals.where((item) =>
          profile != null &&
          item.ownerId == profile!.id &&
          item.renterId != profile!.id));

  // Participant lookup for focused notification destinations, never a role feed.
  List<Booking> get bookings => [...renterBookings, ...ownerBookings];
  List<Rental> get rentals => [...renterRentals, ...ownerRentals];

  Future<void> _loadWorkspace(UserRole role,
      Future<void> Function(bool Function() current) operation) async {
    final state = switch (role) {
      UserRole.renter => renterWorkspace,
      UserRole.owner => ownerWorkspace,
      UserRole.admin => adminWorkspace,
    };
    final account = _accountGeneration;
    final workspace = ++_workspaceGeneration;
    final request = ++state.generation;
    bool current() =>
        _sameAccount(account) &&
        workspace == _workspaceGeneration &&
        request == state.generation;
    state.loading = true;
    state.error = null;
    notifyListeners();
    try {
      await operation(current);
      if (current()) state.loaded = true;
    } catch (exception) {
      if (current()) state.error = exception;
      rethrow;
    } finally {
      if (_sameAccount(account) && request == state.generation) {
        state.loading = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  List<Listing> listings = [];
  List<Listing> recommendedListings = [];
  List<Listing> savedListings = [];
  List<Listing> comparisonListings = [];
  Map<String, RecommendationSection> recommendationSections = {};
  ListingLocationSelection? recommendationCentre;
  int recommendationRadius = 10;
  Map<String, String> recommendationFilters = {};
  DateTime? recommendationUpdatedAt;
  DateTime? recommendationAttemptedAt;
  final Map<String, DateTime> recommendationSuccessAt = {};
  final Set<String> recommendationFailures = {};
  final Map<String, Future<void>> _recommendationFlights = {};
  String? _recommendationContext;
  bool _disposed = false;
  bool recommendationDirty = true;
  final Set<String> recommendationLoadingSections = {};
  final Map<String, int> _recommendationRequests = {};
  bool get recommendationLoading => recommendationLoadingSections.isNotEmpty;
  int _recommendationRevision = 0;
  int _recommendationGeneration = 0;
  String? _recommendationUser;

  Map<String, String> get recommendationQuery => {
        ...recommendationFilters,
        'limit': '30',
        if (recommendationCentre != null) ...{
          'latitude': '${recommendationCentre!.point.latitude}',
          'longitude': '${recommendationCentre!.point.longitude}',
          'radiusKm': '$recommendationRadius',
        },
      };

  void _syncRecommendationUser() {
    if (_recommendationUser == profile?.id) return;
    _recommendationUser = profile?.id;
    _recommendationGeneration++;
    recommendationSections = {};
    recommendationCentre = null;
    recommendationFilters = {};
    recommendationUpdatedAt = null;
    recommendedListings = [];
    recommendationSuccessAt.clear();
    recommendationFailures.clear();
    _recommendationContext = null;
    recommendationDirty = true;
    recommendationLoadingSections.clear();
    _recommendationRequests.clear();
  }

  void prepareRecommendationAccount() => _syncRecommendationUser();

  void _recommendationsChanged() {
    _recommendationRevision++;
    recommendationDirty = true;
    if (renterTabIndex == 0 &&
        profile?.roles.contains(UserRole.renter) == true &&
        profile?.activeRole != UserRole.owner) {
      unawaited(ensureRecommendationFeed());
    }
  }

  bool get recommendationNeedsRefresh =>
      recommendationDirty ||
      recommendationFailures.isNotEmpty ||
      [
        'recommended',
        if (recommendationCentre != null) 'nearby',
        'trending',
        'recentlyViewed'
      ].any((key) =>
          !recommendationSuccessAt.containsKey(key) ||
          DateTime.now().difference(recommendationSuccessAt[key]!).inSeconds >=
              60);

  Future<void> ensureRecommendationFeed() =>
      recommendationNeedsRefresh ? refreshRecommendationFeed() : Future.value();

  void setRecommendationArea(ListingLocationSelection? value, int radius) {
    _syncRecommendationUser();
    recommendationCentre = value;
    recommendationRadius = radius;
    unawaited(refreshRecommendationFeed());
  }

  Future<void> refreshRecommendationFeed({String? section}) {
    if (profile == null || _disposed) return Future.value();
    _syncRecommendationUser();
    final entries = recommendationQuery.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final contextKey = jsonEncode([
      profile!.id,
      {for (final e in entries) e.key: e.value}
    ]);
    if (_recommendationContext != contextKey) {
      _recommendationContext = contextKey;
      _recommendationGeneration++;
      recommendationSections = {};
      recommendedListings = [];
      recommendationSuccessAt.clear();
      recommendationFailures.clear();
      recommendationLoadingSections.clear();
      recommendationUpdatedAt = null;
      recommendationDirty = true;
    }
    final flightKey =
        '$_recommendationGeneration/$contextKey/${section ?? 'all'}';
    if (section != null) {
      final all =
          _recommendationFlights['$_recommendationGeneration/$contextKey/all'];
      if (all != null) return all;
    }
    final pending = _recommendationFlights[flightKey];
    if (pending != null) return pending;
    // Register the flight before notifying listeners or starting another refresh.
    final complete = Completer<void>();
    _recommendationFlights[flightKey] = complete.future;
    unawaited(_fetchRecommendationFeed(section).whenComplete(() {
      _recommendationFlights.remove(flightKey);
      complete.complete();
    }));
    return complete.future;
  }

  Future<void> _fetchRecommendationFeed(String? section) async {
    final userId = profile!.id,
        generation = _recommendationGeneration,
        revision = _recommendationRevision;
    final keys = section == null
        ? [
            'recommended',
            if (recommendationCentre != null) 'nearby',
            'trending',
            'recentlyViewed'
          ]
        : [section];
    final requests = {
      for (final key in keys) key: (_recommendationRequests[key] ?? 0) + 1
    };
    _recommendationRequests.addAll(requests);
    recommendationLoadingSections.addAll(keys);
    recommendationAttemptedAt = DateTime.now();
    notifyListeners();
    bool current(String key) =>
        !_disposed &&
        generation == _recommendationGeneration &&
        profile?.id == userId &&
        _recommendationRequests[key] == requests[key];
    void failed(String key) {
      recommendationFailures.add(key);
      // Keep only results from this same account/query context.
      recommendationSections.putIfAbsent(
          key, () => const RecommendationSection('unavailable'));
    }

    try {
      final query = Uri(queryParameters: {
        ...recommendationQuery,
        'separateNearby': 'true',
        if (section != null) 'section': section
      }).query;
      final response = await api
          .request('GET', '/listings/recommendation-feed?$query')
          .timeout(const Duration(seconds: 25));
      if (response is! Map) throw const FormatException('Invalid feed');
      for (final key in keys) {
        if (!current(key)) continue;
        final result = RecommendationSection.fromJson(response[key]);
        if (result.status == 'unavailable') {
          failed(key);
          continue;
        }
        recommendationSections[key] = result;
        recommendationFailures.remove(key);
        recommendationSuccessAt[key] = DateTime.now();
        if (key == 'recommended') recommendedListings = result.items;
      }
      if (generation == _recommendationGeneration && profile?.id == userId) {
        recommendationDirty = revision != _recommendationRevision ||
            recommendationFailures.isNotEmpty ||
            [
              'recommended',
              if (recommendationCentre != null) 'nearby',
              'trending',
              'recentlyViewed'
            ].any((key) => !recommendationSuccessAt.containsKey(key));
        if (!recommendationDirty) recommendationUpdatedAt = DateTime.now();
      }
    } catch (_) {
      for (final key in keys) {
        if (current(key)) failed(key);
      }
      if (generation == _recommendationGeneration && profile?.id == userId) {
        recommendationDirty = true;
      }
    } finally {
      if (keys.any(current)) {
        for (final key in keys) {
          if (current(key)) recommendationLoadingSections.remove(key);
        }
        notifyListeners();
        if (revision != _recommendationRevision) {
          // Follow up once after this flight is released; further events coalesce.
          Timer.run(() {
            if (!_disposed &&
                generation == _recommendationGeneration &&
                profile?.id == userId) {
              unawaited(ensureRecommendationFeed());
            }
          });
        }
      }
    }
  }

  Future<void> recordListingView(String id) async {
    if (profile == null) return;
    final userId = profile!.id;
    try {
      await api.request('POST', '/listings/$id/views');
      if (_disposed || profile?.id != userId) return;
      _recommendationsChanged();
    } catch (_) {}
  }

  Future<RecommendationSection> complementaryListings(String id) async {
    try {
      final query = Uri(queryParameters: {
        for (final entry in recommendationQuery.entries)
          if (const {
            'latitude',
            'longitude',
            'radiusKm',
            'startDate',
            'endDate'
          }.contains(entry.key))
            entry.key: entry.value,
      }).query;
      return RecommendationSection.fromJson(
          await api.request('GET', '/listings/$id/complements?$query'));
    } catch (_) {
      return const RecommendationSection('unavailable');
    }
  }

  Future<void> clearBrowsingHistory() async {
    await api.request('DELETE', '/users/me/browsing-history');
    _recommendationRevision++;
    recommendationSections['recentlyViewed'] =
        const RecommendationSection('empty');
    recommendationDirty = true;
    await refreshRecommendationFeed();
  }

  List<Listing> ownerListings = [];
  List<Listing> adminListings = [];
  List<Conversation> conversations = [];
  List<Map<String, dynamic>> caseConversations = [];
  String caseInboxSearch = '';
  final Map<String, String> ownerListingFilters = {};

  Future<void> filterOwnerListings(Map<String, String> filters) async {
    ownerListingFilters
      ..clear()
      ..addAll(filters);
    await loadUserRecords('owner-listings', page: 1);
  }

  List<RewardLedgerEntry> rewardEntries = [];
  List<Rental> ownerOrderRecords = [];
  List<Rental> ownerOverdueRecords = [];
  final listingReviewPages = <String, List<Review>>{};
  List<Rental> mergeRentalCache(List<Rental> previous, List<Rental> incoming) =>
      {for (final r in previous) r.id: r, for (final r in incoming) r.id: r}
          .values
          .toList();
  Future<void> joinCurrentBookingRentals(BookingWorkspaceState state,
      {required bool owner, required bool Function() current}) async {
    final page =
        userRecordPages[owner ? 'owner-bookings' : 'renter-bookings']?.page ??
            1;
    if (page <= 1) return;
    final ids = state.bookings
        .map((b) => b.id)
        .where((id) =>
            RegExp(r'^RH-(?:BKG|SVC)-\d{4}-[A-Z0-9]+$', caseSensitive: false)
                .hasMatch(id))
        .take(50)
        .toList();
    if (ids.isEmpty) return;
    final data = await api.request(
        'GET',
        '/rentals/${owner ? 'owner' : 'mine'}?${Uri(queryParameters: {
              'bookingIds': ids.join(','),
              'limit': '100'
            }).query}');
    if (current()) {
      state.rentals =
          mergeRentalCache(state.rentals, _models(data, Rental.fromJson));
    }
  }

  List<RentHubNotification> notifications = [];
  int? _notificationUnread;
  Map<String, int>? _navigationActivity;
  int _notificationUnreadRequest = 0;
  int get unreadNotificationCount =>
      _notificationUnread ?? notifications.where((note) => !note.read).length;
  bool get hasUnreadNotifications => unreadNotificationCount > 0;

  bool get hasPendingOwnerRequests =>
      (_navigationActivity?['requests'] ??
          (ownerActivitySummary['pending'] as num?)?.toInt() ??
          ownerBookings
              .where((booking) =>
                  booking.displayStatus == 'pending' &&
                  booking.paymentStatus == 'authorized')
              .length) >
      0;
  bool get hasListingAttention =>
      (_navigationActivity?['listings'] ??
          ownerListings
              .where((listing) => ['draft', 'pending_review', 'rejected']
                  .contains(listing.status))
              .length) >
      0;
  bool get hasBookingActivity =>
      (_navigationActivity?['bookings'] ??
          notifications
                  .where((note) =>
                      !note.read &&
                      ['booking', 'rental', 'payment'].contains(note.category))
                  .length +
              renterBookings
                  .where((booking) => booking.canContinuePayment)
                  .length) >
      0;
  bool get hasUnreadMessages =>
      (_navigationActivity?['messages'] ??
          conversations.fold<int>(
              0, (sum, conversation) => sum + conversation.unreadCount)) >
      0;

  void _adjustNavigationActivity(String key, int delta) {
    if (delta == 0 || _navigationActivity == null) return;
    _notificationUnreadRequest++;
    final next = _navigationActivity![key]! + delta;
    _navigationActivity![key] = next < 0 ? 0 : next;
  }

  void _acceptNotificationUnread(dynamic data) {
    final navigation = data is ApiItems ? data.meta['navigation'] : null;
    if (navigation is Map &&
        ['requests', 'listings', 'bookings', 'messages']
            .every((key) => navigation[key] is int && navigation[key] >= 0)) {
      _navigationActivity = {
        for (final key in ['requests', 'listings', 'bookings', 'messages'])
          key: navigation[key] as int,
      };
    }
    final value = data is ApiItems ? data.meta['unread'] : null;
    if (value is int && value >= 0) {
      _notificationUnreadRequest++;
      _notificationUnread = value;
    }
  }

  /// Read only; never changes the inbox's filter, page or read status.
  Future<void> refreshNotificationUnread() async {
    if (profile == null || _disposed) return;
    final account = _accountGeneration;
    final request = ++_notificationUnreadRequest;
    try {
      final data = await api
          .request('GET', '/messages/notifications?limit=1')
          .timeout(const Duration(seconds: 10));
      if (!_sameAccount(account) || request != _notificationUnreadRequest) {
        return;
      }
      _acceptNotificationUnread(data);
      notifyListeners();
    } catch (_) {
      // Retain the last known unread state when the summary is unavailable.
    }
  }

  Future<void> refreshNotificationActivity() async {
    final account = _accountGeneration;
    await refreshNotificationUnread();
    if (!_sameAccount(account)) return;
    await Future.wait([
      for (final collection in ['notifications', 'case-conversations'])
        if (userRecordPages[collection]?.loaded == true)
          loadUserRecords(collection).catchError((_) {
            // Keep successful records when a background refresh fails.
          }),
    ]);
  }

  List<Map<String, dynamic>> notificationDevices = [];
  List<Map<String, dynamic>> loginSessions = [];
  List<Transaction> transactions = [];
  List<Review> reviews = [];
  List<Review> receivedReviews = [];
  List<Review> adminReviews = [];
  List<Dispute> disputes = [];
  List<InsuranceClaim> claims = [];
  List<Dispute> adminDisputes = [];
  List<InsuranceClaim> adminClaims = [];
  List<Map<String, dynamic>> users = [];
  List<Map<String, dynamic>> messageReports = [];
  List<Map<String, dynamic>> moderationReports = [];
  List<Map<String, dynamic>> auditLogs = [];
  List<Map<String, dynamic>> generatedReports = [];
  List<Map<String, dynamic>> reportSchedules = [];
  Reward? loyalty;
  Map<String, dynamic> loyaltyConfig = {};
  Map<String, dynamic> platformSettings = {};
  Map<String, dynamic> technologyHealth = {};
  List<Map<String, dynamic>> adminRewardLedger = [];
  List<Map<String, dynamic>> adminReferrals = [];
  int renterTabIndex = 0;

  void selectRenterTab(int index) {
    if (index < 0 || index > 4 || renterTabIndex == index) return;
    renterTabIndex = index;
    if (index == 0) {
      unawaited(ensureRecommendationFeed());
    }
    notifyListeners();
  }

  Future<String?> pickAndUpload({
    required String purpose,
    bool allowPdf = false,
    bool publicUrl = false,
    Future<bool> Function(Uint8List bytes, String filename)? confirmSelection,
    Future<String?> Function(
            Uint8List bytes, String filename, Future<String> Function() upload)?
        uploadSelection,
  }) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: [
        'jpg',
        'jpeg',
        'png',
        'webp',
        if (allowPdf) 'pdf',
      ],
    );
    if (file == null) return null;
    final maxBytes = [
      'verification_document',
      'verification_holder_photo',
      'vehicle_grant'
    ].contains(purpose)
        ? 20 * 1024 * 1024
        : 10 * 1024 * 1024;
    if ((await file.length() ?? 0) > maxBytes) {
      throw ApiException(413, 'File exceeds the upload size limit',
          code: 'FILE_TOO_LARGE', details: {'maxBytes': maxBytes});
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) throw ApiException(400, 'The selected file is empty.');
    if (bytes.length > maxBytes) {
      throw ApiException(413, 'File exceeds the upload size limit',
          code: 'FILE_TOO_LARGE', details: {'maxBytes': maxBytes});
    }
    if (confirmSelection != null && !await confirmSelection(bytes, file.name)) {
      return null;
    }
    Future<String> uploadSelected() async {
      final uploaded = await _perform(() => api.uploadFile(
            '/uploads',
            bytes: bytes,
            filename: file.name,
            purpose: purpose,
          ));
      return uploaded[publicUrl ? 'contentUrl' : 'reference'] as String;
    }

    if (uploadSelection != null) {
      return uploadSelection(bytes, file.name, uploadSelected);
    }
    return uploadSelected();
  }

  Future<String> uploadVerificationCapture(
    Uint8List bytes, {
    required String filename,
  }) async {
    if (bytes.isEmpty) throw ApiException(400, 'The captured image is empty.');
    if (bytes.length > 20 * 1024 * 1024) {
      throw ApiException(413, 'File exceeds the upload size limit',
          code: 'FILE_TOO_LARGE', details: {'maxBytes': 20 * 1024 * 1024});
    }
    final uploaded = await _perform(
      () => api.uploadFile(
        '/uploads',
        bytes: bytes,
        filename: filename,
        purpose: 'verification_document',
      ),
    );
    return uploaded['reference'] as String;
  }

  Future<String> uploadListingPhoto(Uint8List bytes, String filename) async {
    final account = _accountGeneration;
    if (bytes.isEmpty) throw ApiException(400, 'The selected photo is empty.');
    final uploaded = await _perform(() => api.uploadFile('/uploads',
        bytes: bytes, filename: filename, purpose: 'listing_image'));
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your account changed. Please try again.',
          code: 'SESSION_CHANGED');
    }
    final reference = uploaded['contentUrl'];
    if (reference is! String || reference.isEmpty) {
      throw ApiException(502, 'Photo upload could not be confirmed.',
          code: 'INVALID_RESPONSE');
    }
    return reference;
  }

  Future<String> uploadConditionPhoto(Uint8List bytes, String filename,
      {required String purpose}) async {
    if (!const [
      'handover_evidence',
      'return_evidence',
      'vehicle_grant',
      'verification_holder_photo'
    ].contains(purpose)) {
      throw ArgumentError('Unsupported condition photo purpose');
    }
    final maxMb =
        ['vehicle_grant', 'verification_holder_photo'].contains(purpose)
            ? 20
            : 10;
    if (bytes.isEmpty || bytes.length > maxMb * 1024 * 1024) {
      throw ApiException(400, 'Choose a photo smaller than $maxMb MB.',
          code: 'INVALID_PHOTO');
    }
    final account = _accountGeneration;
    final uploaded = await _perform(() => api.uploadFile('/uploads',
        bytes: bytes, filename: filename, purpose: purpose));
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Session changed', code: 'SESSION_CHANGED');
    }
    final reference = uploaded['reference'];
    if (reference is! String || reference.isEmpty) {
      throw ApiException(502, 'Upload unavailable', code: 'INVALID_RESPONSE');
    }
    return reference;
  }

  Future<Map<String, dynamic>> inspectVerificationFrame(
    Uint8List bytes,
    String documentType, {
    String? expectedSide,
    bool validateCapture = false,
    String? frontDocumentRef,
    String? backDocumentRef,
    String? licenceSource,
  }) async =>
      Map<String, dynamic>.from(
        await api.request(
          'POST',
          '/users/me/verification/scan-frame',
          body: {
            'contentBase64': base64Encode(bytes),
            'contentType': 'image/jpeg',
            'documentType': documentType,
            if (expectedSide != null) 'expectedSide': expectedSide,
            'validateCapture': validateCapture,
            if (frontDocumentRef != null) 'frontDocumentRef': frontDocumentRef,
            if (backDocumentRef != null) 'backDocumentRef': backDocumentRef,
            if (licenceSource != null) 'licenceSource': licenceSource,
          },
        ) as Map,
      );

  Future<Map<String, dynamic>> verificationRequirements({
    required String category,
    double? dailyPrice,
  }) async {
    final query = Uri(
      queryParameters: {
        'category': category,
        if (dailyPrice != null) 'dailyPrice': '$dailyPrice',
      },
    ).query;
    return Map<String, dynamic>.from(
      await api.request(
        'GET',
        '/users/me/verification/requirements?$query',
      ) as Map,
    );
  }

  Future<Map<String, dynamic>> checkMykadPair(
          String front, String back) async =>
      Map<String, dynamic>.from(await api.request(
          'POST', '/users/me/verification/check-pair',
          body: {'frontDocumentRef': front, 'backDocumentRef': back}) as Map);

  Future<Map<String, dynamic>> checkDrivingEvidence(
          String reference, String source) async =>
      Map<String, dynamic>.from(await api
          .request('POST', '/users/me/driving-eligibility/check', body: {
        'documentRef': reference,
        'licenceSource': source,
      }) as Map);

  Future<User> refreshIdentityProfile() async {
    final account = _accountGeneration, accountId = profile?.id;
    final refreshed = User.fromJson(
        await api.request('GET', '/users/me') as Map<String, dynamic>);
    if (!_sameAccount(account) || refreshed.id != accountId) {
      throw ApiException(401, 'Your account changed.', code: 'SESSION_CHANGED');
    }
    profile = refreshed;
    notifyListeners();
    return refreshed;
  }

  Future<void> deleteUpload(String reference,
      {bool preserveInUse = false}) async {
    final match =
        RegExp(r'UPL-[A-Z0-9]+', caseSensitive: false).firstMatch(reference);
    if (match == null) return;
    try {
      await api.request('DELETE', '/uploads/${match.group(0)}');
    } on ApiException catch (exception) {
      // Detach a KYC draft without deleting protected verification-history evidence.
      if (!preserveInUse ||
          exception.status != 409 ||
          exception.code != 'UPLOAD_IN_USE') {
        rethrow;
      }
    }
  }

  Future<Uint8List> downloadProtectedUpload(String reference) {
    final match =
        RegExp(r'UPL-[A-Z0-9]+', caseSensitive: false).firstMatch(reference);
    if (match == null) {
      throw ApiException(400, 'The protected upload reference is invalid.');
    }
    return api.downloadBytes('/api/v1/uploads/${match.group(0)}/content');
  }

  Future<Uint8List> downloadPhoto(String reference) async {
    final value = reference.trim();
    final uri = Uri.tryParse(value);
    if (uri != null &&
        (uri.scheme == 'http' ||
            uri.scheme == 'https' ||
            (!uri.hasScheme && value.startsWith('/api/v1/uploads/')))) {
      return api.downloadBytes(value);
    }
    if (!RegExp(r'^(upload://)?UPL-[A-Z0-9]+$', caseSensitive: false)
        .hasMatch(value)) {
      throw ApiException(400, 'The photo reference is invalid.');
    }
    try {
      return await downloadProtectedUpload(value);
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
      final id = value.replaceFirst(RegExp(r'^upload://'), '');
      return api.downloadBytes('/api/v1/uploads/public/$id/content');
    }
  }

  Future<T> _perform<T>(Future<T> Function() operation) async {
    final account = _accountGeneration;
    loading = true;
    error = null;
    lastError = null;
    notifyListeners();
    try {
      final result = await operation();
      if (_sameAccount(account) && _pagedAdminMode) adminRecordRevision++;
      return result;
    } catch (exception) {
      if (_sameAccount(account)) {
        lastError = exception;
        error = friendlyError(exception);
      }
      rethrow;
    } finally {
      if (_sameAccount(account)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  List<T> _models<T>(dynamic data, T Function(Map<String, dynamic>) parse) =>
      (data as List)
          .map((item) => parse(item as Map<String, dynamic>))
          .toList();

  void _acceptWorkspaceProfile(dynamic data) {
    final user = User.fromJson(data as Map<String, dynamic>);
    if (profile != null && profile!.id != user.id) {
      throw ApiException(401, 'Your account changed. Please try again.',
          code: 'SESSION_CHANGED');
    }
    _profile = user;
  }

  Future<void> loadRenter() => _loadWorkspace(UserRole.renter, (current) async {
        final results = await Future.wait([
          api.request('GET', '/users/me'),
          api.request('GET', '/listings'),
          api.request(
              'GET', userRecordPath('renter-bookings', '/bookings/mine')),
          api.request('GET', userRecordPath('renter-rentals', '/rentals/mine')),
          api.request(
              'GET', userRecordPath('conversations', '/messages/threads')),
          api.request('GET', userRecordPath('reviews', '/reviews/mine')),
          api.request('GET', userRecordPath('disputes', '/disputes/mine')),
          api.request('GET', userRecordPath('claims', '/disputes/claims/mine')),
          api.request('GET', '/rewards/summary'),
          api.request('GET', '/users/me/saved-listings'),
          api.request('GET', '/users/me/comparison'),
        ]);
        if (!current()) return;
        _acceptWorkspaceProfile(results[0]);
        _syncRecommendationUser();
        await _connectRealtime(profile!.id);
        if (!current()) return;
        listings = _models(results[1], Listing.fromJson);
        renterWorkspace.bookings =
            userPageModels('renter-bookings', results[2], Booking.fromJson);
        renterWorkspace.rentals =
            userPageModels('renter-rentals', results[3], Rental.fromJson);
        conversations =
            userPageModels('conversations', results[4], Conversation.fromJson);
        reviews = userPageModels('reviews', results[5], Review.fromJson);
        disputes = userPageModels('disputes', results[6], Dispute.fromJson);
        claims = userPageModels('claims', results[7], InsuranceClaim.fromJson);
        loyalty = Reward.fromJson(results[8] as Map<String, dynamic>);
        savedListings = _models(results[9], Listing.fromJson);
        comparisonListings = _models(results[10], Listing.fromJson);
        await joinCurrentBookingRentals(renterWorkspace,
            owner: false, current: current);
      });

  Future<void> loadOwner() => _loadWorkspace(UserRole.owner, (current) async {
        final results = await Future.wait([
          api.request('GET', '/users/me'),
          api.request(
              'GET', userRecordPath('owner-listings', '/listings/owner/mine')),
          api.request(
              'GET', userRecordPath('owner-bookings', '/bookings/owner')),
          api.request('GET', userRecordPath('owner-rentals', '/rentals/owner')),
          api.request(
              'GET', userRecordPath('conversations', '/messages/threads')),
          api.request(
              'GET', userRecordPath('received-reviews', '/reviews/received')),
          api.request('GET', userRecordPath('reviews', '/reviews/mine')),
          api.request('GET', userRecordPath('disputes', '/disputes/mine')),
          api.request('GET', userRecordPath('claims', '/disputes/claims/mine')),
          api.request('GET', '/rewards/summary'),
        ]);
        if (!current()) return;
        _acceptWorkspaceProfile(results[0]);
        await _connectRealtime(profile!.id);
        if (!current()) return;
        ownerListings =
            userPageModels('owner-listings', results[1], Listing.fromJson);
        ownerWorkspace.bookings =
            userPageModels('owner-bookings', results[2], Booking.fromJson);
        ownerWorkspace.rentals =
            userPageModels('owner-rentals', results[3], Rental.fromJson);
        if (userRecordPages['owner-rentals']?.loading != true) {
          ownerOrderRecords = List.of(ownerWorkspace.rentals);
        }
        conversations =
            userPageModels('conversations', results[4], Conversation.fromJson);
        receivedReviews =
            userPageModels('received-reviews', results[5], Review.fromJson);
        reviews = userPageModels('reviews', results[6], Review.fromJson);
        disputes = userPageModels('disputes', results[7], Dispute.fromJson);
        claims = userPageModels('claims', results[8], InsuranceClaim.fromJson);
        loyalty = Reward.fromJson(results[9] as Map<String, dynamic>);
        await joinCurrentBookingRentals(ownerWorkspace,
            owner: true, current: current);
      });

  Future<void> loadAdmin() => _pagedAdminMode
      ? loadAdminOverview()
      : _loadWorkspace(UserRole.admin, (current) async {
          final results = await Future.wait([
            api.request('GET', '/users/me'),
            api.request('GET', '/users?limit=100'),
            api.request('GET', '/listings/admin'),
            api.request('GET', '/bookings/admin'),
            api.request('GET', '/rentals/admin'),
            api.request('GET', '/payments'),
            api.request('GET', '/messages/reports'),
            api.request('GET', '/reviews/admin'),
            api.request('GET', '/disputes/admin'),
            api.request('GET', '/disputes/claims/admin'),
            api.request('GET', '/admin'),
            api.request('GET', '/rewards/admin/config'),
            api.request('GET', '/rewards/admin/ledger'),
            api.request('GET', '/rewards/admin/referrals'),
            api.request('GET', '/admin/reports'),
            api.request('GET', '/admin/settings'),
            api.request('GET', '/admin/technology-health'),
            api.request('GET', '/admin/reporting/schedules'),
            api.request('GET', '/admin/reporting/reports'),
          ]);
          if (!current()) return;
          _acceptWorkspaceProfile(results[0]);
          users = (results[1] as List).cast<Map<String, dynamic>>();
          adminListings = _models(results[2], Listing.fromJson);
          adminWorkspace.bookings = _models(results[3], Booking.fromJson);
          adminWorkspace.rentals = _models(results[4], Rental.fromJson);
          transactions = _models(results[5], Transaction.fromJson);
          messageReports = (results[6] as List).cast<Map<String, dynamic>>();
          adminReviews = _models(results[7], Review.fromJson);
          adminDisputes = _models(results[8], Dispute.fromJson);
          adminClaims = _models(results[9], InsuranceClaim.fromJson);
          auditLogs = (results[10] as List).cast<Map<String, dynamic>>();
          loyaltyConfig = results[11] as Map<String, dynamic>;
          adminRewardLedger =
              (results[12] as List).cast<Map<String, dynamic>>();
          adminReferrals = (results[13] as List).cast<Map<String, dynamic>>();
          moderationReports =
              (results[14] as List).cast<Map<String, dynamic>>();
          platformSettings = results[15] as Map<String, dynamic>;
          technologyHealth = results[16] as Map<String, dynamic>;
          reportSchedules = (results[17] as List).cast<Map<String, dynamic>>();
          generatedReports = (results[18] as List).cast<Map<String, dynamic>>();
        });

  Future<void> runLifecycleAutomation() => _perform(() async {
        await api.request('POST', '/admin/lifecycle/run');
        technologyHealth = await api.request(
          'GET',
          '/admin/technology-health',
        ) as Map<String, dynamic>;
        auditLogs = (await api.request('GET', '/admin') as List)
            .cast<Map<String, dynamic>>();
      });

  Future<void> generateAdminReport({
    required String reportType,
    required int rangeDays,
  }) =>
      _perform(() async {
        final report = await api.request(
          'POST',
          '/admin/reporting/reports',
          body: {'reportType': reportType, 'rangeDays': rangeDays},
        ) as Map<String, dynamic>;
        generatedReports.insert(0, report);
        auditLogs = (await api.request('GET', '/admin') as List)
            .cast<Map<String, dynamic>>();
      });

  Future<void> createReportSchedule({
    required String name,
    required String reportType,
    required String cadence,
    required int rangeDays,
  }) =>
      _perform(() async {
        final schedule = await api.request(
          'POST',
          '/admin/reporting/schedules',
          body: {
            'name': name,
            'reportType': reportType,
            'cadence': cadence,
            'rangeDays': rangeDays,
          },
        ) as Map<String, dynamic>;
        reportSchedules.insert(0, schedule);
      });

  Future<void> setReportScheduleEnabled(
    Map<String, dynamic> schedule,
    bool enabled,
  ) =>
      _perform(() async {
        final id = (schedule['publicId'] ?? schedule['id']) as String;
        final updated = await api.request(
          'PATCH',
          '/admin/reporting/schedules/$id',
          body: {'enabled': enabled},
        ) as Map<String, dynamic>;
        final index = reportSchedules.indexWhere(
          (item) => (item['publicId'] ?? item['id']) == id,
        );
        if (index >= 0) reportSchedules[index] = updated;
      });

  Future<bool> downloadAdminReport(Map<String, dynamic> report) =>
      _perform(() async {
        final id = (report['publicId'] ?? report['id']) as String;
        final payload = await api.request(
          'GET',
          '/admin/reporting/reports/$id/download',
        ) as Map<String, dynamic>;
        final saved = await FilePicker.saveFile(
          fileName: payload['fileName'] as String,
          bytes: Uint8List.fromList(
            utf8.encode(payload['content'] as String),
          ),
          mimeType: payload['mimeType'] as String,
          type: FileType.custom,
          allowedExtensions: const ['csv'],
          dialogTitle: 'Save RentHub report',
        );
        return saved != null;
      });

  final _discoveryRequests = <String, int>{};
  Future<List<Listing>> discoverListings(Map<String, String> parameters,
      {String collection = 'explore'}) async {
    final account = _accountGeneration;
    final request = (_discoveryRequests[collection] ?? 0) + 1;
    _discoveryRequests[collection] = request;
    final query = Uri(queryParameters: {
      for (final entry in parameters.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
    }).query;
    final data =
        await api.request('GET', '/listings${query.isEmpty ? '' : '?$query'}');
    if (_sameAccount(account) && request == _discoveryRequests[collection]) {
      userRecordPages.putIfAbsent(collection, UserRecordPage.new).accept(data,
          requestedPage: int.tryParse(parameters['page'] ?? '1') ?? 1,
          requestedLimit: int.tryParse(parameters['limit'] ?? '20') ?? 20);
    }
    return _models(data, Listing.fromJson);
  }

  Future<List<Listing>> recommendListings(
    Map<String, String> parameters,
  ) async {
    final query = Uri(queryParameters: {
      for (final entry in parameters.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
    }).query;
    return _models(
      await api.request(
        'GET',
        '/listings/recommended${query.isEmpty ? '' : '?$query'}',
      ),
      Listing.fromJson,
    );
  }

  bool isSaved(String listingId) =>
      savedListings.any((listing) => listing.id == listingId);

  bool isCompared(String listingId) =>
      comparisonListings.any((listing) => listing.id == listingId);

  Future<void> toggleSavedListing(Listing listing) => _perform(() async {
        final userId = profile?.id;
        if (isSaved(listing.id)) {
          await api.request('DELETE', '/users/me/saved-listings/${listing.id}');
          if (_disposed || profile?.id != userId) return;
          savedListings.removeWhere((item) => item.id == listing.id);
        } else {
          final saved = Listing.fromJson(
            await api.request('PUT', '/users/me/saved-listings/${listing.id}')
                as Map<String, dynamic>,
          );
          if (_disposed || profile?.id != userId) return;
          savedListings.insert(0, saved);
        }
        _recommendationsChanged();
      });

  Future<void> toggleComparisonListing(Listing listing) => _perform(() async {
        final ids = comparisonListings.map((item) => item.id).toList();
        if (ids.remove(listing.id)) {
          // The item was already selected and is now removed.
        } else {
          if (ids.length >= 3) {
            throw ApiException(
              409,
              'You can compare up to three listings at a time.',
              code: 'COMPARISON_LIMIT',
            );
          }
          ids.add(listing.id);
        }
        final proposed = ids
            .map((id) => id == listing.id
                ? listing
                : comparisonListings.firstWhere((item) => item.id == id))
            .toList();
        if (!validComparison(proposed)) {
          throw ApiException(
              409, 'Choose physical items from the same specific category.',
              code: 'COMPARISON_CATEGORY_MISMATCH');
        }
        comparisonListings = _models(
          await api.request(
            'PUT',
            '/users/me/comparison',
            body: {'listingIds': ids},
          ),
          Listing.fromJson,
        );
      });

  Future<void> clearComparison() => _perform(() async {
        await api.request(
          'PUT',
          '/users/me/comparison',
          body: {'listingIds': <String>[]},
        );
        comparisonListings = [];
      });

  Future<void> replaceComparison(List<Listing> items) => _perform(() async {
        if (!validComparison(items)) {
          throw ApiException(409,
              'Choose up to three physical items from the same specific category.',
              code: 'COMPARISON_CATEGORY_MISMATCH');
        }
        comparisonListings = _models(
            await api.request('PUT', '/users/me/comparison',
                body: {'listingIds': items.map((item) => item.id).toList()}),
            Listing.fromJson);
      });

  Future<void> submitModerationReport({
    required String targetType,
    required String targetId,
    required String reason,
    String details = '',
  }) =>
      _perform(() async {
        await api.request(
          'POST',
          '/admin/reports',
          body: {
            'targetType': targetType,
            'targetId': targetId,
            'reason': reason,
            'details': details.trim(),
          },
        );
      });

  Future<void> blockUser(String userId) => _perform(() async {
        profile = User.fromJson(
          await api.request('POST', '/users/me/blocked-users/$userId')
              as Map<String, dynamic>,
        );
      });

  Future<void> loadRewards() => _perform(() async {
        loyalty = Reward.fromJson(
          await api.request('GET', '/rewards/summary') as Map<String, dynamic>,
        );
      });

  Future<void> redeemReward(int points) => _perform(() async {
        loyalty = Reward.fromJson(
          await api.request(
            'POST',
            '/rewards/redeem',
            body: {'points': points},
          ) as Map<String, dynamic>,
        );
      });

  Future<void> applyReferralCode(String code) => _perform(() async {
        await api.request(
          'POST',
          '/rewards/referrals/apply',
          body: {'referralCode': code.trim().toUpperCase()},
        );
        loyalty = Reward.fromJson(
          await api.request('GET', '/rewards/summary') as Map<String, dynamic>,
        );
      });

  Future<void> updateProfile({
    required String displayName,
    required String phone,
  }) =>
      _perform(() async {
        profile = User.fromJson(
          await api.request(
            'PATCH',
            '/users/me',
            body: {
              'displayName': displayName.trim(),
              'phone': phone.trim(),
            },
          ) as Map<String, dynamic>,
        );
      });

  Future<void> updateAddresses(List<UserAddress> addresses) =>
      _perform(() async {
        profile = User.fromJson(
          await api.request(
            'PATCH',
            '/users/me',
            body: {
              'addresses': addresses.map((item) => item.toJson()).toList(),
            },
          ) as Map<String, dynamic>,
        );
      });

  Future<void> refreshRememberedLocations() async {
    final account = _accountGeneration;
    try {
      final value = User.fromJson(Map<String, dynamic>.from(
          await api.request('GET', '/users/me') as Map));
      if (!_sameAccount(account)) return;
      profile = value;
      notifyListeners();
    } catch (_) {/* A secondary refresh must not invalidate a saved record. */}
  }

  Future<void> removeRecentLocation(String id) => _perform(() async {
        final account = _accountGeneration;
        final value = User.fromJson(Map<String, dynamic>.from(await api.request(
            'DELETE', '/users/me/recent-locations/$id') as Map));
        if (_sameAccount(account)) profile = value;
      });

  Future<void> updateAccountSettings({
    required String language,
    required bool pushNotifications,
    required bool emailNotifications,
  }) =>
      _perform(() async {
        final account = _accountGeneration;
        final updated = User.fromJson(
          await api.request(
            'PATCH',
            '/users/me',
            body: {
              'settings': {
                'language': language,
                'pushNotifications': pushNotifications,
                'emailNotifications': emailNotifications,
              },
            },
          ) as Map<String, dynamic>,
        );
        if (!_sameAccount(account)) return;
        profile = updated;
        final service = this.pushNotifications;
        if (service != null) {
          if (pushNotifications) {
            await service.enableForCurrentUser();
          } else {
            await service.disableForCurrentUser();
          }
        }
      });

  Future<void> deactivateAccount(String reason) => _perform(() async {
        await api.request(
          'POST',
          '/users/me/deactivate',
          body: {'confirmation': true, 'reason': reason.trim()},
        );
        await _socketSubscription?.cancel();
        _socketSubscription = null;
        _socket?.dispose();
        _socket = null;
        _socketUserId = null;
        pushNotifications?.forgetCurrentUser();
        profile = null;
      });

  Future<void> submitIdentityVerification(
    String documentType,
    List<String> documentRefs, {
    String? licenceSource,
    String? holderPhotoRef,
  }) =>
      _perform(() async {
        final account = _accountGeneration;
        final updated = User.fromJson(
          await api.request(
            'POST',
            documentType == 'driving_licence'
                ? '/users/me/driving-eligibility'
                : '/users/me/verification',
            body: {
              'documentType': documentType,
              'documentRefs': documentRefs,
              if (holderPhotoRef != null) 'holderPhotoRef': holderPhotoRef,
              if (licenceSource != null) 'licenceSource': licenceSource,
            },
          ) as Map<String, dynamic>,
        );
        if (!_sameAccount(account)) {
          throw ApiException(401, 'Your account changed.',
              code: 'SESSION_CHANGED');
        }
        profile = updated;
      });

  Future<void> reviewIdentityVerification(
    String userId,
    String status, {
    String reason = '',
    String? attemptId,
    bool driving = false,
    List<String>? licenceClasses,
    String? expiresAt,
    bool identityMatchConfirmed = false,
    bool classReviewConfirmed = false,
    bool holderPhotoReviewed = false,
  }) =>
      _perform(() async {
        final updated = await api.request(
          'PATCH',
          driving
              ? '/users/$userId/driving-eligibility'
              : '/users/$userId/verification',
          body: {
            'status': status,
            if (reason.trim().isNotEmpty) 'reason': reason.trim(),
            if (attemptId != null) 'attemptId': attemptId,
            if (!driving && status == 'approved')
              'holderPhotoReviewed': holderPhotoReviewed,
            if (driving && status == 'approved') ...{
              'licenceClasses': licenceClasses,
              'expiresAt': expiresAt,
              'identityMatchConfirmed': identityMatchConfirmed,
              'classReviewConfirmed': classReviewConfirmed,
            },
          },
        ) as Map<String, dynamic>;
        final index = users.indexWhere((item) => item['_id'] == userId);
        if (index >= 0) users[index] = updated;
      });

  Future<void> updateLoyaltyConfig(Map<String, dynamic> input) =>
      _perform(() async {
        loyaltyConfig = await api.request(
          'PUT',
          '/rewards/admin/config',
          body: input,
        ) as Map<String, dynamic>;
        if (!_pagedAdminMode) {
          adminRewardLedger = (await api.request(
            'GET',
            '/rewards/admin/ledger',
          ) as List)
              .cast<Map<String, dynamic>>();
          auditLogs = (await api.request('GET', '/admin') as List)
              .cast<Map<String, dynamic>>();
        }
      });

  Dispute? disputeForRental(String rentalId) {
    for (final dispute in disputes) {
      if (dispute.rentalId == rentalId) return dispute;
    }
    return null;
  }

  Rental currentDisputeRental(Rental fallback) =>
      [...rentals, ...ownerOrderRecords]
          .where((item) => item.id == fallback.id)
          .firstOrNull ??
      fallback;

  String? disputeCreationBlockReason(Rental rental) {
    final current = currentDisputeRental(rental);
    final booking =
        bookings.where((item) => item.id == current.bookingId).firstOrNull;
    // A stale active cache must never undo completion on the supplied record.
    if (rental.status == 'completed') {
      return dispute_policy.disputeWindowClosedMessage;
    }
    if (rental.status == 'expired') {
      return dispute_policy.disputeCreationBlockReason(rental,
          booking: booking);
    }
    return dispute_policy.disputeCreationBlockReason(current, booking: booking);
  }

  bool canStartDispute(Rental rental) =>
      disputeCreationBlockReason(rental) == null;

  Future<void> refreshDisputeEligibility(Rental rental) async {
    final account = _accountGeneration;
    await refreshFocusedBooking(rental.bookingId, rental.id);
    if (!_sameAccount(account)) {
      throw ApiException(
          401, 'Your session changed. Reopen this rental after signing in.',
          code: 'SESSION_CHANGED');
    }
  }

  InsuranceClaim? claimForRental(String rentalId) {
    for (final claim in claims) {
      if (claim.rentalId == rentalId) return claim;
    }
    return null;
  }

  Future<Map<String, dynamic>> loadDisputeCase(String id) async {
    final account = accountGeneration;
    final row =
        (await api.request('GET', '/disputes/$id')) as Map<String, dynamic>;
    if (_sameAccount(account)) {
      final updated = Dispute.fromJson(row);
      disputes = [
        if (!disputes.any((item) => item.id == updated.id)) updated,
        ...disputes.map((item) => item.id == updated.id ? updated : item),
      ];
      if (row['claim'] is Map) {
        final claim = InsuranceClaim.fromJson(
            Map<String, dynamic>.from(row['claim'] as Map));
        claims = [
          claim,
          ...claims.where((item) => item.rentalId != claim.rentalId)
        ];
      }
      notifyListeners();
    }
    return row;
  }

  Future<void> refreshCase(String id) async {
    final account = accountGeneration;
    final result = await loadDisputeCase(id);
    if (!_sameAccount(account)) return;
    final updated = Dispute.fromJson(result);
    if (updated.closed &&
        updated.bookingId.isNotEmpty &&
        updated.rentalId.isNotEmpty) {
      await refreshFocusedBooking(updated.bookingId, updated.rentalId);
    }
  }

  Future<Dispute> createDispute({
    required Rental rental,
    required String category,
    required String summary,
    required String description,
    List<String> evidence = const [],
  }) =>
      _perform(() async {
        final blocked = disputeCreationBlockReason(rental);
        if (blocked != null) {
          throw ApiException(409, blocked,
              code: blocked == dispute_policy.disputeWindowClosedMessage
                  ? 'DISPUTE_WINDOW_CLOSED'
                  : 'INVALID_RENTAL_STATE');
        }
        final account = _accountGeneration;
        final dispute = Dispute.fromJson(
          await api.request(
            'POST',
            '/disputes',
            body: {
              'rentalId': rental.id,
              'category': category,
              'summary': summary.trim(),
              'description': description.trim(),
              'evidence': evidence,
            },
          ) as Map<String, dynamic>,
        );
        if (!_sameAccount(account)) return dispute;
        disputes.insert(0, dispute);
        final saved =
            rentals.where((item) => item.id == rental.id).firstOrNull ?? rental;
        _replaceRental(saved.withStatus('disputed'));
        notifyListeners();
        unawaited(_refreshAfterDispute(saved, account));
        return dispute;
      });

  Future<void> _refreshAfterDispute(Rental rental, int account) async {
    final revision = _rentalRevisions[rental.id];
    try {
      final row = await api
          .request('GET', '/rentals/${rental.id}')
          .timeout(const Duration(seconds: 15));
      if (!_sameAccount(account)) return;
      if (_rentalRevisions[rental.id] == revision) {
        final fresh = Rental.fromJson(Map<String, dynamic>.from(row as Map));
        if (!['active', 'overdue', 'scheduled'].contains(fresh.status) ||
            disputeForRental(rental.id)?.closed == true) {
          _replaceRental(fresh);
          notifyListeners();
        }
      }
    } catch (_) {
      // The case is already saved. Keep its local record and never repeat POST.
    }
    if (!_sameAccount(account) || profile?.id != rental.ownerId) return;
    await Future.wait([
      for (final key in ['owner-overdue', 'owner-bookings'])
        if (userRecordPages[key] case final state?)
          loadUserRecords(key, page: state.page, limit: state.limit),
    ]);
  }

  Future<Dispute> respondToDispute(
    Dispute dispute,
    String text, {
    List<String> evidence = const [],
  }) =>
      _perform(() async {
        final updated = Dispute.fromJson(
          await api.request(
            'POST',
            '/disputes/${dispute.id}/responses',
            body: {'text': text.trim(), 'evidence': evidence},
          ) as Map<String, dynamic>,
        );
        _replaceDispute(updated, disputes);
        return updated;
      });

  Future<InsuranceClaim> submitClaim({
    required Dispute dispute,
    required String description,
    required double amount,
    required List<String> evidence,
  }) =>
      _perform(() async {
        final account = accountGeneration;
        late final InsuranceClaim claim;
        try {
          claim = InsuranceClaim.fromJson(
            await api.request(
              'POST',
              '/disputes/${dispute.id}/claims',
              body: {
                'description': description.trim(),
                'amountRequested': amount,
                'evidence': evidence,
              },
            ) as Map<String, dynamic>,
          );
        } catch (error) {
          if (_sameAccount(account) &&
              error is ApiException &&
              ['CLAIM_EXISTS', 'CLAIM_NOT_COVERED'].contains(error.code)) {
            // Read the saved case; never replay a claim write after a conflict.
            try {
              await loadDisputeCase(dispute.id);
            } catch (_) {}
          }
          rethrow;
        }
        if (!_sameAccount(account)) return claim;
        claims.removeWhere((item) => item.rentalId == claim.rentalId);
        claims.insert(0, claim);
        notifyListeners();
        return claim;
      });

  Future<void> updateDisputeStatus(
    Dispute dispute,
    String status,
    String note,
  ) =>
      _perform(() async {
        final updated = Dispute.fromJson(
          await api.request(
            'PATCH',
            '/disputes/${dispute.id}/review-status',
            body: {'status': status, 'note': note.trim()},
          ) as Map<String, dynamic>,
        );
        _replaceDispute(updated, adminDisputes);
      });

  Future<void> resolveDispute({
    required Dispute dispute,
    required String outcome,
    required String notes,
    double? renterAmount,
    double? ownerAmount,
    String? responsibleParty,
  }) =>
      _perform(() async {
        final updated = Dispute.fromJson(
          await api.request(
            'PATCH',
            '/disputes/${dispute.id}/resolve',
            body: {
              'outcome': outcome,
              'notes': notes.trim(),
              if (renterAmount != null) 'renterAmount': renterAmount,
              if (ownerAmount != null) 'ownerAmount': ownerAmount,
              if (responsibleParty != null)
                'responsibleParty': responsibleParty,
            },
          ) as Map<String, dynamic>,
        );
        _replaceDispute(updated, adminDisputes);
        await _refreshTrustIfSupported();
      });

  Future<void> decideClaim({
    required InsuranceClaim claim,
    required String status,
    required String reason,
    double? approvedAmount,
  }) =>
      _perform(() async {
        final updated = InsuranceClaim.fromJson(
          await api.request(
            'PATCH',
            '/disputes/claims/${claim.id}/decision',
            body: {
              'status': status,
              'reason': reason.trim(),
              if (approvedAmount != null) 'approvedAmount': approvedAmount,
            },
          ) as Map<String, dynamic>,
        );
        final index = adminClaims.indexWhere((item) => item.id == updated.id);
        if (index >= 0) adminClaims[index] = updated;
        notifyListeners();
      });

  void _replaceDispute(Dispute dispute, List<Dispute> target) {
    final index = target.indexWhere((item) => item.id == dispute.id);
    if (index < 0) {
      target.insert(0, dispute);
    } else {
      target[index] = dispute;
    }
    notifyListeners();
  }

  Future<void> _connectRealtime(String userId) async {
    unawaited(refreshNotificationUnread());
    if (_socketUserId == userId) return;
    _socketSubscription?.cancel();
    _notificationSubscription?.cancel();
    _socket?.dispose();
    _socketUserId = userId;
    _socket = SocketService(
      socketUrl,
      userId: userId,
      tokenProvider: api.authenticationToken,
    )..initializeListeners();
    _socketSubscription = _socket!.messages.listen((event) {
      if (event is! Map) return;
      final message = Message.fromJson(Map<String, dynamic>.from(event));
      _realtimeMessages.add(message);
      unawaited(refreshConversations().catchError((_) {}));
    });
    _notificationSubscription = _socket!.notifications.listen((event) {
      if (_disposed || profile?.id != userId) return;
      if (event != null && (event is! Map || event['userId'] != userId)) return;
      unawaited(refreshNotificationActivity());
    });
    _socket!.connect();
  }

  Stream<Message> watchThread(String threadId, {String? peerId}) {
    _socket?.join(threadId);
    return _realtimeMessages.stream.where((message) => peerId != null &&
            peerId.isNotEmpty
        ? (message.senderId == peerId && message.recipientId == profile?.id ||
            message.recipientId == peerId && message.senderId == profile?.id)
        : message.threadId == threadId);
  }

  Stream<dynamic> watchCase(String id) {
    _socket?.joinCase(id);
    return (_socket?.caseUpdates ?? const Stream<dynamic>.empty()).where(
        (event) => event == null || event is Map && event['disputeId'] == id);
  }

  void leaveCase(String id) => _socket?.leaveCase(id);

  Future<List<Review>> listingReviews(String listingId) async => _models(
        await api.request('GET', '/reviews/listing/$listingId'),
        Review.fromJson,
      );

  Future<Booking> createBooking({
    required Listing listing,
    required DateTime start,
    required DateTime end,
    String? pickupTime,
    String? returnTime,
    String agreementVersion = 'renthub-booking-v1',
    String fulfilmentMethod = 'pickup',
    String serviceVenue = 'To be confirmed',
    Map<String, dynamic>? serviceLocation,
    Map<String, dynamic>? deliveryLocation,
    String? deliveryQuoteId,
    bool damageWaiverSelected = false,
    String renterNote = '',
    required bool agreementAccepted,
    String? idempotencyKey,
  }) =>
      _perform(() async {
        final checkoutKey = idempotencyKey ?? newCheckoutIdempotencyKey();
        final account = _accountGeneration;
        final bookingData = await api.request(
          'POST',
          '/bookings',
          body: {
            'listingId': listing.id,
            'idempotencyKey': checkoutKey,
            'startDate': listing.isService
                ? start.toUtc().toIso8601String()
                : calendarDateApiValue(start),
            'endDate': listing.isService
                ? end.toUtc().toIso8601String()
                : calendarDateApiValue(end),
            if (listing.isService) 'serviceVenue': serviceVenue,
            if (serviceLocation != null) 'serviceLocation': serviceLocation,
            if (deliveryLocation != null) 'deliveryLocation': deliveryLocation,
            if (deliveryQuoteId != null) 'deliveryQuoteId': deliveryQuoteId,
            if (!listing.isService) 'fulfilmentMethod': fulfilmentMethod,
            if (!listing.isService) ...{
              'pickupTime': pickupTime,
              'returnTime': returnTime
            },
            if (!listing.isService)
              'damageWaiverSelected': damageWaiverSelected,
            if (renterNote.trim().isNotEmpty) 'renterNote': renterNote.trim(),
            'agreementAccepted': agreementAccepted,
            'agreementVersion': agreementVersion,
          },
        ) as Map<String, dynamic>;
        final booking = Booking.fromJson(bookingData);
        if (!_sameAccount(account)) {
          throw ApiException(401, 'Your account changed. Please try again.',
              code: 'SESSION_CHANGED');
        }
        _replaceBooking(booking);
        if (deliveryLocation != null || serviceLocation != null) {
          unawaited(refreshRememberedLocations());
        }
        return booking;
      });

  Future<Booking> getBooking(String id) async {
    final account = _accountGeneration;
    final booking = Booking.fromJson(Map<String, dynamic>.from(
        await api.request('GET', '/bookings/$id') as Map));
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your account changed. Please try again.',
          code: 'SESSION_CHANGED');
    }
    _replaceBooking(booking, activity: false);
    return booking;
  }

  Future<PaymentAttempt> authorizeBookingPayment(
          {required String bookingId,
          required String method,
          required String idempotencyKey,
          String simulationOutcome = 'success'}) async =>
      PaymentAttempt.fromJson(Map<String, dynamic>.from(
          await api.request('POST', '/payments/authorizations', body: {
        'bookingId': bookingId,
        'method': method,
        'idempotencyKey': idempotencyKey,
        'simulationOutcome': simulationOutcome,
      }) as Map));

  Future<List<PaymentAttempt>> bookingPaymentAttempts(String bookingId) async {
    final rows = await api.request('GET', '/payments/booking/$bookingId');
    if (rows is! List) throw const FormatException('Invalid payment history');
    return rows
        .where((row) =>
            row is Map &&
            row['type'] == 'authorization' &&
            (row['metadata'] is! Map || row['metadata']['extensionId'] == null))
        .map((row) => PaymentAttempt.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  // Compatibility for existing integration harnesses; live UI uses separate steps.
  Future<Booking> createAndAuthorizeBooking(
      {required Listing listing,
      required DateTime start,
      required DateTime end,
      required String paymentMethod,
      String fulfilmentMethod = 'pickup',
      String serviceVenue = 'To be confirmed',
      Map<String, dynamic>? serviceLocation,
      Map<String, dynamic>? deliveryLocation,
      bool damageWaiverSelected = false,
      String renterNote = '',
      required bool agreementAccepted,
      String? idempotencyKey}) async {
    final account = _accountGeneration;
    final key = idempotencyKey ?? newCheckoutIdempotencyKey();
    final booking = await createBooking(
        listing: listing,
        start: start,
        end: end,
        fulfilmentMethod: fulfilmentMethod,
        serviceVenue: serviceVenue,
        serviceLocation: serviceLocation,
        deliveryLocation: deliveryLocation,
        damageWaiverSelected: damageWaiverSelected,
        renterNote: renterNote,
        agreementAccepted: agreementAccepted,
        idempotencyKey: key);
    await api.request('POST', '/payments/authorizations', body: {
      'bookingId': booking.id,
      'method': paymentMethod,
      'idempotencyKey': key
    });
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your account changed. Please try again.',
          code: 'SESSION_CHANGED');
    }
    return getBooking(booking.id);
  }

  Future<void> cancelBooking(String id, String reason) => _perform(() async {
        if (renterRentals.any((rental) =>
            rental.bookingId == id && rental.hasSubmittedHandover)) {
          throw ApiException(409,
              'The Owner has submitted handover evidence. Report an issue instead of cancelling.',
              code: 'HANDOVER_CANCELLATION_BLOCKED');
        }
        final account = _accountGeneration;
        final updated = Booking.fromJson(
          await api.request(
            'POST',
            '/bookings/$id/cancel',
            body: {'reason': reason},
          ) as Map<String, dynamic>,
        );
        if (_sameAccount(account)) _replaceBooking(updated);
      });

  Future<Review> submitReview({
    required Rental rental,
    required int overallRating,
    required int communicationRating,
    int? conditionRating,
    int? valueRating,
    required String text,
  }) =>
      _perform(() async {
        final review = Review.fromJson(
          await api.request(
            'POST',
            '/reviews',
            body: {
              'rentalId': rental.id,
              'overallRating': overallRating,
              'communicationRating': communicationRating,
              if (rental.listingType == 'physical' && conditionRating != null)
                'conditionRating': conditionRating,
              if (valueRating != null) 'valueRating': valueRating,
              'text': text.trim(),
            },
          ) as Map<String, dynamic>,
        );
        reviews.insert(0, review);
        notifyListeners();
        return review;
      });

  Future<Review> editReview({
    required Review existing,
    required Rental rental,
    required int overallRating,
    required int communicationRating,
    int? conditionRating,
    int? valueRating,
    required String text,
  }) =>
      _perform(() async {
        final review = Review.fromJson(
          await api.request(
            'PATCH',
            '/reviews/${existing.id}',
            body: {
              'overallRating': overallRating,
              'communicationRating': communicationRating,
              if (rental.listingType == 'physical' && conditionRating != null)
                'conditionRating': conditionRating,
              if (valueRating != null) 'valueRating': valueRating,
              'text': text.trim(),
            },
          ) as Map<String, dynamic>,
        );
        final index = reviews.indexWhere((item) => item.id == review.id);
        if (index >= 0) reviews[index] = review;
        notifyListeners();
        return review;
      });

  Future<void> flagReview(String id, String reason) => _perform(() async {
        await api.request(
          'POST',
          '/reviews/$id/flag',
          body: {'reason': reason.trim()},
        );
        final index = receivedReviews.indexWhere((item) => item.id == id);
        if (index >= 0) {
          final previous = receivedReviews[index];
          receivedReviews[index] = Review(
            previous.id,
            previous.rating,
            previous.text,
            rentalId: previous.rentalId,
            listingId: previous.listingId,
            listingTitle: previous.listingTitle,
            authorId: previous.authorId,
            authorName: previous.authorName,
            subjectId: previous.subjectId,
            subjectName: previous.subjectName,
            status: previous.status,
            flagged: true,
            createdAt: previous.createdAt,
          );
        }
        notifyListeners();
      });

  Future<void> moderateReview(
    String id,
    String status, {
    String reason = '',
  }) =>
      _perform(() async {
        await api.request(
          'PATCH',
          '/reviews/$id/moderation',
          body: {
            'status': status,
            if (reason.trim().isNotEmpty) 'reason': reason.trim(),
          },
        );
        await loadAdmin();
      });

  Future<void> decideBooking(
    String id,
    String status, {
    String reason = '',
  }) =>
      _perform(() async {
        final booking =
            ownerBookings.where((item) => item.id == id).firstOrNull;
        if (booking == null || !canManageBooking(booking)) {
          throw ApiException(403,
              'Only the Owner of this listing can approve or reject its requests.',
              code: 'FORBIDDEN');
        }
        final account = _accountGeneration;
        final updated = Booking.fromJson(
          await api.request(
            'PATCH',
            '/bookings/$id/decision',
            body: {
              'status': status,
              if (reason.trim().isNotEmpty) 'reason': reason.trim(),
            },
          ) as Map<String, dynamic>,
        );
        if (!_sameAccount(account)) return;
        _replaceBooking(updated);
        if (status == 'approved') await _reloadOwnerBookingState();
      });

  void _replaceBooking(Booking booking, {bool activity = true}) {
    final previous = ownerWorkspace.bookings
        .where((item) => item.id == booking.id)
        .firstOrNull;
    bool pendingRequest(Booking item) =>
        canManageBooking(item) &&
        item.displayStatus == 'pending' &&
        item.paymentStatus == 'authorized';
    if (previous != null && _navigationActivity != null) {
      final delta = (pendingRequest(booking) ? 1 : 0) -
          (pendingRequest(previous) ? 1 : 0);
      _adjustNavigationActivity('requests', delta);
    }
    if (activity) _recommendationsChanged();
    for (final state in [renterWorkspace, ownerWorkspace, adminWorkspace]) {
      final belongs = state == renterWorkspace
          ? profile != null && booking.renterId == profile!.id
          : state == ownerWorkspace
              ? canManageBooking(booking)
              : profile?.roles.contains(UserRole.admin) == true;
      state.bookings = [
        if (belongs && !state.bookings.any((item) => item.id == booking.id))
          booking,
        for (final item in state.bookings)
          if (item.id != booking.id) item else if (belongs) booking,
      ];
    }
    notifyListeners();
  }

  final Map<String, int> _rentalRevisions = {};
  void _replaceRental(Rental rental) {
    // A list request started before this confirmed result must not restore its old action.
    for (final key in ['owner-rentals', 'owner-overdue', 'renter-rentals']) {
      final page = userRecordPages[key];
      if (page?.loading == true) {
        page!.generation++;
        page.loading = false;
      }
    }
    _rentalRevisions[rental.id] = (_rentalRevisions[rental.id] ?? 0) + 1;
    ownerOverdueRecords = [
      for (final r in ownerOverdueRecords)
        if (r.id != rental.id) r else if (rental.hasOverdueReturn) rental
    ];
    ownerOrderRecords = [
      for (final r in ownerOrderRecords) r.id == rental.id ? rental : r
    ];
    for (final state in [renterWorkspace, ownerWorkspace, adminWorkspace]) {
      final belongs = state == renterWorkspace
          ? profile != null && rental.renterId == profile!.id
          : state == ownerWorkspace
              ? profile != null &&
                  rental.ownerId == profile!.id &&
                  rental.renterId != profile!.id
              : profile?.roles.contains(UserRole.admin) == true;
      state.rentals = [
        if (belongs && !state.rentals.any((item) => item.id == rental.id))
          rental,
        for (final item in state.rentals)
          if (item.id != rental.id) item else if (belongs) rental,
      ];
    }
  }

  Future<void> _reloadOwnerBookingState() async {
    await _reloadBookingState(ownerWorkspace, owner: true);
  }

  Future<void> _reloadBookingState(BookingWorkspaceState state,
      {required bool owner}) async {
    final account = _accountGeneration;
    final request = ++state.generation;
    bool current() => _sameAccount(account) && request == state.generation;
    state.loading = true;
    state.error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        api.request(
            'GET',
            userRecordPath(owner ? 'owner-bookings' : 'renter-bookings',
                owner ? '/bookings/owner' : '/bookings/mine')),
        api.request('GET', owner ? '/rentals/owner' : '/rentals/mine'),
      ]);
      if (!current()) return;
      state.bookings = userPageModels(
          owner ? 'owner-bookings' : 'renter-bookings',
          results[0],
          Booking.fromJson);
      state.rentals =
          mergeRentalCache(state.rentals, _models(results[1], Rental.fromJson));
      await joinCurrentBookingRentals(state, owner: owner, current: current);
      state.loaded = true;
    } catch (exception) {
      if (current()) state.error = exception;
      rethrow;
    } finally {
      if (current()) {
        state.loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> runRentalAction(
    Rental rental,
    String action, {
    Map<String, dynamic>? body,
    bool owner = false,
  }) =>
      _perform(() async {
        final account = _accountGeneration;
        if (owner &&
            (profile == null ||
                rental.ownerId != profile!.id ||
                rental.renterId == profile!.id)) {
          throw ApiException(403, 'Only the Owner can manage this rental.',
              code: 'FORBIDDEN');
        }
        if (action == 'handover-not-completed' &&
            (!owner || rental.ownerId != profile?.id)) {
          throw ApiException(403, 'Only the Owner can confirm non-collection.',
              code: 'FORBIDDEN');
        }
        final method = action == 'extension-decision' ? 'PATCH' : 'POST';
        if (action == 'handover-acknowledge' &&
            (profile == null ||
                rental.renterId != profile!.id ||
                rental.ownerId == profile!.id)) {
          throw ApiException(403, 'Only the renter can confirm receipt.',
              code: 'FORBIDDEN');
        }
        final path = switch (action) {
          'handover-not-completed' =>
            '/rentals/${rental.id}/handover/not-completed',
          'handover-acknowledge' =>
            '/rentals/${rental.id}/handover/acknowledge',
          'handover' => '/rentals/${rental.id}/handover',
          'start-service' => '/rentals/${rental.id}/start-service',
          'extension' => '/rentals/${rental.id}/extensions',
          'extension-decision' => '/rentals/${rental.id}/extensions/decision',
          'return' => '/rentals/${rental.id}/return',
          'return-confirm' => '/rentals/${rental.id}/return/confirm',
          'service-delivered' => '/rentals/${rental.id}/service-delivered',
          'service-completion' => '/rentals/${rental.id}/service-completion',
          _ => throw ArgumentError('Unknown rental action: $action'),
        };
        var confirmedResult = false;
        try {
          final result = await api.request(method, path, body: body);
          // A returned rental can leave the current result page. Retain its
          // saved evidence before refreshing lists; fresh list rows still win.
          if (_sameAccount(account) &&
              [
                'return',
                'handover',
                'handover-acknowledge',
                'handover-not-completed',
                'return-confirm',
                'start-service',
                'service-delivered',
                'service-completion'
              ].contains(action) &&
              result is Map &&
              (result['publicId'] ?? result['id']) == rental.id) {
            _replaceRental(Rental.fromJson(Map<String, dynamic>.from(result)));
            confirmedResult = true;
          }
        } catch (_) {
          // Read status after an uncertain outcome; never repeat the write.
          if (_sameAccount(account)) {
            try {
              final updated = Rental.fromJson(await api.request(
                  'GET', '/rentals/${rental.id}') as Map<String, dynamic>);
              if (_sameAccount(account)) {
                _replaceRental(updated);
                await getBooking(rental.bookingId);
              }
            } catch (_) {/* Keep the cached draft and original failure. */}
          }
          rethrow;
        }
        if (!_sameAccount(account)) return;
        try {
          await _reloadBookingState(owner ? ownerWorkspace : renterWorkspace,
              owner: owner);
        } catch (_) {
          // The write succeeded. Retain its result and the workspace refresh error.
          if (!confirmedResult) rethrow;
        }
        if (['return-confirm', 'service-completion'].contains(action)) {
          await _refreshTrustIfSupported();
        }
      });

  Future<Rental> extensionRental(String id) async {
    final account = _accountGeneration;
    final rental = Rental.fromJson(
        await api.request('GET', '/rentals/$id') as Map<String, dynamic>);
    if (!_sameAccount(account) ||
        profile == null ||
        rental.renterId != profile!.id) {
      throw ApiException(403, 'This payment belongs to another renter.',
          code: 'FORBIDDEN');
    }
    return rental;
  }

  Future<Rental> payExtension(Rental rental,
      {required String method,
      required String outcome,
      required String attemptKey}) async {
    final account = _accountGeneration;
    if (profile == null || rental.renterId != profile!.id) {
      throw ApiException(403, 'Only the renter can pay this extension.',
          code: 'FORBIDDEN');
    }
    final updated = Rental.fromJson(await api
        .request('POST', '/rentals/${rental.id}/extensions/payment', body: {
      'extensionId': rental.extension!.id,
      'method': method,
      'simulationOutcome': outcome,
      'idempotencyKey': attemptKey,
    }) as Map<String, dynamic>);
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your session changed.');
    }
    await _reloadBookingState(renterWorkspace, owner: false);
    return updated;
  }

  Future<Map<String, dynamic>> paymentBalance(String bookingId) async =>
      Map<String, dynamic>.from(await api.request(
          'GET', '/payments/booking/$bookingId/balance') as Map);

  Future<Conversation> bookingConversation(String bookingId) async {
    final account = _accountGeneration;
    final data = await api.request('POST',
        '/messages/threads/from-booking/${Uri.encodeComponent(bookingId)}');
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your session changed.');
    }
    return Conversation.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<Conversation> listingConversation(String listingId) async {
    final account = _accountGeneration;
    final data = await api.request('POST',
        '/messages/threads/from-listing/${Uri.encodeComponent(listingId)}');
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your session changed.');
    }
    return Conversation.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<Conversation> getConversation(String threadId) async {
    final account = _accountGeneration;
    final data = await api.request(
        'GET', '/messages/threads/${Uri.encodeComponent(threadId)}');
    if (!_sameAccount(account)) {
      throw ApiException(401, 'Your session changed.');
    }
    return Conversation.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<List<Message>> loadMessages(String threadId) async => _models(
        await api.request('GET', '/messages/threads/$threadId/messages'),
        Message.fromJson,
      );
  Future<(List<Message>, bool, String?)> loadMessagePage(String threadId,
      {String? before}) async {
    final data = await api.request('GET',
        '/messages/threads/$threadId/messages${before == null ? '' : '?before=${Uri.encodeComponent(before)}'}');
    final rows = _models(data, Message.fromJson);
    final meta = data is ApiItems ? data.meta : const <String, dynamic>{};
    return (
      rows,
      meta['hasMore'] as bool? ?? rows.length >= 20,
      meta['nextBefore'] as String? ?? (rows.isEmpty ? null : rows.first.id)
    );
  }

  Future<Message?> changeMessage(Message message, String action,
      {String? text}) async {
    final data = await api.request('PATCH', '/messages/${message.id}', body: {
      'action': action,
      if (action != 'delete') 'expectedRevision': message.revision,
      if (text != null) 'text': text
    });
    unawaited(refreshConversations().catchError((_) {}));
    return action == 'delete'
        ? null
        : Message.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<Message> sendMessage(
    String threadId,
    String text, {
    String? attachmentRef,
    MessageLocation? location,
    String? clientMessageId,
  }) =>
      _perform(() async {
        final message = Message.fromJson(
          await api.request(
            'POST',
            '/messages/threads/$threadId/messages',
            body: {
              if (text.trim().isNotEmpty) 'text': text.trim(),
              if (attachmentRef != null) 'attachmentRef': attachmentRef,
              if (location != null) 'location': location.toJson(),
              if (clientMessageId != null) 'clientMessageId': clientMessageId,
            },
          ) as Map<String, dynamic>,
        );
        unawaited(refreshConversations().catchError((_) {}));
        return message;
      });

  Future<Message?> pickAndSendMessageImage(
    String threadId, {
    Future<bool> Function(Uint8List bytes, String filename)? confirmSelection,
  }) async {
    final reference = await pickAndUpload(
        purpose: 'message_image', confirmSelection: confirmSelection);
    if (reference == null) return null;
    try {
      return await sendMessage(threadId, '', attachmentRef: reference);
    } catch (_) {
      try {
        await deleteUpload(reference);
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> markThreadRead(String threadId) async {
    final account = _accountGeneration;
    await api.request('POST', '/messages/threads/$threadId/read');
    if (!_sameAccount(account)) return;
    await refreshConversations();
    if (_sameAccount(account)) await refreshNotificationUnread();
  }

  Future<void> reportMessage(
    String messageId,
    String reason,
    String details,
  ) =>
      _perform(() async {
        await api.request(
          'POST',
          '/messages/$messageId/report',
          body: {
            'reason': reason,
            if (details.trim().isNotEmpty) 'details': details.trim(),
          },
        );
      });

  Future<void> refreshConversations() async {
    await loadUserRecords('conversations');
  }

  Future<void> connectAdminMessaging() async {
    if (profile?.roles.contains(UserRole.admin) == true) {
      await _connectRealtime(profile!.id);
    }
  }

  void disconnectMessaging(int account) {
    if (!_sameAccount(account)) return;
    _socketSubscription?.cancel();
    _notificationSubscription?.cancel();
    _socket?.dispose();
    _socket = null;
    _socketUserId = null;
  }

  Future<void> loadNotifications({String? category}) async {
    final next = category ?? 'all', changed = notificationCategory != next;
    notificationCategory = next;
    if (changed) notifications = [];
    await loadUserRecords('notifications', page: changed ? 1 : null);
  }

  Future<void> loadNotificationDevices() => _perform(() async {
        notificationDevices = (await api.request(
          'GET',
          '/messages/push/devices',
        ) as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
      });

  Future<void> removeNotificationDevice(String deviceId) => _perform(() async {
        await api.request('DELETE', '/messages/push/devices/$deviceId');
        notificationDevices.removeWhere(
          (item) => item['deviceId'] == deviceId,
        );
      });

  Future<void> loadLoginSessions() => _perform(() async {
        loginSessions = (await api.request(
          'GET',
          '/users/me/sessions',
        ) as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
      });

  Future<void> revokeLoginSession(String sessionId) => _perform(() async {
        await api.request('DELETE', '/users/me/sessions/$sessionId');
        loginSessions.removeWhere((item) => item['id'] == sessionId);
      });

  Future<void> revokeOtherLoginSessions() => _perform(() async {
        await api.request('POST', '/users/me/sessions/revoke-others');
        loginSessions.removeWhere((item) => item['current'] != true);
      });

  Future<void> markNotificationRead(String id) async {
    final account = _accountGeneration;
    await api.request('POST', '/messages/notifications/$id/read');
    if (!_sameAccount(account)) return;
    final wasUnread = notifications.any((note) => note.id == id && !note.read);
    _notificationUnreadRequest++;
    if (wasUnread && _notificationUnread != null && _notificationUnread! > 0) {
      _notificationUnread = _notificationUnread! - 1;
    }
    notifications = [
      for (final note in notifications)
        note.id != id
            ? note
            : RentHubNotification(
                id: note.id,
                category: note.category,
                title: note.title,
                body: note.body,
                entityId: note.entityId,
                entityType: note.entityType,
                type: note.type,
                read: true,
                createdAt: note.createdAt)
    ];
    if (!_disposed) notifyListeners();
    await refreshNotificationUnread();
  }

  Future<void> refreshFocusedBooking(String id, String? rentalId) async {
    final account = _accountGeneration;
    final row = await api
        .request('GET', '/bookings/$id')
        .timeout(const Duration(seconds: 15));
    final rentalRow = rentalId == null
        ? null
        : await api
            .request('GET', '/rentals/$rentalId')
            .timeout(const Duration(seconds: 15));
    if (!_sameAccount(account)) return;
    final booking = Booking.fromJson(Map<String, dynamic>.from(row as Map));
    _replaceBooking(booking, activity: false);
    if (rentalRow != null) {
      final rental =
          Rental.fromJson(Map<String, dynamic>.from(rentalRow as Map));
      _replaceRental(rental);
    }
    notifyListeners();
  }

  Future<void> markAllNotificationsRead() => _perform(() async {
        final account = _accountGeneration;
        await api.request('POST', '/messages/notifications/read-all');
        if (!_sameAccount(account)) return;
        _notificationUnreadRequest++;
        _notificationUnread = 0;
        await loadNotifications();
      });

  Future<void> removeNotification(String id) => _perform(() async {
        final account = _accountGeneration;
        await api.request('DELETE', '/messages/notifications/$id');
        if (!_sameAccount(account)) return;
        final wasUnread =
            notifications.any((note) => note.id == id && !note.read);
        _notificationUnreadRequest++;
        if (wasUnread &&
            _notificationUnread != null &&
            _notificationUnread! > 0) {
          _notificationUnread = _notificationUnread! - 1;
        }
        notifications.removeWhere((item) => item.id == id);
        await refreshNotificationUnread();
      });

  Future<void> clearNotifications() => _perform(() async {
        final account = _accountGeneration;
        await api.request('DELETE', '/messages/notifications');
        if (!_sameAccount(account)) return;
        _notificationUnreadRequest++;
        _notificationUnread = 0;
        notifications = [];
        await refreshNotificationUnread();
      });

  Future<Listing> createOwnerListing(Map<String, dynamic> payload,
          {bool submitForReview = true}) =>
      _perform(() async {
        var listing = Listing.fromJson(
          await api.request('POST', '/listings', body: payload)
              as Map<String, dynamic>,
        );
        ownerListings.insert(0, listing);
        if (payload['locationDetails'] != null) {
          unawaited(refreshRememberedLocations());
        }
        if (submitForReview) {
          listing = Listing.fromJson(
              await api.request('POST', '/listings/${listing.id}/submit')
                  as Map<String, dynamic>);
          _replaceOwnerListing(listing);
        }
        notifyListeners();
        return listing;
      });

  Future<Map<String, dynamic>> getPriceRecommendation({
    required String category,
    required String subcategory,
    required String condition,
    required String state,
    required String brand,
    required String productModel,
    required double itemAgeYears,
    required int rentalDurationDays,
    String? excludeListingId,
    String? canonicalProductId,
    String? catalogBrandId,
    String productMatchType = 'manual_entry',
    String? catalogSource,
    String? location,
    String isbn = '',
    String edition = '',
    String variant = '',
    String packageType = '',
  }) =>
      _perform(() async => await api.request(
            'POST',
            '/listings/price-recommendation',
            body: {
              'itemProfile': {
                'category': category,
                'subcategory': subcategory,
                'condition': condition,
                'brand': brand.trim().isEmpty ? 'Unknown' : brand.trim(),
                'product_model': productModel.trim(),
                if (isbn.isNotEmpty) 'isbn': isbn.trim(),
                if (edition.isNotEmpty) 'edition': edition.trim(),
                if (variant.isNotEmpty) 'variant': variant.trim(),
                if (packageType.isNotEmpty) 'packageType': packageType,
                'state': state,
                'item_age_years': itemAgeYears,
                'productMatchType': productMatchType,
                if (canonicalProductId?.isNotEmpty ?? false)
                  'canonicalProductId': canonicalProductId,
                if (catalogBrandId?.isNotEmpty ?? false)
                  'catalogBrandId': catalogBrandId,
                if (catalogSource?.isNotEmpty ?? false)
                  'catalogSource': catalogSource,
                if (location?.isNotEmpty ?? false) 'location': location,
              },
              'rentalDurationDays': rentalDurationDays,
              if (excludeListingId != null)
                'excludeListingId': excludeListingId,
            },
          ) as Map<String, dynamic>);

  Future<List<Map<String, dynamic>>> searchCatalogBrands({
    required String category,
    required String subcategory,
    required String query,
  }) async {
    final parameters = Uri(queryParameters: {
      'category': category,
      'subcategory': subcategory,
      'query': query,
    }).query;
    return (await api.request('GET', '/catalog/brands?$parameters') as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<CatalogPage> loadCatalogPage({
    required String category,
    required String subcategory,
    required String query,
    String? brand,
    String? catalogBrandId,
    int limit = 12,
    bool refresh = false,
    bool preferCache = true,
    String? mode,
  }) async {
    final requestAccount = profile?.id;
    final parameters = Uri(queryParameters: {
      'category': category,
      'subcategory': subcategory,
      'query': query,
      'limit': '$limit',
      'refresh': '$refresh',
      'preferCache': '$preferCache',
      if (mode != null) 'mode': mode,
      if (brand != null) 'brand': brand,
      if (catalogBrandId?.isNotEmpty ?? false)
        'catalogBrandId': catalogBrandId!,
    }).query;
    final result = await api.requestEnvelope(
        'GET', '/catalog/${brand == null ? 'brands' : 'models'}?$parameters');
    if (profile?.id != requestAccount) {
      throw ApiException(401, 'Your account changed. Reopen product selection.',
          code: 'SESSION_CHANGED');
    }
    return CatalogPage.fromEnvelope(result, requestedLimit: limit);
  }

  Future<List<Map<String, dynamic>>> searchCatalogModels({
    required String category,
    required String subcategory,
    required String brand,
    String query = '',
    String? catalogBrandId,
  }) async {
    final parameters = Uri(queryParameters: {
      'category': category,
      'subcategory': subcategory,
      'brand': brand,
      'query': query,
      if (catalogBrandId?.isNotEmpty ?? false)
        'catalogBrandId': catalogBrandId!,
    }).query;
    return (await api.request('GET', '/catalog/models?$parameters') as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  void refreshOwnedListingSnapshot(Listing listing) {
    if (profile?.id != listing.ownerId) return;
    _replaceOwnerListing(listing);
    notifyListeners();
  }

  void _replaceOwnerListing(Listing listing) {
    final index = ownerListings.indexWhere((item) => item.id == listing.id);
    if (index >= 0) {
      bool attention(Listing item) =>
          ['draft', 'pending_review', 'rejected'].contains(item.status);
      _adjustNavigationActivity(
          'listings',
          (attention(listing) ? 1 : 0) -
              (attention(ownerListings[index]) ? 1 : 0));
      ownerListings[index] = listing;
    }
  }

  Future<Listing> updateOwnerListing(
    String id,
    Map<String, dynamic> payload, {
    bool submitForReview = true,
  }) =>
      _perform(() async {
        var listing = Listing.fromJson(
          await api.request('PATCH', '/listings/$id', body: payload)
              as Map<String, dynamic>,
        );
        // Retain the saved draft if the authoritative submit gate rejects it.
        _replaceOwnerListing(listing);
        if (payload['locationDetails'] != null) {
          unawaited(refreshRememberedLocations());
        }
        if (submitForReview && listing.status == 'draft') {
          listing = Listing.fromJson(
            await api.request('POST', '/listings/$id/submit')
                as Map<String, dynamic>,
          );
        }
        _replaceOwnerListing(listing);
        return listing;
      });

  Future<Listing> submitOwnerListing(String id) => _perform(() async {
        final listing = Listing.fromJson(await api.request(
            'POST', '/listings/$id/submit') as Map<String, dynamic>);
        _replaceOwnerListing(listing);
        return listing;
      });

  Future<Map<String, dynamic>> getListingAvailability(String id) async =>
      await api.request('GET', '/listings/$id/availability')
          as Map<String, dynamic>;

  Future<ListingAvailability> getRenterListingAvailability(String id) async =>
      ListingAvailability.fromJson(
        await api.request('GET', '/listings/$id/availability')
            as Map<String, dynamic>,
      );

  Future<void> saveListingAvailability(
    String id,
    Map<String, dynamic> payload,
  ) =>
      _perform(() async {
        await api.request('PUT', '/listings/$id/availability', body: payload);
      });

  Future<void> saveListingPromotion(
    String id,
    Map<String, dynamic> payload,
  ) =>
      _perform(() async {
        final listing = Listing.fromJson(
          await api.request('PUT', '/listings/$id/promotion', body: payload)
              as Map<String, dynamic>,
        );
        _replaceOwnerListing(listing);
      });

  Future<void> clearListingPromotion(String id) => _perform(() async {
        final listing = Listing.fromJson(
          await api.request('DELETE', '/listings/$id/promotion')
              as Map<String, dynamic>,
        );
        _replaceOwnerListing(listing);
      });

  Future<void> deleteListing(String id, {bool admin = false}) =>
      _perform(() async {
        final account = accountGeneration;
        await api.request('POST',
            admin ? '/admin/listings/$id/delete' : '/listings/$id/delete');
        if (account != accountGeneration) return;
        ownerListings.removeWhere((listing) => listing.id == id);
        if (admin) {
          await loadAdminOverview();
        } else {
          await loadUserRecords('owner-listings');
          if (account == accountGeneration) {
            await loadUserRecords('owner-bookings');
          }
        }
      });

  Future<void> deactivateListing(String id) => _perform(() async {
        final listing = Listing.fromJson(
          await api.request('DELETE', '/listings/$id') as Map<String, dynamic>,
        );
        _replaceOwnerListing(listing);
      });

  Future<void> changeAccountStatus(
    String mongoId,
    String status,
    String reason,
  ) =>
      _perform(() async {
        await api.request(
          'PATCH',
          '/users/$mongoId/status',
          body: {'status': status, 'reason': reason},
        );
        await loadAdmin();
      });

  Future<void> resolveMessageReport(
    String id,
    String status,
    String resolution,
  ) =>
      _perform(() async {
        await api.request(
          'PATCH',
          '/messages/reports/$id',
          body: {'status': status, 'resolution': resolution},
        );
        await loadAdmin();
      });

  Future<void> resolveModerationReport(
    String id,
    String status,
    String resolution,
  ) =>
      _perform(() async {
        await api.request(
          'PATCH',
          '/admin/reports/$id',
          body: {'status': status, 'resolution': resolution},
        );
        await loadAdmin();
      });

  Future<void> updatePlatformSettings(Map<String, dynamic> input) =>
      _perform(() async {
        platformSettings = await api.request(
          'PUT',
          '/admin/settings',
          body: input,
        ) as Map<String, dynamic>;
        if (!_pagedAdminMode) {
          auditLogs = (await api.request('GET', '/admin') as List)
              .cast<Map<String, dynamic>>();
        }
      });

  Future<void> moderateListing(
    String id,
    String status, {
    String reason = '',
    bool vehicleGrantReviewed = false,
  }) =>
      _perform(() async {
        await api.request(
          'PATCH',
          '/listings/$id/moderation',
          body: {
            'status': status,
            if (vehicleGrantReviewed) 'vehicleGrantReviewed': true,
            if (reason.trim().isNotEmpty) 'reason': reason.trim(),
          },
        );
        await loadAdmin();
      });

  Future<void> refundTransaction(
    String id,
    double amount,
    String reason,
  ) =>
      _perform(() async {
        final scope = '${profile?.id}:$id:$amount:$reason';
        final attemptKey =
            _refundAttemptKeys.putIfAbsent(scope, newCheckoutIdempotencyKey);
        await api.request(
          'POST',
          '/payments/$id/refunds',
          body: {
            'amount': amount,
            'reason': reason,
            'idempotencyKey': attemptKey,
          },
        );
        _refundAttemptKeys.remove(scope);
        await loadAdmin();
      });

  @override
  void dispose() {
    _disposed = true;
    listingPhotos.clear();
    _recommendationGeneration++;
    _socketSubscription?.cancel();
    _notificationSubscription?.cancel();
    _socket?.dispose();
    _realtimeMessages.close();
    super.dispose();
  }
}
