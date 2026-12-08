import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/models/session_models.dart';
import '../../core/network/api_client.dart';

class ScheduledRemindersPage {
  const ScheduledRemindersPage({
    required this.items,
    required this.currentPage,
    required this.lastPage,
    required this.total,
    this.pendingCount,
    this.sentCount,
    this.types = const {},
  });

  final List<Map<String, dynamic>> items;
  final int currentPage;
  final int lastPage;
  final int total;
  final int? pendingCount;
  final int? sentCount;
  final Map<String, String> types;

  bool get hasMore => currentPage < lastPage;
}

class AdminRepository {
  AdminRepository(this._apiClient);

  final ApiClient _apiClient;

  int? get activeGymId => _apiClient.activeGymId;
  int? get activeBranchId => _apiClient.activeBranchId;

  void setScope({int? gymId, int? branchId}) {
    _apiClient.setScope(gymId: gymId, branchId: branchId);
  }

  FormData _buildMultipartForm(
    Map<String, dynamic> payload, {
    String? methodOverride,
    Map<String, MultipartFile> files = const {},
  }) {
    final form = FormData();
    if (methodOverride != null) {
      form.fields.add(MapEntry('_method', methodOverride));
    }
    void appendField(String key, dynamic value) {
      if (value == null) return;
      if (value is bool) {
        form.fields.add(MapEntry(key, value ? '1' : '0'));
      } else if (value is Iterable) {
        var idx = 0;
        for (final entry in value) {
          if (entry is Map) {
            entry.forEach((nestedKey, nestedVal) {
              appendField('$key[$idx][$nestedKey]', nestedVal);
            });
          } else {
            appendField('$key[]', entry);
          }
          idx++;
        }
      } else if (value is Map) {
        value.forEach((nestedKey, nestedVal) {
          appendField('$key[$nestedKey]', nestedVal);
        });
      } else {
        form.fields.add(MapEntry(key, value.toString()));
      }
    }

    payload.forEach(appendField);
    files.forEach((key, file) => form.files.add(MapEntry(key, file)));
    return form;
  }

