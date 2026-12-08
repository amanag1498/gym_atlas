import 'package:dio/dio.dart';

import '../../core/api_client.dart';
import '../smart_attendance/smart_attendance_check_in_client.dart';
import '../smart_attendance/smart_attendance_detection.dart';

class MemberRepository implements SmartAttendanceCheckInClient {
  MemberRepository(this._client);

  final MemberApiClient _client;

  Future<Map<String, dynamic>> fetchContext() async =>
      _client.get('/member/context');
  Future<Map<String, dynamic>> fetchRewards() async =>
      _client.get('/member/rewards');
  Future<Map<String, dynamic>> fetchRewardEvents({
    int page = 1,
    int perPage = 20,
  }) async => _client.get(
    '/member/rewards/events',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> applyReferralCode(String code) =>
      _client.post('/member/referral/apply', data: {'code': code});
  Future<Map<String, dynamic>> claimRewardPerk(int perkId) =>
      _client.post('/member/rewards/perks/$perkId/claim');
  Future<Map<String, dynamic>> updateRewardProfile({
    required bool leaderboardVisible,
    String? displayName,
  }) => _client.put(
    '/member/rewards/profile',
    data: {
      'leaderboard_visible': leaderboardVisible,
      'display_name': displayName,
    },
  );
  Future<Map<String, dynamic>> fetchEvents({int page = 1, int perPage = 100}) =>
      _client.get(
        '/member/events',
        queryParameters: {'page': page, 'per_page': perPage},
      );
  Future<Map<String, dynamic>> fetchEvent(int eventId) =>
      _client.get('/member/events/$eventId');
  Future<Map<String, dynamic>> fetchPublicEvent(
    String publicToken, {
    String? manageToken,
  }) => _client.get(
    '/member/events/public/${Uri.encodeComponent(publicToken)}',
    queryParameters: manageToken == null ? null : {'manage_token': manageToken},
  );
  Future<Map<String, dynamic>> fetchEventBookings({
    int page = 1,
    int perPage = 100,
  }) => _client.get(
    '/member/events/bookings',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> bookEvent(int eventId, {String? phone}) =>
      _client.post(
        '/member/events/$eventId/book',
        data: phone == null ? null : {'phone': phone},
      );
  Future<Map<String, dynamic>> bookPublicEvent(
    String publicToken, {
    String? phone,
  }) => _client.post(
    '/member/events/public/${Uri.encodeComponent(publicToken)}/book',
    data: phone == null ? null : {'phone': phone},
  );
  Future<Map<String, dynamic>> claimEventBooking(
    int eventId,
    String manageToken,
  ) => _client.post(
    '/member/events/$eventId/claim-booking',
    data: {'manage_token': manageToken},
  );
  Future<Map<String, dynamic>> cancelEventBooking(int eventId) =>
      _client.post('/member/events/$eventId/cancel-booking');
  Future<Map<String, dynamic>> fetchAttendanceHistory({
    int page = 1,
    int perPage = 15,
  }) async => _client.get(
    '/member/attendance',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> fetchAttendanceStatus() async =>
      _client.get('/member/attendance/status');
  Future<bool> hasActiveSmartAttendanceHub() async {
    final response = await fetchAttendanceStatus();
    final data = Map<String, dynamic>.from(
      response['data'] as Map? ?? const <String, dynamic>{},
    );
    return data['enabled'] == true &&
        data['smart_attendance_available'] == true;
  }

  Future<Map<String, dynamic>> fetchBiometricAttendanceProfile() async =>
      _client.get('/member/attendance/biometric-profile');

  @override
  Future<SmartAttendanceCheckInResponse> recordSmartAttendanceCheckIn(
    SmartAttendanceDetection detection,
  ) async {
    final response = await _client.post(
      '/member/attendance/smart-check-in',
      data: {
        if (detection.hubId != null) 'hub_id': detection.hubId,
        if (detection.hubId == null) 'hub_public_id': detection.publicId,
        'protocol_version': detection.protocolVersion,
        if (detection.rssi != null) 'rssi': detection.rssi,
        'detected_at': detection.detectedAt.toIso8601String(),
        'source': detection.source,
        'metadata': {
          'transport': detection.source.contains('background')
              ? 'background_ble'
              : 'foreground_ble',
        },
      },
    );
    return SmartAttendanceCheckInResponse.fromApi(response);
  }

  @override
  Future<void> recordSmartAttendanceCheckOut({
    required int attendanceLogId,
    required DateTime lastPresenceAt,
  }) async {
    try {
      await _client.post(
        '/member/attendance/smart-check-out',
        data: {
          'attendance_log_id': attendanceLogId,
          'last_presence_at': lastPresenceAt.toIso8601String(),
        },
      );
    } on DioException catch (error) {
      // A gym admin can delete a test visit before the phone clears its secure
      // local session. Treat that missing server visit as already finalized.
      if (error.response?.statusCode != 404) rethrow;
    }
  }

  @override
  Future<bool> smartAttendanceVisitExists({
    required int attendanceLogId,
  }) async {
    try {
      await _client.get('/member/attendance/smart-session/$attendanceLogId');
      return true;
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return false;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> fetchMembership() async =>
      _client.get('/member/membership');
  Future<Map<String, dynamic>> fetchMyGym() async => _client.get('/member/gym');
  Future<Map<String, dynamic>> leaveCurrentGym() async =>
      _client.post('/member/membership/leave');
  Future<Map<String, dynamic>> fetchMemberTrainer() async =>
      _client.get('/member/trainer');
  Future<Map<String, dynamic>> removeGymTrainerAssignment() =>
      _client.delete('/member/trainer-assignment');
  Future<Map<String, dynamic>> fetchIndependentTrainerInvitations({
    String? status,
    int page = 1,
    int perPage = 15,
  }) => _client.get(
    '/member/independent-trainer-invitations',
    queryParameters: {
      if (status != null) 'status': status,
      'page': page,
      'per_page': perPage,
    },
  );
  Future<Map<String, dynamic>> acceptIndependentTrainerInvitation(
    int invitationId,
  ) => _client.post(
    '/member/independent-trainer-invitations/$invitationId/accept',
  );
  Future<Map<String, dynamic>> rejectIndependentTrainerInvitation(
    int invitationId,
  ) => _client.post(
    '/member/independent-trainer-invitations/$invitationId/reject',
  );
  Future<Map<String, dynamic>> fetchIndependentTrainers({
    int page = 1,
    int perPage = 15,
  }) => _client.get(
    '/member/independent-trainers',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> revokeIndependentTrainerRelationship(
    int relationshipId,
  ) => _client.post('/member/independent-trainers/$relationshipId/revoke');
  Future<Map<String, dynamic>> fetchWorkoutPlans({
    int? relationshipId,
    int page = 1,
    int perPage = 15,
  }) async => _client.get(
    '/member/workout-plans',
    queryParameters: {
      'page': page,
      'per_page': perPage,
      if (relationshipId != null)
        'independent_trainer_member_relationship_id': relationshipId,
    },
  );
  Future<Map<String, dynamic>> fetchWorkoutPlan(int workoutPlanId) async =>
      _client.get('/member/workout-plans/$workoutPlanId');
  Future<Map<String, dynamic>> createWorkoutPlanShare(
    int workoutPlanId,
    Map<String, dynamic> payload,
  ) => _client.post(
    '/member/workout-plans/$workoutPlanId/shares',
    data: payload,
  );
  Future<Map<String, dynamic>> fetchWorkoutPlanShare(String token) =>
      _client.get('/member/workout-plan-shares/${Uri.encodeComponent(token)}');
  Future<Map<String, dynamic>> adoptWorkoutPlanShare(
    String token, {
    String? name,
  }) => _client.post(
    '/member/workout-plan-shares/${Uri.encodeComponent(token)}/adopt',
    data: {if (name != null && name.trim().isNotEmpty) 'name': name.trim()},
  );
  Future<Map<String, dynamic>> fetchDietPlans({
    int? relationshipId,
    int page = 1,
    int perPage = 15,
  }) => _client.get(
    '/member/diet-plans',
    queryParameters: {
      'page': page,
      'per_page': perPage,
      if (relationshipId != null)
        'independent_trainer_member_relationship_id': relationshipId,
    },
  );
  Future<Map<String, dynamic>> fetchDietTemplates({
    int page = 1,
    int perPage = 50,
  }) => _client.get(
    '/member/diet-templates',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> fetchFoodCatalog({
    int page = 1,
    int perPage = 100,
    String? search,
  }) => _client.get(
    '/member/food-catalog',
    queryParameters: {
      'page': page,
      'per_page': perPage,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    },
  );
  Future<Map<String, dynamic>> adoptDietTemplate(
    int templateId, {
    String? name,
  }) => _client.post(
    '/member/diet-templates/$templateId/adopt',
    data: {if (name != null && name.trim().isNotEmpty) 'name': name.trim()},
  );
  Future<Map<String, dynamic>> createDietPlan(Map<String, dynamic> payload) =>
      _client.post('/member/diet-plans', data: payload);
  Future<Map<String, dynamic>> updateDietPlan(
    int planId,
    Map<String, dynamic> payload,
  ) => _client.put('/member/diet-plans/$planId', data: payload);
  Future<Map<String, dynamic>> deleteDietPlan(int planId) =>
      _client.delete('/member/diet-plans/$planId');
  Future<Map<String, dynamic>> updateDietMealLog(
    int planId,
    int mealId, {
    required bool completed,
    String? loggedFor,
  }) => _client.post(
    '/member/diet-plans/$planId/meals/$mealId/log',
    data: {
      'completed': completed,
      if (loggedFor != null) 'logged_for': loggedFor,
    },
  );
  Future<Map<String, dynamic>> fetchWorkoutBooks({
    Map<String, dynamic>? queryParameters,
  }) async =>
      _client.get('/member/workout-books', queryParameters: queryParameters);
  Future<Map<String, dynamic>> fetchRecommendedWorkoutBooks({
    Map<String, dynamic>? queryParameters,
  }) async => _client.get(
    '/member/workout-books/recommended',
    queryParameters: queryParameters,
  );
  Future<Map<String, dynamic>> fetchWorkoutExercises({
    Map<String, dynamic>? queryParameters,
  }) async => _client.get(
    '/member/workout-exercises',
    queryParameters: queryParameters,
  );
  Future<Map<String, dynamic>> fetchWorkoutExercise(
    int exerciseId, {
    int? equipmentProfileId,
  }) => _client.get(
    '/member/workout-exercises/$exerciseId',
    queryParameters: {
      if (equipmentProfileId != null)
        'equipment_profile_id': equipmentProfileId,
    },
  );
  Future<Map<String, dynamic>> favouriteWorkoutExercise(int exerciseId) =>
      _client.post('/member/workout-exercises/$exerciseId/favourite');
  Future<Map<String, dynamic>> unfavouriteWorkoutExercise(int exerciseId) =>
      _client.delete('/member/workout-exercises/$exerciseId/favourite');
  Future<Map<String, dynamic>> fetchEquipmentProfiles() =>
      _client.get('/member/equipment-profiles');
  Future<Map<String, dynamic>> saveEquipmentProfile(
    Map<String, dynamic> payload, {
    int? profileId,
  }) => profileId == null
      ? _client.post('/member/equipment-profiles', data: payload)
      : _client.put('/member/equipment-profiles/$profileId', data: payload);
  Future<Map<String, dynamic>> deleteEquipmentProfile(int profileId) =>
      _client.delete('/member/equipment-profiles/$profileId');
  Future<Map<String, dynamic>> fetchWorkoutHistory({
    int page = 1,
    int perPage = 15,
  }) async => _client.get(
    '/member/workout-history',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> previewWorkoutHistoryImport(
    Map<String, dynamic> payload,
  ) => _client.post('/member/workout-history/imports/preview', data: payload);
  Future<Map<String, dynamic>> confirmWorkoutHistoryImport(int batchId) =>
      _client.post('/member/workout-history/imports/$batchId/confirm');
  Future<Map<String, dynamic>> exportWorkoutData() =>
      _client.get('/member/workout-data/export');
  Future<Map<String, dynamic>> fetchExerciseHistory(
    int exerciseId, {
    int page = 1,
    int perPage = 15,
  }) async => _client.get(
    '/member/exercise-history/$exerciseId',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> fetchLogbookSummary() async =>
      _client.get('/member/logbook-summary');
  Future<Map<String, dynamic>> fetchPersonalRecords({
    int page = 1,
    int perPage = 15,
  }) async => _client.get(
    '/member/logbook-summary',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> fetchProgressSummary() async =>
      _client.get('/member/progress/summary');
  Future<Map<String, dynamic>> fetchWorkoutAnalytics({
    String? from,
    String? to,
    String? timezone,
  }) => _client.get(
    '/member/progress/workout-analytics',
    queryParameters: {
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (timezone != null) 'timezone': timezone,
    },
  );
  Future<Map<String, dynamic>> fetchWorkoutCalendar({
    String? from,
    String? to,
  }) => _client.get(
    '/member/workout-calendar',
    queryParameters: {if (from != null) 'from': from, if (to != null) 'to': to},
  );
  Future<Map<String, dynamic>> fetchWorkoutPreferences() =>
      _client.get('/member/workout-preferences');
  Future<Map<String, dynamic>> updateWorkoutPreferences(
    Map<String, dynamic> payload,
  ) => _client.put('/member/workout-preferences', data: payload);
  Future<Map<String, dynamic>> saveWorkoutScheduleOverride(
    Map<String, dynamic> payload,
  ) => _client.post('/member/workout-schedule-overrides', data: payload);
  Future<Map<String, dynamic>> cancelWorkoutScheduleOverride(int id) =>
      _client.delete('/member/workout-schedule-overrides/$id');
  Future<Map<String, dynamic>> syncDailySteps(Map<String, dynamic> payload) =>
      _client.post('/member/steps/sync', data: payload);
  Future<Map<String, dynamic>> fetchTodaySteps() async =>
      _client.get('/member/steps/today');
  Future<Map<String, dynamic>> fetchStepSummary({String range = '7d'}) async =>
      _client.get('/member/steps/summary', queryParameters: {'range': range});
  Future<Map<String, dynamic>> fetchWeightLogs({int page = 1}) async => _client
      .get('/member/progress/weight-logs', queryParameters: {'page': page});
  Future<Map<String, dynamic>> fetchBodyMeasurements({int page = 1}) async =>
      _client.get(
        '/member/progress/body-measurements',
        queryParameters: {'page': page},
      );
  Future<Map<String, dynamic>> fetchPhotos({int page = 1}) async =>
      _client.get('/member/progress/photos', queryParameters: {'page': page});
  Future<Map<String, dynamic>> fetchNotifications({
    int page = 1,
    int perPage = 20,
  }) async => _client.get(
    '/notifications',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> fetchChatMessages(
    int recipientId, {
    int? beforeId,
    int perPage = 80,
  }) => _client.get(
    '/chat/messages',
    queryParameters: {
      'recipient_id': recipientId,
      'per_page': perPage,
      if (beforeId != null) 'before_id': beforeId,
    },
  );
  Future<Map<String, dynamic>> fetchChatConversations({
    int page = 1,
    int perPage = 50,
  }) => _client.get(
    '/chat/conversations',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> sendChatMessage(
    int recipientId,
    String message, {
    String? clientMessageId,
  }) => _client.post(
    '/chat/messages',
    data: {
      'recipient_id': recipientId,
      'message': message,
      if (clientMessageId != null) 'client_message_id': clientMessageId,
    },
  );
  Future<Map<String, dynamic>> markChatRead(int recipientId) =>
      _client.post('/chat/read', data: {'recipient_id': recipientId});
  Future<Map<String, dynamic>> fetchChatSafety(int otherUserId) => _client.get(
    '/chat/safety',
    queryParameters: {'other_user_id': otherUserId},
  );
  Future<Map<String, dynamic>> acceptChatTerms() =>
      _client.post('/chat/safety/terms');
  Future<Map<String, dynamic>> reportChatUser(
    int userId, {
    required String reason,
    String? details,
    int? messageId,
  }) => _client.post(
    '/chat/safety/report',
    data: {
      'reported_user_id': userId,
      'reason': reason,
      if (details != null && details.isNotEmpty) 'details': details,
      if (messageId != null) 'message_id': messageId,
    },
  );
  Future<Map<String, dynamic>> blockChatUser(int userId) =>
      _client.post('/chat/safety/block', data: {'blocked_user_id': userId});
  Future<Map<String, dynamic>> unblockChatUser(int userId) =>
      _client.delete('/chat/safety/block/$userId');
  Future<Map<String, dynamic>> markNotificationRead(int notificationId) async =>
      _client.post('/notifications/$notificationId/read');
  Future<Map<String, dynamic>> markNotificationUnread(
    int notificationId,
  ) async => _client.post('/notifications/$notificationId/unread');
  Future<Map<String, dynamic>> markAllNotificationsRead() async =>
      _client.post('/notifications/read-all');
  Future<Map<String, dynamic>> fetchGymInvitations({
    String? status,
    int page = 1,
    int perPage = 15,
  }) async => _client.get(
    '/member/gym-invitations',
    queryParameters: {
      if (status != null) 'status': status,
      'page': page,
      'per_page': perPage,
    },
  );
  Future<Map<String, dynamic>> acceptGymInvitation(int invitationId) =>
      _client.post('/member/gym-invitations/$invitationId/accept');
  Future<Map<String, dynamic>> rejectGymInvitation(int invitationId) =>
      _client.post('/member/gym-invitations/$invitationId/reject');
  Future<List<Map<String, dynamic>>> fetchNotificationPreferences() async {
    final response = await _client.get('/notification-preferences');
    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> updateNotificationPreferences(
    List<Map<String, dynamic>> preferences,
  ) async {
    final response = await _client.put(
      '/notification-preferences',
      data: {
        'preferences': preferences
            .map(
              (item) => {
                'notification_type': item['notification_type'],
                'gym_id': item['gym_id'],
                'branch_id': item['branch_id'],
                'is_enabled': item['is_enabled'] == true,
                if (item['channels'] is Map)
                  'channels': Map<String, dynamic>.from(
                    item['channels'] as Map,
                  ),
              },
            )
            .toList(),
      },
    );

    return (response['data'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchWhatsAppConsents() async {
    final response = await _client.get('/member/whatsapp-consents');
    return (response['data'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> updateWhatsAppConsent({
    required int? gymId,
    required String purpose,
    required bool granted,
  }) => _client.put(
    '/member/whatsapp-consents',
    data: {'gym_id': gymId, 'purpose': purpose, 'granted': granted},
  );

  Future<Map<String, dynamic>> fetchPublicGyms({
    Map<String, dynamic>? filters,
  }) async => _client.get('/public/discovery/gyms', queryParameters: filters);
  Future<Map<String, dynamic>> fetchPublicGymDetail(
    String slug, {
    Map<String, dynamic>? filters,
  }) async =>
      _client.get('/public/discovery/gyms/$slug', queryParameters: filters);
  Future<Map<String, dynamic>> fetchSavedGyms({
    int page = 1,
    int perPage = 12,
  }) async => _client.get(
    '/member/favorite-gyms',
    queryParameters: {'page': page, 'per_page': perPage},
  );
  Future<Map<String, dynamic>> saveGym(int gymId) =>
      _client.post('/member/favorite-gyms/$gymId');
  Future<Map<String, dynamic>> removeSavedGym(int gymId) =>
      _client.delete('/member/favorite-gyms/$gymId');
  Future<Map<String, dynamic>> fetchProfile() => _client.get('/member/profile');
  Future<Map<String, dynamic>> fetchSelfEnrollmentPreview(String token) =>
      _client.get('/member/self-enrollment/$token/preview');
  Future<Map<String, dynamic>> joinGymFromSelfEnrollment(
    String token, {
    int? branchId,
    bool reuseProfile = true,
    String? phone,
    String? gender,
    String? dateOfBirth,
  }) => _client.post(
    '/member/self-enrollment/$token',
    data: {
      'branch_id': branchId,
      'reuse_profile': reuseProfile,
      'phone': phone,
      'gender': gender,
      'date_of_birth': dateOfBirth,
      'consent': true,
    },
  );
  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> payload) =>
      _client.put('/member/profile', data: payload);
  Future<Map<String, dynamic>> uploadProfilePhoto({
    required List<int> bytes,
    required String filename,
  }) => _client.post(
    '/member/profile/photo',
    data: FormData.fromMap({
      'photo': MultipartFile.fromBytes(bytes, filename: filename),
    }),
  );
  Future<Map<String, dynamic>> submitTrialRequest(
    Map<String, dynamic> payload,
  ) => _client.post('/member/trial-requests', data: payload);
  Future<Map<String, dynamic>> fetchTrialEligibility(int gymId) =>
      _client.get('/member/trial-requests/eligibility/$gymId');
  Future<Map<String, dynamic>> fetchTrialRequests({
    int page = 1,
    int perPage = 50,
  }) async {
    try {
      return await _client.get(
        '/member/trial-requests',
        queryParameters: {'page': page, 'per_page': perPage},
      );
    } on DioException catch (error) {
      // Preserve compatibility while a new app build and backend release roll
      // out independently. The screen will continue using its local cache.
      if (error.response?.statusCode == 404) {
        return const {'data': <Map<String, dynamic>>[]};
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> fetchTrialRequest(int trialRequestId) =>
      _client.get('/member/trial-requests/$trialRequestId');
  Future<Map<String, dynamic>> startWorkout(Map<String, dynamic> payload) =>
      _client.post('/member/workout-sessions/start', data: payload);
  Future<Map<String, dynamic>> createWorkoutPlan(
    Map<String, dynamic> payload,
  ) => _client.post('/member/workout-plans', data: payload);
  Future<Map<String, dynamic>> adoptWorkoutBookPlan(
    int workoutTemplateId,
    Map<String, dynamic> payload,
  ) => _client.post(
    '/member/workout-book-plans/$workoutTemplateId/adopt',
    data: payload,
  );
  Future<Map<String, dynamic>> duplicateWorkoutPlan(
    int workoutPlanId, {
    Map<String, dynamic>? payload,
  }) => _client.post(
    '/member/workout-plans/$workoutPlanId/duplicate',
    data: payload ?? const {},
  );
  Future<Map<String, dynamic>> updateWorkoutPlan(
    int workoutPlanId,
    Map<String, dynamic> payload,
  ) => _client.put('/member/workout-plans/$workoutPlanId', data: payload);
  Future<Map<String, dynamic>> deleteWorkoutPlan(int workoutPlanId) =>
      _client.delete('/member/workout-plans/$workoutPlanId');
  Future<Map<String, dynamic>> fetchWorkoutSession(int sessionId) =>
      _client.get('/member/workout-sessions/$sessionId');
  Future<Map<String, dynamic>> fetchActiveWorkoutSession() =>
      _client.get('/member/workout-sessions/active');
  Future<Map<String, dynamic>> saveWorkoutProgress(
    int sessionId,
    Map<String, dynamic> payload,
  ) => _client.put(
    '/member/workout-sessions/$sessionId/progress',
    data: payload,
  );
  Future<Map<String, dynamic>> addWorkoutExercise(
    int sessionId,
    Map<String, dynamic> payload,
  ) => _client.post(
    '/member/workout-sessions/$sessionId/exercises',
    data: payload,
  );
  Future<Map<String, dynamic>> completeWorkoutSession(
    int sessionId,
    Map<String, dynamic> payload,
  ) => _client.post(
    '/member/workout-sessions/$sessionId/complete',
    data: payload,
  );
  Future<Map<String, dynamic>> fetchWorkoutProgressionRecommendations({
    String? status,
    int perPage = 50,
  }) => _client.get(
    '/member/workout-progression-recommendations',
    queryParameters: {
      if (status != null) 'status': status,
      'per_page': perPage,
    },
  );
  Future<Map<String, dynamic>> addWeightLog(Map<String, dynamic> payload) =>
      _client.post('/member/progress/weight-logs', data: payload);
  Future<Map<String, dynamic>> addBodyMeasurement(
    Map<String, dynamic> payload,
  ) => _client.post('/member/progress/body-measurements', data: payload);
  Future<Map<String, dynamic>> addProgressPhoto(Map<String, dynamic> payload) =>
      _client.post('/member/progress/photos', data: payload);

  Future<Map<String, dynamic>> uploadProgressPhoto({
    required List<int> bytes,
    required String filename,
    required String photoType,
    required String capturedOn,
    String? notes,
    String? albumKey,
  }) => _client.post(
    '/member/progress/photos',
    data: FormData.fromMap({
      'photo': MultipartFile.fromBytes(bytes, filename: filename),
      'photo_type': photoType,
      'captured_on': capturedOn,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      if (albumKey != null && albumKey.trim().isNotEmpty)
        'album_key': albumKey.trim(),
    }),
  );
}