  Future<Map<String, dynamic>> fetchDashboard(String role) async {
    final path = role == 'platform_admin'
        ? '/platform-admin/dashboard'
        : '/gym/dashboard';
    final response = await _apiClient.get(path);
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchGymContext() async {
    final response = await _apiClient.get('/gym/context');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchRewardOverview(int gymId) async {
    final response = await _apiClient.get(
      '/gym/rewards/overview',
      queryParameters: {'gym_id': gymId},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchRewardPerks(int gymId) async {
    final response = await _apiClient.get(
      '/gym/rewards/perks',
      queryParameters: {'gym_id': gymId},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> createRewardPerk(int gymId, Map<String, dynamic> data) =>
      _apiClient.post('/gym/rewards/perks', data: {'gym_id': gymId, ...data});

  Future<void> disableRewardPerk(int gymId, int perkId) => _apiClient.post(
    '/gym/rewards/perks/$perkId/disable',
    data: {'gym_id': gymId},
  );

  Future<void> fulfillRewardPerkClaim(int gymId, int claimId) =>
      _apiClient.post(
        '/gym/rewards/perk-claims/$claimId/fulfill',
        data: {'gym_id': gymId},
      );

  Future<void> updateGymRewardsEnabled(int gymId, bool enabled) =>
      _apiClient.put(
        '/gym/rewards/settings',
        data: {'gym_id': gymId, 'gym_enabled': enabled},
      );

  Future<List<Map<String, dynamic>>> fetchRewardClosures(int gymId) async {
    final response = await _apiClient.get(
      '/gym/rewards/closures',
      queryParameters: {'gym_id': gymId},
    );
    return (response['data'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> searchRewardMembers(
    int gymId,
    String search,
  ) async {
    final response = await _apiClient.get(
      '/gym/rewards/members',
      queryParameters: {'gym_id': gymId, 'search': search},
    );
    return (response['data'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchRewardAwards(
    int gymId, {
    int page = 1,
  }) => fetchCollection(
    '/gym/rewards/awards',
    page: page,
    perPage: 20,
    queryParameters: {'gym_id': gymId},
  );

  Future<PaginatedResponse<Map<String, dynamic>>> fetchRewardLedger(
    int gymId, {
    int page = 1,
    String? sourceType,
    String? search,
  }) => fetchCollection(
    '/gym/rewards/ledger',
    page: page,
    perPage: 20,
    queryParameters: {
      'gym_id': gymId,
      if (sourceType != null && sourceType.trim().isNotEmpty)
        'source_type': sourceType.trim(),
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    },
  );

  Future<void> saveRewardWeeklyOff(
    int gymId,
    int branchId,
    List<String> days,
  ) => _apiClient.put(
    '/gym/rewards/branches/$branchId/weekly-off',
    data: {'gym_id': gymId, 'weekly_off': days},
  );

  Future<void> createRewardClosure(int gymId, Map<String, dynamic> payload) =>
      _apiClient.post(
        '/gym/rewards/closures',
        data: {'gym_id': gymId, ...payload},
      );

  Future<void> removeRewardClosure(int gymId, int closureId) => _apiClient
      .delete('/gym/rewards/closures/$closureId', data: {'gym_id': gymId});

  Future<void> awardRewardAchievement(
    int gymId,
    Map<String, dynamic> payload,
  ) => _apiClient.post(
    '/gym/rewards/awards',
    data: {'gym_id': gymId, ...payload},
  );

  Future<void> reverseRewardAchievement(
    int gymId,
    int eventId,
    String reason,
  ) => _apiClient.post(
    '/gym/rewards/awards/$eventId/reverse',
    data: {'gym_id': gymId, 'reason': reason},
  );

  Future<Map<String, dynamic>> fetchRewardGoals(int gymId) async {
    final response = await _apiClient.get(
      '/gym/rewards/goals',
      queryParameters: {'gym_id': gymId},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> createRewardGoal(int gymId, Map<String, dynamic> data) =>
      _apiClient.post(
        '/gym/rewards/goals',
        data: {'gym_id': gymId, ...data},
      );

  Future<void> updateRewardGoal(
    int gymId,
    int goalId,
    Map<String, dynamic> data,
  ) => _apiClient.put(
    '/gym/rewards/goals/$goalId',
    data: {'gym_id': gymId, ...data},
  );

  Future<void> toggleRewardGoal(int gymId, int goalId) => _apiClient.post(
    '/gym/rewards/goals/$goalId/toggle',
    data: {'gym_id': gymId},
  );

  Future<void> deleteRewardGoal(int gymId, int goalId) => _apiClient.delete(
    '/gym/rewards/goals/$goalId',
    data: {'gym_id': gymId},
  );

  Future<Map<String, dynamic>> fetchPlatformRewardOverview({
    String? search,
  }) async {
    final response = await _apiClient.get(
      '/platform-admin/rewards/overview',
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> updatePlatformGymRewardsEnabled(int gymId, bool enabled) =>
      _apiClient.put(
        '/platform-admin/rewards/gyms/$gymId',
        data: {'gym_enabled': enabled},
      );

  Future<Map<String, dynamic>> fetchPlatformRewardGoals() async {
    final response = await _apiClient.get('/platform-admin/rewards/goals');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> createPlatformRewardGoal(Map<String, dynamic> data) =>
      _apiClient.post('/platform-admin/rewards/goals', data: data);

  Future<void> updatePlatformRewardGoal(
    int goalId,
    Map<String, dynamic> data,
  ) => _apiClient.put('/platform-admin/rewards/goals/$goalId', data: data);

  Future<void> togglePlatformRewardGoal(int goalId) =>
      _apiClient.post('/platform-admin/rewards/goals/$goalId/toggle');

  Future<void> deletePlatformRewardGoal(int goalId) =>
      _apiClient.delete('/platform-admin/rewards/goals/$goalId');

  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _apiClient.get(
      path,
      queryParameters: {'page': page, 'per_page': perPage, ...?queryParameters},
    );
    final items = (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final pagination = Map<String, dynamic>.from(
      ((response['meta'] as Map?)?['pagination'] as Map?) ?? const {},
    );

    final firstPage = PaginatedResponse<Map<String, dynamic>>(
      items: items,
      currentPage: _paginationInt(pagination['current_page']) ?? page,
      lastPage: _paginationInt(pagination['last_page']) ?? page,
      total: _paginationInt(pagination['total']) ?? items.length,
    );

    // Existing max-sized requests are complete option/audit datasets used by
    // forms rather than visible paginated tables. Continue through every API
    // page so gyms with more than 100 records are not silently truncated.
    if (page != 1 || perPage < 100 || !firstPage.hasMore) {
      return firstPage;
    }

    final merged = <Map<String, dynamic>>[...firstPage.items];
    final seenIds = firstPage.items
        .map((item) => item['id'])
        .where((id) => id != null)
        .toSet();
    var currentPage = firstPage.currentPage;
    var lastPage = firstPage.lastPage;
    var total = firstPage.total;

    while (currentPage < lastPage) {
      final next = await fetchCollection(
        path,
        page: currentPage + 1,
        perPage: perPage,
        queryParameters: queryParameters,
      );
      for (final item in next.items) {
        final id = item['id'];
        if (id == null || seenIds.add(id)) {
          merged.add(item);
        }
      }
      if (next.currentPage <= currentPage) break;
      currentPage = next.currentPage;
      lastPage = next.lastPage;
      total = next.total;
    }

    return PaginatedResponse<Map<String, dynamic>>(
      items: merged,
      currentPage: currentPage,
      lastPage: lastPage,
      total: total,
    );
  }

  int? _paginationInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  Future<Map<String, dynamic>> fetchMemberDetail(int memberId) async {
    final response = await _apiClient.get('/gym/members/$memberId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> assignMemberTrainer(
    int memberId, {
    int? assignedTrainerUserId,
  }) => _apiClient.post(
    '/gym/members/$memberId/assign-trainer',
    data: {'assigned_trainer_user_id': assignedTrainerUserId},
  );

  Future<void> activateMember(int memberId) =>
      _apiClient.post('/gym/members/$memberId/activate');

  Future<void> deactivateMember(int memberId) =>
      _apiClient.post('/gym/members/$memberId/deactivate');

  Future<void> removeMemberFromGym(int memberId) =>
      _apiClient.delete('/gym/members/$memberId');

  Future<Map<String, dynamic>> fetchMembershipDetail(int membershipId) async {
    final response = await _apiClient.get(
      '/gym/member-memberships/$membershipId',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> reactivateMembership(int membershipId, {String? notes}) =>
      _apiClient.post(
        '/gym/member-memberships/$membershipId/reactivate',
        data: {if (notes != null && notes.trim().isNotEmpty) 'notes': notes},
      );

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymEvents({
    int page = 1,
    Map<String, dynamic>? filters,
  }) => fetchCollection('/gym/events', page: page, queryParameters: filters);

  Future<Map<String, dynamic>> createGymEvent(
    Map<String, dynamic> payload, {
    Uint8List? coverBytes,
  }) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final Object body = coverBytes != null
        ? _buildMultipartForm(
            payload,
            files: {
              'cover_image': MultipartFile.fromBytes(
                coverBytes,
                filename: 'event_cover_$stamp.jpg',
              ),
            },
          )
        : payload;
    final response = await _apiClient.post('/gym/events', data: body);
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> updateGymEvent(
    int eventId,
    Map<String, dynamic> payload, {
    Uint8List? coverBytes,
    bool removeCoverImage = false,
  }) {
    final merged = <String, dynamic>{
      ...payload,
      if (removeCoverImage) 'remove_cover_image': true,
    };
    if (coverBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final form = _buildMultipartForm(
        merged,
        methodOverride: 'PUT',
        files: {
          'cover_image': MultipartFile.fromBytes(
            coverBytes,
            filename: 'event_cover_${eventId}_$stamp.jpg',
          ),
        },
      );
      return _apiClient.post('/gym/events/$eventId', data: form);
    }
    return _apiClient.put('/gym/events/$eventId', data: merged);
  }

  Future<void> cancelGymEvent(int eventId, {required String reason}) =>
      _apiClient.post('/gym/events/$eventId/cancel', data: {'reason': reason});

  Future<List<Map<String, dynamic>>> fetchGymEventRoster(int eventId) async {
    final result = await fetchCollection(
      '/gym/events/$eventId/bookings',
      perPage: 100,
    );
    return result.items;
  }

  Future<void> updateGymEventAttendance(
    int eventId,
    int bookingId, {
    required String status,
  }) => _apiClient.put(
    '/gym/events/$eventId/bookings/$bookingId/attendance',
    data: {'status': status},
  );

  Future<Map<String, dynamic>> fetchBiometricDevices() async {
    final response = await _apiClient.get('/gym/biometric-devices');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchMemberBiometricEnrollments(
    int memberId,
  ) async {
    final response = await _apiClient.get(
      '/gym/members/$memberId/biometric-enrollments',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> requestMemberBiometricEnrollment(
    int memberId, {
    required List<int> deviceIds,
    required List<String> modalities,
  }) => _apiClient.post(
    '/gym/members/$memberId/biometric-enrollments',
    data: {'device_ids': deviceIds, 'modalities': modalities},
  );

  Future<Map<String, dynamic>> createBiometricDevice(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/biometric-devices',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> updateBiometricDevice(
    int deviceId,
    Map<String, dynamic> payload,
  ) => _apiClient.put('/gym/biometric-devices/$deviceId', data: payload);

  Future<void> toggleBiometricDevice(int deviceId) =>
      _apiClient.post('/gym/biometric-devices/$deviceId/toggle');

  Future<Map<String, dynamic>> rotateBiometricDeviceSecret(int deviceId) async {
    final response = await _apiClient.post(
      '/gym/biometric-devices/$deviceId/rotate-secret',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> testBiometricDeviceConnection(
    int deviceId,
  ) async {
    final response = await _apiClient.post(
      '/gym/biometric-devices/$deviceId/test-connection',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchSmartAttendanceHubs() async {
    final response = await _apiClient.get('/gym/smart-attendance-hubs');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> createSmartAttendanceHub(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/smart-attendance-hubs',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> updateSmartAttendanceHub(
    int hubId,
    Map<String, dynamic> payload,
  ) => _apiClient.put('/gym/smart-attendance-hubs/$hubId', data: payload);

  Future<void> toggleSmartAttendanceHub(int hubId) =>
      _apiClient.post('/gym/smart-attendance-hubs/$hubId/toggle');

  Future<Map<String, dynamic>> rotateSmartAttendanceHubSecret(int hubId) async {
    final response = await _apiClient.post(
      '/gym/smart-attendance-hubs/$hubId/rotate-secret',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> confirmBiometricEnrollment(int linkId) =>
      _apiClient.post('/gym/biometric-enrollments/$linkId/confirm');

  Future<void> revokeBiometricEnrollment(int linkId) =>
      _apiClient.post('/gym/biometric-enrollments/$linkId/revoke');

  Future<Map<String, dynamic>> fetchPlatformGymDetail(int gymId) async {
    final response = await _apiClient.get('/platform-admin/gyms/$gymId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchPlatformUserDetail(int userId) async {
    final response = await _apiClient.get('/platform-admin/users/$userId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchPrivacyRequests({
    String? status,
  }) async {
    final response = await fetchCollection(
      '/platform-admin/privacy-requests',
      perPage: 100,
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      },
    );
    return response.items;
  }

  Future<Map<String, dynamic>> updatePrivacyRequest(
    int requestId, {
    required String status,
    String? resolutionNote,
  }) async {
    final response = await _apiClient.patch(
      '/platform-admin/privacy-requests/$requestId',
      data: {
        'status': status,
        if (resolutionNote != null && resolutionNote.trim().isNotEmpty)
          'resolution_note': resolutionNote.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> activatePlatformUser(int userId) =>
      _apiClient.post('/platform-admin/users/$userId/activate');

  Future<void> deactivatePlatformUser(int userId) =>
      _apiClient.post('/platform-admin/users/$userId/deactivate');

  Future<List<Map<String, dynamic>>> fetchPlatformGymOwners({
    String? search,
  }) async {
    final response = await fetchCollection(
      '/platform-admin/gym-owners',
      perPage: 100,
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return response.items;
  }

  Future<Map<String, dynamic>> fetchPlatformGymOwnerDetail(int userId) async {
    final response = await _apiClient.get('/platform-admin/gym-owners/$userId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> createPlatformGymOwner(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/platform-admin/gym-owners',
      data: payload,
    );
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const {},
    );
    final owner = Map<String, dynamic>.from(data['owner'] as Map? ?? const {});
    if (data['temporary_password'] != null) {
      owner['temporary_password'] = data['temporary_password'];
    }
    return owner;
  }

  Future<void> activatePlatformGymOwner(int userId) =>
      _apiClient.post('/platform-admin/gym-owners/$userId/activate');

  Future<void> deactivatePlatformGymOwner(
    int userId, {
    bool confirmOrphanActiveGyms = false,
  }) => _apiClient.post(
    '/platform-admin/gym-owners/$userId/deactivate',
    data: {'confirm_orphan_active_gyms': confirmOrphanActiveGyms},
  );

  Future<List<Map<String, dynamic>>> fetchPlatformFacilities({
    String? search,
    String? status,
  }) async {
    final response = await fetchCollection(
      '/platform-admin/facilities',
      perPage: 100,
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return response.items;
  }

  Future<Map<String, dynamic>> fetchPlatformFacilityDetail(
    int facilityId,
  ) async {
    final response = await _apiClient.get(
      '/platform-admin/facilities/$facilityId',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> createPlatformFacility(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/platform-admin/facilities',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updatePlatformFacility(
    int facilityId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put(
      '/platform-admin/facilities/$facilityId',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> togglePlatformFacilityStatus(
    int facilityId,
  ) async {
    final response = await _apiClient.post(
      '/platform-admin/facilities/$facilityId/toggle-status',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> deletePlatformFacility(int facilityId) =>
      _apiClient.delete('/platform-admin/facilities/$facilityId');

  Future<PaginatedResponse<Map<String, dynamic>>> fetchPlatformWorkoutBooks({
    int page = 1,
    int perPage = 20,
    String? search,
    String? status,
  }) {
    return fetchCollection(
      '/platform-admin/workout-books',
      page: page,
      perPage: perPage,
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> fetchPlatformWorkoutBookDetail(int id) async {
    final response = await _apiClient.get('/platform-admin/workout-books/$id');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> createPlatformWorkoutBook(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/platform-admin/workout-books',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updatePlatformWorkoutBook(
    int id,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put(
      '/platform-admin/workout-books/$id',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> deletePlatformWorkoutBook(int id) =>
      _apiClient.delete('/platform-admin/workout-books/$id');

  Future<PaginatedResponse<Map<String, dynamic>>> fetchPlatformDietTemplates({
    int page = 1,
    int perPage = 20,
  }) {
    return fetchCollection(
      '/platform-admin/diet-templates',
      page: page,
      perPage: perPage,
    );
  }

  Future<Map<String, dynamic>> createPlatformDietTemplate(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/platform-admin/diet-templates',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updatePlatformDietTemplate(
    int id,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put(
      '/platform-admin/diet-templates/$id',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymDietPlans({
    required int gymId,
    int? branchId,
    String? status,
    int page = 1,
    int perPage = 20,
  }) {
    return fetchCollection(
      '/gym/diet-plans',
      page: page,
      perPage: perPage,
      queryParameters: {
        'gym_id': gymId,
        'branch_id': branchId,
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      },
    );
  }

  Future<List<Map<String, dynamic>>> fetchGymFoodCatalog({
    String? search,
    String? category,
    bool isPlatform = false,
  }) async {
    final response = await fetchCollection(
      isPlatform ? '/platform-admin/food-catalog' : '/gym/food-catalog',
      perPage: 100,
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
      },
    );
    return response.items;
  }

  Future<List<Map<String, dynamic>>> fetchGymDietTemplates({
    required int gymId,
    int? branchId,
  }) async {
    final response = await fetchCollection(
      '/gym/diet-templates',
      perPage: 100,
      queryParameters: {
        'gym_id': gymId,
        'branch_id': branchId,
      },
    );
    return response.items;
  }

  Future<List<Map<String, dynamic>>> fetchGymDietMembers({
    required int gymId,
    int? branchId,
  }) async {
    final response = await fetchCollection(
      '/gym/members',
      perPage: 100,
      queryParameters: {
        'gym_id': gymId,
        'branch_id': branchId,
      },
    );
    return response.items;
  }

  Future<List<Map<String, dynamic>>> createGymDietPlan(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post('/gym/diet-plans', data: payload);
    final raw = response['data'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    if (raw is Map) {
      return [Map<String, dynamic>.from(raw)];
    }
    return const [];
  }

  Future<List<Map<String, dynamic>>> assignGymDietTemplate(
    int templateId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/diet-templates/$templateId/assign',
      data: payload,
    );
    final raw = response['data'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    if (raw is Map) {
      return [Map<String, dynamic>.from(raw)];
    }
    return const [];
  }

  Future<Map<String, dynamic>> updateGymDietPlan(
    int planId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put(
      '/gym/diet-plans/$planId',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> deleteGymDietPlan(int planId) =>
      _apiClient.delete('/gym/diet-plans/$planId');

  Future<Map<String, dynamic>> fetchPlatformReport(
    String reportKey, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final path = switch (reportKey) {
      'gyms' => '/platform-admin/reports/gyms',
      'users' => '/platform-admin/reports/users',
      'payments' => '/platform-admin/reports/payments',
      'attendance' => '/platform-admin/reports/attendance',
      'custom-fees' => '/platform-admin/reports/custom-fees',
      _ => '/platform-admin/reports',
    };

    final response = await _apiClient.get(
      path,
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchPlatformGyms({String? search}) async {
    final response = await fetchCollection(
      '/platform-admin/gyms',
      perPage: 100,
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return response.items;
  }

  Future<Map<String, dynamic>> createPlatformGym(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/platform-admin/gyms',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updatePlatformGym(
    int gymId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put(
      '/platform-admin/gyms/$gymId',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchPaymentHistory(
    int membershipId,
  ) async {
    final response = await _apiClient.get(
      '/gym/member-memberships/$membershipId/payments',
      queryParameters: {'per_page': 20},
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchMemberPayments(int memberId) async {
    final response = await _apiClient.get(
      '/gym/members/$memberId/payments',
      queryParameters: {'per_page': 20},
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymPayments({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) {
    return fetchCollection(
      '/gym/payments',
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymDues({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) {
    return fetchCollection(
      '/gym/dues',
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  Future<List<Map<String, dynamic>>> fetchMemberAttendance(int memberId) async {
    final response = await _apiClient.get(
      '/gym/members/$memberId/attendance',
      queryParameters: {'per_page': 20},
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymAttendance({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) {
    return fetchCollection(
      '/gym/attendance',
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymAttendanceToday({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _apiClient.get(
      '/gym/attendance/today',
      queryParameters: {'page': page, 'per_page': perPage, ...?queryParameters},
    );
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const {},
    );
    final items = (data['items'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final pagination = Map<String, dynamic>.from(
      ((response['meta'] as Map?)?['pagination'] as Map?) ?? const {},
    );
    return PaginatedResponse<Map<String, dynamic>>(
      items: items,
      currentPage: _paginationInt(pagination['current_page']) ?? page,
      lastPage: _paginationInt(pagination['last_page']) ?? page,
      total: _paginationInt(pagination['total']) ?? items.length,
    );
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymTrialRequests({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) {
    return fetchCollection(
      '/gym/trial-requests',
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  Future<Map<String, dynamic>> fetchGymTrialRequestDetail(
    int trialRequestId,
  ) async {
    final response = await _apiClient.get(
      '/gym/trial-requests/$trialRequestId',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> acceptGymTrialRequest(
    int trialRequestId, {
    String? notes,
  }) async {
    final response = await _apiClient.post(
      '/gym/trial-requests/$trialRequestId/accept',
      data: {
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> rejectGymTrialRequest(
    int trialRequestId, {
    String? notes,
  }) async {
    final response = await _apiClient.post(
      '/gym/trial-requests/$trialRequestId/reject',
      data: {
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> completeGymTrialRequest(
    int trialRequestId, {
    String? notes,
  }) async {
    final response = await _apiClient.post(
      '/gym/trial-requests/$trialRequestId/complete',
      data: {
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> assignGymTrialTrainer(
    int trialRequestId, {
    int? assignedTrainerId,
    String? notes,
  }) async {
    final response = await _apiClient.post(
      '/gym/trial-requests/$trialRequestId/assign-trainer',
      data: {
        'assigned_trainer_id': assignedTrainerId,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> convertGymTrialRequest(
    int trialRequestId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/trial-requests/$trialRequestId/convert',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchCustomFeeAudits(
    int membershipId,
  ) async {
    final response = await _apiClient.get(
      '/gym/member-memberships/$membershipId/custom-fee-audits',
      queryParameters: {'per_page': 20},
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<Map<String, dynamic>> fetchMemberCustomFee(
    int memberId, {
    int? membershipId,
  }) async {
    final response = await _apiClient.get(
      '/gym/members/$memberId/custom-fee',
      queryParameters: {
        if (membershipId != null) 'member_membership_id': membershipId,
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchCustomFeeAuditLogs({
    int? branchId,
    int? memberId,
  }) async {
    final response = await _apiClient.get(
      '/gym/custom-fees/audit-logs',
      queryParameters: {
        'per_page': 100,
        if (branchId != null) 'branch_id': branchId,
        if (memberId != null) 'member_id': memberId,
      },
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchNotificationPreferences() async {
    final response = await _apiClient.get('/notification-preferences');
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> updateNotificationPreferences(
    List<Map<String, dynamic>> preferences,
  ) async {
    final response = await _apiClient.put(
      '/notification-preferences',
      data: {
        'preferences': preferences.map((item) {
          final isEnabled = item['is_enabled'] == true;
          final rawChannels = item['channels'] as Map?;
          return {
            'notification_type': item['notification_type'],
            'gym_id': item['gym_id'],
            'branch_id': item['branch_id'],
            'is_enabled': isEnabled,
            'channels': {
              'in_app': isEnabled && (rawChannels?['in_app'] != false),
              'whatsapp': isEnabled && (rawChannels?['whatsapp'] != false),
            },
          };
        }).toList(),
      },
    );

    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchNotifications({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) {
    return fetchCollection(
      '/notifications',
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  Future<void> markNotificationRead(int notificationId) =>
      _apiClient.post('/notifications/$notificationId/read');

  Future<void> markNotificationUnread(int notificationId) =>
      _apiClient.post('/notifications/$notificationId/unread');

  Future<void> markAllNotificationsRead({int? gymId, int? branchId}) =>
      _apiClient.post(
        '/notifications/read-all',
        data: {
          if (gymId != null) 'gym_id': gymId,
          if (branchId != null) 'branch_id': branchId,
        },
      );

  Future<Map<String, dynamic>> fetchGymProfile() async {
    final response = await _apiClient.get('/gym/profile');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchGymPublicListingSettings() async {
    final response = await _apiClient.get('/gym/public-listing-settings');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updateGymProfile(Map<String, dynamic> payload) =>
      _apiClient.put('/gym/profile', data: payload);
  Future<Map<String, dynamic>> updateGymPublicListingSettings(
    Map<String, dynamic> payload,
  ) => _apiClient.put('/gym/public-listing-settings', data: payload);
  Future<Map<String, dynamic>> fetchGymReport(
    String reportKey, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final path = switch (reportKey) {
      'revenue' => '/gym/reports/revenue',
      'dues' => '/gym/reports/dues',
      'memberships' => '/gym/reports/memberships',
      'attendance' => '/gym/reports/attendance',
      'trainers' => '/gym/reports/trainers',
      'custom-fees' => '/gym/reports/custom-fees',
      'leads' => '/gym/reports/leads',
      'inactive-members' => '/gym/reports/inactive-members',
      'branch-comparison' => '/gym/reports/branch-comparison',
      _ => '/gym/reports',
    };
    final response = await _apiClient.get(
      path,
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchGymSettings() async {
    final response = await _apiClient.get('/gym/settings');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchPlatformSettings() async {
    final response = await _apiClient.get('/platform-admin/settings');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updatePlatformSettings(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put(
      '/platform-admin/settings',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updateGymSettings(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.put('/gym/settings', data: payload);
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymAuditLogs({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) {
    return fetchCollection(
      '/gym/audit-logs',
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  Future<void> createBranch(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/branches', data: payload);
  Future<Map<String, dynamic>> fetchBranchDetail(int branchId) async {
    final response = await _apiClient.get('/gym/branches/$branchId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> updateBranch(int branchId, Map<String, dynamic> payload) =>
      _apiClient.put('/gym/branches/$branchId', data: payload);

  Future<void> toggleBranchStatus(int branchId) =>
      _apiClient.post('/gym/branches/$branchId/toggle-status');

  Future<void> deleteBranch(int branchId) =>
      _apiClient.delete('/gym/branches/$branchId');
  Future<Map<String, dynamic>> fetchStaffDetail(int staffId) async {
    final response = await _apiClient.get('/gym/staff/$staffId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> createStaff(
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) {
    if (profilePhotoBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return _apiClient.post(
        '/gym/staff',
        data: _buildMultipartForm(
          payload,
          files: {
            'profile_photo': MultipartFile.fromBytes(
              profilePhotoBytes,
              filename: 'staff_$stamp.jpg',
            ),
          },
        ),
      );
    }
    return _apiClient.post('/gym/staff', data: payload);
  }

  Future<void> updateStaff(
    int staffId,
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) {
    if (profilePhotoBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return _apiClient.post(
        '/gym/staff/$staffId',
        data: _buildMultipartForm(
          payload,
          methodOverride: 'PUT',
          files: {
            'profile_photo': MultipartFile.fromBytes(
              profilePhotoBytes,
              filename: 'staff_${staffId}_$stamp.jpg',
            ),
          },
        ),
      );
    }
    return _apiClient.put('/gym/staff/$staffId', data: payload);
  }

  Future<void> activateStaff(int staffId) =>
      _apiClient.post('/gym/staff/$staffId/activate');

  Future<void> deactivateStaff(int staffId) =>
      _apiClient.post('/gym/staff/$staffId/deactivate');

  Future<void> deleteStaff(int staffId) =>
      _apiClient.delete('/gym/staff/$staffId');

  Future<void> createTrainer(
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) {
    if (profilePhotoBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return _apiClient.post(
        '/gym/trainers',
        data: _buildMultipartForm(
          payload,
          files: {
            'profile_photo': MultipartFile.fromBytes(
              profilePhotoBytes,
              filename: 'trainer_$stamp.jpg',
            ),
          },
        ),
      );
    }
    return _apiClient.post('/gym/trainers', data: payload);
  }

  Future<Map<String, dynamic>> fetchTrainerDetail(int trainerId) async {
    final response = await _apiClient.get('/gym/trainers/$trainerId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> createMember(
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) {
    if (profilePhotoBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return _apiClient.post(
        '/gym/members',
        data: _buildMultipartForm(
          payload,
          files: {
            'profile_photo': MultipartFile.fromBytes(
              profilePhotoBytes,
              filename: 'member_$stamp.jpg',
            ),
          },
        ),
      );
    }
    return _apiClient.post('/gym/members', data: payload);
  }

  Future<void> updateTrainer(
    int trainerId,
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) {
    if (profilePhotoBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return _apiClient.post(
        '/gym/trainers/$trainerId',
        data: _buildMultipartForm(
          payload,
          methodOverride: 'PUT',
          files: {
            'profile_photo': MultipartFile.fromBytes(
              profilePhotoBytes,
              filename: 'trainer_${trainerId}_$stamp.jpg',
            ),
          },
        ),
      );
    }
    return _apiClient.put('/gym/trainers/$trainerId', data: payload);
  }

  Future<void> activateTrainer(int trainerId) =>
      _apiClient.post('/gym/trainers/$trainerId/activate');

  Future<void> deactivateTrainer(int trainerId) =>
      _apiClient.post('/gym/trainers/$trainerId/deactivate');

  Future<void> assignTrainerMembers(int trainerId, List<int> memberIds) =>
      _apiClient.post(
        '/gym/trainers/$trainerId/assign-members',
        data: {'member_ids': memberIds},
      );

  Future<void> deleteTrainer(int trainerId) =>
      _apiClient.delete('/gym/trainers/$trainerId');

  Future<void> updateMember(
    int memberId,
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) {
    if (profilePhotoBytes != null) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return _apiClient.post(
        '/gym/members/$memberId',
        data: _buildMultipartForm(
          payload,
          methodOverride: 'PUT',
          files: {
            'profile_photo': MultipartFile.fromBytes(
              profilePhotoBytes,
              filename: 'member_${memberId}_$stamp.jpg',
            ),
          },
        ),
      );
    }
    return _apiClient.put('/gym/members/$memberId', data: payload);
  }
  Future<void> createMembershipPlan(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/membership-plans', data: payload);
  Future<void> updateMembershipPlan(int planId, Map<String, dynamic> payload) =>
      _apiClient.put('/gym/membership-plans/$planId', data: payload);
  Future<void> activateMembershipPlan(int planId) =>
      _apiClient.post('/gym/membership-plans/$planId/activate');
  Future<void> deactivateMembershipPlan(int planId) =>
      _apiClient.post('/gym/membership-plans/$planId/deactivate');
  Future<void> assignMembership(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/member-memberships', data: payload);
  Future<void> assignMembershipForMember(
    int memberId,
    Map<String, dynamic> payload,
  ) => _apiClient.post(
    '/gym/members/$memberId/assign-membership',
    data: payload,
  );
  Future<void> renewMembership(
    int membershipId,
    Map<String, dynamic> payload,
  ) => _apiClient.post('/gym/memberships/$membershipId/renew', data: payload);
  Future<void> freezeMembership(int membershipId, {String? notes}) =>
      _apiClient.post(
        '/gym/memberships/$membershipId/freeze',
        data: {
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        },
      );
  Future<void> extendMembership(
    int membershipId,
    Map<String, dynamic> payload,
  ) => _apiClient.post('/gym/memberships/$membershipId/extend', data: payload);
  Future<void> cancelMembership(int membershipId, {String? notes}) =>
      _apiClient.post(
        '/gym/memberships/$membershipId/cancel',
        data: {
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        },
      );
  Future<void> updateCustomFee(
    int membershipId,
    Map<String, dynamic> payload,
  ) => _apiClient.post(
    '/gym/member-memberships/$membershipId/custom-fee',
    data: payload,
  );
  Future<void> updateMemberCustomFee(
    int memberId,
    Map<String, dynamic> payload,
  ) => _apiClient.post('/gym/members/$memberId/custom-fee', data: payload);
  Future<void> collectPayment(int membershipId, Map<String, dynamic> payload) =>
      _apiClient.post(
        '/gym/member-memberships/$membershipId/payments',
        data: payload,
      );

  Future<void> collectGymPayment(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/payments', data: payload);

  Future<void> reversePayment(int paymentId, {required String reason}) =>
      _apiClient.post(
        '/gym/payments/$paymentId/reverse',
        data: {'reason': reason},
      );

  Future<void> createGymLedgerEntry(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/payments/ledger-entries', data: payload);

  Future<void> reverseGymLedgerEntry(int entryId, {required String reason}) =>
      _apiClient.post(
        '/gym/payments/ledger-entries/$entryId/reverse',
        data: {'reason': reason},
      );

  Future<Uint8List> fetchPaymentInvoice(int paymentId) =>
      _apiClient.getBytes('/gym/payments/$paymentId/invoice');

  Future<Uint8List> exportGymReport(
    String type, {
    Map<String, dynamic>? filters,
  }) => _apiClient.getBytes(
    '/gym/reports/export/$type',
    queryParameters: filters,
  );

  Future<Map<String, dynamic>> fetchGymPaymentReports({
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _apiClient.get(
      '/gym/payments/reports',
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Uint8List> exportGymAuditLogs({Map<String, dynamic>? filters}) =>
      _apiClient.getBytes('/gym/audit-logs/export', queryParameters: filters);
  Future<void> manualAttendance(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/attendance/manual', data: payload);
  Future<void> biometricAttendance(Map<String, dynamic> payload) =>
      _apiClient.post('/gym/attendance/biometric-scan', data: payload);
  Future<void> publishAnnouncement(String role, Map<String, dynamic> payload) {
    final path = role == 'platform_admin'
        ? '/platform-admin/announcements'
        : '/gym/announcements';
    return _apiClient.post(path, data: payload);
  }

  Future<void> deleteAnnouncement(String role, int announcementId) {
    final path = role == 'platform_admin'
        ? '/platform-admin/announcements/$announcementId'
        : '/gym/announcements/$announcementId';
    return _apiClient.delete(path);
  }

  String _communicationBase(String role) => role == 'platform_admin'
      ? '/platform-admin/communications'
      : '/gym/communications';

  Future<Map<String, dynamic>> fetchWhatsAppConnection(String role) async {
    final response = await _apiClient.get(
      '${_communicationBase(role)}/whatsapp',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchCommunicationCampaigns(
    String role,
  ) async {
    final response = await _apiClient.get(
      '${_communicationBase(role)}/campaigns',
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchCommunicationAutomations(
    String role,
  ) async {
    final response = await _apiClient.get(
      '${_communicationBase(role)}/automations',
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchCommunicationNotificationTypes(
    String role,
  ) async {
    final response = await _apiClient.get(
      '${_communicationBase(role)}/notification-types',
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchWhatsAppInbox(String role) async {
    try {
      final response = await _apiClient.get(
        '${_communicationBase(role)}/whatsapp/inbox',
      );
      return (response['data'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        return const [];
      }
      rethrow;
    }
  }

  Future<Uri> createWhatsAppOnboardingSession(String role) async {
    final response = await _apiClient.post(
      '${_communicationBase(role)}/whatsapp/onboarding-session',
    );
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const {},
    );
    return Uri.parse(data['url'] as String);
  }

  Future<void> syncWhatsAppTemplates(String role) =>
      _apiClient.post('${_communicationBase(role)}/whatsapp/sync-templates');

  Future<void> createWhatsAppTemplate(
    String role,
    Map<String, dynamic> payload,
  ) => _apiClient.post(
    '${_communicationBase(role)}/whatsapp/templates',
    data: payload,
  );

  Future<void> updateWhatsAppTemplate(
    String role,
    int templateId,
    Map<String, dynamic> payload,
  ) => _apiClient.put(
    '${_communicationBase(role)}/whatsapp/templates/$templateId',
    data: payload,
  );

  Future<void> disconnectWhatsApp(String role) =>
      _apiClient.delete('${_communicationBase(role)}/whatsapp');

  Future<Map<String, dynamic>> createCommunicationCampaign(
    String role,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '${_communicationBase(role)}/campaigns',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> sendCommunicationCampaign(String role, int campaignId) =>
      _apiClient.post('${_communicationBase(role)}/campaigns/$campaignId/send');

  Future<Map<String, dynamic>> previewCommunicationCampaign(
    String role,
    int campaignId,
  ) async {
    final response = await _apiClient.get(
      '${_communicationBase(role)}/campaigns/$campaignId/preview',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> saveCommunicationAutomation(
    String role,
    Map<String, dynamic> payload,
  ) => _apiClient.put('${_communicationBase(role)}/automations', data: payload);

  Future<Map<String, dynamic>> fetchWhatsAppConversation(
    String role,
    int conversationId,
  ) async {
    final response = await _apiClient.get(
      '${_communicationBase(role)}/whatsapp/inbox/$conversationId',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<void> replyToWhatsAppConversation(
    String role,
    int conversationId, {
    String? body,
    int? templateId,
    List<String>? templateParameters,
  }) => _apiClient.post(
    '${_communicationBase(role)}/whatsapp/inbox/$conversationId/reply',
    data: {
      if (body != null && body.trim().isNotEmpty) 'body': body.trim(),
      if (templateId != null) 'whatsapp_template_id': templateId,
      if (templateId != null)
        'template_parameters': templateParameters ?? <dynamic>[],
    },
  );

  Future<void> cancelCommunicationCampaign(String role, int campaignId) =>
      _apiClient.post(
        '${_communicationBase(role)}/campaigns/$campaignId/cancel',
      );

  // --- Parity Additions: Catalogs, Self-Enrollment, Compensation, Imports, Attendance & Events ---

  /// Uploads gym logo, cover and gallery images. The profile endpoint requires
  /// `name` and `city`, so the current values are resent unchanged.
  Future<Map<String, dynamic>> uploadGymProfileMedia({
    required String name,
    required String city,
    Uint8List? logoBytes,
    Uint8List? coverBytes,
    List<Uint8List> galleryBytes = const [],
    bool removeLogo = false,
    bool removeCover = false,
    List<int> removeGalleryPhotoIds = const [],
  }) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final form = FormData();
    form.fields
      ..add(const MapEntry('_method', 'PUT'))
      ..add(MapEntry('name', name))
      ..add(MapEntry('city', city));
    if (removeLogo) form.fields.add(const MapEntry('remove_logo', '1'));
    if (removeCover) form.fields.add(const MapEntry('remove_cover_image', '1'));
    for (final id in removeGalleryPhotoIds) {
      form.fields.add(MapEntry('remove_gallery_photo_ids[]', '$id'));
    }
    if (logoBytes != null) {
      form.files.add(
        MapEntry(
          'logo',
          MultipartFile.fromBytes(logoBytes, filename: 'logo_$stamp.jpg'),
        ),
      );
    }
    if (coverBytes != null) {
      form.files.add(
        MapEntry(
          'cover_image',
          MultipartFile.fromBytes(coverBytes, filename: 'cover_$stamp.jpg'),
        ),
      );
    }
    for (var i = 0; i < galleryBytes.length; i++) {
      form.files.add(
        MapEntry(
          'gallery_images[]',
          MultipartFile.fromBytes(
            galleryBytes[i],
            filename: 'gallery_${stamp}_$i.jpg',
          ),
        ),
      );
    }
    final response = await _apiClient.post('/gym/profile', data: form);
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  /// Uploads or removes branch gallery photos via the branch update endpoint.
  Future<Map<String, dynamic>> uploadBranchPhotos({
    required int branchId,
    required Map<String, dynamic> branch,
    List<Uint8List> galleryBytes = const [],
    List<int> removePhotoIndexes = const [],
  }) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final form = FormData();
    form.fields
      ..add(const MapEntry('_method', 'PUT'))
      ..add(MapEntry('name', branch['name']?.toString() ?? 'Branch'));
    final address = branch['address'] ?? branch['address_line'];
    if (address != null && address.toString().trim().isNotEmpty) {
      form.fields.add(MapEntry('address', address.toString().trim()));
    }
    for (final key in ['city', 'state', 'country', 'pincode', 'timezone']) {
      final value = branch[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        form.fields.add(MapEntry(key, value.toString()));
      }
    }
    final isActive = branch['is_active'] ?? (branch['status'] != 'inactive');
    form.fields.add(MapEntry('is_active', isActive == true ? '1' : '0'));
    for (final index in removePhotoIndexes) {
      form.fields.add(MapEntry('remove_photo_indexes[]', '$index'));
    }
    for (var i = 0; i < galleryBytes.length; i++) {
      form.files.add(
        MapEntry(
          'gallery_images[]',
          MultipartFile.fromBytes(
            galleryBytes[i],
            filename: 'branch_${branchId}_${stamp}_$i.jpg',
          ),
        ),
      );
    }
    final response = await _apiClient.post('/gym/branches/$branchId', data: form);
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchGymFacilities() async {
    final response = await _apiClient.get('/gym/facilities');
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchGymCities() async {
    final response = await _apiClient.get('/gym/cities');
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> fetchSelfEnrollment({int? branchId}) async {
    final response = await _apiClient.get(
      '/gym/self-enrollment',
      queryParameters: {'branch_id': branchId},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> toggleSelfEnrollmentLink(int linkId) async {
    final response = await _apiClient.post(
      '/gym/self-enrollment/$linkId/toggle',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> rotateSelfEnrollmentLink(int linkId) async {
    final response = await _apiClient.post(
      '/gym/self-enrollment/$linkId/rotate',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Uint8List> fetchSelfEnrollmentQrSvgBytes(
    int linkId, {
    bool download = false,
  }) => _apiClient.getBytes(
    '/gym/self-enrollment/$linkId/qr.svg',
    queryParameters: {if (download) 'download': 1},
  );

  Future<Map<String, dynamic>> fetchCompensation({
    String? month,
    int? branchId,
  }) async {
    final response = await _apiClient.get(
      '/gym/compensation',
      queryParameters: {
        if (month != null && month.trim().isNotEmpty) 'month': month.trim(),
        'branch_id': branchId,
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> fetchCommissionRecipients({
    int? branchId,
  }) async {
    final response = await _apiClient.get(
      '/gym/compensation/recipients',
      queryParameters: {'branch_id': branchId},
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> saveCompensationProfile(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/compensation/profiles',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> generatePayrollStatements(String month) async {
    final response = await _apiClient.post(
      '/gym/compensation/generate',
      data: {'month': month},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchPayrollStatementDetail(
    int statementId,
  ) async {
    final response = await _apiClient.get(
      '/gym/compensation/statements/$statementId',
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> payPayrollStatement(
    int statementId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/compensation/statements/$statementId/pay',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updateMembershipCommissions(
    int membershipId,
    List<Map<String, dynamic>> commissions,
  ) async {
    final response = await _apiClient.put(
      '/gym/member-memberships/$membershipId/commissions',
      data: {'commissions': commissions},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchGymLedgerEntriesWithMeta({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _apiClient.get(
      '/gym/payments/ledger-entries',
      queryParameters: {'page': page, 'per_page': perPage, ...?queryParameters},
    );
    final items = (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final meta = Map<String, dynamic>.from(
      response['meta'] as Map? ?? const {},
    );
    final pagination = Map<String, dynamic>.from(
      meta['pagination'] as Map? ?? const {},
    );
    final summary = Map<String, dynamic>.from(
      meta['summary'] as Map? ?? const {},
    );
    return {
      'page': PaginatedResponse<Map<String, dynamic>>(
        items: items,
        currentPage: _paginationInt(pagination['current_page']) ?? page,
        lastPage: _paginationInt(pagination['last_page']) ?? page,
        total: _paginationInt(pagination['total']) ?? items.length,
      ),
      'summary': summary,
    };
  }

  Future<Uint8List> exportGymLedgerEntries({Map<String, dynamic>? filters}) =>
      _apiClient.getBytes(
        '/gym/payments/ledger-entries/export',
        queryParameters: filters,
      );

  Future<List<Map<String, dynamic>>> searchEligibleUsers({
    required String targetType,
    required String query,
  }) async {
    final path = switch (targetType) {
      'staff' => '/gym/staff/eligible-users',
      'trainer' => '/gym/trainers/eligible-users',
      _ => '/gym/members/eligible-users',
    };
    final response = await _apiClient.get(
      path,
      queryParameters: {'q': query.trim()},
    );
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> fetchTrainerDetailWithMeta(int trainerId) async {
    final response = await _apiClient.get('/gym/trainers/$trainerId');
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const {},
    );
    final meta = Map<String, dynamic>.from(
      response['meta'] as Map? ?? const {},
    );
    return {
      ...data,
      if (meta['performance_snapshot'] is Map)
        'performance_snapshot': Map<String, dynamic>.from(
          meta['performance_snapshot'] as Map,
        ),
      if (meta['activity_timeline'] is List)
        'activity_timeline': (meta['activity_timeline'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      if (meta['assigned_members'] is List)
        'assigned_members': (meta['assigned_members'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      if (meta['assigned_members_count'] != null)
        'assigned_members_count':
            _paginationInt(meta['assigned_members_count']),
    };
  }

  Future<Uint8List> exportGymMembersCsv({Map<String, dynamic>? filters}) =>
      _apiClient.getBytes('/gym/members/export', queryParameters: filters);

  Future<Map<String, dynamic>> previewMemberCsvImport({
    required String csvText,
  }) async {
    final response = await _apiClient.post(
      '/gym/members/import/preview',
      data: {'csv_text': csvText},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> confirmMemberCsvImport({
    required String previewToken,
  }) async {
    final response = await _apiClient.post(
      '/gym/members/import',
      data: {'preview_token': previewToken},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchGymAttendanceTodayOverview({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _apiClient.get(
      '/gym/attendance/today',
      queryParameters: {'page': page, 'per_page': perPage, ...?queryParameters},
    );
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const {},
    );
    final items = (data['items'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final meta = Map<String, dynamic>.from(
      response['meta'] as Map? ?? const {},
    );
    final pagination = Map<String, dynamic>.from(
      meta['pagination'] as Map? ?? const {},
    );
    final currentPresence = (meta['current_presence'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    return {
      'page': PaginatedResponse<Map<String, dynamic>>(
        items: items,
        currentPage: _paginationInt(pagination['current_page']) ?? page,
        lastPage: _paginationInt(pagination['last_page']) ?? page,
        total: _paginationInt(pagination['total']) ?? items.length,
      ),
      'current_presence': currentPresence,
      'pending_corrections_count':
          _paginationInt(meta['pending_corrections_count']) ?? 0,
    };
  }

  Future<void> checkoutAttendanceVisit(int attendanceLogId) =>
      _apiClient.post('/gym/attendance/$attendanceLogId/checkout');

  Future<PaginatedResponse<Map<String, dynamic>>> fetchAttendanceCorrections({
    int page = 1,
    int perPage = 20,
    String? status,
    int? branchId,
  }) => fetchCollection(
    '/gym/attendance/corrections',
    page: page,
    perPage: perPage,
    queryParameters: {
      if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      'branch_id': branchId,
    },
  );

  Future<Map<String, dynamic>> createAttendanceCorrection(
    Map<String, dynamic> payload,
  ) async {
    final response = await _apiClient.post(
      '/gym/attendance/corrections',
      data: payload,
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> approveAttendanceCorrection(
    int correctionId, {
    String? notes,
  }) async {
    final response = await _apiClient.post(
      '/gym/attendance/corrections/$correctionId/approve',
      data: {
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> rejectAttendanceCorrection(
    int correctionId, {
    String? notes,
  }) async {
    final response = await _apiClient.post(
      '/gym/attendance/corrections/$correctionId/reject',
      data: {
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> resolveBiometricDeviceEvent(
    int eventId, {
    required int memberId,
  }) async {
    final response = await _apiClient.post(
      '/gym/biometric-events/$eventId/resolve',
      data: {'member_id': memberId},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> fetchGymEventsWithMeta({
    int page = 1,
    Map<String, dynamic>? filters,
  }) async {
    final response = await _apiClient.get(
      '/gym/events',
      queryParameters: {'page': page, 'per_page': 20, ...?filters},
    );
    final items = (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final meta = Map<String, dynamic>.from(
      response['meta'] as Map? ?? const {},
    );
    final pagination = Map<String, dynamic>.from(
      meta['pagination'] as Map? ?? const {},
    );
    final hosts = (meta['hosts'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final summary = Map<String, dynamic>.from(
      meta['summary'] as Map? ?? const {},
    );
    return {
      'page': PaginatedResponse<Map<String, dynamic>>(
        items: items,
        currentPage: _paginationInt(pagination['current_page']) ?? page,
        lastPage: _paginationInt(pagination['last_page']) ?? page,
        total: _paginationInt(pagination['total']) ?? items.length,
      ),
      'hosts': hosts,
      'summary': summary,
    };
  }

  Future<Map<String, dynamic>> fetchGymEventDetail(int eventId) async {
    final response = await _apiClient.get('/gym/events/$eventId');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Uint8List> fetchGymEventQrSvgBytes(
    int eventId, {
    bool download = false,
  }) => _apiClient.getBytes(
    '/gym/events/$eventId/qr.svg',
    queryParameters: {if (download) 'download': 1},
  );

  Future<ScheduledRemindersPage> fetchScheduledReminders({
    int page = 1,
    int perPage = 20,
    String? status,
    String? type,
    String? search,
  }) async {
    final response = await _apiClient.get(
      '/gym/scheduled-reminders',
      queryParameters: {
        'page': page,
        'per_page': perPage,
        if (status != null && status.isNotEmpty) 'status': status,
        if (type != null && type.isNotEmpty) 'type': type,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    final items = (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final meta = Map<String, dynamic>.from(response['meta'] as Map? ?? const {});
    final pagination = Map<String, dynamic>.from(
      meta['pagination'] as Map? ?? const {},
    );
    final summary = Map<String, dynamic>.from(
      meta['summary'] as Map? ?? const {},
    );
    final rawTypes = summary['types'] as Map? ?? const {};
    final types = <String, String>{
      for (final entry in rawTypes.entries)
        if (entry.key != null && entry.value != null)
          entry.key.toString(): entry.value.toString(),
    };
    return ScheduledRemindersPage(
      items: items,
      currentPage: _paginationInt(pagination['current_page']) ?? page,
      lastPage: _paginationInt(pagination['last_page']) ?? page,
      total: _paginationInt(pagination['total']) ?? items.length,
      pendingCount: _paginationInt(summary['pending_count']),
      sentCount: _paginationInt(summary['sent_count']),
      types: types,
    );
  }

  Future<int> runReminderEngine(Map<String, dynamic> payload) async {
    final response = await _apiClient.post(
      '/gym/scheduled-reminders/run-due',
      data: payload,
    );
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const {},
    );
    return _paginationInt(data['processed_count']) ?? 0;
  }

  Future<void> updatePlatformGymApproval(
    int gymId,
    Map<String, dynamic> payload,
  ) => _apiClient.patch('/platform-admin/gyms/$gymId/approval', data: payload);

  Future<void> updatePlatformGymStatus(
    int gymId,
    Map<String, dynamic> payload,
  ) => _apiClient.patch('/platform-admin/gyms/$gymId/status', data: payload);

  Future<void> updatePlatformGymVerification(
    int gymId,
    Map<String, dynamic> payload,
  ) => _apiClient.patch(
    '/platform-admin/gyms/$gymId/verification',
    data: payload,
  );

  Future<void> updatePlatformGymListingFlags(
    int gymId,
    Map<String, dynamic> payload,
  ) => _apiClient.patch(
    '/platform-admin/gyms/$gymId/listing-flags',
    data: payload,
  );

  Future<void> approvePlatformGym(int gymId, {String? approvalNotes}) =>
      _apiClient.post(
        '/platform-admin/gyms/$gymId/approve',
        data: {
          if (approvalNotes != null && approvalNotes.trim().isNotEmpty)
            'approval_notes': approvalNotes.trim(),
        },
      );

  Future<void> rejectPlatformGym(int gymId, {String? approvalNotes}) =>
      _apiClient.post(
        '/platform-admin/gyms/$gymId/reject',
        data: {
          if (approvalNotes != null && approvalNotes.trim().isNotEmpty)
            'approval_notes': approvalNotes.trim(),
        },
      );

  Future<void> activatePlatformGym(int gymId) =>
      _apiClient.post('/platform-admin/gyms/$gymId/activate');

  Future<void> deactivatePlatformGym(int gymId) =>
      _apiClient.post('/platform-admin/gyms/$gymId/deactivate');

  Future<void> verifyPlatformGym(int gymId) =>
      _apiClient.post('/platform-admin/gyms/$gymId/verify');

  Future<void> featurePlatformGym(int gymId) =>
      _apiClient.post('/platform-admin/gyms/$gymId/feature');

  Future<void> promotePlatformGym(int gymId) =>
      _apiClient.post('/platform-admin/gyms/$gymId/promote');

  Future<Map<String, dynamic>> fetchPrivacyConsents() async {
    final response = await _apiClient.get('/public/privacy/consents');
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> grantPrivacyConsent(String purpose) async {
    final response = await _apiClient.post(
      '/public/privacy/consents',
      data: {'purpose': purpose},
    );
    return Map<String, dynamic>.from(response['data'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> withdrawPrivacyConsent(String purpose) async {
    await _apiClient.delete('/public/privacy/consents/$purpose');
    return fetchPrivacyConsents();
  }

  Future<List<Map<String, dynamic>>> fetchMyPrivacyRequests() async {
    final response = await _apiClient.get('/public/privacy/requests');
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> submitMyPrivacyRequest(String type, String? details) async {
    await _apiClient.post(
      '/public/privacy/requests',
      data: {
        'type': type,
        if (details != null && details.trim().isNotEmpty)
          'details': details.trim(),
      },
    );
  }
}
