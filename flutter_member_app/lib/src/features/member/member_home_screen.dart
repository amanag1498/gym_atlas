import 'package:gym_flutter_core/india_time.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/guides.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show ChatNotificationService;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/user_facing_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../core/widgets/premium_card.dart';
import '../../core/background_step_sync.dart';
import '../../core/models.dart';
import '../auth/session_controller.dart';
import 'member_logbook_screen.dart';
import 'member_assigned_trainer_screen.dart';
import 'member_assigned_workout_screen.dart';
import 'member_diet_plan_screen.dart';
import 'member_events_screen.dart';
import 'member_membership_screen.dart';
import 'member_notifications_screen.dart';
import 'member_onboarding_flow.dart';
import 'member_profile_screen.dart';
import 'member_progress_screen.dart';
import 'member_gym_details_sheet.dart';
import 'member_gym_discovery_screen.dart';
import 'member_settings_screen.dart';
import 'member_trial_requests_screen.dart';
import 'member_workout_book_screen.dart';
import 'member_repository.dart';
import 'member_rewards_screen.dart';
import 'workout_day_selection.dart';
import 'services/step_sync_service.dart';
import 'socket_service.dart';
import 'health/step_health_types.dart';
import 'widgets/gym_status_widgets.dart';
import 'widgets/step_dashboard_widget.dart';

Map<String, dynamic> _recordMap(dynamic value) {
  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }

  return const <String, dynamic>{};
}

List<Map<String, dynamic>> _coachingRecords(Map<String, dynamic> response) {
  final data = response['data'];
  if (data is List) {
    return data.whereType<Map>().map(_recordMap).toList();
  }
  final envelope = _recordMap(data);
  for (final key in const ['data', 'relationships', 'trainers']) {
    final records = envelope[key];
    if (records is List) {
      return records.whereType<Map>().map(_recordMap).toList();
    }
  }
  return const [];
}

String _realtimeScope(
  Map<String, dynamic> contextData,
  List<Map<String, dynamic>> independentTrainers,
) {
  final membership = _recordMap(contextData['current_membership']);
  final relationshipIds =
      independentTrainers
          .where((relationship) => relationship['access_active'] != false)
          .map((relationship) => relationship['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList()
        ..sort();
  return '${contextData['user_state']}|${membership['id']}|${relationshipIds.join(',')}';
}

class MemberHomeScreen extends StatefulWidget {
  const MemberHomeScreen({
    super.key,
    this.initialIndex = 0,
    this.chatLaunchVersion = 0,
    this.chatTargetTrainerId,
    this.openTrialRequestsOnLoad = false,
    this.storePreviewData,
  });

  final int initialIndex;
  final int chatLaunchVersion;
  final int? chatTargetTrainerId;
  final bool openTrialRequestsOnLoad;
  final Map<String, dynamic>? storePreviewData;

  @override
  State<MemberHomeScreen> createState() => _MemberHomeScreenState();
}

class _MemberHomeScreenState extends State<MemberHomeScreen>
    with WidgetsBindingObserver {
  MemberRepository? _repository;
  StepSyncService? _stepSyncService;
  final MemberSocketService _socketService = MemberSocketService();
  io.Socket? _socket;
  late int _index;
  int? _preferredWorkoutPlanId;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _contextData = const {};
  List<Map<String, dynamic>> _attendance = const [];
  List<Map<String, dynamic>> _plans = const [];
  List<Map<String, dynamic>> _history = const [];
  Map<String, dynamic> _progressSummary = const {};
  Map<String, dynamic> _logbookSummary = const {};
  Map<String, dynamic> _rewards = const {};
  List<Map<String, dynamic>> _notifications = const [];
  List<Map<String, dynamic>> _publicGyms = const [];
  List<Map<String, dynamic>> _independentTrainers = const [];
  int _chatEventVersion = 0;
  bool _stepSyncInFlight = false;
  String _stepPermissionStatus = 'unknown';
  bool _stepSyncLoading = false;
  StepSyncResult? _latestStepSyncResult;
  bool _initialTrialRequestsOpened = false;
  Timer? _gymStatusTimer;

  Future<Map<String, dynamic>> _safeMapRequest(
    Future<Map<String, dynamic>> Function() request, {
    required String label,
  }) async {
    try {
      return await request();
    } catch (exception) {
      debugPrint('[member-home][warn] $label failed: $exception');
      return const <String, dynamic>{'data': null};
    }
  }

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    WidgetsBinding.instance.addObserver(this);
    final previewData = widget.storePreviewData;
    if (previewData == null) {
      scheduleMicrotask(_bootstrap);
    } else {
      _applyStorePreviewData(previewData);
    }
  }

  void _applyStorePreviewData(Map<String, dynamic> previewData) {
    List<Map<String, dynamic>> records(String key) {
      return (previewData[key] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }

    _contextData = Map<String, dynamic>.from(
      previewData['context'] as Map? ?? const {},
    );
    _attendance = records('attendance');
    _plans = records('plans');
    _history = records('history');
    _progressSummary = Map<String, dynamic>.from(
      previewData['progress_summary'] as Map? ?? const {},
    );
    _logbookSummary = Map<String, dynamic>.from(
      previewData['logbook_summary'] as Map? ?? const {},
    );
    _rewards = Map<String, dynamic>.from(
      previewData['rewards'] as Map? ?? const {},
    );
    _notifications = records('notifications');
    _publicGyms = records('public_gyms');
    _independentTrainers = records('independent_trainers');
    _stepPermissionStatus = 'granted';
    _loading = false;
    _scheduleInitialTrialRequests();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureRepository();
  }

  void _ensureRepository() {
    final session = context.read<MemberSessionController>();
    _repository ??= MemberRepository(session.client);
    _stepSyncService ??= StepSyncService(repository: _repository!);
  }

  MemberRepository get _memberRepository {
    _ensureRepository();
    return _repository!;
  }

  Future<void> _bootstrap() async {
    final session = context.read<MemberSessionController>();
    await _syncStepsIfNeeded();
    await _load();
    _scheduleInitialTrialRequests();
    if (session.token != null) {
      _connectRealtime(session.token!);
    }
  }

  void _connectRealtime(String token) {
    _socket = _socketService.connect(token);
    _socket?.on('notification:new', (data) {
      if (!mounted) return;
      setState(
        () => _notifications = [
          Map<String, dynamic>.from(data as Map? ?? const {}),
          ..._notifications,
        ],
      );
    });
    _socket?.on('chat:new_message', (_) {
      if (!mounted) {
        return;
      }
      setState(() => _chatEventVersion++);
    });
  }

  Future<void> _load() async {
    final previousScope = _realtimeScope(_contextData, _independentTrainers);
    final sessionController = context.read<MemberSessionController>();
    if (sessionController.token == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final contextResponse = await _memberRepository.fetchContext();
      if (!mounted || sessionController.token == null) return;
      final freshContext = Map<String, dynamic>.from(
        contextResponse['data'] as Map? ?? const {},
      );
      final selectedGymId = (freshContext['selected_gym_id'] as num?)?.toInt();
      await sessionController.selectGymContext(selectedGymId);
      final results = await Future.wait([
        _safeMapRequest(
          _memberRepository.fetchAttendanceHistory,
          label: 'attendance history',
        ),
        _safeMapRequest(
          () => _memberRepository.fetchWorkoutPlans(perPage: 100),
          label: 'workout plans',
        ),
        _safeMapRequest(
          () => _memberRepository.fetchWorkoutHistory(perPage: 100),
          label: 'workout history',
        ),
        _safeMapRequest(
          _memberRepository.fetchLogbookSummary,
          label: 'logbook summary',
        ),
        _safeMapRequest(
          _memberRepository.fetchProgressSummary,
          label: 'progress summary',
        ),
        _safeMapRequest(
          _memberRepository.fetchNotifications,
          label: 'notifications',
        ),
        _safeMapRequest(
          _memberRepository.fetchPublicGyms,
          label: 'public gyms',
        ),
        _safeMapRequest(
          _memberRepository.fetchIndependentTrainers,
          label: 'independent trainers',
        ),
        _recordMap(freshContext['capabilities'])['rewards'] == true
            ? _safeMapRequest(_memberRepository.fetchRewards, label: 'rewards')
            : Future.value(const <String, dynamic>{'data': null}),
      ]);
      _contextData = freshContext;
      _scheduleGymStatusRefresh();
      final userData = _contextData['user'];
      if (mounted && userData is Map) {
        await sessionController.updateCurrentUser(
          MemberUser.fromJson(Map<String, dynamic>.from(userData)),
        );
      }
      _attendance = (results[0]['data'] as List<dynamic>? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _plans = (results[1]['data'] as List<dynamic>? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _history = (results[2]['data'] as List<dynamic>? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _logbookSummary = Map<String, dynamic>.from(
        results[3]['data'] as Map? ?? const {},
      );
      _progressSummary = Map<String, dynamic>.from(
        results[4]['data'] as Map? ?? const {},
      );
      _notifications = (results[5]['data'] as List<dynamic>? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _publicGyms = (results[6]['data'] as List<dynamic>? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _independentTrainers = _coachingRecords(results[7]);
      _rewards = _recordMap(results[8]['data']);
      final nextScope = _realtimeScope(_contextData, _independentTrainers);
      final token = sessionController.token;
      if (_socket != null && token != null && previousScope != nextScope) {
        _connectRealtime(token);
      }
    } catch (exception) {
      if (!mounted || sessionController.token == null) return;
      debugPrint('[member-home][error] Dashboard load failed: $exception');
      _error =
          'We could not load your dashboard. Check your connection and try again.';
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _gymStatusTimer?.cancel();
    if (widget.storePreviewData == null &&
        state == AppLifecycleState.resumed &&
        _index == 0) {
      unawaited(_handleDashboardFocus());
    }
  }

  void _scheduleGymStatusRefresh({Duration? retryAfter}) {
    _gymStatusTimer?.cancel();
    if (widget.storePreviewData != null || _index != 0) return;
    final selectedGymId = _contextData['selected_gym_id'];
    final relationships =
        (_contextData['gym_relationships'] as List? ?? const [])
            .whereType<Map>();
    final relationship = relationships.firstWhere(
      (item) => item['gym_id'] == selectedGymId,
      orElse: () => relationships.firstOrNull ?? const {},
    );
    final delay =
        retryAfter ??
        gymStatusRefreshDelay(_recordMap(relationship['operating_status']));
    if (delay != null) {
      _gymStatusTimer = Timer(delay, _refreshGymStatus);
    }
  }

  Future<void> _refreshGymStatus() async {
    if (!mounted || _index != 0 || _loading) return;
    final previous = _contextData;
    final session = context.read<MemberSessionController>();
    final token = session.token;
    if (token == null) return;
    try {
      final response = await _memberRepository.fetchContext();
      final data = _recordMap(response['data']);
      if (!mounted ||
          _index != 0 ||
          _loading ||
          session.token != token ||
          !identical(previous, _contextData) ||
          previous['selected_gym_id'] != data['selected_gym_id']) {
        return;
      }
      setState(() {
        _contextData = {
          ...previous,
          'gym_relationships': data['gym_relationships'],
        };
      });
      _scheduleGymStatusRefresh();
    } catch (_) {
      if (mounted && identical(previous, _contextData)) {
        _scheduleGymStatusRefresh(retryAfter: const Duration(minutes: 1));
      }
    }
  }

  Future<void> _handleDashboardFocus() async {
    await _syncStepsIfNeeded();
    if (mounted) {
      await _load();
    }
  }

  Future<void> _handleManualRefresh() async {
    await _syncStepsIfNeeded(force: true);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _syncStepsIfNeeded({bool force = false}) async {
    _ensureRepository();
    final session = context.read<MemberSessionController>();
    final token = session.token;
    if (!session.hasConsent('health_and_fitness_data')) {
      return;
    }
    if (_stepSyncInFlight) {
      return;
    }

    if (mounted) {
      setState(() => _stepSyncLoading = true);
    }
    _stepSyncInFlight = true;
    try {
      final result = await _stepSyncService?.syncToday(force: force);
      if (mounted && result != null) {
        setState(() {
          _stepPermissionStatus = result.snapshot.permissionStatus.name;
          _latestStepSyncResult = result;
        });
        if (!result.throttled &&
            result.snapshot.canSync &&
            _recordMap(_contextData['capabilities'])['rewards'] == true) {
          final updatedRewards = await _safeMapRequest(
            _memberRepository.fetchRewards,
            label: 'rewards',
          );
          final data = _recordMap(updatedRewards['data']);
          if (mounted && data.isNotEmpty) {
            setState(() => _rewards = data);
          }
        }
      }
      if (mounted &&
          token != null &&
          !session.busy &&
          session.token == token &&
          session.allowsBackgroundSteps &&
          result != null &&
          !result.throttled &&
          result.snapshot.canSync &&
          result.snapshot.source != 'android_sensor') {
        final backgroundAllowed =
            await _stepSyncService?.prepareBackgroundRead() ?? false;
        if (mounted &&
            !session.busy &&
            session.token == token &&
            session.allowsBackgroundSteps) {
          if (backgroundAllowed) {
            await BackgroundStepSync.start(token);
          } else {
            await BackgroundStepSync.stop();
          }
        }
      }
    } catch (exception, stackTrace) {
      debugPrint('[member-home][steps] sync failed: $exception');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _stepSyncInFlight = false;
      if (mounted) {
        setState(() => _stepSyncLoading = false);
      }
    }
  }

  Future<void> _handleStepPermissionRequest() async {
    _ensureRepository();
    final session = context.read<MemberSessionController>();
    if (!session.hasConsent('health_and_fitness_data')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Turn on Health and fitness data in Settings > Privacy & consent to use steps.',
            ),
          ),
        );
      }
      return;
    }
    if (mounted) {
      setState(() => _stepSyncLoading = true);
    }

    try {
      final snapshot = await _stepSyncService?.requestPermission();
      if (mounted && snapshot != null) {
        setState(() {
          _stepPermissionStatus = snapshot.permissionStatus.name;
        });
      }
    } catch (exception, stackTrace) {
      debugPrint('[member-home][steps] permission request failed: $exception');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      if (mounted) {
        setState(() => _stepSyncLoading = false);
      }
    }

    await _syncStepsIfNeeded(force: true);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _openNotificationsScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberNotificationsScreen(
          repository: _memberRepository,
          initialNotifications: _notifications,
          onChanged: _load,
          onOpenTrialRequests: () =>
              _openTrialRequestsScreen(initialStatusTab: true),
        ),
      ),
    );

    if (mounted) {
      await _load();
    }
  }

  void _scheduleInitialTrialRequests() {
    if (!widget.openTrialRequestsOnLoad ||
        _initialTrialRequestsOpened ||
        _loading ||
        !mounted) {
      return;
    }
    _initialTrialRequestsOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_openTrialRequestsScreen(initialStatusTab: true));
      }
    });
  }

  Future<void> _openSettingsScreen() async {
    final session = context.read<MemberSessionController>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberSettingsScreen(
          repository: _memberRepository,
          session: session,
          onOpenProfile: _openProfileScreen,
          onOpenMembership: _openMembershipScreen,
          onOpenAttendance: _openAttendanceScreen,
          onPreferencesChanged: _load,
        ),
      ),
    );

    if (mounted) {
      await _load();
    }
  }

  Future<void> _openGymSwitcher() async {
    final relationships =
        (_contextData['gym_relationships'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
    if (relationships.length < 2) {
      return;
    }

    final selectedGymId = (_contextData['selected_gym_id'] as num?)?.toInt();
    final nextGymId = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Choose gym workspace'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: relationships.map((relationship) {
                final gym = Map<String, dynamic>.from(
                  relationship['gym'] as Map? ?? const {},
                );
                final branch = Map<String, dynamic>.from(
                  relationship['branch'] as Map? ?? const {},
                );
                final trainer = Map<String, dynamic>.from(
                  relationship['assigned_trainer'] as Map? ?? const {},
                );
                final membership = Map<String, dynamic>.from(
                  relationship['membership'] as Map? ?? const {},
                );
                final gymId = (relationship['gym_id'] as num?)?.toInt();
                final selected = gymId != null && gymId == selectedGymId;
                final details = <String>[
                  if (branch['name'] != null) branch['name'].toString(),
                  if (trainer['name'] != null) 'Trainer: ${trainer['name']}',
                  if (membership['status'] != null)
                    membership['status'].toString(),
                ];

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    selected: selected,
                    selectedTileColor: AppColors.primary.withValues(alpha: .08),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: selected ? AppColors.primary : AppColors.stroke,
                      ),
                    ),
                    leading: CircleAvatar(
                      backgroundColor: AppColors.surfaceSoft,
                      child: const Icon(Icons.fitness_center_rounded),
                    ),
                    title: Text(
                      gym['name']?.toString() ?? 'Gym workspace',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(details.join(' • ')),
                    trailing: selected
                        ? const Icon(Icons.check_circle_rounded)
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: gymId == null
                        ? null
                        : () => Navigator.of(dialogContext).pop(gymId),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );

    if (nextGymId == null || nextGymId == selectedGymId || !mounted) {
      return;
    }

    await context.read<MemberSessionController>().selectGymContext(nextGymId);
    await _load();
  }

  Future<void> _openLogbookScreen() async {
    final user = context.read<MemberSessionController>().user;

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberLogbookScreen(
          repository: _memberRepository,
          memberName: user?.name ?? 'Athlete',
        ),
      ),
    );

    if (mounted) {
      await _load();
    }
  }

  Future<void> _openMembershipScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberMembershipScreen(
          repository: _memberRepository,
          onDiscoverGyms: () => setState(() => _index = 4),
          onOpenAttendance: _openAttendanceScreen,
        ),
      ),
    );
  }

  Future<void> _openGymDetailsSheet(Map<String, dynamic> relationship) async {
    final previewGymDetails = widget.storePreviewData?['gym_details'];
    await showMemberGymDetailsSheet(
      context,
      repository: _memberRepository,
      initialRelationship: relationship,
      initialData: previewGymDetails is Map
          ? Map<String, dynamic>.from(previewGymDetails)
          : null,
    );
  }

  Future<void> _openAttendanceScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) =>
            MemberAttendanceScreen(repository: _memberRepository),
      ),
    );
  }

  Future<void> _openProfileScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberProfileScreen(
          repository: _memberRepository,
          onProfileUpdated: _load,
        ),
      ),
    );
  }

  Future<void> _openTrialRequestsScreen({
    Map<String, dynamic>? initialGym,
    bool initialStatusTab = false,
  }) async {
    final user = context.read<MemberSessionController>().user;
    if (user == null) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberTrialRequestsScreen(
          repository: _memberRepository,
          currentUser: user,
          initialGym: initialGym,
          initialStatusTab: initialStatusTab,
        ),
      ),
    );

    if (mounted) {
      await _load();
    }
  }

  Future<void> _openAssignedWorkoutScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberAssignedWorkoutScreen(
          repository: _memberRepository,
          initialPlans: _plans,
          onOpenWorkoutBook: _openWorkoutBookScreen,
          onStartAssignedWorkout: (planId) {
            Navigator.of(context).pop();
            setState(() {
              _preferredWorkoutPlanId = planId;
              _index = 1;
            });
          },
        ),
      ),
    );
  }

  Future<void> _openDashboardWorkoutPreview(Map<String, dynamic> plan) async {
    var planDetail = Map<String, dynamic>.from(plan);
    final planId = (planDetail['id'] as num?)?.toInt();
    if (planId != null) {
      try {
        final response = await _memberRepository.fetchWorkoutPlan(planId);
        final detail = Map<String, dynamic>.from(
          response['data'] as Map? ?? const <String, dynamic>{},
        );
        if (detail.isNotEmpty) {
          planDetail = detail;
        }
      } catch (_) {
        // The dashboard payload remains a useful preview if refresh fails.
      }
    }

    if (!mounted) return;
    final days = (planDetail['days'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .toList();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => WorkoutBookPreviewSheet(
        title: planDetail['name']?.toString() ?? 'Workout plan',
        planDetail: planDetail,
        days: days,
        primaryLabel: 'Continue to workout',
        primaryAction: () {
          unawaited(_openAssignedWorkoutScreen());
        },
      ),
    );
  }

  Future<void> _openDietPlanScreen() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) => MemberDietPlanScreen(repository: _memberRepository),
    ),
  );

  Future<void> _openWorkoutBookScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MemberWorkoutBookScreen(
          repository: _memberRepository,
          onStartPlan: (planId) {
            Navigator.of(context).pop();
            setState(() {
              _preferredWorkoutPlanId = planId;
              _index = 1;
            });
          },
        ),
      ),
    );

    if (mounted) {
      await _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gymStatusTimer?.cancel();
    _socketService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<MemberSessionController>();
    final user = session.user;
    if (user == null) {
      return const SizedBox.shrink();
    }

    final trainerConnection = Map<String, dynamic>.from(
      _contextData['trainer_connection'] as Map? ?? const {},
    );
    final memberProfile = Map<String, dynamic>.from(
      _contextData['member_profile'] as Map? ?? const {},
    );
    final memberUser = Map<String, dynamic>.from(
      _contextData['user'] as Map? ?? const {},
    );
    final userState =
        _contextData['user_state']?.toString() ?? 'independent_user';
    final gymRelationships =
        (_contextData['gym_relationships'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
    final selectedGymId = (_contextData['selected_gym_id'] as num?)?.toInt();
    final onboardingCompleted =
        (memberProfile['member_onboarding_completed'] as bool?) ??
        (memberUser['member_onboarding_completed'] as bool?) ??
        false;
    final stepsData = _recordMap(_contextData['steps']);
    final localStepSnapshot = _latestStepSyncResult?.snapshot;
    final localStepReadAt = _latestStepSyncResult?.readAt;
    final hasServerStepData =
        stepsData.isNotEmpty &&
        (stepsData['lastSyncedAt'] != null ||
            (stepsData['today'] as num? ?? 0) > 0);
    final effectiveSteps = hasServerStepData
        ? stepsData
        : _fallbackStepsFromLocalSnapshot(
            localStepSnapshot,
            readAt: localStepReadAt,
          );
    final capabilities = _recordMap(_contextData['capabilities']);

    final pages = [
      _DashboardPage(
        userName: user.name,
        unreadNotifications: _notifications
            .where((item) => item['read_at'] == null)
            .length,
        contextData: _contextData,
        attendance: _attendance,
        plans: _plans,
        history: _history,
        progressSummary: _progressSummary,
        steps: effectiveSteps,
        stepPermissionStatus: _stepPermissionStatus,
        stepLoading: _stepSyncLoading,
        stepStatusMessage: _latestStepSyncResult?.errorMessage,
        onRefresh: _handleManualRefresh,
        onRequestStepPermission: () =>
            unawaited(_handleStepPermissionRequest()),
        onOpenNotifications: _openNotificationsScreen,
        onOpenDietPlan: _openDietPlanScreen,
        onOpenEvents: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => MemberEventsScreen(repository: _memberRepository),
          ),
        ),
        onMessageTrainer: () => setState(() => _index = 3),
        onViewMembership: _openMembershipScreen,
        onOpenProfile: _openProfileScreen,
        onOpenSettings: _openSettingsScreen,
        onOpenLogbook: _openLogbookScreen,
        onOpenWorkout: _openDashboardWorkoutPreview,
        rewards: _rewards,
        onOpenRewards: () => Navigator.of(context)
            .push<void>(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MemberRewardsScreen(repository: _memberRepository),
              ),
            )
            .then((_) => _load()),
        gymRelationships: gymRelationships,
        selectedGymId: selectedGymId,
        onSwitchGym: _openGymSwitcher,
        onOpenGymDetails: _openGymDetailsSheet,
      ),
      _WorkoutPage(
        key: ValueKey('member-workout-gym-$selectedGymId'),
        userName: user.name,
        plans: _plans,
        history: _history,
        logbookSummary: _logbookSummary,
        repository: _memberRepository,
        independentTrainers: _independentTrainers,
        workoutDaySelectionEnabled:
            capabilities['workout_day_selection'] == true,
        onOpenWorkoutBook: _openWorkoutBookScreen,
        restoreActiveSession: widget.storePreviewData == null,
        initialPlanId: _preferredWorkoutPlanId,
        onPlanConsumed: () {
          if (_preferredWorkoutPlanId != null) {
            setState(() => _preferredWorkoutPlanId = null);
          }
        },
      ),
      MemberProgressScreen(
        key: ValueKey('member-progress-gym-$selectedGymId'),
        repository: _memberRepository,
        initialSummary: _progressSummary,
        onRefreshParent: _load,
        memberName: user.name,
      ),
      MemberAssignedTrainerScreen(
        key: ValueKey('member-trainers-gym-$selectedGymId'),
        repository: _memberRepository,
        socket: _socket,
        chatEventVersion: _chatEventVersion,
        chatLaunchVersion: widget.chatLaunchVersion,
        chatTargetTrainerId: widget.chatTargetTrainerId,
        userState: userState,
        selectedGymId: selectedGymId,
        selectedGymName: _selectedGymName(gymRelationships, selectedGymId),
        currentUserName: user.name,
        fallbackTrainerConnection: trainerConnection,
        onOpenAssignedWorkout: _openAssignedWorkoutScreen,
        onCoachingChanged: _load,
      ),
      MemberGymDiscoveryScreen(
        repository: _memberRepository,
        onRefreshParent: _load,
        currentUser: user,
        onOpenTrialRequests:
            ({
              Map<String, dynamic>? initialGym,
              bool initialStatusTab = false,
            }) => _openTrialRequestsScreen(
              initialGym: initialGym,
              initialStatusTab: initialStatusTab,
            ),
      ),
    ];

    return GuideAvailability(
      enabled:
          !_loading &&
          _error == null &&
          onboardingCompleted &&
          widget.storePreviewData == null,
      child: AppGradientScaffold(
        title: 'Welcome Back',
        subtitle: user.name,
        actions: [
          IconButton(
            tooltip: 'Events and bookings',
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) =>
                    MemberEventsScreen(repository: _memberRepository),
              ),
            ),
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          if (gymRelationships.length > 1)
            IconButton(
              tooltip: 'Switch gym',
              onPressed: _openGymSwitcher,
              icon: const Icon(Icons.swap_horiz_rounded),
            ),
          _UnreadBellAction(
            unreadCount: _notifications
                .where((item) => item['read_at'] == null)
                .length,
            onPressed: _openNotificationsScreen,
          ),
          IconButton(
            onPressed: _openDietPlanScreen,
            icon: const Icon(Icons.restaurant_menu_rounded),
          ),
          GuideTarget(
            id: 'member_home_v1/settings',
            child: IconButton(
              onPressed: _openSettingsScreen,
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
          IconButton(
            onPressed: _handleManualRefresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          transitionBuilder: (child, animation) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.03, 0.015),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
          child: _loading
              ? const _MemberHomeSkeleton(key: ValueKey('member-loading'))
              : _error != null
              ? ErrorStateView(
                  key: const ValueKey('member-error'),
                  message: _error!,
                  onRetry: _handleManualRefresh,
                )
              : !onboardingCompleted
              ? KeyedSubtree(
                  key: const ValueKey('member-onboarding'),
                  child: MemberOnboardingFlow(
                    repository: _memberRepository,
                    profile: memberProfile,
                    publicGyms: _publicGyms,
                    trainerConnection: trainerConnection,
                    onFinished: () async {
                      await _load();
                      if (mounted) {
                        setState(() => _index = 1);
                      }
                    },
                  ),
                )
              : KeyedSubtree(
                  key: ValueKey('member-page-$_index'),
                  child: pages[_index],
                ),
        ),
        floatingActionButton: null,
        bottomNavigationBar: onboardingCompleted
            ? _MemberBottomNav(
                currentIndex: _index,
                onSelect: (value) {
                  _gymStatusTimer?.cancel();
                  setState(() => _index = value);
                  if (value == 0) {
                    unawaited(_handleDashboardFocus());
                  }
                },
              )
            : null,
      ),
    );
  }

  Map<String, dynamic>? _fallbackStepsFromLocalSnapshot(
    StepHealthSnapshot? snapshot, {
    DateTime? readAt,
  }) {
    if (snapshot == null ||
        snapshot.permissionStatus != StepPermissionStatus.granted) {
      return null;
    }

    final goal = 10000;
    final progress = snapshot.steps == 0
        ? 0
        : ((snapshot.steps / goal) * 100).round().clamp(0, 100);

    return <String, dynamic>{
      'today': snapshot.steps,
      'goal': goal,
      'progressPercent': progress,
      'distanceKm': snapshot.distanceMeters / 1000,
      'calories': snapshot.caloriesEstimated,
      'streakDays': 0,
      'lastSyncedAt': readAt?.toIso8601String(),
    };
  }
}

String _selectedGymName(
  List<Map<String, dynamic>> relationships,
  int? selectedGymId,
) {
  if (selectedGymId == null) return 'Selected gym';
  final relationship = relationships.firstWhere(
    (item) => (item['gym_id'] as num?)?.toInt() == selectedGymId,
    orElse: () => const <String, dynamic>{},
  );
  final gym = _recordMap(relationship['gym']);
  return gym['name']?.toString() ?? 'Selected gym';
}

class _MemberBottomNav extends StatelessWidget {
  const _MemberBottomNav({required this.currentIndex, required this.onSelect});

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return _GlassBottomNav(currentIndex: currentIndex, onSelect: onSelect);
  }
}

class _GlassBottomNav extends StatelessWidget {
  const _GlassBottomNav({required this.currentIndex, required this.onSelect});

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 62,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: 62,
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.shadow.withValues(alpha: 0.10),
                    blurRadius: 14,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  GuideTarget(
                    id: 'member_home_v1/home',
                    child: _GlassBottomNavItem(
                      label: 'Home',
                      icon: Icons.home_rounded,
                      active: currentIndex == 0,
                      onTap: () => onSelect(0),
                    ),
                  ),
                  GuideTarget(
                    id: 'member_home_v1/train',
                    child: _GlassBottomNavItem(
                      label: 'Train',
                      icon: Icons.fitness_center_rounded,
                      active: currentIndex == 1,
                      onTap: () => onSelect(1),
                    ),
                  ),
                  const SizedBox(width: 58),
                  GuideTarget(
                    id: 'member_home_v1/progress',
                    child: _GlassBottomNavItem(
                      label: 'Body',
                      icon: Icons.monitor_weight_rounded,
                      active: currentIndex == 2,
                      onTap: () => onSelect(2),
                    ),
                  ),
                  GuideTarget(
                    id: 'member_home_v1/coach',
                    child: _GlassBottomNavItem(
                      label: 'Chats',
                      icon: Icons.chat_bubble_rounded,
                      active: currentIndex == 3,
                      onTap: () => onSelect(3),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: -26,
            child: GuideTarget(
              id: 'member_home_v1/discover',
              child: _MemberCenterAction(
                active: currentIndex == 4,
                onTap: () => onSelect(4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassBottomNavItem extends StatelessWidget {
  const _GlassBottomNavItem({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Semantics(
      button: true,
      selected: active,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            width: 58,
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  scale: active ? 1.06 : 1,
                  child: Icon(
                    icon,
                    color: active ? AppColors.primary : AppColors.textMuted,
                    size: 23,
                  ),
                ),
                const SizedBox(height: 2),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: active ? AppColors.primary : AppColors.textMuted,
                      fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                      fontSize: 10,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MemberCenterAction extends StatelessWidget {
  const _MemberCenterAction({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Semantics(
      button: true,
      selected: active,
      label: 'Gyms',
      onTap: onTap,
      child: ExcludeSemantics(
        child: SizedBox(
          width: 72,
          height: 88,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(32),
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(
                            alpha: active ? 0.34 : 0.24,
                          ),
                          blurRadius: active ? 24 : 16,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.primaryBright, AppColors.primary],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black12,
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            Icons.search_rounded,
                            color: Colors.white.withValues(alpha: 0.16),
                            size: 42,
                          ),
                          const Icon(
                            Icons.travel_explore_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Text(
                  'Gyms',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: active ? AppColors.primary : AppColors.textMuted,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                    fontSize: 10,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberHomeSkeleton extends StatelessWidget {
  const _MemberHomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: const [
          SkeletonProfileHeader(),
          SizedBox(height: AppSpacing.lg),
          SkeletonDashboardGrid(),
          SizedBox(height: AppSpacing.lg),
          SkeletonWorkoutCard(),
          SizedBox(height: AppSpacing.md),
          SkeletonWorkoutCard(),
          SizedBox(height: AppSpacing.lg),
          SkeletonDiscoveryCard(),
          SizedBox(height: AppSpacing.lg),
          SkeletonHistoryList(items: 3),
          SizedBox(height: AppSpacing.lg),
          SkeletonNotificationsList(items: 4),
        ],
      ),
    );
  }
}

class _GymWorkspaceLogo extends StatelessWidget {
  const _GymWorkspaceLogo({
    required this.imageUrl,
    required this.gymName,
    required this.size,
  });

  final String? imageUrl;
  final String gymName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final normalizedImageUrl = imageUrl?.trim();
    final initials = gymName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Semantics(
      image: true,
      label: '$gymName logo',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('active-gym-logo'),
          width: size,
          height: size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.primaryBright, AppColors.accentPurple],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.14),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: normalizedImageUrl?.isNotEmpty == true
              ? AppNetworkImage(
                  imageUrl: normalizedImageUrl,
                  height: size - 6,
                  width: size - 6,
                  borderRadius: 11,
                  fit: BoxFit.cover,
                  placeholderIcon: Icons.storefront_rounded,
                )
              : Container(
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initials.isEmpty ? 'GYM' : initials,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _MemberWorkspaceIdentity extends StatelessWidget {
  const _MemberWorkspaceIdentity({
    required this.relationship,
    required this.relationshipCount,
    required this.isTrialUser,
    required this.onSwitchGym,
    this.onOpenGymDetails,
  });

  final Map<String, dynamic> relationship;
  final int relationshipCount;
  final bool isTrialUser;
  final VoidCallback? onSwitchGym;
  final VoidCallback? onOpenGymDetails;

  @override
  Widget build(BuildContext context) {
    final gym = Map<String, dynamic>.from(
      relationship['gym'] as Map? ?? const {},
    );
    final branch = Map<String, dynamic>.from(
      relationship['branch'] as Map? ?? const {},
    );
    final operatingStatus = Map<String, dynamic>.from(
      relationship['operating_status'] as Map? ?? const {},
    );
    final liveOccupancy = Map<String, dynamic>.from(
      relationship['live_occupancy'] as Map? ?? const {},
    );
    final upcomingClosure = Map<String, dynamic>.from(
      relationship['upcoming_closure'] as Map? ?? const {},
    );
    final hasGym = relationship.isNotEmpty;
    final title = gym['name']?.toString().trim().isNotEmpty == true
        ? gym['name']!.toString().trim()
        : isTrialUser
        ? 'Find your training space'
        : 'Your personal fitness space';
    final branchDetails = <String>[
      if (branch['name']?.toString().trim().isNotEmpty == true)
        branch['name'].toString().trim(),
      if (branch['city']?.toString().trim().isNotEmpty == true)
        branch['city'].toString().trim(),
    ];
    final detail = hasGym
        ? branchDetails.join(' · ')
        : isTrialUser
        ? 'Explore clubs and discover the right fit'
        : 'Train your way and connect with a gym anytime';
    final canSwitch = hasGym && relationshipCount > 1 && onSwitchGym != null;
    final state = operatingStatus['state']?.toString().toLowerCase() ?? '';
    final statusLabel =
        operatingStatus['label']?.toString().trim() ?? 'Hours not set';
    final statusDetail = operatingStatus['detail']?.toString().trim() ?? '';
    final statusText = statusDetail.isNotEmpty
        ? '$statusLabel · $statusDetail'
        : statusLabel;
    final statusColor = gymOpeningStateColor(state);

    final crowdCount =
        (liveOccupancy['members_in_gym_count'] as num?)?.toInt() ?? 0;
    final busynessLevel =
        liveOccupancy['busyness_level']?.toString() ?? 'quiet';
    final busynessLabel =
        liveOccupancy['busyness_label']?.toString().trim() ?? 'Quiet';
    final crowdColor = gymBusynessColor(busynessLevel);

    final showLiveBar =
        hasGym && (operatingStatus.isNotEmpty || liveOccupancy.isNotEmpty);
    final showClosureBanner =
        hasGym &&
        upcomingClosure.isNotEmpty &&
        !(state == 'holiday' && upcomingClosure['is_today'] == true);

    return Semantics(
      container: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
          final compact = constraints.maxWidth < 350 || largeText;
          final stackLiveBar = largeText || constraints.maxWidth < 300;
          final switchButton = canSwitch
              ? Tooltip(
                  message: 'Switch gym',
                  child: TextButton.icon(
                    onPressed: onSwitchGym,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: AppColors.primary.withValues(
                        alpha: 0.08,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                    label: const Text(
                      'Switch',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                )
              : null;

          final identityContent = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (hasGym)
                _GymWorkspaceLogo(
                  imageUrl: gym['logo_url']?.toString().trim(),
                  gymName: title,
                  size: compact ? 44 : 48,
                )
              else
                _PersonalWorkspaceIcon(
                  isTrialUser: isTrialUser,
                  size: compact ? 44 : 48,
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                        height: 1.12,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            hasGym
                                ? Icons.location_on_outlined
                                : isTrialUser
                                ? Icons.explore_outlined
                                : Icons.bolt_rounded,
                            size: 13,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              detail,
                              maxLines: largeText ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (hasGym && onOpenGymDetails != null) ...[
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textMuted,
                ),
              ],
            ],
          );

          final interactiveHeader = (hasGym && onOpenGymDetails != null)
              ? Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const ValueKey('home-gym-info-trigger'),
                    onTap: onOpenGymDetails,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: identityContent,
                    ),
                  ),
                )
              : identityContent;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (switchButton != null && !largeText)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: interactiveHeader),
                    const SizedBox(width: 6),
                    switchButton,
                  ],
                )
              else
                interactiveHeader,
              if (switchButton != null && largeText) ...[
                const SizedBox(height: 8),
                switchButton,
              ],
              if (showLiveBar) ...[
                const SizedBox(height: 12),
                Material(
                  color: AppColors.surfaceSoft,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: AppColors.stroke.withValues(alpha: 0.75),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onOpenGymDetails,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: stackLiveBar
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [
                                if (operatingStatus.isNotEmpty)
                                  _HeroLiveStatusItem(
                                    color: statusColor,
                                    text: statusText,
                                    state: state,
                                  ),
                                if (liveOccupancy.isNotEmpty)
                                  _HeroLiveCrowdItem(
                                    color: crowdColor,
                                    count: crowdCount,
                                    busynessLabel: busynessLabel,
                                  ),
                              ],
                            )
                          : Row(
                              children: [
                                if (operatingStatus.isNotEmpty)
                                  Expanded(
                                    child: _HeroLiveStatusItem(
                                      color: statusColor,
                                      text: statusText,
                                      state: state,
                                    ),
                                  ),
                                if (operatingStatus.isNotEmpty &&
                                    liveOccupancy.isNotEmpty)
                                  Container(
                                    width: 1,
                                    height: 14,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    color: AppColors.stroke,
                                  ),
                                if (liveOccupancy.isNotEmpty)
                                  Flexible(
                                    flex: 0,
                                    child: _HeroLiveCrowdItem(
                                      color: crowdColor,
                                      count: crowdCount,
                                      busynessLabel: busynessLabel,
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
              if (showClosureBanner) ...[
                const SizedBox(height: 8),
                _HomeSlimClosureNotice(
                  closure: upcomingClosure,
                  onTap: onOpenGymDetails,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _HeroLiveStatusItem extends StatelessWidget {
  const _HeroLiveStatusItem({
    required this.color,
    required this.text,
    required this.state,
  });

  final Color color;
  final String text;
  final String state;

  @override
  Widget build(BuildContext context) {
    final textColor = state == 'open' ? AppColors.textPrimary : color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: textColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroLiveCrowdItem extends StatelessWidget {
  const _HeroLiveCrowdItem({
    required this.color,
    required this.count,
    required this.busynessLabel,
  });

  final Color color;
  final int count;
  final String busynessLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.groups_2_rounded, size: 15, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            '$count in gym · $busynessLabel',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeSlimClosureNotice extends StatelessWidget {
  const _HomeSlimClosureNotice({required this.closure, this.onTap});

  final Map<String, dynamic> closure;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final daysAway = (closure['days_away'] as num?)?.toInt();
    final isToday = closure['is_today'] == true || daysAway == 0;
    final closedOnRaw = closure['closed_on']?.toString() ?? '';
    final parsed = tryParseIndiaDate(closedOnRaw);
    final dateLabel = parsed != null
        ? DateFormat('d MMM').format(parsed)
        : closedOnRaw;
    final reason = closure['reason']?.toString().trim() ?? 'Scheduled closure';
    final prefix = isToday
        ? 'Closed today'
        : daysAway == 1
        ? 'Closed tomorrow ($dateLabel)'
        : 'Closed $dateLabel';

    return Material(
      color: AppColors.warning.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.warning.withValues(alpha: 0.28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.event_busy_rounded,
                size: 15,
                color: AppColors.warning,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$prefix · $reason',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: AppColors.warning,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonalWorkspaceIcon extends StatelessWidget {
  const _PersonalWorkspaceIcon({required this.isTrialUser, required this.size});

  final bool isTrialUser;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: isTrialUser ? 'Trial training' : 'Independent training',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('personal-workspace-icon'),
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primaryBright, AppColors.accentPurple],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.14),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            isTrialUser ? Icons.explore_rounded : Icons.fitness_center_rounded,
            color: Colors.white,
            size: size * 0.46,
          ),
        ),
      ),
    );
  }
}

class _DashboardPage extends StatelessWidget {
  const _DashboardPage({
    required this.userName,
    required this.unreadNotifications,
    required this.contextData,
    required this.attendance,
    required this.plans,
    required this.history,
    required this.progressSummary,
    required this.steps,
    required this.stepPermissionStatus,
    required this.stepLoading,
    required this.stepStatusMessage,
    required this.onRefresh,
    required this.onRequestStepPermission,
    required this.onOpenNotifications,
    required this.onOpenDietPlan,
    required this.onOpenEvents,
    required this.onMessageTrainer,
    required this.onViewMembership,
    required this.onOpenProfile,
    required this.onOpenSettings,
    required this.onOpenLogbook,
    required this.onOpenWorkout,
    required this.rewards,
    required this.onOpenRewards,
    required this.gymRelationships,
    required this.selectedGymId,
    required this.onSwitchGym,
    required this.onOpenGymDetails,
  });

  final String userName;
  final int unreadNotifications;
  final Map<String, dynamic> contextData;
  final List<Map<String, dynamic>> attendance;
  final List<Map<String, dynamic>> plans;
  final List<Map<String, dynamic>> history;
  final Map<String, dynamic> progressSummary;
  final Map<String, dynamic>? steps;
  final String stepPermissionStatus;
  final bool stepLoading;
  final String? stepStatusMessage;
  final Future<void> Function() onRefresh;
  final VoidCallback onRequestStepPermission;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenDietPlan;
  final VoidCallback onOpenEvents;
  final VoidCallback onMessageTrainer;
  final VoidCallback onViewMembership;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenLogbook;
  final ValueChanged<Map<String, dynamic>> onOpenWorkout;
  final Map<String, dynamic> rewards;
  final VoidCallback onOpenRewards;
  final List<Map<String, dynamic>> gymRelationships;
  final int? selectedGymId;
  final VoidCallback onSwitchGym;
  final ValueChanged<Map<String, dynamic>> onOpenGymDetails;

  @override
  Widget build(BuildContext context) {
    final userState =
        contextData['user_state']?.toString() ?? 'independent_user';
    final isTrialUser = userState == 'trial_user';
    final hasGymMembership =
        userState == 'gym_member' || userState == 'gym_member_with_trainer';
    final hasTrainer = userState == 'gym_member_with_trainer';
    final membership = Map<String, dynamic>.from(
      contextData['current_membership'] as Map? ?? const {},
    );
    final memberProfile = Map<String, dynamic>.from(
      contextData['member_profile'] as Map? ?? const {},
    );
    final attendanceStatus = Map<String, dynamic>.from(
      contextData['attendance_status'] as Map? ?? const {},
    );
    final latestWeightLog = Map<String, dynamic>.from(
      progressSummary['latest_weight_log'] as Map? ?? const {},
    );
    final todayWorkout = plans.firstWhere(
      (plan) => (plan['status']?.toString() ?? '').toLowerCase() == 'active',
      orElse: () => plans.firstOrNull ?? const {},
    );
    final dueAmount = (membership['due_amount'] as num?)?.toDouble() ?? 0;
    final expiryDate = membership['expiry_date']?.toString();
    final hasWarning =
        hasGymMembership && (dueAmount > 0 || _isExpiringSoon(expiryDate));
    final checkedInToday = attendanceStatus['checked_in_today'] == true;
    final stepSummary = steps == null
        ? null
        : StepDashboardData(
            today: (steps!['today'] as num?)?.toInt() ?? 0,
            goal: (steps!['goal'] as num?)?.toInt() ?? 10000,
            progressPercent: (steps!['progressPercent'] as num?)?.toInt() ?? 0,
            distanceKm: (steps!['distanceKm'] as num?)?.toDouble() ?? 0,
            calories: (steps!['calories'] as num?)?.toInt() ?? 0,
            streakDays: (steps!['streakDays'] as num?)?.toInt() ?? 0,
            lastSyncedAt: steps!['lastSyncedAt']?.toString(),
          );
    final activeWorkoutLabel =
        todayWorkout['name']?.toString() ?? 'No workout assigned';
    final profileReady =
        (memberProfile['member_onboarding_completed'] as bool?) ?? false;
    final hasWeightLog = latestWeightLog['weight_kg'] != null;
    final stepToday = stepSummary?.today ?? 0;
    final stepGoal = stepSummary?.goal ?? 10000;
    final stepGoalReached = stepToday >= stepGoal && stepGoal > 0;
    final hasActivePlan = todayWorkout.isNotEmpty;
    final selectedGymRelationship = gymRelationships.firstWhere(
      (relationship) =>
          (relationship['gym_id'] as num?)?.toInt() == selectedGymId,
      orElse: () => gymRelationships.firstOrNull ?? const {},
    );
    final readinessSignals = <bool>[
      profileReady,
      hasWeightLog,
      hasActivePlan,
      checkedInToday || !hasGymMembership,
      stepGoalReached || stepToday >= 3000,
    ];
    final readinessCount = readinessSignals.where((value) => value).length;
    final readinessPercent = (0.18 + (readinessCount * 0.16)).clamp(0.18, 0.98);
    final weeklyActivity = _weeklyActivityDays(history);
    final latestWorkoutItems = _latestWorkoutItems(history);
    final heroLabel = 'Today\'s readiness';
    final heroTitle = checkedInToday
        ? 'Session active'
        : stepGoalReached
        ? 'Hit today\'s goal'
        : hasGymMembership
        ? 'Ready for today'
        : isTrialUser
        ? 'Keep exploring'
        : 'Build your momentum';
    final heroSubtitle = hasWarning
        ? 'Membership needs attention'
        : hasTrainer
        ? 'Coach-backed training is ready'
        : hasGymMembership
        ? 'Start strong and log today\'s work'
        : isTrialUser
        ? 'Explore gyms and keep moving'
        : 'Build your independent routine';
    final firstName =
        userName.trim().split(RegExp(r'\s+')).firstOrNull ?? userName;
    final focusBanner = hasWarning
        ? _DashboardFocusBannerData(
            eyebrow: 'Membership Alert',
            title: dueAmount > 0
                ? 'Your membership has pending dues'
                : 'Your membership is nearing renewal',
            description: dueAmount > 0
                ? 'Review membership details and clear dues to avoid access issues.'
                : 'Renew early and keep your access uninterrupted.',
            label: 'Open membership',
            icon: Icons.card_membership_rounded,
            color: AppColors.primary,
            onTap: onViewMembership,
          )
        : hasActivePlan
        ? _DashboardFocusBannerData(
            eyebrow: 'Today Focus',
            title: activeWorkoutLabel,
            description: checkedInToday
                ? 'You are checked in. Open your plan and keep momentum going.'
                : 'Your next training session is ready whenever you are.',
            label: 'Open workout',
            icon: Icons.fitness_center_rounded,
            color: AppColors.primaryBright,
            onTap: () => onOpenWorkout(todayWorkout),
          )
        : hasTrainer
        ? _DashboardFocusBannerData(
            eyebrow: 'Coach Support',
            title: 'Your coach channel is open',
            description:
                'Message your trainer for guidance, changes, or workout clarification.',
            label: 'Open chat',
            icon: Icons.chat_bubble_rounded,
            color: AppColors.accentPurple,
            onTap: onMessageTrainer,
          )
        : _DashboardFocusBannerData(
            eyebrow: 'Next Step',
            title: 'Keep your member profile progressing',
            description:
                'Complete your setup, explore gyms, and build a stronger routine.',
            label: 'Open profile',
            icon: Icons.person_rounded,
            color: AppColors.primary,
            onTap: onOpenProfile,
          );
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: const Color(0xFF19D6A6),
      backgroundColor: Colors.white,
      child: _PremiumDashboardBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 104),
          children: [
            RevealOnBuild(
              child: _MemberGreetingHeader(
                firstName: firstName,
                subtitle: 'Ready for today\'s session?',
                unreadNotifications: unreadNotifications,
                onOpenNotifications: onOpenNotifications,
                onOpenDietPlan: onOpenDietPlan,
                onOpenSettings: onOpenSettings,
              ),
            ),
            const SizedBox(height: 14),
            RevealOnBuild(
              delay: const Duration(milliseconds: 25),
              child: _MemberHomeHero(
                key: const ValueKey('member-unified-hero'),
                identity: _MemberWorkspaceIdentity(
                  relationship: selectedGymRelationship,
                  relationshipCount: gymRelationships.length,
                  isTrialUser: isTrialUser,
                  onSwitchGym: gymRelationships.length > 1 ? onSwitchGym : null,
                  onOpenGymDetails: selectedGymRelationship.isNotEmpty
                      ? () => onOpenGymDetails(selectedGymRelationship)
                      : null,
                ),
                title: heroTitle,
                subtitle: heroSubtitle,
                badge: heroLabel,
                progress: readinessPercent,
                progressLabel: '${(readinessPercent * 100).round()}%',
                chips: const [],
              ),
            ),
            const SizedBox(height: 16),
            if (rewards['enabled'] == true) ...[
              RevealOnBuild(
                delay: const Duration(milliseconds: 45),
                child: MemberRewardsHomeCard(
                  rewards: rewards,
                  onTap: onOpenRewards,
                ),
              ),
              const SizedBox(height: 16),
            ],
            RevealOnBuild(
              delay: const Duration(milliseconds: 55),
              child: _DashboardSection(
                eyebrow: 'Focus',
                title: 'Your next best move',
                child: _DashboardFocusBanner(data: focusBanner),
              ),
            ),
            const SizedBox(height: 16),
            RevealOnBuild(
              delay: const Duration(milliseconds: 75),
              child: _WeeklyActivityStrip(
                days: weeklyActivity,
                onOpenLogbook: onOpenLogbook,
              ),
            ),
            const SizedBox(height: 16),
            RevealOnBuild(
              delay: const Duration(milliseconds: 90),
              child: _DashboardSection(
                eyebrow: 'Movement',
                title: 'Steps and health',
                child: StepDashboardWidget(
                  steps: stepSummary,
                  permissionStatus: stepPermissionStatus,
                  loading: stepLoading,
                  statusMessage: stepStatusMessage,
                  onRefresh: () => unawaited(onRefresh()),
                  onRequestPermission: onRequestStepPermission,
                ),
              ),
            ),
            const SizedBox(height: 16),
            RevealOnBuild(
              delay: const Duration(milliseconds: 105),
              child: _DashboardSection(
                eyebrow: 'History',
                title: 'Recent training',
                child: _RecentWorkoutRows(
                  workouts: latestWorkoutItems.take(3).toList(),
                  hasActivePlan: hasActivePlan,
                  onOpenLogbook: onOpenLogbook,
                ),
              ),
            ),
            const SizedBox(height: 16),
            RevealOnBuild(
              delay: const Duration(milliseconds: 120),
              child: _DashboardSection(
                eyebrow: 'Discover',
                title: 'Events and bookings',
                child: _MemberUtilityPill(
                  icon: Icons.calendar_month_rounded,
                  title: 'Upcoming events',
                  subtitle: 'Classes, sessions, and your bookings',
                  colors: const [AppColors.primary, AppColors.accentPurple],
                  onTap: onOpenEvents,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<_WeeklyActivityDay> _weeklyActivityDays(
    List<Map<String, dynamic>> sessions,
  ) {
    final today = indiaNow();
    final normalizedToday = indiaDateTime(today.year, today.month, today.day);
    return List<_WeeklyActivityDay>.generate(7, (index) {
      final day = normalizedToday.subtract(Duration(days: 6 - index));
      final count = sessions.where((session) {
        final date = tryParseIndiaDate(
          session['session_date']?.toString() ?? '',
        );
        if (date == null) {
          return false;
        }
        return date.year == day.year &&
            date.month == day.month &&
            date.day == day.day;
      }).length;
      return _WeeklyActivityDay(
        date: day,
        sessions: count,
        isToday: index == 6,
      );
    });
  }

  List<Map<String, Object>> _latestWorkoutItems(
    List<Map<String, dynamic>> history,
  ) {
    final sortedHistory = [...history]
      ..sort((a, b) {
        final aDate = tryParseIndiaDate(a['session_date']?.toString() ?? '');
        final bDate = tryParseIndiaDate(b['session_date']?.toString() ?? '');
        return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
          aDate ?? DateTime.fromMillisecondsSinceEpoch(0),
        );
      });

    return sortedHistory.take(3).map((session) {
      final name =
          session['plan_name']?.toString() ??
          session['workout_name']?.toString() ??
          'Workout session';
      final date = tryParseIndiaDate(session['session_date']?.toString() ?? '');
      final calories = _roundedNumber(session['estimated_kcal']);
      final duration = _roundedNumber(session['duration_minutes']);
      final rawStatus = (session['status']?.toString() ?? '').toLowerCase();
      final completed = rawStatus == 'completed';
      final meta = <String>[
        if (date != null) DateFormat('MMM d').format(date),
        if (duration != null && duration > 0) '$duration min',
        if (calories != null && calories > 0) '$calories kcal',
      ];
      return <String, Object>{
        'title': name,
        'meta': meta.isEmpty ? 'Workout session' : meta.join(' · '),
        'completed': completed,
        'status': completed
            ? 'Completed'
            : rawStatus.isEmpty
            ? 'Logged'
            : '${rawStatus[0].toUpperCase()}${rawStatus.substring(1)}',
      };
    }).toList();
  }

  bool _isExpiringSoon(String? date) {
    final parsed = tryParseIndiaDate(date ?? '');
    if (parsed == null) {
      return false;
    }
    final now = indiaNow();
    final diff = parsed
        .difference(indiaDateTime(now.year, now.month, now.day))
        .inDays;
    return diff >= 0 && diff <= 7;
  }

  int? _roundedNumber(dynamic value) {
    if (value is num) {
      return value.round();
    }
    return num.tryParse(value?.toString() ?? '')?.round();
  }
}

class _WeeklyActivityDay {
  const _WeeklyActivityDay({
    required this.date,
    required this.sessions,
    required this.isToday,
  });

  final DateTime date;
  final int sessions;
  final bool isToday;
}

class _DashboardChipData {
  const _DashboardChipData({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class _DashboardMetricData {
  const _DashboardMetricData({
    required this.label,
    required this.value,
    required this.helper,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final String helper;
  final IconData icon;
  final Color color;
}

class _DashboardFocusBannerData {
  const _DashboardFocusBannerData({
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String eyebrow;
  final String title;
  final String description;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

class _DashboardSection extends StatelessWidget {
  const _DashboardSection({
    required this.eyebrow,
    required this.title,
    required this.child,
  });

  final String eyebrow;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

class _PremiumDashboardBackground extends StatefulWidget {
  const _PremiumDashboardBackground({required this.child});

  final Widget child;

  @override
  State<_PremiumDashboardBackground> createState() =>
      _PremiumDashboardBackgroundState();
}

class _PremiumDashboardBackgroundState
    extends State<_PremiumDashboardBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool? _animationsDisabled;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (_animationsDisabled == animationsDisabled) return;
    _animationsDisabled = animationsDisabled;

    if (animationsDisabled) {
      _controller
        ..stop()
        ..value = 0;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final phase = _controller.value * math.pi * 2;
        final topRightDx = math.sin(phase) * 10;
        final topRightDy = math.cos(phase) * 8;
        final leftDx = math.cos(phase * 0.8) * 8;
        final leftDy = math.sin(phase * 0.8) * 10;
        final bottomDx = math.sin(phase * 0.6) * 12;
        final bottomDy = math.cos(phase * 0.6) * 9;

        return Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFFF8FAFC),
                    const Color(0xFFF1F5F9).withValues(alpha: 0.92),
                  ],
                ),
              ),
            ),
            Positioned(
              top: -96 + topRightDy,
              right: -82 + topRightDx,
              child: const _DashboardGlowOrb(
                size: 220,
                color: AppColors.primary,
                opacity: 0.08,
              ),
            ),
            Positioned(
              top: 280 + leftDy,
              left: -110 + leftDx,
              child: const _DashboardGlowOrb(
                size: 210,
                color: AppColors.primaryBright,
                opacity: 0.04,
              ),
            ),
            Positioned(
              bottom: 140 + bottomDy,
              right: -120 + bottomDx,
              child: const _DashboardGlowOrb(
                size: 230,
                color: AppColors.accentPurple,
                opacity: 0.035,
              ),
            ),
            widget.child,
          ],
        );
      },
    );
  }
}

class _DashboardGlowOrb extends StatelessWidget {
  const _DashboardGlowOrb({
    required this.size,
    required this.color,
    required this.opacity,
  });

  final double size;
  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberGreetingHeader extends StatelessWidget {
  const _MemberGreetingHeader({
    required this.firstName,
    required this.subtitle,
    required this.unreadNotifications,
    required this.onOpenNotifications,
    required this.onOpenDietPlan,
    required this.onOpenSettings,
  });

  final String firstName;
  final String subtitle;
  final int unreadNotifications;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenDietPlan;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hi, $firstName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.7,
                    height: 1.02,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          _HeaderAction(
            icon: Icons.notifications_none_rounded,
            label: 'Notifications',
            count: unreadNotifications,
            onTap: onOpenNotifications,
          ),
          const SizedBox(width: 10),
          _HeaderAction(
            icon: Icons.restaurant_menu_rounded,
            label: 'Diet plans',
            onTap: onOpenDietPlan,
          ),
          const SizedBox(width: 10),
          GuideTarget(
            id: 'member_home_v1/settings',
            child: _HeaderAction(
              icon: Icons.settings_rounded,
              label: 'Settings',
              onTap: onOpenSettings,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.count = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) {
    final semanticLabel = count > 0 ? '$label, $count unread' : label;
    return Tooltip(
      message: semanticLabel,
      child: Semantics(
        button: true,
        label: semanticLabel,
        onTap: onTap,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.shadow.withValues(alpha: 0.10),
                        blurRadius: 14,
                        offset: const Offset(0, 8),
                      ),
                    ],
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.stroke.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Icon(icon, color: AppColors.textPrimary, size: 21),
                ),
                if (count > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 19,
                        minHeight: 19,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        count > 9 ? '9+' : '$count',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MemberHomeHero extends StatelessWidget {
  const _MemberHomeHero({
    super.key,
    required this.identity,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.progress,
    required this.progressLabel,
    required this.chips,
  });

  final Widget identity;
  final String title;
  final String subtitle;
  final String badge;
  final double progress;
  final String progressLabel;
  final List<_DashboardChipData> chips;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    return PremiumCard(
      borderRadius: 24,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.all(16), child: identity),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.045),
              border: const Border(top: BorderSide(color: AppColors.stroke)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    badge.toUpperCase(),
                    style: textTheme.labelSmall?.copyWith(
                      color: AppColors.primaryBright,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              title,
                              style: textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(subtitle, style: textTheme.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _HeroRing(
                        progress: progress,
                        label: progressLabel,
                        size: largeText ? 76 : 66,
                        flat: true,
                      ),
                    ],
                  ),
                  if (chips.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      children: [
                        for (final chip in chips)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 5,
                            children: [
                              Icon(
                                chip.icon,
                                size: 14,
                                color: AppColors.primary,
                              ),
                              Flexible(
                                child: Text(
                                  chip.label,
                                  style: textTheme.labelMedium,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PerformanceHeroPanel extends StatelessWidget {
  const _PerformanceHeroPanel({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.progress,
    required this.progressLabel,
    this.primaryActionLabel,
    this.secondaryActionLabel,
    this.onPrimaryAction,
    this.onSecondaryAction,
    required this.chips,
  });

  final String title;
  final String subtitle;
  final String badge;
  final double progress;
  final String progressLabel;
  final String? primaryActionLabel;
  final String? secondaryActionLabel;
  final VoidCallback? onPrimaryAction;
  final VoidCallback? onSecondaryAction;
  final List<_DashboardChipData> chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(34),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.98),
              const Color(0xFFF6FBFF),
              const Color(0xFFF8FAFC),
            ],
          ),
          border: Border.all(color: AppColors.stroke.withValues(alpha: 0.8)),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.05),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              top: -34,
              right: -28,
              child: _DashboardGlowOrb(
                size: 148,
                color: AppColors.primary,
                opacity: 0.14,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final largeText =
                      MediaQuery.textScalerOf(context).scale(1) > 1.3;
                  final compact = constraints.maxWidth < 360 || largeText;
                  final ringSize = compact ? 86.0 : 104.0;
                  final summary = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppColors.stroke.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          badge.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.displaySmall?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w800,
                          height: 0.95,
                          letterSpacing: -1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        subtitle,
                        maxLines: largeText ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  );
                  final ring = _HeroRing(
                    progress: progress,
                    label: progressLabel,
                    size: ringSize,
                  );
                  final readinessBody = largeText
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            summary,
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: ring,
                            ),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: summary),
                            const SizedBox(width: 12),
                            ring,
                          ],
                        );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      readinessBody,
                      if (chips.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: chips
                              .map((chip) => _HeroChip(data: chip))
                              .toList(),
                        ),
                      ],
                      if (primaryActionLabel != null &&
                          onPrimaryAction != null) ...[
                        const SizedBox(height: 20),
                        if (largeText) ...[
                          _DashboardPillButton(
                            label: primaryActionLabel!,
                            onTap: onPrimaryAction!,
                            filled: true,
                          ),
                          if (secondaryActionLabel != null &&
                              onSecondaryAction != null) ...[
                            const SizedBox(height: 10),
                            _DashboardPillButton(
                              label: secondaryActionLabel!,
                              onTap: onSecondaryAction!,
                              filled: false,
                            ),
                          ],
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: _DashboardPillButton(
                                  label: primaryActionLabel!,
                                  onTap: onPrimaryAction!,
                                  filled: true,
                                ),
                              ),
                              if (secondaryActionLabel != null &&
                                  onSecondaryAction != null) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _DashboardPillButton(
                                    label: secondaryActionLabel!,
                                    onTap: onSecondaryAction!,
                                    filled: false,
                                  ),
                                ),
                              ],
                            ],
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroRing extends StatelessWidget {
  const _HeroRing({
    required this.progress,
    required this.label,
    required this.size,
    this.flat = false,
  });

  final double progress;
  final String label;
  final double size;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!flat)
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.78),
                  border: Border.all(
                    color: AppColors.stroke.withValues(alpha: 0.7),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.10),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
              ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 850),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => SizedBox(
                width: size - (flat ? 8 : 26),
                height: size - (flat ? 8 : 26),
                child: CircularProgressIndicator(
                  value: value,
                  strokeWidth: flat ? 4 : (size < 100 ? 8 : 10),
                  backgroundColor: AppColors.stroke.withValues(alpha: 0.8),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.primary,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(9),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: size < 100 ? 18 : null,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.data});

  final _DashboardChipData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(data.icon, size: 14, color: AppColors.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              data.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _MetricRail extends StatelessWidget {
  const _MetricRail({required this.metrics});

  final List<_DashboardMetricData> metrics;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 70,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: metrics.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) => _MetricRailItem(data: metrics[index]),
      ),
    );
  }
}

class _MetricRailItem extends StatelessWidget {
  const _MetricRailItem({required this.data});

  final _DashboardMetricData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 126,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            data.color.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.86),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: data.color.withValues(alpha: 0.12),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: data.color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(data.icon, color: data.color, size: 18),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: const Color(0xFF18202A),
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
                Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: const Color(0xFF758092),
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardFocusBanner extends StatelessWidget {
  const _DashboardFocusBanner({required this.data});

  final _DashboardFocusBannerData data;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: data.onTap,
      borderRadius: BorderRadius.circular(28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.surface, AppColors.surfaceSoft],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppColors.stroke.withValues(alpha: 0.72)),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primaryBright.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppColors.primaryBright.withValues(alpha: 0.14),
                ),
              ),
              child: Icon(data.icon, color: AppColors.primaryBright, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.eyebrow.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.primaryBright,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    data.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    data.description,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          data.label,
                          maxLines: 2,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: AppColors.primaryBright,
                                fontWeight: FontWeight.w900,
                              ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        color: AppColors.primaryBright,
                        size: 18,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyActivityStrip extends StatelessWidget {
  const _WeeklyActivityStrip({required this.days, required this.onOpenLogbook});

  final List<_WeeklyActivityDay> days;
  final VoidCallback onOpenLogbook;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final total = days.fold<int>(0, (total, day) => total + day.sessions);
    final peak = days.fold<int>(1, (peak, day) => math.max(peak, day.sessions));

    return PremiumCard(
      key: const ValueKey('weekly-activity-chart'),
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Last 7 days', style: theme.titleMedium),
          const SizedBox(height: 4),
          if (total == 0) ...[
            Text('No workouts logged this week', style: theme.bodyMedium),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: onOpenLogbook,
              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
              iconAlignment: IconAlignment.end,
              label: const Text('View logbook'),
            ),
          ] else ...[
            Text(
              '$total ${total == 1 ? 'workout' : 'workouts'} logged',
              style: theme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final day in days)
                  Expanded(
                    child: _WeeklyActivityColumn(day: day, peak: peak),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _WeeklyActivityColumn extends StatelessWidget {
  const _WeeklyActivityColumn({required this.day, required this.peak});

  final _WeeklyActivityDay day;
  final int peak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final dayLabel = DateFormat('E').format(day.date);
    return Semantics(
      excludeSemantics: true,
      label:
          '${DateFormat('EEEE, MMMM d').format(day.date)}, ${day.sessions} ${day.sessions == 1 ? 'session' : 'sessions'}',
      child: Column(
        spacing: 8,
        children: [
          SizedBox(
            height: 48,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: 16,
                height: day.sessions == 0 ? 3 : 48 * day.sessions / peak,
                decoration: BoxDecoration(
                  color: day.sessions == 0
                      ? AppColors.stroke
                      : day.isToday
                      ? AppColors.primaryBright
                      : AppColors.primary.withValues(alpha: 0.58),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              dayLabel,
              style: theme.labelSmall?.copyWith(
                color: day.isToday
                    ? AppColors.primaryBright
                    : AppColors.textMuted,
                fontWeight: day.isToday ? FontWeight.w700 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentWorkoutRows extends StatelessWidget {
  const _RecentWorkoutRows({
    required this.workouts,
    required this.hasActivePlan,
    required this.onOpenLogbook,
  });

  final List<Map<String, Object>> workouts;
  final bool hasActivePlan;
  final VoidCallback onOpenLogbook;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.75)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent workouts',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              TextButton(
                onPressed: onOpenLogbook,
                child: Text(
                  'Open logs',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          if (workouts.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.fitness_center_rounded,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      hasActivePlan
                          ? 'Open your plan and complete your first session.'
                          : 'Choose a workout to start building history.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            ...workouts.asMap().entries.map(
              (entry) => _RecentWorkoutRow(
                title: entry.value['title']?.toString() ?? 'Workout',
                meta: entry.value['meta']?.toString() ?? '',
                completed: entry.value['completed'] == true,
                status: entry.value['status']?.toString() ?? 'Logged',
                showDivider: entry.key < workouts.length - 1,
                onTap: onOpenLogbook,
              ),
            ),
        ],
      ),
    );
  }
}

class _RecentWorkoutRow extends StatelessWidget {
  const _RecentWorkoutRow({
    required this.title,
    required this.meta,
    required this.completed,
    required this.status,
    required this.showDivider,
    required this.onTap,
  });

  final String title;
  final String meta;
  final bool completed;
  final String status;
  final bool showDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title, $meta, $status. Open workout history.',
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.primary.withValues(alpha: 0.10),
                            AppColors.primaryBright.withValues(alpha: 0.06),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(17),
                      ),
                      child: const Icon(
                        Icons.bolt_rounded,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color:
                            (completed ? AppColors.success : AppColors.primary)
                                .withValues(alpha: 0.10),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color:
                              (completed
                                      ? AppColors.success
                                      : AppColors.primary)
                                  .withValues(alpha: 0.18),
                        ),
                      ),
                      child: Icon(
                        completed ? Icons.check_rounded : Icons.history_rounded,
                        color: completed
                            ? AppColors.success
                            : AppColors.primary,
                        size: 21,
                      ),
                    ),
                  ],
                ),
              ),
              if (showDivider) Divider(height: 1, color: AppColors.stroke),
            ],
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _MemberUtilityRail extends StatelessWidget {
  const _MemberUtilityRail({
    required this.onOpenLogbook,
    required this.onOpenAttendance,
    required this.onOpenSettings,
  });

  final VoidCallback onOpenLogbook;
  final VoidCallback onOpenAttendance;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 360;
        final children = [
          _MemberUtilityPill(
            icon: Icons.menu_book_rounded,
            title: 'Workout logs',
            subtitle: 'History, PRs, volume',
            colors: const [Color(0xFF19D6A6), Color(0xFF67A7FF)],
            onTap: onOpenLogbook,
          ),
          _MemberUtilityPill(
            icon: Icons.fact_check_outlined,
            title: 'Attendance',
            subtitle: 'Check-ins and visits',
            colors: const [Color(0xFF67A7FF), Color(0xFF9A7BFF)],
            onTap: onOpenAttendance,
          ),
          _MemberUtilityPill(
            icon: Icons.settings_rounded,
            title: 'Settings',
            subtitle: 'Account, alerts, logout',
            colors: const [Color(0xFF9A7BFF), Color(0xFFFF8D5C)],
            onTap: onOpenSettings,
          ),
        ];

        if (compact) {
          return Column(
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0) const SizedBox(height: 10),
                children[index],
              ],
            ],
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0) const SizedBox(width: 12),
                SizedBox(
                  width: (constraints.maxWidth - 12) / 2,
                  child: children[index],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MemberUtilityPill extends StatelessWidget {
  const _MemberUtilityPill({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.stroke.withValues(alpha: 0.72)),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _DashboardPillButton extends StatelessWidget {
  const _DashboardPillButton({
    required this.label,
    required this.onTap,
    required this.filled,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 48,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          gradient: filled
              ? const LinearGradient(
                  colors: [AppColors.primaryBright, AppColors.primary],
                )
              : null,
          color: filled ? null : Colors.white.withValues(alpha: 0.70),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: filled
                ? Colors.transparent
                : AppColors.stroke.withValues(alpha: 0.72),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: filled ? Colors.white : AppColors.textPrimary,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _DashboardTopBar extends StatelessWidget {
  const _DashboardTopBar({
    required this.firstName,
    required this.userLabel,
    required this.unreadNotifications,
    required this.onOpenNotifications,
    required this.onOpenProfile,
  });

  final String firstName;
  final String userLabel;
  final int unreadNotifications;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hi, $firstName',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ready to move today',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.stroke),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 14,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  userLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _DashboardIconButton(
            icon: Icons.notifications_none_rounded,
            count: unreadNotifications,
            onTap: onOpenNotifications,
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: onOpenProfile,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.surface, AppColors.surfaceStrong],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.stroke),
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: AppColors.textPrimary,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _DashboardIconButton extends StatelessWidget {
  const _DashboardIconButton({
    required this.icon,
    required this.onTap,
    this.count = 0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.surface, AppColors.surfaceStrong],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.stroke),
            ),
            child: Icon(icon, color: AppColors.textPrimary, size: 22),
          ),
          if (count > 0)
            Positioned(
              top: -3,
              right: -3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: AppColors.accentNeon,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.surface, width: 2),
                ),
                alignment: Alignment.center,
                child: Text(
                  count > 9 ? '9+' : '$count',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _DashboardMetricGrid extends StatelessWidget {
  const _DashboardMetricGrid({required this.metrics});

  final List<_DashboardMetricData> metrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 680 ? 2 : 4;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: metrics.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: 112,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
          ),
          itemBuilder: (context, index) =>
              _DashboardMetricCard(data: metrics[index]),
        );
      },
    );
  }
}

// ignore: unused_element
class _DashboardMetricCard extends StatelessWidget {
  const _DashboardMetricCard({required this.data});

  final _DashboardMetricData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PremiumCard(
      padding: const EdgeInsets.all(14),
      glowColor: data.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(data.icon, color: data.color, size: 18),
              ),
              const Spacer(),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: data.color,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            data.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            data.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            data.helper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _DashboardHeroCard extends StatelessWidget {
  const _DashboardHeroCard({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.progress,
    required this.progressLabel,
    required this.primaryActionLabel,
    required this.secondaryActionLabel,
    required this.onPrimaryAction,
    required this.onSecondaryAction,
    required this.chips,
  });

  final String title;
  final String subtitle;
  final String badge;
  final double progress;
  final String progressLabel;
  final String primaryActionLabel;
  final String secondaryActionLabel;
  final VoidCallback onPrimaryAction;
  final VoidCallback onSecondaryAction;
  final List<_DashboardChipData> chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 420;
        final ultraCompact = constraints.maxWidth < 360;
        final radius = compact ? 28.0 : 34.0;
        final padding = compact ? 18.0 : 22.0;
        final titleStyle =
            (compact
                    ? theme.textTheme.titleLarge
                    : theme.textTheme.headlineSmall)
                ?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  height: 1.08,
                );
        final subtitleStyle =
            (compact ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
                ?.copyWith(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontWeight: FontWeight.w500,
                );

        return Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                AppColors.primaryBright,
                AppColors.primary,
                AppColors.accentPurple,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.18),
                blurRadius: compact ? 22 : 28,
                offset: Offset(0, compact ? 12 : 16),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(
              children: [
                Positioned(
                  top: compact ? -28 : -34,
                  right: compact ? -18 : -10,
                  child: Container(
                    width: compact ? 132 : 170,
                    height: compact ? 132 : 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                Positioned(
                  bottom: compact ? -36 : -44,
                  left: compact ? -34 : -24,
                  child: Container(
                    width: compact ? 120 : 140,
                    height: compact ? 120 : 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(padding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 10 : 12,
                          vertical: compact ? 6 : 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Text(
                          badge,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      SizedBox(height: compact ? 12 : 16),
                      Builder(
                        builder: (context) {
                          final details = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: titleStyle),
                              SizedBox(height: compact ? 8 : 10),
                              Text(subtitle, style: subtitleStyle),
                              SizedBox(height: compact ? 14 : 18),
                              Wrap(
                                spacing: compact ? 8 : 10,
                                runSpacing: compact ? 8 : 10,
                                children: chips
                                    .map(
                                      (chip) => _DashboardHeroChip(
                                        data: chip,
                                        compact: compact,
                                      ),
                                    )
                                    .toList(),
                              ),
                              SizedBox(height: compact ? 14 : 18),
                              ultraCompact
                                  ? Column(
                                      children: [
                                        SizedBox(
                                          width: double.infinity,
                                          child: _ReferenceMiniButton(
                                            title: primaryActionLabel,
                                            onPressed: onPrimaryAction,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        SizedBox(
                                          width: double.infinity,
                                          child: _ReferenceMiniButton(
                                            title: secondaryActionLabel,
                                            secondary: true,
                                            onPressed: onSecondaryAction,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Row(
                                      children: [
                                        Expanded(
                                          child: _ReferenceMiniButton(
                                            title: primaryActionLabel,
                                            onPressed: onPrimaryAction,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: _ReferenceMiniButton(
                                            title: secondaryActionLabel,
                                            secondary: true,
                                            onPressed: onSecondaryAction,
                                          ),
                                        ),
                                      ],
                                    ),
                            ],
                          );
                          final orb = _DashboardHeroProgressOrb(
                            progress: progress,
                            progressLabel: progressLabel,
                            compact: compact,
                          );

                          if (compact) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                details,
                                const SizedBox(height: 16),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: orb,
                                ),
                              ],
                            );
                          }

                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: details),
                              const SizedBox(width: 18),
                              orb,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ignore: unused_element
class _DashboardHeroChip extends StatelessWidget {
  const _DashboardHeroChip({required this.data, required this.compact});

  final _DashboardChipData data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 8 : 9,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(compact ? 14 : 16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(data.icon, size: compact ? 14 : 15, color: Colors.white),
          SizedBox(width: compact ? 6 : 8),
          Text(
            data.label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _DashboardHeroProgressOrb extends StatelessWidget {
  const _DashboardHeroProgressOrb({
    required this.progress,
    required this.progressLabel,
    required this.compact,
  });

  final double progress;
  final String progressLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outerSize = compact ? 108.0 : 124.0;
    final innerSize = compact ? 86.0 : 100.0;
    return Container(
      width: outerSize,
      height: outerSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: progress),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => SizedBox(
              width: innerSize,
              height: innerSize,
              child: CircularProgressIndicator(
                value: value,
                strokeWidth: compact ? 8 : 10,
                backgroundColor: Colors.white.withValues(alpha: 0.22),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                progressLabel,
                style:
                    (compact
                            ? theme.textTheme.titleLarge
                            : theme.textTheme.headlineSmall)
                        ?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
              ),
              Text(
                'readiness',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.82),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _DashboardSectionHeader extends StatelessWidget {
  const _DashboardSectionHeader({
    required this.title,
    required this.subtitle,
    // ignore: unused_element_parameter
    this.trailingLabel,
    // ignore: unused_element_parameter
    this.onTrailingTap,
  });

  final String title;
  final String subtitle;
  final String? trailingLabel;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (trailingLabel != null)
          TextButton(
            onPressed: onTrailingTap,
            child: Text(
              trailingLabel!,
              style: theme.textTheme.labelLarge?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    );
  }
}

// ignore: unused_element
class _DashboardTodayPlanCard extends StatelessWidget {
  const _DashboardTodayPlanCard({
    required this.hasPlan,
    required this.title,
    required this.subtitle,
    required this.duration,
    required this.status,
    required this.onOpenWorkout,
  });

  final bool hasPlan;
  final String title;
  final String subtitle;
  final String duration;
  final String status;
  final VoidCallback onOpenWorkout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PremiumCard(
      glowColor: hasPlan ? AppColors.accentPurple : AppColors.primaryBright,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 72,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: hasPlan
                    ? const [AppColors.accentPurple, AppColors.accentNeon]
                    : const [AppColors.primaryBright, AppColors.primary],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: (hasPlan ? AppColors.accentPurple : AppColors.primary)
                      .withValues(alpha: 0.20),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(
              hasPlan ? Icons.fitness_center_rounded : Icons.add_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Today Plan',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _CompactStatusPill(label: status),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$subtitle • $duration',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 38,
                  width: 142,
                  child: _ReferenceMiniButton(
                    title: hasPlan ? 'Open Workout' : 'Choose Plan',
                    onPressed: onOpenWorkout,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _DashboardTrainerStrip extends StatelessWidget {
  const _DashboardTrainerStrip({
    required this.hasTrainer,
    required this.trainerName,
    required this.workoutLabel,
    required this.onTap,
  });

  final bool hasTrainer;
  final String trainerName;
  final String workoutLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PremiumCard(
      onTap: onTap,
      glowColor: hasTrainer ? AppColors.primary : AppColors.accentNeon,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: hasTrainer
                    ? const [AppColors.primaryBright, AppColors.primary]
                    : const [AppColors.accentNeon, AppColors.accentPurple],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              hasTrainer ? Icons.person_rounded : Icons.lock_outline_rounded,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasTrainer ? trainerName : 'Trainer support',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  hasTrainer
                      ? workoutLabel
                      : 'Connect with a gym to unlock coaching',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Icon(
            hasTrainer ? Icons.chat_bubble_rounded : Icons.north_east_rounded,
            color: AppColors.primary,
            size: 20,
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _CompactStatusPill extends StatelessWidget {
  const _CompactStatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.primary,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ignore: unused_element
class _DashboardWeeklyActivityCard extends StatelessWidget {
  const _DashboardWeeklyActivityCard({
    required this.checkedInToday,
    required this.streakDays,
    required this.weeklyBars,
  });

  final bool checkedInToday;
  final int streakDays;
  final List<double> weeklyBars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 380;
        return PremiumCard(
          glowColor: AppColors.primaryBright,
          padding: EdgeInsets.all(compact ? 18 : 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Weekly Activity',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          checkedInToday
                              ? 'Attendance is live today'
                              : streakDays > 0
                              ? '$streakDays day workout streak'
                              : 'No active streak yet',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '7 days',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: compact ? 16 : 18),
              SizedBox(
                height: compact ? 148 : 170,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(weeklyBars.length, (index) {
                    final bar = weeklyBars[index];
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.18, end: bar),
                              duration: Duration(
                                milliseconds: 350 + (index * 90),
                              ),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) => Container(
                                height:
                                    (compact ? 24 : 28) +
                                    (value * (compact ? 92 : 108)),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: index == weeklyBars.length - 1
                                        ? const [
                                            AppColors.accentNeon,
                                            AppColors.accentPurple,
                                          ]
                                        : const [
                                            AppColors.primaryBright,
                                            AppColors.primary,
                                          ],
                                    begin: Alignment.bottomCenter,
                                    end: Alignment.topCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              const ['S', 'M', 'T', 'W', 'T', 'F', 'S'][index],
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ignore: unused_element
class _ReferenceMiniButton extends StatelessWidget {
  const _ReferenceMiniButton({
    required this.title,
    required this.onPressed,
    this.secondary = false,
  });

  final String title;
  final VoidCallback onPressed;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(25),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: secondary
                ? const [AppColors.accentNeon, AppColors.accentPurple]
                : const [AppColors.primaryBright, AppColors.primary],
          ),
          borderRadius: BorderRadius.circular(25),
          boxShadow: const [
            BoxShadow(
              color: Colors.black12,
              blurRadius: 1,
              offset: Offset(0, 0.5),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _ReferenceWorkoutRow extends StatelessWidget {
  const _ReferenceWorkoutRow({
    required this.title,
    required this.meta,
    required this.progress,
    required this.onTap,
  });

  final String title;
  final String meta;
  final double progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2)],
        ),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.primaryBright, AppColors.primary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.fitness_center_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    meta,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(7.5),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 14,
                      backgroundColor: Colors.grey.shade100,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onTap,
              icon: const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ignore: unused_element
class _FeatureLockedCard extends StatelessWidget {
  const _FeatureLockedCard({
    required this.title,
    required this.message,
    required this.icon,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(icon, color: AppColors.primaryBright),
          ),
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _WorkoutPage extends StatefulWidget {
  const _WorkoutPage({
    super.key,
    required this.userName,
    required this.plans,
    required this.history,
    required this.logbookSummary,
    required this.repository,
    required this.independentTrainers,
    required this.workoutDaySelectionEnabled,
    required this.onOpenWorkoutBook,
    required this.restoreActiveSession,
    this.initialPlanId,
    this.onPlanConsumed,
  });

  final String userName;
  final List<Map<String, dynamic>> plans;
  final List<Map<String, dynamic>> history;
  final Map<String, dynamic> logbookSummary;
  final MemberRepository repository;
  final List<Map<String, dynamic>> independentTrainers;
  final bool workoutDaySelectionEnabled;
  final VoidCallback onOpenWorkoutBook;
  final bool restoreActiveSession;
  final int? initialPlanId;
  final VoidCallback? onPlanConsumed;

  @override
  State<_WorkoutPage> createState() => __WorkoutPageState();
}

class __WorkoutPageState extends State<_WorkoutPage>
    with WidgetsBindingObserver {
  final _planIdController = TextEditingController();
  final Map<int, List<Map<String, dynamic>>> _exerciseHistoryCache =
      <int, List<Map<String, dynamic>>>{};
  final Map<int, bool> _exerciseHistoryLoading = <int, bool>{};
  final Map<int, String?> _exerciseHistoryError = <int, String?>{};
  List<Map<String, dynamic>> _workoutHistory = const [];
  int? _activeSessionId;
  DateTime? _activeStartedAt;
  String? _activePlanDayLabel;
  List<Map<String, dynamic>> _sessionExercises = const [];
  bool _startingWorkout = false;
  bool _completingWorkout = false;
  bool _addingExercise = false;
  bool _customExerciseLibraryLoading = false;
  bool _showPrAchievement = false;
  int? _restExerciseIndex;
  int _restRemainingSeconds = 0;
  int _restTotalSeconds = 0;
  Timer? _restTimer;
  DateTime? _restEndsAt;
  Timer? _workTimer;
  Timer? _draftSaveTimer;
  DateTime? _workStartedAt;
  int? _workExerciseIndex;
  int? _workSetIndex;
  int _workElapsedSeconds = 0;
  List<Map<String, dynamic>> _customExerciseLibrary = const [];
  int? _selectedRelationshipId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _workoutHistory = widget.history
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final initialPlanId =
        widget.initialPlanId ??
        (widget.plans.firstOrNull?['id'] as num?)?.toInt();
    if (initialPlanId != null) {
      _planIdController.text = '$initialPlanId';
    }
    if (widget.restoreActiveSession) {
      scheduleMicrotask(_restoreActiveSessionIfAny);
    }
  }

  @override
  void didUpdateWidget(covariant _WorkoutPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.history != widget.history && _activeSessionId == null) {
      _workoutHistory = widget.history
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    if (_planIdController.text.trim().isEmpty) {
      final initialPlanId =
          widget.initialPlanId ??
          (widget.plans.firstOrNull?['id'] as num?)?.toInt();
      if (initialPlanId != null) {
        _planIdController.text = '$initialPlanId';
      }
    }
    if (widget.initialPlanId != null &&
        widget.initialPlanId != oldWidget.initialPlanId) {
      _planIdController.text = '${widget.initialPlanId}';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onPlanConsumed?.call();
      });
    }
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    _workTimer?.cancel();
    _draftSaveTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    _planIdController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshRestTimerFromClock();
      _refreshWorkTimerFromClock();
      _syncWakeLock();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _draftSaveTimer?.cancel();
      unawaited(_saveWorkoutDraft());
    }
  }

  void _syncWakeLock() {
    if (_activeSessionId != null) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final visiblePlans = _visiblePlans();
    final personalRecords =
        (widget.logbookSummary['personal_records'] as List<dynamic>? ??
                const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
    final selectedPlan = visiblePlans.firstWhere(
      (plan) =>
          _planIdController.text.trim().isNotEmpty &&
          plan['id']?.toString() == _planIdController.text.trim(),
      orElse: () => visiblePlans.firstOrNull ?? const <String, dynamic>{},
    );
    final activeDuration = _activeStartedAt == null
        ? null
        : DateTime.now().difference(_activeStartedAt!);
    final totalVolume = _sessionExercises.fold<double>(
      0,
      (sum, exercise) => sum + _exerciseVolume(exercise),
    );
    final completedExercises = _sessionExercises.where((exercise) {
      final mode = exercise['tracking_mode']?.toString() ?? 'reps';
      return (exercise['sets'] as List<dynamic>? ?? const []).any(
        (item) => _setHasActual(mode, Map<String, dynamic>.from(item as Map)),
      );
    }).length;

    final selectedPlanDays = selectedPlan['days'] is List
        ? (selectedPlan['days'] as List).length
        : 0;
    final selectedGoal =
        selectedPlan['goal']?.toString() ?? 'Build a stronger routine';
    final selectedPlanId = _selectedPlanId();
    final hasAssignedPlans = visiblePlans.isNotEmpty;
    final selectedPlanNeedsDays =
        widget.workoutDaySelectionEnabled &&
        hasAssignedPlans &&
        selectedPlan.isNotEmpty &&
        selectedPlanDays == 0;
    final canStartWorkout =
        !_startingWorkout && _activeSessionId == null && !selectedPlanNeedsDays;
    final historyPreview = _workoutHistory.take(4).toList();
    final firstName = firstNameFromFullName(widget.userName);
    const showLiveSessionHeroCard = bool.fromEnvironment(
      'SHOW_LIVE_SESSION_HERO_CARD',
    );
    final restTimerVisible =
        _restExerciseIndex != null && _restRemainingSeconds > 0;
    final restExerciseName =
        restTimerVisible && _sessionExercises.length > _restExerciseIndex!
        ? (Map<String, dynamic>.from(
                _sessionExercises[_restExerciseIndex!]['exercise'] as Map? ??
                    const {},
              )['name']?.toString() ??
              'Exercise')
        : 'Exercise';

    final content = ListView(
      padding: EdgeInsets.zero,
      physics: const BouncingScrollPhysics(),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: MemberPageGreetingHeader(
            firstName: firstName,
            subtitle: 'Workout tracker ready for today\'s session.',
            actions: [
              MemberHeaderActionButton(
                icon: Icons.history_rounded,
                onTap: _openLogbook,
                tooltip: 'Workout history',
              ),
              GuideTarget(
                id: 'member_train_v1/books',
                enabled: _activeSessionId == null,
                child: MemberHeaderActionButton(
                  icon: Icons.menu_book_rounded,
                  onTap: widget.onOpenWorkoutBook,
                  tooltip: 'Workout book',
                ),
              ),
            ],
          ),
        ),
        if (widget.independentTrainers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('All plans'),
                    selected: _selectedRelationshipId == null,
                    onSelected: (_) => setState(() {
                      _selectedRelationshipId = null;
                      _planIdController.clear();
                    }),
                  ),
                  const SizedBox(width: 8),
                  ...widget.independentTrainers.map((relationship) {
                    final relationshipId = (relationship['id'] as num?)
                        ?.toInt();
                    final accessActive = relationship['access_active'] != false;
                    final trainer = _recordMap(
                      relationship['trainer'] ?? relationship['trainer_user'],
                    );
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        avatar: const Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                        ),
                        label: Text(
                          '${trainer['name']?.toString() ?? 'Independent trainer'}${accessActive ? '' : ' (paused)'}',
                        ),
                        selected:
                            relationshipId != null &&
                            _selectedRelationshipId == relationshipId,
                        onSelected: relationshipId == null || !accessActive
                            ? null
                            : (_) => setState(() {
                                _selectedRelationshipId = relationshipId;
                                final first = widget.plans.firstWhere(
                                  (plan) =>
                                      (plan['independent_trainer_member_relationship_id']
                                              as num?)
                                          ?.toInt() ==
                                      relationshipId,
                                  orElse: () => const {},
                                );
                                _planIdController.text =
                                    first['id']?.toString() ?? '';
                              }),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        if (showLiveSessionHeroCard)
          _FitLifeWorkoutHeader(
            active: _activeSessionId != null,
            planCount: visiblePlans.length,
            exerciseCount: _sessionExercises.length,
            totalVolume: totalVolume,
            duration: activeDuration ?? Duration.zero,
            onOpenBook: widget.onOpenWorkoutBook,
            onOpenLogbook: _openLogbook,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_workExerciseIndex != null) ...[
                _WorkTimerOverlay(
                  elapsedSeconds: _workElapsedSeconds,
                  onFinish: _finishWorkTimer,
                  onCancel: _cancelWorkTimer,
                ),
                const SizedBox(height: 18),
              ],
              if (_activeSessionId != null) ...[
                RevealOnBuild(
                  child: _FitLifeWorkoutStats(
                    completedExercises: completedExercises,
                    totalExercises: _sessionExercises.length,
                    totalVolume: _formatVolume(totalVolume),
                    planDays: selectedPlanDays,
                  ),
                ),
                const SizedBox(height: 22),
              ],
              _FitLifeSectionHeader(
                title: _activeSessionId == null
                    ? 'Choose Workout'
                    : 'Workout Session',
                actionLabel: visiblePlans.isEmpty
                    ? null
                    : visiblePlans.length > 1
                    ? 'Change'
                    : 'Library',
                onAction: visiblePlans.isEmpty
                    ? null
                    : visiblePlans.length > 1
                    ? () => _openPlanPicker(visiblePlans)
                    : widget.onOpenWorkoutBook,
              ),
              const SizedBox(height: 12),
              if (_activeSessionId != null)
                GuideTarget(
                  id: 'member_active_workout_v1/active',
                  child: _ActiveWorkoutMiniBar(
                    duration: activeDuration ?? Duration.zero,
                    exerciseCount: _sessionExercises.length,
                    totalVolume: totalVolume,
                    dayLabel: _activePlanDayLabel,
                  ),
                )
              else if (visiblePlans.isEmpty)
                _FitLifeEmptyPanel(
                  title: 'No assigned workout yet',
                  message:
                      'Start a custom workout now and add exercises from the exercise library, or open the workout book to adopt a plan.',
                  icon: Icons.fitness_center_rounded,
                )
              else
                RevealOnBuild(
                  child: _FitLifeWorkoutPlanRow(
                    plan: selectedPlan,
                    selected: true,
                    onTap: visiblePlans.length > 1
                        ? () => _openPlanPicker(visiblePlans)
                        : null,
                  ),
                ),
              if (_activeSessionId == null) ...[
                const SizedBox(height: 18),
                GuideTarget(
                  id: 'member_train_v1/start',
                  child: _FitLifePrimaryAction(
                    label: _startingWorkout
                        ? 'Starting workout...'
                        : hasAssignedPlans
                        ? (selectedPlanId != null
                              ? (widget.workoutDaySelectionEnabled &&
                                        selectedPlanDays > 1
                                    ? 'Choose Day & Start'
                                    : 'Start Workout')
                              : 'Select Workout Plan')
                        : 'Start Custom Workout',
                    icon: Icons.play_arrow_rounded,
                    loading: _startingWorkout,
                    enabled:
                        canStartWorkout &&
                        (!hasAssignedPlans || selectedPlanId != null),
                    onTap: _startWorkout,
                  ),
                ),
              ],
              if (hasAssignedPlans &&
                  selectedPlan.isNotEmpty &&
                  _activeSessionId == null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    StatusBadge(
                      label: '$selectedPlanDays workout days',
                      color: AppColors.primaryBright,
                    ),
                    StatusBadge(label: selectedGoal, color: AppColors.primary),
                  ],
                ),
                if (selectedPlanNeedsDays) ...[
                  const SizedBox(height: 10),
                  _WorkoutPlanWarning(
                    message: selectedPlan['is_member_editable'] == true
                        ? 'Add at least one workout day to this personal plan before starting.'
                        : 'This plan has no workout days yet. Ask your trainer or gym to complete it.',
                  ),
                ],
              ],
              if (_activeSessionId != null) ...[
                const SizedBox(height: 24),
                _FitLifeSectionHeader(
                  title: 'Active Exercises',
                  actionLabel: _addingExercise ? 'Adding...' : 'Add',
                  onAction: _addingExercise ? null : _openAddExerciseSheet,
                ),
                const SizedBox(height: 12),
                if (_sessionExercises.isEmpty)
                  _FitLifeEmptyPanel(
                    title: 'No exercises loaded',
                    message: visiblePlans.isEmpty
                        ? 'Add custom exercises from the exercise library, or end the workout below.'
                        : 'Add exercises from your assigned workout library, or end the workout below.',
                    icon: Icons.playlist_add_rounded,
                  )
                else ...[
                  ..._sessionExercises.asMap().entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_startsWorkoutGroup(entry.key)) ...[
                            _WorkoutGroupHeader(exercise: entry.value),
                            const SizedBox(height: 10),
                          ],
                          GuideTarget(
                            id: 'member_active_workout_v1/exercise',
                            enabled: entry.key == 0,
                            child: _WorkoutExerciseCard(
                              exercise: entry.value,
                              initiallyExpanded: entry.key == 0,
                              previousBest: _recordForExercise(
                                personalRecords,
                                entry.value,
                              ),
                              recentHistory:
                                  _exerciseHistoryCache[_exerciseId(
                                    entry.value,
                                  )] ??
                                  const [],
                              historyLoading:
                                  _exerciseHistoryLoading[_exerciseId(
                                    entry.value,
                                  )] ==
                                  true,
                              historyError:
                                  _exerciseHistoryError[_exerciseId(
                                    entry.value,
                                  )],
                              onLoadHistory: () =>
                                  _loadExerciseHistory(entry.value),
                              onAddSet: () => _addSet(entry.key),
                              onDuplicateLastSet: () =>
                                  _duplicateLastSet(entry.key),
                              onUpdateExerciseNotes: (value) =>
                                  _updateExerciseNotes(entry.key, value),
                              onUpdateSet: (setIndex, field, value) =>
                                  _updateSet(entry.key, setIndex, field, value),
                              onDeleteSet: (setIndex) =>
                                  _deleteSet(entry.key, setIndex),
                              onSkipExercise: () => _skipExercise(entry.key),
                              onStartRest: (seconds) => _startRest(
                                entry.key,
                                _groupAwareRestSeconds(entry.key, seconds),
                              ),
                              runningWorkSetIndex:
                                  _workExerciseIndex == entry.key
                                  ? _workSetIndex
                                  : null,
                              workElapsedSeconds:
                                  _workExerciseIndex == entry.key
                                  ? _workElapsedSeconds
                                  : 0,
                              onStartWork: (setIndex) =>
                                  _startWorkTimer(entry.key, setIndex),
                              onFinishWork: _finishWorkTimer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                GuideTarget(
                  id: 'member_active_workout_v1/finish',
                  child: _FitLifePrimaryAction(
                    label: _completingWorkout
                        ? (_sessionExercises.isEmpty
                              ? 'Ending workout...'
                              : 'Completing workout...')
                        : (_sessionExercises.isEmpty
                              ? 'End Workout'
                              : 'Complete Workout'),
                    icon: _sessionExercises.isEmpty
                        ? Icons.stop_circle_rounded
                        : Icons.emoji_events_rounded,
                    loading: _completingWorkout,
                    enabled: !_completingWorkout,
                    gradient: const [
                      AppColors.primaryBright,
                      AppColors.primary,
                    ],
                    onTap: _completeWorkout,
                  ),
                ),
              ],
              if (_showPrAchievement) ...[
                const SizedBox(height: 18),
                PulseGlow(
                  enabled: true,
                  glowColor: AppColors.primaryBright,
                  child: _FitLifeAchievementPanel(
                    title: 'New personal record',
                    message: 'Your latest session unlocked a new best.',
                  ),
                ),
              ],
              const SizedBox(height: 24),
              _FitLifeSectionHeader(
                title: 'Latest Activity',
                actionLabel: 'Logbook',
                onAction: _openLogbook,
              ),
              const SizedBox(height: 12),
              if (historyPreview.isEmpty)
                _FitLifeEmptyPanel(
                  title: 'No workout history yet',
                  message:
                      'Complete your first workout to unlock trends, PRs, and volume history.',
                  icon: Icons.insights_rounded,
                  actionLabel: canStartWorkout
                      ? (hasAssignedPlans
                            ? (selectedPlanId != null ? 'Start Workout' : null)
                            : 'Start Custom Workout')
                      : null,
                  onAction: canStartWorkout ? _startWorkout : null,
                )
              else
                ...historyPreview.asMap().entries.map(
                  (entry) => RevealOnBuild(
                    delay: Duration(milliseconds: 45 * entry.key),
                    child: _FitLifeHistoryRow(
                      title:
                          entry.value['session_date']?.toString() ?? 'Session',
                      subtitle: _historySubtitle(entry.value),
                      index: entry.key,
                      onTap: _openLogbook,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !restTimerVisible,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              reverseDuration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: restTimerVisible
                  ? GestureDetector(
                      key: const ValueKey('rest-timer-dialog'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.42),
                        child: SafeArea(
                          child: Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 440,
                                ),
                                child: GuideTarget(
                                  id: 'member_rest_v1/rest',
                                  child: _RestTimerOverlay(
                                    exerciseName: restExerciseName,
                                    remainingSeconds: _restRemainingSeconds,
                                    totalSeconds: _restTotalSeconds,
                                    onSubtract: () => _adjustRest(-15),
                                    onAdd: () => _adjustRest(15),
                                    onSkip: _skipRest,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('rest-timer-hidden')),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _startWorkout() async {
    final messenger = ScaffoldMessenger.of(context);
    final selectedPlanId = _selectedPlanId();

    if (widget.plans.isNotEmpty && selectedPlanId == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Select an assigned workout plan before starting a workout.',
          ),
        ),
      );
      return;
    }

    Map<String, dynamic>? selectedDay;
    if (selectedPlanId != null && widget.workoutDaySelectionEnabled) {
      final selectedPlan = widget.plans.firstWhere(
        (plan) => (plan['id'] as num?)?.toInt() == selectedPlanId,
        orElse: () => const <String, dynamic>{},
      );
      final selectableDays = _planDays(selectedPlan);
      if (selectableDays.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'This workout plan has no workout days. Update the plan or ask your trainer for help.',
            ),
          ),
        );
        return;
      }
      selectedDay = await _chooseWorkoutDay(selectedPlan);
      if (selectedDay == null) {
        return;
      }
    }

    final preWorkout = await _askPreWorkoutWeight();
    if (preWorkout == null) {
      return;
    }

    setState(() => _startingWorkout = true);

    try {
      if (_activeSessionId != null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('A workout session is already active.')),
        );
        return;
      }
      final response = await widget.repository.startWorkout({
        ...workoutStartPayload(
          workoutPlanId: selectedPlanId,
          workoutPlanDayId: (selectedDay?['id'] as num?)?.toInt(),
          sessionDate: indiaNow().toIso8601String().split('T').first,
        ),
        ...preWorkout,
      });
      final data = Map<String, dynamic>.from(
        response['data'] as Map? ?? const {},
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _activeSessionId =
            (data['id'] as num?)?.toInt() ??
            (data['session'] is Map
                ? (Map<String, dynamic>.from(data['session'] as Map)['id']
                          as num?)
                      ?.toInt()
                : null);
        _activeStartedAt =
            tryParseIndiaDate(data['started_at']?.toString() ?? '') ??
            indiaNow();
        _activePlanDayLabel = _sessionDayLabel(data);
        _sessionExercises = _normalizeSessionExercises(data['exercises']);
        _showPrAchievement = false;
        _restExerciseIndex = null;
        _restRemainingSeconds = 0;
        _restTotalSeconds = 0;
      });
      _syncWakeLock();
      messenger.showSnackBar(
        const SnackBar(content: Text('Workout session started.')),
      );
    } catch (exception) {
      final message = exception.toString().toLowerCase();
      if (message.contains('active workout session')) {
        await _restoreActiveSessionIfAny(forceReloadHistory: true);
      }
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    } finally {
      if (mounted) {
        setState(() => _startingWorkout = false);
      }
    }
  }

  Future<void> _completeWorkout() async {
    final sessionId = _activeSessionId;
    if (sessionId == null) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final endingWithoutExercises = _sessionExercises.isEmpty;
    _draftSaveTimer?.cancel();
    setState(() => _completingWorkout = true);

    try {
      final response = await widget.repository
          .completeWorkoutSession(sessionId, {
            'completed_at': indiaNow().toIso8601String(),
            'notes': 'Completed from member app',
            'exercises': _buildCompletionPayload(),
          });
      final data = Map<String, dynamic>.from(
        response['data'] as Map? ?? const {},
      );
      final summary = Map<String, dynamic>.from(
        data['completion_summary'] as Map? ?? const {},
      );
      final newRecordIds =
          summary['new_personal_record_exercise_ids'] as List<dynamic>? ??
          const [];

      if (!mounted) {
        return;
      }

      setState(() {
        _activeSessionId = null;
        _activeStartedAt = null;
        _activePlanDayLabel = null;
        _workoutHistory = [
          Map<String, dynamic>.from(response['data'] as Map? ?? const {}),
          ..._workoutHistory.where(
            (item) => (item['id'] as num?)?.toInt() != sessionId,
          ),
        ];
        _sessionExercises = const [];
        _showPrAchievement = newRecordIds.isNotEmpty;
        _restExerciseIndex = null;
        _restRemainingSeconds = 0;
        _restTotalSeconds = 0;
      });
      _cancelWorkTimer();
      _cancelRestNotification();
      _syncWakeLock();
      await _showCompletionCelebration(context, newRecordIds.isNotEmpty);
      if (mounted && summary.isNotEmpty) {
        await _showWorkoutSummary(summary);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            endingWithoutExercises
                ? 'Workout ended successfully.'
                : 'Workout completed successfully.',
          ),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    } finally {
      if (mounted) {
        setState(() => _completingWorkout = false);
      }
    }
  }

  List<Map<String, dynamic>> _normalizeSessionExercises(Object? raw) {
    final items = (raw as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    return items.map((exercise) {
      final mode = exercise['tracking_mode']?.toString() ?? 'reps';
      final sets = (exercise['sets'] as List<dynamic>? ?? const []).map((set) {
        final normalized = Map<String, dynamic>.from(set as Map);
        if (exercise['is_per_side'] == true && normalized['side'] == null) {
          normalized['side'] = 'both';
        }
        return normalized;
      }).toList();
      final plannedSets = (exercise['planned_sets'] as num?)?.toInt() ?? 0;
      if (sets.isEmpty && plannedSets > 0) {
        for (var index = 0; index < plannedSets; index++) {
          sets.add({
            'set_number': index + 1,
            'reps': 0,
            'duration_seconds': 0,
            'distance_meters': 0,
            'speed_kph': 0,
            'pace_seconds_per_km': 0,
            'weight': (exercise['target_weight'] as num?)?.toDouble() ?? 0,
            'rest_seconds':
                (exercise['rest_timer_seconds'] as num?)?.toInt() ?? 60,
            'notes': null,
            'side': exercise['is_per_side'] == true ? 'both' : null,
            'is_completed': false,
          });
        }
      }

      return {
        ...exercise,
        'tracking_mode': mode,
        'performed_status': exercise['performed_status'] ?? 'planned',
        'exercise': Map<String, dynamic>.from(
          exercise['exercise'] as Map? ?? const {},
        ),
        'sets': sets,
        'notes_controller_seed': exercise['notes']?.toString() ?? '',
      };
    }).toList();
  }

  List<Map<String, dynamic>> _buildCompletionPayload() {
    return _sessionExercises.expand((exercise) {
      final mode = exercise['tracking_mode']?.toString() ?? 'reps';
      final exerciseId =
          (exercise['exercise_id'] as num?)?.toInt() ??
          (Map<String, dynamic>.from(
                    exercise['exercise'] as Map? ?? const {},
                  )['id']
                  as num?)
              ?.toInt();
      final sets = (exercise['sets'] as List<dynamic>? ?? const [])
          .map((set) => Map<String, dynamic>.from(set as Map))
          .where((set) => _setHasActual(mode, set))
          .toList();

      // Empty exercises are intentionally omitted. The server marks every
      // unsubmitted session exercise as skipped when completing the workout.
      if (sets.isEmpty) {
        return const <Map<String, dynamic>>[];
      }

      return <Map<String, dynamic>>[
        {
          'id': exercise['id'],
          if (exercise['id'] == null && exerciseId != null)
            'exercise_id': exerciseId,
          'tracking_mode': mode,
          'performed_status': 'completed',
          'notes': exercise['notes']?.toString(),
          'sets': sets.map((set) {
            return {
              'set_number': (set['set_number'] as num?)?.toInt() ?? 1,
              'reps': (set['reps'] as num?)?.toInt() ?? 0,
              'duration_seconds': (set['duration_seconds'] as num?)?.toInt(),
              'distance_meters': (set['distance_meters'] as num?)?.toDouble(),
              'speed_kph': (set['speed_kph'] as num?)?.toDouble(),
              'pace_seconds_per_km':
                  ((set['pace_seconds_per_km'] as num?)?.toInt() ?? 0) > 0
                  ? (set['pace_seconds_per_km'] as num).toInt()
                  : null,
              'weight': (set['weight'] as num?)?.toDouble() ?? 0,
              'rest_seconds': (set['rest_seconds'] as num?)?.toInt() ?? 0,
              if ((set['notes']?.toString().trim() ?? '').isNotEmpty)
                'notes': set['notes']?.toString().trim(),
              if (const {'rir', 'rpe'}.contains(set['effort_scale']))
                'effort_scale': set['effort_scale']?.toString(),
              if (const {'rir', 'rpe'}.contains(set['effort_scale']) &&
                  (set['effort_value'] as num?) != null)
                'effort_value': (set['effort_value'] as num?)?.toDouble(),
              if (const {
                'left',
                'right',
                'both',
                'alternating',
              }.contains(set['side']))
                'side': set['side']?.toString(),
              'is_completed': true,
            };
          }).toList(),
        },
      ];
    }).toList();
  }

  bool _setHasActual(String mode, Map<String, dynamic> set) {
    return switch (mode) {
      'timed' => ((set['duration_seconds'] as num?)?.toInt() ?? 0) > 0,
      'cardio' =>
        ((set['duration_seconds'] as num?)?.toInt() ?? 0) > 0 ||
            ((set['distance_meters'] as num?)?.toDouble() ?? 0) > 0,
      'distance' => ((set['distance_meters'] as num?)?.toDouble() ?? 0) > 0,
      _ => ((set['reps'] as num?)?.toInt() ?? 0) > 0,
    };
  }

  void _scheduleDraftSave() {
    if (_activeSessionId == null) return;
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(
      const Duration(milliseconds: 800),
      () => unawaited(_saveWorkoutDraft()),
    );
  }

  Future<void> _saveWorkoutDraft() async {
    final sessionId = _activeSessionId;
    if (sessionId == null) return;
    try {
      await widget.repository.saveWorkoutProgress(sessionId, {
        'exercises': _sessionExercises.map((exercise) {
          final mode = exercise['tracking_mode']?.toString() ?? 'reps';
          final sets = (exercise['sets'] as List<dynamic>? ?? const [])
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
          return {
            'id': exercise['id'],
            'notes': exercise['notes']?.toString(),
            'performed_status': exercise['performed_status'] == 'skipped'
                ? 'skipped'
                : 'planned',
            'sets': sets.map((set) {
              final pace = (set['pace_seconds_per_km'] as num?)?.toInt() ?? 0;
              return {
                'set_number': (set['set_number'] as num?)?.toInt() ?? 1,
                'reps': (set['reps'] as num?)?.toInt() ?? 0,
                'duration_seconds':
                    (set['duration_seconds'] as num?)?.toInt() ?? 0,
                'distance_meters':
                    (set['distance_meters'] as num?)?.toDouble() ?? 0,
                'speed_kph': (set['speed_kph'] as num?)?.toDouble() ?? 0,
                'pace_seconds_per_km': pace > 0 ? pace : null,
                'weight': (set['weight'] as num?)?.toDouble() ?? 0,
                'rest_seconds': (set['rest_seconds'] as num?)?.toInt() ?? 0,
                'effort_scale': set['effort_scale']?.toString(),
                'effort_value': (set['effort_value'] as num?)?.toDouble(),
                'side': set['side']?.toString(),
                'notes': set['notes']?.toString(),
                'is_completed': _setHasActual(mode, set),
              };
            }).toList(),
          };
        }).toList(),
        'runtime_state': {
          'rest_exercise_index': _restExerciseIndex,
          'rest_ends_at': _restEndsAt?.toUtc().toIso8601String(),
          'rest_total_seconds': _restTotalSeconds,
          'work_exercise_index': _workExerciseIndex,
          'work_set_index': _workSetIndex,
          'work_started_at': _workStartedAt?.toUtc().toIso8601String(),
        },
      });
    } catch (exception) {
      debugPrint('[workout] draft autosave skipped: $exception');
    }
  }

  Future<void> _loadExerciseHistory(Map<String, dynamic> exercise) async {
    final exerciseId = _exerciseId(exercise);
    if (exerciseId == null || _exerciseHistoryLoading[exerciseId] == true) {
      return;
    }
    setState(() {
      _exerciseHistoryLoading[exerciseId] = true;
      _exerciseHistoryError[exerciseId] = null;
    });
    try {
      final response = await widget.repository.fetchExerciseHistory(exerciseId);
      final data = Map<String, dynamic>.from(
        response['data'] as Map? ?? const {},
      );
      final history = (data['history'] as List<dynamic>? ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      if (!mounted) {
        return;
      }
      setState(() {
        _exerciseHistoryCache[exerciseId] = history;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() {
        _exerciseHistoryError[exerciseId] = userFacingError(exception);
      });
    } finally {
      if (mounted) {
        setState(() {
          _exerciseHistoryLoading[exerciseId] = false;
        });
      }
    }
  }

  int? _exerciseId(Map<String, dynamic> exercise) {
    return (exercise['exercise_id'] as num?)?.toInt();
  }

  Map<String, dynamic>? _recordForExercise(
    List<Map<String, dynamic>> records,
    Map<String, dynamic> exercise,
  ) {
    final exerciseId = _exerciseId(exercise);
    for (final record in records) {
      if ((record['exercise_id'] as num?)?.toInt() == exerciseId) {
        return record;
      }
    }
    return null;
  }

  void _addSet(int exerciseIndex) {
    setState(() {
      final exercise = Map<String, dynamic>.from(
        _sessionExercises[exerciseIndex],
      );
      final sets = (exercise['sets'] as List<dynamic>? ?? const [])
          .map((set) => Map<String, dynamic>.from(set as Map))
          .toList();
      sets.add({
        'set_number': sets.length + 1,
        'reps': 0,
        'duration_seconds': 0,
        'distance_meters': 0,
        'speed_kph': 0,
        'pace_seconds_per_km': 0,
        'weight': sets.isEmpty ? 0 : sets.last['weight'],
        'rest_seconds': (exercise['rest_timer_seconds'] as num?)?.toInt() ?? 60,
        'notes': null,
        'is_completed': false,
      });
      exercise['sets'] = sets;
      _sessionExercises = _replaceExercise(exerciseIndex, exercise);
    });
    _scheduleDraftSave();
  }

  void _duplicateLastSet(int exerciseIndex) {
    setState(() {
      final exercise = Map<String, dynamic>.from(
        _sessionExercises[exerciseIndex],
      );
      final sets = (exercise['sets'] as List<dynamic>? ?? const [])
          .map((set) => Map<String, dynamic>.from(set as Map))
          .toList();
      if (sets.isEmpty) {
        _addSet(exerciseIndex);
        return;
      }
      final previous = Map<String, dynamic>.from(sets.last);
      sets.add({...previous, 'set_number': sets.length + 1});
      exercise['sets'] = sets;
      _sessionExercises = _replaceExercise(exerciseIndex, exercise);
    });
    _scheduleDraftSave();
  }

  void _deleteSet(int exerciseIndex, int setIndex) {
    setState(() {
      final exercise = Map<String, dynamic>.from(
        _sessionExercises[exerciseIndex],
      );
      final sets = (exercise['sets'] as List<dynamic>? ?? const [])
          .map((set) => Map<String, dynamic>.from(set as Map))
          .toList();
      if (setIndex < 0 || setIndex >= sets.length) {
        return;
      }
      sets.removeAt(setIndex);
      for (var index = 0; index < sets.length; index++) {
        sets[index]['set_number'] = index + 1;
      }
      exercise['sets'] = sets;
      _sessionExercises = _replaceExercise(exerciseIndex, exercise);
    });
    _scheduleDraftSave();
  }

  void _updateExerciseNotes(int exerciseIndex, String value) {
    setState(() {
      final exercise = Map<String, dynamic>.from(
        _sessionExercises[exerciseIndex],
      );
      exercise['notes'] = value;
      _sessionExercises = _replaceExercise(exerciseIndex, exercise);
    });
    _scheduleDraftSave();
  }

  void _skipExercise(int exerciseIndex) {
    final exercise = _sessionExercises[exerciseIndex];
    final mode = exercise['tracking_mode']?.toString() ?? 'reps';
    final hasActual = (exercise['sets'] as List<dynamic>? ?? const []).any(
      (item) => _setHasActual(mode, Map<String, dynamic>.from(item as Map)),
    );
    if (hasActual) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This exercise already has completed work, so it will remain in the workout summary.',
          ),
        ),
      );
      return;
    }
    setState(() {
      final updated = Map<String, dynamic>.from(exercise);
      updated['performed_status'] = 'skipped';
      _sessionExercises = _replaceExercise(exerciseIndex, updated);
    });
    _scheduleDraftSave();
  }

  void _updateSet(int exerciseIndex, int setIndex, String field, String value) {
    setState(() {
      final exercise = Map<String, dynamic>.from(
        _sessionExercises[exerciseIndex],
      );
      final sets = (exercise['sets'] as List<dynamic>? ?? const [])
          .map((set) => Map<String, dynamic>.from(set as Map))
          .toList();
      final set = Map<String, dynamic>.from(sets[setIndex]);
      switch (field) {
        case 'weight':
        case 'distance_meters':
        case 'speed_kph':
        case 'effort_value':
          set[field] = value.trim().isEmpty ? null : double.tryParse(value);
          break;
        case 'reps':
        case 'duration_seconds':
        case 'pace_seconds_per_km':
        case 'rest_seconds':
          set[field] = int.tryParse(value) ?? 0;
          break;
        default:
          set[field] = value.trim().isEmpty ? null : value;
      }
      sets[setIndex] = set;
      exercise['sets'] = sets;
      exercise['performed_status'] = 'planned';
      _sessionExercises = _replaceExercise(exerciseIndex, exercise);
    });
    _scheduleDraftSave();
  }

  bool _startsWorkoutGroup(int exerciseIndex) {
    final key = _sessionExercises[exerciseIndex]['group_key']?.toString();
    if (key == null || key.isEmpty) return false;
    if (exerciseIndex == 0) return true;
    return _sessionExercises[exerciseIndex - 1]['group_key']?.toString() != key;
  }

  int _groupAwareRestSeconds(int exerciseIndex, int plannedRestSeconds) {
    final exercise = _sessionExercises[exerciseIndex];
    final key = exercise['group_key']?.toString();
    if (key == null || key.isEmpty || exercise['rest_after'] != 'group') {
      return plannedRestSeconds;
    }
    final isLastInGroup =
        exerciseIndex == _sessionExercises.length - 1 ||
        _sessionExercises[exerciseIndex + 1]['group_key']?.toString() != key;
    return isLastInGroup
        ? plannedRestSeconds
        : (exercise['transition_seconds'] as num?)?.toInt() ?? 0;
  }

  List<Map<String, dynamic>> _replaceExercise(
    int exerciseIndex,
    Map<String, dynamic> exercise,
  ) {
    final items = _sessionExercises.toList();
    items[exerciseIndex] = exercise;
    return items;
  }

  void _startRest(int exerciseIndex, int seconds) {
    _cancelWorkTimer();
    _restTimer?.cancel();
    if (seconds <= 0) {
      setState(() {
        _restExerciseIndex = null;
        _restRemainingSeconds = 0;
        _restTotalSeconds = 0;
        _restEndsAt = null;
      });
      _cancelRestNotification();
      _scheduleDraftSave();
      return;
    }
    final duration = seconds;
    HapticFeedback.selectionClick();
    setState(() {
      _restExerciseIndex = exerciseIndex;
      _restRemainingSeconds = duration;
      _restTotalSeconds = duration;
      _restEndsAt = indiaNow().add(Duration(seconds: duration));
    });
    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _refreshRestTimerFromClock();
    });
    _scheduleRestNotification();
    _scheduleDraftSave();
  }

  void _scheduleRestNotification() {
    final endsAt = _restEndsAt;
    final exerciseIndex = _restExerciseIndex;
    if (endsAt == null || exerciseIndex == null) return;
    final exercise = exerciseIndex < _sessionExercises.length
        ? Map<String, dynamic>.from(
            _sessionExercises[exerciseIndex]['exercise'] as Map? ?? const {},
          )
        : const <String, dynamic>{};
    unawaited(
      ChatNotificationService()
          .scheduleWorkoutTimer(
            endsAt: endsAt,
            exerciseName: exercise['name']?.toString() ?? 'exercise',
            playSound: true,
            enableVibration: true,
          )
          .catchError((Object exception) {
            debugPrint('[workout] background timer alert skipped: $exception');
          }),
    );
  }

  void _cancelRestNotification() {
    unawaited(
      ChatNotificationService().cancelWorkoutTimer().catchError((
        Object exception,
      ) {
        debugPrint('[workout] timer alert cancellation skipped: $exception');
      }),
    );
  }

  void _refreshRestTimerFromClock() {
    final endsAt = _restEndsAt;
    if (endsAt == null || !mounted) return;
    final remaining = endsAt.difference(indiaNow()).inSeconds;
    if (remaining <= 0) {
      _restTimer?.cancel();
      setState(() {
        _restRemainingSeconds = 0;
        _restExerciseIndex = null;
        _restTotalSeconds = 0;
        _restEndsAt = null;
      });
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
      _cancelRestNotification();
      _scheduleDraftSave();
      return;
    }
    setState(() => _restRemainingSeconds = remaining);
  }

  void _adjustRest(int seconds) {
    final endsAt = _restEndsAt;
    if (endsAt == null) return;
    final adjusted = endsAt.add(Duration(seconds: seconds));
    _restEndsAt = adjusted.isAfter(indiaNow())
        ? adjusted
        : indiaNow().add(const Duration(seconds: 1));
    _restTotalSeconds = math.max(1, _restTotalSeconds + seconds);
    _refreshRestTimerFromClock();
    _scheduleRestNotification();
    _scheduleDraftSave();
  }

  void _skipRest() {
    _restTimer?.cancel();
    setState(() {
      _restExerciseIndex = null;
      _restRemainingSeconds = 0;
      _restTotalSeconds = 0;
      _restEndsAt = null;
    });
    _cancelRestNotification();
    _scheduleDraftSave();
  }

  void _startWorkTimer(int exerciseIndex, int setIndex) {
    _skipRest();
    _workTimer?.cancel();
    setState(() {
      _workExerciseIndex = exerciseIndex;
      _workSetIndex = setIndex;
      _workStartedAt = indiaNow();
      _workElapsedSeconds = 0;
    });
    _workTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _refreshWorkTimerFromClock();
    });
    _scheduleDraftSave();
  }

  void _refreshWorkTimerFromClock() {
    final startedAt = _workStartedAt;
    if (startedAt == null || !mounted) return;
    setState(() {
      _workElapsedSeconds = math.max(
        0,
        DateTime.now().difference(startedAt).inSeconds,
      );
    });
  }

  void _finishWorkTimer() {
    final exerciseIndex = _workExerciseIndex;
    final setIndex = _workSetIndex;
    final elapsed = math.max(1, _workElapsedSeconds);
    if (exerciseIndex != null && setIndex != null) {
      _updateSet(exerciseIndex, setIndex, 'duration_seconds', '$elapsed');
    }
    _cancelWorkTimer();
  }

  void _cancelWorkTimer() {
    _workTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _workExerciseIndex = null;
      _workSetIndex = null;
      _workStartedAt = null;
      _workElapsedSeconds = 0;
    });
    _scheduleDraftSave();
  }

  double _exerciseVolume(Map<String, dynamic> exercise) {
    return (exercise['sets'] as List<dynamic>? ?? const []).fold<double>(0, (
      sum,
      item,
    ) {
      final set = Map<String, dynamic>.from(item as Map);
      return sum +
          (((set['weight'] as num?)?.toDouble() ?? 0) *
              ((set['reps'] as num?)?.toInt() ?? 0));
    });
  }

  String _formatVolume(double value) {
    return '${value.toStringAsFixed(0)} kg';
  }

  String _historySubtitle(Map<String, dynamic> session) {
    final status = _titleCase(session['status']?.toString() ?? 'completed');
    final volume = _formatVolume(
      (session['total_volume'] as num?)?.toDouble() ?? 0,
    );
    final duration = _historyDurationLabel(session);
    final day = _sessionDayLabel(session);
    return [
      if (day != null) day,
      status,
      duration,
      'Volume $volume',
    ].join(' • ');
  }

  String _historyDurationLabel(Map<String, dynamic> session) {
    final startedAt = tryParseIndiaDate(
      session['started_at']?.toString() ?? '',
    );
    final completedAt = tryParseIndiaDate(
      session['completed_at']?.toString() ?? '',
    );

    if (startedAt == null || completedAt == null) {
      return '0s';
    }

    final duration = completedAt.difference(startedAt);
    if (duration.inHours > 0) {
      return '${duration.inHours}h ${duration.inMinutes.remainder(60)}m';
    }
    if (duration.inMinutes > 0) {
      return '${duration.inMinutes}m ${duration.inSeconds.remainder(60)}s';
    }
    return '${duration.inSeconds}s';
  }

  int? _selectedPlanId() {
    return selectedWorkoutPlanId(
      plans: widget.plans,
      relationshipId: _selectedRelationshipId,
      requestedPlanId: int.tryParse(_planIdController.text.trim()),
    );
  }

  List<Map<String, dynamic>> _visiblePlans() =>
      workoutPlansForRelationship(widget.plans, _selectedRelationshipId);

  Future<void> _openPlanPicker(List<Map<String, dynamic>> plans) async {
    final selectedId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _WorkoutPlanSelectionSheet(
        plans: plans,
        selectedPlanId: _selectedPlanId(),
      ),
    );
    if (!mounted || selectedId == null) return;
    setState(() => _planIdController.text = '$selectedId');
  }

  List<Map<String, dynamic>> _planDays(Map<String, dynamic> plan) {
    return workoutPlanDays(plan);
  }

  Map<String, dynamic>? _recommendedDay(Map<String, dynamic> plan) {
    return recommendedWorkoutDay(plan: plan, history: _workoutHistory);
  }

  Future<Map<String, dynamic>?> _chooseWorkoutDay(
    Map<String, dynamic> plan,
  ) async {
    final days = _planDays(plan);
    if (days.isEmpty) {
      return null;
    }
    if (days.length == 1) {
      return days.first;
    }

    final recommended = _recommendedDay(plan);
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _WorkoutDaySelectionSheet(
        planName: plan['name']?.toString() ?? 'Workout plan',
        days: days,
        recommendedDayId: (recommended?['id'] as num?)?.toInt(),
      ),
    );
  }

  String? _sessionDayLabel(Map<String, dynamic> session) {
    return workoutSessionDayLabel(session);
  }

  Future<void> _ensureCustomExerciseLibraryLoaded() async {
    if (_customExerciseLibraryLoading || _customExerciseLibrary.isNotEmpty) {
      return;
    }

    setState(() => _customExerciseLibraryLoading = true);

    try {
      final response = await widget.repository.fetchWorkoutExercises();
      final rawItems = response['data'] as List<dynamic>? ?? const [];
      final exercises = rawItems
          .map((item) => Map<String, dynamic>.from(item as Map))
          .map(
            (exercise) => <String, dynamic>{
              'exercise_id': (exercise['id'] as num?)?.toInt(),
              'exercise': exercise,
              'sets': 3,
              'tracking_mode':
                  exercise['default_tracking_mode']?.toString() ?? 'reps',
              'reps': '10',
              'is_per_side': exercise['is_per_side'] == true,
              'is_bodyweight': exercise['is_bodyweight'] == true,
              'target_weight': 0,
              'rest_seconds': 60,
              'notes': null,
            },
          )
          .where((exercise) => exercise['exercise_id'] != null)
          .toList();

      if (!mounted) {
        return;
      }

      setState(() {
        _customExerciseLibrary = exercises;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    } finally {
      if (mounted) {
        setState(() => _customExerciseLibraryLoading = false);
      }
    }
  }

  String _titleCase(String value) {
    if (value.isEmpty) {
      return 'Unknown';
    }
    return value
        .split('_')
        .map(
          (part) => part.isEmpty
              ? part
              : '${part[0].toUpperCase()}${part.substring(1)}',
        )
        .join(' ');
  }

  Future<void> _restoreActiveSessionIfAny({
    bool forceReloadHistory = false,
  }) async {
    try {
      final response = await widget.repository.fetchActiveWorkoutSession();
      final rawData = response['data'];
      if (rawData is Map) {
        final data = Map<String, dynamic>.from(rawData);
        if (!mounted) return;
        setState(() {
          _activeSessionId = (data['id'] as num?)?.toInt();
          _activeStartedAt =
              tryParseIndiaDate(data['started_at']?.toString() ?? '') ??
              indiaNow();
          _activePlanDayLabel = _sessionDayLabel(data);
          _sessionExercises = _normalizeSessionExercises(data['exercises']);
        });
        _restoreRuntimeState(data);
        _syncWakeLock();
        return;
      }
      if (!forceReloadHistory) return;
    } catch (_) {
      // Fall back to history while backend and app releases overlap.
    }

    List<Map<String, dynamic>> sourceHistory = _workoutHistory;

    if (forceReloadHistory) {
      try {
        final response = await widget.repository.fetchWorkoutHistory();
        sourceHistory = (response['data'] as List<dynamic>? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _workoutHistory = sourceHistory;
      } catch (_) {
        return;
      }
    }

    Map<String, dynamic>? activeSession;
    for (final session in sourceHistory) {
      if ((session['status']?.toString().toLowerCase() ?? '') == 'active') {
        activeSession = session;
        break;
      }
    }

    final sessionId = (activeSession?['id'] as num?)?.toInt();
    if (sessionId == null) {
      return;
    }

    try {
      final response = await widget.repository.fetchWorkoutSession(sessionId);
      final data = Map<String, dynamic>.from(
        response['data'] as Map? ?? const {},
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _activeSessionId = (data['id'] as num?)?.toInt() ?? sessionId;
        _activeStartedAt =
            tryParseIndiaDate(data['started_at']?.toString() ?? '') ??
            indiaNow();
        _activePlanDayLabel = _sessionDayLabel(data);
        _sessionExercises = _normalizeSessionExercises(data['exercises']);
      });
      _restoreRuntimeState(data);
      _syncWakeLock();
    } catch (_) {
      // Ignore stale references and let the user start fresh.
    }
  }

  void _restoreRuntimeState(Map<String, dynamic> session) {
    final runtime = Map<String, dynamic>.from(
      session['runtime_state'] as Map? ?? const {},
    );
    final endsAt = tryParseIndiaDate(runtime['rest_ends_at']?.toString() ?? '');
    final exerciseIndex = (runtime['rest_exercise_index'] as num?)?.toInt();
    if (endsAt != null && exerciseIndex != null && endsAt.isAfter(indiaNow())) {
      _restTimer?.cancel();
      setState(() {
        _restExerciseIndex = exerciseIndex;
        _restEndsAt = endsAt;
        _restTotalSeconds =
            (runtime['rest_total_seconds'] as num?)?.toInt() ??
            endsAt.difference(indiaNow()).inSeconds;
        _restRemainingSeconds = endsAt.difference(indiaNow()).inSeconds;
      });
      _restTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _refreshRestTimerFromClock(),
      );
      _scheduleRestNotification();
    }

    final workStartedAt = tryParseIndiaDate(
      runtime['work_started_at']?.toString() ?? '',
    );
    final workExerciseIndex = (runtime['work_exercise_index'] as num?)?.toInt();
    final workSetIndex = (runtime['work_set_index'] as num?)?.toInt();
    if (workStartedAt != null &&
        workExerciseIndex != null &&
        workSetIndex != null) {
      _workTimer?.cancel();
      setState(() {
        _workStartedAt = workStartedAt;
        _workExerciseIndex = workExerciseIndex;
        _workSetIndex = workSetIndex;
        _workElapsedSeconds = math.max(
          0,
          DateTime.now().difference(workStartedAt).inSeconds,
        );
      });
      _workTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _refreshWorkTimerFromClock(),
      );
    }
  }

  List<Map<String, dynamic>> _collectExerciseLibrary() {
    if (widget.plans.isEmpty) {
      return _customExerciseLibrary;
    }

    final library = <int, Map<String, dynamic>>{};

    for (final plan in widget.plans) {
      final days = (plan['days'] as List<dynamic>? ?? const []);
      for (final dayItem in days) {
        final day = Map<String, dynamic>.from(dayItem as Map);
        final exercises = (day['exercises'] as List<dynamic>? ?? const []);
        for (final exerciseItem in exercises) {
          final exercise = Map<String, dynamic>.from(exerciseItem as Map);
          final exerciseId = (exercise['exercise_id'] as num?)?.toInt();
          if (exerciseId == null) {
            continue;
          }
          library.putIfAbsent(exerciseId, () => exercise);
        }
      }
    }

    final values = library.values.toList();
    values.sort((a, b) {
      final aName =
          Map<String, dynamic>.from(
            a['exercise'] as Map? ?? const {},
          )['name']?.toString() ??
          '';
      final bName =
          Map<String, dynamic>.from(
            b['exercise'] as Map? ?? const {},
          )['name']?.toString() ??
          '';
      return aName.compareTo(bName);
    });
    return values;
  }

  Future<void> _openAddExerciseSheet() async {
    final sessionId = _activeSessionId;
    if (sessionId == null) {
      return;
    }

    if (widget.plans.isEmpty) {
      await _ensureCustomExerciseLibraryLoaded();
    }

    final library = _collectExerciseLibrary();
    if (library.isEmpty) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.plans.isEmpty
                ? 'No custom exercise library is available right now.'
                : 'No exercise library is available from your assigned workout plans yet.',
          ),
        ),
      );
      return;
    }

    final existingIds = _sessionExercises
        .map((exercise) => (exercise['exercise_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final available = library
        .where(
          (exercise) =>
              !existingIds.contains((exercise['exercise_id'] as num?)?.toInt()),
        )
        .toList();

    if (available.isEmpty) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.plans.isEmpty
                ? 'All available custom exercises are already in this workout.'
                : 'All available plan exercises are already in this workout.',
          ),
        ),
      );
      return;
    }

    if (!mounted) {
      return;
    }

    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _AddExerciseSheet(exercises: available),
    );

    if (selected == null) {
      return;
    }

    setState(() => _addingExercise = true);
    try {
      final response = await widget.repository.addWorkoutExercise(sessionId, {
        'exercise_id': (selected['exercise_id'] as num?)?.toInt(),
        'sort_order': _sessionExercises.length + 1,
        'planned_sets': (selected['sets'] as num?)?.toInt() ?? 3,
        'tracking_mode': selected['tracking_mode']?.toString() ?? 'reps',
        'planned_reps': selected['reps']?.toString() ?? '10',
        'planned_duration_seconds': selected['planned_duration_seconds'],
        'planned_distance_meters': selected['planned_distance_meters'],
        'planned_speed_kph': selected['planned_speed_kph'],
        'planned_pace_seconds_per_km': selected['planned_pace_seconds_per_km'],
        'target_weight': (selected['target_weight'] as num?)?.toDouble() ?? 0,
        'target_resistance': selected['target_resistance'],
        'target_machine_level': selected['target_machine_level'],
        'is_per_side': selected['is_per_side'] == true,
        'is_bodyweight': selected['is_bodyweight'] == true,
        'rest_timer_seconds': (selected['rest_seconds'] as num?)?.toInt() ?? 60,
        'notes': selected['notes']?.toString(),
      });
      final data = Map<String, dynamic>.from(
        response['data'] as Map? ?? const {},
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _sessionExercises = _normalizeSessionExercises(data['exercises']);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Exercise added to active workout.')),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    } finally {
      if (mounted) {
        setState(() => _addingExercise = false);
      }
    }
  }

  Future<void> _openLogbook() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MemberLogbookScreen(
          repository: widget.repository,
          memberName: widget.userName,
          initialTabIndex: 1,
        ),
      ),
    );
  }

  Future<Map<String, dynamic>?> _askPreWorkoutWeight() async {
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _PreWorkoutWeightDialog(),
    );
  }

  Future<void> _showWorkoutSummary(Map<String, dynamic> summary) {
    return showDialog<void>(
      context: context,
      builder: (_) => _WorkoutSummaryDialog(summary: summary),
    );
  }

  Future<void> _showCompletionCelebration(BuildContext context, bool hasPr) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Workout complete',
      pageBuilder: (context, _, __) => const SizedBox.shrink(),
      transitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
            ),
            child: Center(
              child: PremiumCard(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PulseGlow(
                        enabled: true,
                        pulseScale: hasPr ? 1.08 : 1.05,
                        glowColor: Theme.of(context).colorScheme.secondary,
                        child: Icon(
                          hasPr
                              ? Icons.emoji_events_rounded
                              : Icons.check_circle_rounded,
                          size: 56,
                          color: Theme.of(context).colorScheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        hasPr
                            ? 'Workout complete. New PR unlocked.'
                            : 'Workout complete.',
                        style: Theme.of(context).textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FitLifeWorkoutHeader extends StatelessWidget {
  const _FitLifeWorkoutHeader({
    required this.active,
    required this.planCount,
    required this.exerciseCount,
    required this.totalVolume,
    required this.duration,
    required this.onOpenBook,
    required this.onOpenLogbook,
  });

  final bool active;
  final int planCount;
  final int exerciseCount;
  final double totalVolume;
  final Duration duration;
  final VoidCallback onOpenBook;
  final VoidCallback onOpenLogbook;

  @override
  Widget build(BuildContext context) {
    final progress =
        (active
                ? (exerciseCount <= 0
                      ? 0.22
                      : exerciseCount / (exerciseCount + 2))
                : (planCount > 0 ? 0.66 : 0.28))
            .clamp(0.18, 0.94)
            .toDouble();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
      child: _PerformanceHeroPanel(
        title: active ? 'Session in motion' : 'Workout tracker ready',
        subtitle: active
            ? 'Log sets, rest, and volume with the same focused flow as the home dashboard.'
            : 'Choose a plan and start today with a cleaner, more guided tracker.',
        badge: active ? 'Live session' : 'Workout tracker',
        progress: progress,
        progressLabel: active ? '${duration.inMinutes}m' : '$planCount',
        primaryActionLabel: 'Workout Book',
        secondaryActionLabel: 'Strength Archive',
        onPrimaryAction: onOpenBook,
        onSecondaryAction: onOpenLogbook,
        chips: [
          _DashboardChipData(
            icon: Icons.library_books_rounded,
            label: '$planCount plans ready',
          ),
          _DashboardChipData(
            icon: Icons.fitness_center_rounded,
            label: active
                ? '$exerciseCount exercises loaded'
                : 'Ready to start logging',
          ),
          _DashboardChipData(
            icon: active
                ? Icons.timer_outlined
                : Icons.local_fire_department_rounded,
            label: active
                ? '${duration.inMinutes} min elapsed'
                : '${totalVolume.toStringAsFixed(0)} kg last volume',
          ),
        ],
      ),
    );
  }
}

class _FitLifeWorkoutStats extends StatelessWidget {
  const _FitLifeWorkoutStats({
    required this.completedExercises,
    required this.totalExercises,
    required this.totalVolume,
    required this.planDays,
  });

  final int completedExercises;
  final int totalExercises;
  final String totalVolume;
  final int planDays;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surface, AppColors.surfaceStrong],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.stroke),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _FitLifeStatCell(
              value: '$completedExercises/$totalExercises',
              label: 'Logged',
              color: AppColors.primaryBright,
              icon: Icons.checklist_rounded,
            ),
          ),
          _FitLifeDivider(),
          Expanded(
            child: _FitLifeStatCell(
              value: totalVolume,
              label: 'Volume',
              color: AppColors.primary,
              icon: Icons.fitness_center_rounded,
            ),
          ),
          _FitLifeDivider(),
          Expanded(
            child: _FitLifeStatCell(
              value: '$planDays',
              label: 'Days',
              color: AppColors.textSecondary,
              icon: Icons.calendar_today_rounded,
            ),
          ),
        ],
      ),
    );
  }
}

class _FitLifeStatCell extends StatelessWidget {
  const _FitLifeStatCell({
    required this.value,
    required this.label,
    required this.color,
    required this.icon,
  });

  final String value;
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.16)),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(height: 12),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _FitLifeDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: AppColors.stroke,
    );
  }
}

class _FitLifeSectionHeader extends StatelessWidget {
  const _FitLifeSectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        if (actionLabel != null)
          TextButton(
            onPressed: onAction,
            child: Text(
              actionLabel!,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
      ],
    );
  }
}

class _FitLifeWorkoutPlanRow extends StatelessWidget {
  const _FitLifeWorkoutPlanRow({
    required this.plan,
    required this.selected,
    required this.onTap,
  });

  final Map<String, dynamic> plan;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final days = plan['days'] is List ? (plan['days'] as List).length : 0;
    final duration = plan['estimated_session_minutes']?.toString() ?? '45';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.surface, AppColors.surfaceStrong],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? AppColors.primaryBright : AppColors.stroke,
          ),
          boxShadow: [
            BoxShadow(
              color: (selected ? AppColors.primary : AppColors.shadow)
                  .withValues(alpha: selected ? 0.10 : 0.05),
              blurRadius: selected ? 20 : 12,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  colors: selected
                      ? const [AppColors.primaryBright, AppColors.primary]
                      : [
                          AppColors.primaryBright.withValues(alpha: 0.08),
                          AppColors.primary.withValues(alpha: 0.04),
                        ],
                ),
                border: Border.all(
                  color: selected
                      ? Colors.transparent
                      : AppColors.stroke.withValues(alpha: 0.85),
                ),
              ),
              child: Icon(
                selected
                    ? Icons.play_arrow_rounded
                    : Icons.fitness_center_rounded,
                color: selected ? Colors.white : AppColors.primaryBright,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan['name']?.toString() ?? 'Workout plan',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$days days | $duration mins',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            _FitLifeMiniBadge(
              label: selected ? 'Selected' : 'Load',
              selected: selected,
            ),
          ],
        ),
      ),
    );
  }
}

class _FitLifeMiniBadge extends StatelessWidget {
  const _FitLifeMiniBadge({required this.label, this.selected = false});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: selected
            ? AppColors.primaryBright.withValues(alpha: 0.10)
            : AppColors.backgroundAlt,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected
              ? AppColors.primaryBright.withValues(alpha: 0.18)
              : AppColors.stroke,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: selected ? AppColors.primaryBright : AppColors.textSecondary,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _WorkoutPlanWarning extends StatelessWidget {
  const _WorkoutPlanWarning({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.24)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 19,
            color: AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FitLifePrimaryAction extends StatelessWidget {
  const _FitLifePrimaryAction({
    required this.label,
    required this.icon,
    required this.loading,
    required this.enabled,
    required this.onTap,
    this.gradient = const [AppColors.primaryBright, AppColors.primary],
  });

  final String label;
  final IconData icon;
  final bool loading;
  final bool enabled;
  final VoidCallback onTap;
  final List<Color> gradient;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled || loading ? 1 : 0.58,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(28),
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradient,
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: gradient.last.withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: Colors.white),
                      const SizedBox(width: 8),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _FitLifeEmptyPanel extends StatelessWidget {
  const _FitLifeEmptyPanel({
    required this.title,
    required this.message,
    required this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surface, AppColors.surfaceStrong],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.stroke),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: AppColors.primaryBright.withValues(alpha: 0.10),
              border: Border.all(
                color: AppColors.primaryBright.withValues(alpha: 0.16),
              ),
            ),
            child: Icon(icon, color: AppColors.primaryBright),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: 160,
                    height: 44,
                    child: _FitLifeSmallGradientButton(
                      label: actionLabel!,
                      onTap: onAction!,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FitLifeSmallGradientButton extends StatelessWidget {
  const _FitLifeSmallGradientButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.stroke),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Center(
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: AppColors.primaryBright,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }
}

class _FitLifeAchievementPanel extends StatelessWidget {
  const _FitLifeAchievementPanel({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primaryBright.withValues(alpha: 0.08),
            AppColors.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primaryBright.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.emoji_events_rounded,
              color: AppColors.primaryBright,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                ),
                Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FitLifeHistoryRow extends StatelessWidget {
  const _FitLifeHistoryRow({
    required this.title,
    required this.subtitle,
    required this.index,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title. $subtitle. Open workout history.',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Ink(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.surface, AppColors.surfaceStrong],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppColors.stroke.withValues(alpha: 0.82),
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.shadow.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 7),
                  ),
                ],
              ),
              child: _FitLifeHistoryRowContent(
                title: title,
                subtitle: subtitle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FitLifeHistoryRowContent extends StatelessWidget {
  const _FitLifeHistoryRowContent({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: AppColors.primaryBright.withValues(alpha: 0.08),
              border: Border.all(
                color: AppColors.primaryBright.withValues(alpha: 0.14),
              ),
            ),
            child: const Icon(
              Icons.insights_rounded,
              color: AppColors.primaryBright,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
        ],
      ),
    );
  }
}

class _WorkoutPlanSelectionSheet extends StatelessWidget {
  const _WorkoutPlanSelectionSheet({
    required this.plans,
    required this.selectedPlanId,
  });

  final List<Map<String, dynamic>> plans;
  final int? selectedPlanId;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 54,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.stroke,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose a workout plan',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w900,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your selection will be ready to start on the Train tab.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                itemCount: plans.length,
                itemBuilder: (context, index) {
                  final plan = plans[index];
                  final planId = (plan['id'] as num?)?.toInt();
                  return _FitLifeWorkoutPlanRow(
                    plan: plan,
                    selected: planId == selectedPlanId,
                    onTap: planId == null
                        ? null
                        : () => Navigator.of(context).pop(planId),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveWorkoutMiniBar extends StatelessWidget {
  const _ActiveWorkoutMiniBar({
    required this.duration,
    required this.exerciseCount,
    required this.totalVolume,
    this.dayLabel,
  });

  final Duration duration;
  final int exerciseCount;
  final double totalVolume;
  final String? dayLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: AppColors.surface,
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.9)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          _WorkoutInfoPill(
            icon: Icons.bolt_rounded,
            label: 'Workout active',
            emphasized: true,
          ),
          if (dayLabel != null)
            _WorkoutInfoPill(
              icon: Icons.calendar_view_day_rounded,
              label: dayLabel!,
              emphasized: true,
            ),
          _WorkoutInfoPill(
            icon: Icons.schedule_rounded,
            label: '${duration.inMinutes} min',
          ),
          _WorkoutInfoPill(
            icon: Icons.view_list_rounded,
            label: '$exerciseCount exercises',
          ),
          _WorkoutInfoPill(
            icon: Icons.fitness_center_rounded,
            label: '${totalVolume.toStringAsFixed(0)} kg',
          ),
        ],
      ),
    );
  }
}

class _WorkoutDaySelectionSheet extends StatelessWidget {
  const _WorkoutDaySelectionSheet({
    required this.planName,
    required this.days,
    required this.recommendedDayId,
  });

  final String planName;
  final List<Map<String, dynamic>> days;
  final int? recommendedDayId;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 54,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.stroke,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose today\'s workout',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    planName,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                itemCount: days.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final day = days[index];
                  final dayId = (day['id'] as num?)?.toInt();
                  final dayNumber =
                      (day['day_number'] as num?)?.toInt() ?? index + 1;
                  final label = day['label']?.toString().trim() ?? '';
                  final focus = day['focus']?.toString().trim() ?? '';
                  final exercises =
                      (day['exercises'] as List<dynamic>? ?? const [])
                          .whereType<Map>()
                          .map((exercise) {
                            final details = _recordMap(exercise['exercise']);
                            return details['name']?.toString().trim() ?? '';
                          })
                          .where((name) => name.isNotEmpty)
                          .toList();
                  final recommended = dayId == recommendedDayId;
                  final title = label.isEmpty
                      ? 'Day $dayNumber'
                      : 'Day $dayNumber — $label';
                  final summary = exercises.isEmpty
                      ? '${exercises.length} exercises'
                      : '${exercises.length} exercises • ${exercises.take(3).join(', ')}';

                  return InkWell(
                    onTap: dayId == null
                        ? null
                        : () => Navigator.of(context).pop(day),
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: recommended
                            ? AppColors.primaryBright.withValues(alpha: 0.08)
                            : AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: recommended
                              ? AppColors.primaryBright.withValues(alpha: 0.35)
                              : AppColors.stroke,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.stroke),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$dayNumber',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w900,
                                  ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              color: AppColors.textPrimary,
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                    ),
                                    if (recommended)
                                      const _FitLifeMiniBadge(
                                        label: 'Recommended',
                                        selected: true,
                                      ),
                                  ],
                                ),
                                if (focus.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    focus,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: AppColors.textSecondary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                                const SizedBox(height: 5),
                                Text(
                                  summary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.textMuted,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkoutInfoPill extends StatelessWidget {
  const _WorkoutInfoPill({
    required this.icon,
    required this.label,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final accent = emphasized
        ? AppColors.primaryBright
        : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: emphasized ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: accent),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: emphasized ? AppColors.textPrimary : accent,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutGroupHeader extends StatelessWidget {
  const _WorkoutGroupHeader({required this.exercise});

  final Map<String, dynamic> exercise;

  @override
  Widget build(BuildContext context) {
    final key = exercise['group_key']?.toString() ?? 'A';
    final type = exercise['group_type'] == 'circuit' ? 'Circuit' : 'Superset';
    final rounds = (exercise['group_rounds'] as num?)?.toInt() ?? 1;
    final transition = (exercise['transition_seconds'] as num?)?.toInt() ?? 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primaryBright.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primaryBright.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.sync_alt_rounded, color: AppColors.primaryBright),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$key · $type · $rounds round${rounds == 1 ? '' : 's'} · $transition sec transitions',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutSummaryDialog extends StatelessWidget {
  const _WorkoutSummaryDialog({required this.summary});

  final Map<String, dynamic> summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final duration =
        (summary['session_duration_seconds'] as num?)?.toInt() ?? 0;
    final planned = (summary['planned_exercises'] as num?)?.toInt() ?? 0;
    final completed = (summary['completed_exercises'] as num?)?.toInt() ?? 0;
    final skipped = (summary['skipped_exercises'] as num?)?.toInt() ?? 0;
    final volume =
        (summary['total_compatible_volume'] as num?)?.toDouble() ?? 0;
    final exercises = (summary['exercises'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final recommendations =
        (summary['progression_recommendations'] as List<dynamic>? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: math.max(
            280,
            MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom -
                48,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
            border: Border.all(color: AppColors.stroke),
            boxShadow: [
              BoxShadow(
                color: AppColors.textPrimary.withValues(alpha: 0.16),
                blurRadius: 32,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.success,
                          size: 30,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Workout complete',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            completed == 0
                                ? 'Session saved. You can add details from your logbook later.'
                                : 'Strong work. Here is what you logged today.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close workout summary',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl,
                    0,
                    AppSpacing.xl,
                    AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final width = (constraints.maxWidth - 12) / 2;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _WorkoutSummaryMetric(
                                width: width,
                                icon: Icons.task_alt_rounded,
                                label: 'Exercises',
                                value: '$completed/$planned',
                              ),
                              _WorkoutSummaryMetric(
                                width: width,
                                icon: Icons.timer_outlined,
                                label: 'Duration',
                                value: _formatWorkoutDuration(duration),
                              ),
                              _WorkoutSummaryMetric(
                                width: width,
                                icon: Icons.fitness_center_rounded,
                                label: 'Volume',
                                value: '${volume.toStringAsFixed(0)} kg',
                              ),
                              _WorkoutSummaryMetric(
                                width: width,
                                icon: Icons.fast_forward_rounded,
                                label: 'Skipped',
                                value: '$skipped',
                              ),
                            ],
                          );
                        },
                      ),
                      if (exercises.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          'Exercise results',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ...exercises.map(
                          (exercise) => Padding(
                            key: ValueKey(
                              exercise['session_exercise_id'] ??
                                  exercise['exercise_id'] ??
                                  exercise['exercise_name'],
                            ),
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: _WorkoutSummaryExerciseCard(
                              exercise: exercise,
                            ),
                          ),
                        ),
                      ],
                      if (recommendations.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Next workout',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ...recommendations.map(
                          (recommendation) => _WorkoutNextStepCard(
                            key: ValueKey(recommendation['id']),
                            recommendation: recommendation,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.sm,
                  AppSpacing.xl,
                  AppSpacing.xl,
                ),
                child: FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.done_rounded),
                  label: const Text('Done'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkoutSummaryMetric extends StatelessWidget {
  const _WorkoutSummaryMetric({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          border: Border.all(color: AppColors.stroke),
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(icon, color: AppColors.primary, size: 22),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkoutSummaryExerciseCard extends StatelessWidget {
  const _WorkoutSummaryExerciseCard({required this.exercise});

  final Map<String, dynamic> exercise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = exercise['tracking_mode']?.toString() ?? 'reps';
    final status = exercise['performed_status']?.toString() ?? 'skipped';
    final skipped = status == 'skipped';
    final planned = Map<String, dynamic>.from(
      exercise['planned'] as Map? ?? const {},
    );
    final performed = Map<String, dynamic>.from(
      exercise['performed'] as Map? ?? const {},
    );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  exercise['exercise_name']?.toString() ?? 'Exercise',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: skipped
                      ? AppColors.surfaceSoft
                      : AppColors.success.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  skipped ? 'Skipped' : 'Completed',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: skipped
                        ? AppColors.textSecondary
                        : AppColors.success,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Planned  ${_workoutSummaryMetric(mode, planned, planned: true)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            skipped
                ? 'No sets logged'
                : 'Logged  ${_workoutSummaryMetric(mode, performed, planned: false)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: skipped ? AppColors.textMuted : AppColors.textPrimary,
              fontWeight: skipped ? FontWeight.w500 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutNextStepCard extends StatelessWidget {
  const _WorkoutNextStepCard({super.key, required this.recommendation});

  final Map<String, dynamic> recommendation;

  @override
  Widget build(BuildContext context) {
    final pending = recommendation['status'] == 'pending';
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.16)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExcludeSemantics(
            child: Icon(Icons.trending_up_rounded, color: AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '${recommendation['explanation'] ?? 'Your next workout target is ready.'}${pending ? ' Your trainer will review it.' : ''}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatWorkoutDuration(int totalSeconds) {
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) return '${hours}h ${minutes}m';
  if (minutes > 0) return '${minutes}m ${seconds}s';
  return '${seconds}s';
}

String _workoutSummaryMetric(
  String mode,
  Map<String, dynamic> values, {
  required bool planned,
}) {
  if (mode == 'timed') {
    return _formatWorkoutDuration(
      (values['duration_seconds'] as num?)?.toInt() ?? 0,
    );
  }
  if (mode == 'cardio' || mode == 'distance') {
    final distance = (values['distance_meters'] as num?)?.toDouble() ?? 0;
    final duration = (values['duration_seconds'] as num?)?.toInt() ?? 0;
    final distanceLabel = distance >= 1000
        ? '${(distance / 1000).toStringAsFixed(2)} km'
        : '${distance.toStringAsFixed(0)} m';
    return '$distanceLabel • ${_formatWorkoutDuration(duration)}';
  }
  if (planned) {
    final reps = values['reps']?.toString().trim();
    final load = (values['load'] as num?)?.toDouble();
    final parts = <String>[
      '${reps == null || reps.isEmpty ? 'Open' : reps} reps',
      if (load != null && load > 0) '${load.toStringAsFixed(1)} kg',
    ];
    return parts.join(' • ');
  }
  final reps = (values['reps'] as num?)?.toInt() ?? 0;
  final maxLoad = (values['max_load'] as num?)?.toDouble() ?? 0;
  final estimated = (values['best_estimated_one_rep_max'] as num?)?.toDouble();
  return <String>[
    '$reps reps',
    if (maxLoad > 0) 'max ${maxLoad.toStringAsFixed(1)} kg',
    if (estimated != null && estimated > 0)
      'e1RM ${estimated.toStringAsFixed(1)} kg',
  ].join(' • ');
}

class _PreWorkoutWeightDialog extends StatefulWidget {
  const _PreWorkoutWeightDialog();

  @override
  State<_PreWorkoutWeightDialog> createState() =>
      _PreWorkoutWeightDialogState();
}

class _PreWorkoutWeightDialogState extends State<_PreWorkoutWeightDialog> {
  late final TextEditingController _controller;
  late final FocusNode _weightFocusNode;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _saveToProgress = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _weightFocusNode = FocusNode();
    _controller.addListener(_handleWeightChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleWeightChanged);
    _controller.dispose();
    _weightFocusNode.dispose();
    super.dispose();
  }

  bool get _hasWeight => _controller.text.trim().isNotEmpty;

  void _finish(Map<String, dynamic>? result) {
    if (_closing || !mounted) {
      return;
    }
    _closing = true;
    FocusScope.of(context).unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop<Map<String, dynamic>>(result);
    });
  }

  void _handleWeightChanged() {
    if (!_hasWeight && _saveToProgress) {
      _saveToProgress = false;
    }
    setState(() {});
  }

  void _continue() {
    if (!_formKey.currentState!.validate()) {
      _weightFocusNode.requestFocus();
      return;
    }
    final weight = double.tryParse(_controller.text.trim());
    if (weight == null) {
      return;
    }
    _finish(<String, dynamic>{
      'pre_workout_weight_kg': weight,
      'save_pre_workout_weight': _saveToProgress,
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: math.max(
            220,
            MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom -
                48,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
            border: Border.all(color: AppColors.stroke),
            boxShadow: [
              BoxShadow(
                color: AppColors.textPrimary.withValues(alpha: 0.16),
                blurRadius: 32,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Icon(
                            Icons.monitor_weight_rounded,
                            color: AppColors.primary,
                            size: 27,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ready to train?',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Add your current weight for a more complete workout record.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close check-in',
                        onPressed: () => _finish(null),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  TextFormField(
                    controller: _controller,
                    focusNode: _weightFocusNode,
                    autofocus: false,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _continue(),
                    decoration: InputDecoration(
                      labelText: 'Current weight',
                      hintText: 'For example, 72.5',
                      helperText: 'Enter a value between 20 and 500 kg',
                      prefixIcon: const Icon(Icons.scale_rounded),
                      suffixText: 'kg',
                      filled: true,
                      fillColor: AppColors.surfaceSoft,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusSm,
                        ),
                      ),
                    ),
                    validator: (value) {
                      final weight = double.tryParse(value?.trim() ?? '');
                      if (weight == null) {
                        return 'Enter your weight or start without check-in.';
                      }
                      if (weight < 20 || weight > 500) {
                        return 'Weight must be between 20 and 500 kg.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Material(
                    color: _hasWeight
                        ? AppColors.primary.withValues(alpha: 0.06)
                        : AppColors.surfaceSoft,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      side: BorderSide(
                        color: _hasWeight
                            ? AppColors.primary.withValues(alpha: 0.18)
                            : AppColors.stroke,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile.adaptive(
                      value: _saveToProgress,
                      onChanged: _hasWeight
                          ? (value) => setState(() => _saveToProgress = value)
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
                      title: Text(
                        'Save to progress history',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        'Keep this weight in your body progress timeline.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  FilledButton.icon(
                    onPressed: _hasWeight ? _continue : null,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Start workout'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton(
                    onPressed: () => _finish(const <String, dynamic>{}),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      side: const BorderSide(color: AppColors.strokeStrong),
                    ),
                    child: const Text('Start without check-in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutExerciseCard extends StatefulWidget {
  const _WorkoutExerciseCard({
    required this.exercise,
    required this.initiallyExpanded,
    required this.previousBest,
    required this.recentHistory,
    required this.historyLoading,
    required this.historyError,
    required this.onLoadHistory,
    required this.onAddSet,
    required this.onDuplicateLastSet,
    required this.onUpdateExerciseNotes,
    required this.onUpdateSet,
    required this.onDeleteSet,
    required this.onSkipExercise,
    required this.onStartRest,
    required this.runningWorkSetIndex,
    required this.workElapsedSeconds,
    required this.onStartWork,
    required this.onFinishWork,
  });

  final Map<String, dynamic> exercise;
  final bool initiallyExpanded;
  final Map<String, dynamic>? previousBest;
  final List<Map<String, dynamic>> recentHistory;
  final bool historyLoading;
  final String? historyError;
  final VoidCallback onLoadHistory;
  final VoidCallback onAddSet;
  final VoidCallback onDuplicateLastSet;
  final ValueChanged<String> onUpdateExerciseNotes;
  final void Function(int setIndex, String field, String value) onUpdateSet;
  final ValueChanged<int> onDeleteSet;
  final VoidCallback onSkipExercise;
  final ValueChanged<int> onStartRest;
  final int? runningWorkSetIndex;
  final int workElapsedSeconds;
  final ValueChanged<int> onStartWork;
  final VoidCallback onFinishWork;

  @override
  State<_WorkoutExerciseCard> createState() => _WorkoutExerciseCardState();
}

class _WorkoutExerciseCardState extends State<_WorkoutExerciseCard> {
  late bool _expanded;
  bool _expandedHistory = false;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _notesController = TextEditingController(
      text: widget.exercise['notes']?.toString() ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant _WorkoutExerciseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextText = widget.exercise['notes']?.toString() ?? '';
    if (_notesController.text != nextText) {
      _notesController.text = nextText;
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exerciseInfo = Map<String, dynamic>.from(
      widget.exercise['exercise'] as Map? ?? const {},
    );
    final sets = (widget.exercise['sets'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final trackingMode = widget.exercise['tracking_mode']?.toString() ?? 'reps';
    final previousBest = widget.previousBest;
    final completedSetCount = sets.where((set) {
      if (trackingMode == 'timed') {
        return ((set['duration_seconds'] as num?)?.toInt() ?? 0) > 0;
      }
      if (trackingMode == 'cardio' || trackingMode == 'distance') {
        return ((set['distance_meters'] as num?)?.toDouble() ?? 0) > 0 ||
            ((set['duration_seconds'] as num?)?.toInt() ?? 0) > 0;
      }
      return ((set['reps'] as num?)?.toInt() ?? 0) > 0;
    }).length;
    final plannedSets =
        (widget.exercise['planned_sets'] as num?)?.toInt() ?? sets.length;
    final plannedReps = widget.exercise['planned_reps']?.toString();
    final progress = plannedSets <= 0
        ? 0.0
        : (completedSetCount / plannedSets).clamp(0, 1).toDouble();
    final subtitle = previousBest == null
        ? '${sets.length} sets${plannedReps == null ? '' : ' planned • $plannedReps reps'}'
        : '${sets.length} sets • Best ${_formatBest(previousBest)}';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surface, AppColors.surfaceStrong],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.88)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: AppColors.primaryBright.withValues(alpha: 0.08),
                  border: Border.all(
                    color: AppColors.primaryBright.withValues(alpha: 0.14),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$completedSetCount/$plannedSets',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppColors.primaryBright,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'sets',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exerciseInfo['name']?.toString() ?? 'Exercise',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
                tooltip: _expanded ? 'Collapse exercise' : 'Log exercise',
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _WorkoutMetaChip(
                icon: Icons.track_changes_rounded,
                label:
                    '${_trackingModeLabel(trackingMode)} • $completedSetCount of $plannedSets sets',
              ),
              if (plannedReps != null && plannedReps.isNotEmpty)
                _WorkoutMetaChip(
                  icon: Icons.repeat_rounded,
                  label: '$plannedReps reps target',
                ),
              if ((widget.exercise['group_key']?.toString() ?? '').isNotEmpty)
                _WorkoutMetaChip(
                  icon: Icons.link_rounded,
                  label:
                      '${widget.exercise['group_key']}${widget.exercise['group_order'] ?? ''}',
                ),
              if ((widget.exercise['progression_policy']?.toString() ??
                      'off') !=
                  'off')
                _WorkoutMetaChip(
                  icon: Icons.trending_up_rounded,
                  label:
                      '${widget.exercise['progression_policy'].toString().replaceAll('_', ' ')} v${widget.exercise['progression_version'] ?? 1}',
                ),
              if ((exerciseInfo['muscle_group']?.toString() ?? '').isNotEmpty)
                _WorkoutMetaChip(
                  icon: Icons.accessibility_new_rounded,
                  label: exerciseInfo['muscle_group']?.toString() ?? '',
                ),
            ],
          ),
          if ((widget.exercise['progression_explanation']?.toString().trim() ??
                  '')
              .isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              widget.exercise['progression_explanation'].toString(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: AppColors.stroke,
              color: AppColors.primaryBright,
            ),
          ),
          AnimatedCrossFade(
            firstChild: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _expanded = true),
                  icon: const Icon(Icons.edit_note_rounded),
                  label: const Text('Log sets'),
                ),
              ),
            ),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 14),
                ...sets.asMap().entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _WorkoutSetRow(
                      set: entry.value,
                      trackingMode: trackingMode,
                      isPerSide: widget.exercise['is_per_side'] == true,
                      onChanged: (field, value) =>
                          widget.onUpdateSet(entry.key, field, value),
                      onDelete: () => widget.onDeleteSet(entry.key),
                      onStartRest: () => widget.onStartRest(
                        (entry.value['rest_seconds'] as num?)?.toInt() ??
                            (widget.exercise['rest_timer_seconds'] as num?)
                                ?.toInt() ??
                            45,
                      ),
                      workTimerRunning: widget.runningWorkSetIndex == entry.key,
                      workElapsedSeconds:
                          widget.runningWorkSetIndex == entry.key
                          ? widget.workElapsedSeconds
                          : 0,
                      onStartWork: () => widget.onStartWork(entry.key),
                      onFinishWork: widget.onFinishWork,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundAlt.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _WorkoutCompactAction(
                        label: 'Set',
                        tooltip: 'Add set',
                        icon: Icons.add_rounded,
                        onTap: widget.onAddSet,
                      ),
                      _WorkoutCompactAction(
                        label: 'Copy',
                        tooltip: 'Duplicate last set',
                        icon: Icons.copy_rounded,
                        onTap: widget.onDuplicateLastSet,
                      ),
                      _WorkoutCompactAction(
                        label: _expandedHistory ? 'Hide' : 'History',
                        tooltip: _expandedHistory
                            ? 'Hide recent history'
                            : 'Show recent history',
                        icon: Icons.history_rounded,
                        selected: _expandedHistory,
                        onTap: () {
                          final nextValue = !_expandedHistory;
                          setState(() => _expandedHistory = nextValue);
                          if (nextValue) {
                            widget.onLoadHistory();
                          }
                        },
                      ),
                      _WorkoutCompactAction(
                        label: widget.exercise['performed_status'] == 'skipped'
                            ? 'Skipped'
                            : 'Skip',
                        tooltip: 'Skip exercise',
                        icon: Icons.skip_next_rounded,
                        danger: true,
                        onTap: widget.exercise['performed_status'] == 'skipped'
                            ? null
                            : widget.onSkipExercise,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _notesController,
                  maxLines: 2,
                  onChanged: widget.onUpdateExerciseNotes,
                  decoration: const InputDecoration(
                    labelText: 'Exercise notes',
                    hintText: 'Add notes for form, tempo, or fatigue',
                  ),
                ),
              ],
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 220),
            sizeCurve: Curves.easeOutCubic,
          ),
          if (_expanded && _expandedHistory) ...[
            const SizedBox(height: 14),
            if (widget.historyLoading)
              const LoadingStateView(
                label: 'Loading recent history for this exercise...',
              )
            else if (widget.historyError != null)
              ErrorStateView(
                message: widget.historyError!,
                onRetry: widget.onLoadHistory,
              )
            else if (widget.recentHistory.isEmpty)
              const EmptyStateView(
                title: 'No recent history',
                message:
                    'Previous sessions for this exercise will show here after more workouts.',
                icon: Icons.history_toggle_off_rounded,
              )
            else
              ...widget.recentHistory
                  .take(2)
                  .map(
                    (session) => Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.history_rounded,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${session['session_date'] ?? 'Recent'} • Volume ${((session['total_volume'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} kg',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ],
        ],
      ),
    );
  }

  String _formatBest(Map<String, dynamic> record) {
    final weight = (record['best_weight'] as num?)?.toDouble() ?? 0;
    final reps = (record['best_reps'] as num?)?.toInt() ?? 0;
    final estimated = (record['best_estimated_one_rep_max'] as num?)
        ?.toDouble();
    return '${weight.toStringAsFixed(0)}kg x $reps${estimated == null ? '' : ' • e1RM ${estimated.toStringAsFixed(1)}kg'}';
  }

  String _trackingModeLabel(String mode) => switch (mode) {
    'timed' => 'Timed',
    'cardio' => 'Cardio',
    'distance' => 'Distance',
    _ => 'Reps & load',
  };
}

class _WorkoutMetaChip extends StatelessWidget {
  const _WorkoutMetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.backgroundAlt,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.92)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutCompactAction extends StatelessWidget {
  const _WorkoutCompactAction({
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.selected = false,
    this.danger = false,
  });

  final String label;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final bool selected;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final activeColor = danger ? AppColors.error : AppColors.primaryBright;
    final foreground = selected ? activeColor : AppColors.textSecondary;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Opacity(
          opacity: onTap == null ? 0.48 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? activeColor.withValues(alpha: 0.10)
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? activeColor.withValues(alpha: 0.30)
                    : AppColors.stroke,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: foreground),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutSetRow extends StatelessWidget {
  const _WorkoutSetRow({
    required this.set,
    required this.trackingMode,
    required this.isPerSide,
    required this.onChanged,
    required this.onDelete,
    required this.onStartRest,
    required this.workTimerRunning,
    required this.workElapsedSeconds,
    required this.onStartWork,
    required this.onFinishWork,
  });

  final Map<String, dynamic> set;
  final String trackingMode;
  final bool isPerSide;
  final void Function(String field, String value) onChanged;
  final VoidCallback onDelete;
  final VoidCallback onStartRest;
  final bool workTimerRunning;
  final int workElapsedSeconds;
  final VoidCallback onStartWork;
  final VoidCallback onFinishWork;

  @override
  Widget build(BuildContext context) {
    final setNumber = (set['set_number'] as num?)?.toInt() ?? 1;
    final restSeconds = (set['rest_seconds'] as num?)?.toInt() ?? 45;
    final effortScale = const {'rir', 'rpe'}.contains(set['effort_scale'])
        ? set['effort_scale']?.toString()
        : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.92)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _WorkoutSetIndex(number: setNumber),
              const SizedBox(width: 10),
              _WorkoutInlineBadge(label: '$restSeconds sec rest'),
              const Spacer(),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded),
                color: AppColors.error,
                tooltip: 'Delete set',
              ),
            ],
          ),
          if (isPerSide) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey('set-$setNumber-side-${set['side']}'),
              initialValue:
                  const {
                    'left',
                    'right',
                    'both',
                    'alternating',
                  }.contains(set['side']?.toString())
                  ? set['side']?.toString()
                  : 'both',
              decoration: const InputDecoration(labelText: 'Side'),
              items: const [
                DropdownMenuItem(value: 'both', child: Text('Both sides')),
                DropdownMenuItem(value: 'left', child: Text('Left')),
                DropdownMenuItem(value: 'right', child: Text('Right')),
                DropdownMenuItem(
                  value: 'alternating',
                  child: Text('Alternating'),
                ),
              ],
              onChanged: (value) => onChanged('side', value ?? 'both'),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: _metricFields()),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('set-$setNumber-effort-$effortScale'),
                  initialValue: effortScale ?? 'off',
                  decoration: const InputDecoration(
                    labelText: 'Effort (optional)',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'off', child: Text('Not rated')),
                    DropdownMenuItem(value: 'rir', child: Text('RIR')),
                    DropdownMenuItem(value: 'rpe', child: Text('RPE')),
                  ],
                  onChanged: (value) {
                    onChanged('effort_scale', value == 'off' ? '' : value!);
                    if (value == 'off') onChanged('effort_value', '');
                  },
                ),
              ),
              if (effortScale != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _WorkoutNumberField(
                    label: effortScale == 'rir' ? 'RIR 0-10' : 'RPE 1-10',
                    value: set['effort_value'] as num?,
                    decimal: true,
                    showZero: true,
                    onChanged: (value) => onChanged('effort_value', value),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _WorkoutNumberField(
                  label: 'Rest sec',
                  value: restSeconds,
                  onChanged: (value) => onChanged('rest_seconds', value),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  initialValue: set['notes']?.toString() ?? '',
                  decoration: const InputDecoration(labelText: 'Set notes'),
                  onChanged: (value) => onChanged('notes', value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                onPressed: onStartRest,
                avatar: const Icon(Icons.timer_outlined, size: 16),
                label: const Text('Rest'),
              ),
              if (trackingMode == 'timed' || trackingMode == 'cardio')
                ActionChip(
                  onPressed: workTimerRunning ? onFinishWork : onStartWork,
                  avatar: Icon(
                    workTimerRunning
                        ? Icons.stop_circle_outlined
                        : Icons.play_arrow_rounded,
                    size: 16,
                  ),
                  label: Text(
                    workTimerRunning
                        ? 'Finish ${workElapsedSeconds}s'
                        : 'Work timer',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _metricFields() {
    Widget field(String key, String label) => SizedBox(
      width: 132,
      child: _WorkoutNumberField(
        label: label,
        value: set[key] as num?,
        decimal:
            key == 'weight' || key == 'distance_meters' || key == 'speed_kph',
        onChanged: (value) => onChanged(key, value),
      ),
    );

    return switch (trackingMode) {
      'timed' => [
        field('duration_seconds', 'Duration sec'),
        field('weight', 'Load kg'),
      ],
      'cardio' => [
        field('duration_seconds', 'Duration sec'),
        field('distance_meters', 'Distance m'),
        field('speed_kph', 'Speed km/h'),
        field('pace_seconds_per_km', 'Pace sec/km'),
      ],
      'distance' => [
        field('distance_meters', 'Distance m'),
        field('duration_seconds', 'Duration sec'),
        field('weight', 'Load kg'),
      ],
      _ => [field('weight', 'Load kg'), field('reps', 'Reps')],
    };
  }
}

class _WorkoutNumberField extends StatelessWidget {
  const _WorkoutNumberField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.decimal = false,
    this.showZero = false,
  });

  final String label;
  final num? value;
  final ValueChanged<String> onChanged;
  final bool decimal;
  final bool showZero;

  @override
  Widget build(BuildContext context) {
    final numericValue = value ?? 0;
    return TextFormField(
      initialValue: value == null
          ? ''
          : (numericValue == 0 && !showZero ? '' : numericValue.toString()),
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(labelText: label),
      onChanged: onChanged,
    );
  }
}

class _WorkoutSetIndex extends StatelessWidget {
  const _WorkoutSetIndex({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: AppColors.primaryBright.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.primaryBright.withValues(alpha: 0.14),
        ),
      ),
      child: Center(
        child: Text(
          '$number',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: AppColors.primaryBright,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

class _WorkoutInlineBadge extends StatelessWidget {
  const _WorkoutInlineBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.backgroundAlt,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _RestTimerOverlay extends StatelessWidget {
  const _RestTimerOverlay({
    required this.exerciseName,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.onSubtract,
    required this.onAdd,
    required this.onSkip,
  });

  final String exerciseName;
  final int remainingSeconds;
  final int totalSeconds;
  final VoidCallback onSubtract;
  final VoidCallback onAdd;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final total = totalSeconds <= 0 ? 1 : totalSeconds;
    final progress = (remainingSeconds / total).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      key: ValueKey('rest-$totalSeconds'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (context, entrance, child) {
        return Transform.scale(
          scale: 0.96 + (0.04 * entrance),
          child: Opacity(opacity: entrance.clamp(0.0, 1.0), child: child),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xFFFFF2E8), Color(0xFFFFFFFF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.22),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
              blurRadius: 22,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 1, end: progress),
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) {
                return SizedBox.square(
                  dimension: 72,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: value,
                        strokeWidth: 8,
                        backgroundColor: Colors.white,
                        color: const Color(0xFFF59E0B),
                        strokeCap: StrokeCap.round,
                      ),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          '$remainingSeconds',
                          key: ValueKey(remainingSeconds),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w900,
                              ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Rest timer running',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Recover for $exerciseName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: Colors.white,
                      color: const Color(0xFFF59E0B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton(
                        onPressed: onSubtract,
                        child: const Text('-15s'),
                      ),
                      OutlinedButton(
                        onPressed: onAdd,
                        child: const Text('+15s'),
                      ),
                      TextButton(onPressed: onSkip, child: const Text('Skip')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkTimerOverlay extends StatelessWidget {
  const _WorkTimerOverlay({
    required this.elapsedSeconds,
    required this.onFinish,
    required this.onCancel,
  });

  final int elapsedSeconds;
  final VoidCallback onFinish;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      child: Row(
        children: [
          const Icon(Icons.av_timer_rounded, color: AppColors.primaryBright),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Work timer • ${elapsedSeconds}s',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
          FilledButton(onPressed: onFinish, child: const Text('Finish')),
        ],
      ),
    );
  }
}

class _AddExerciseSheet extends StatefulWidget {
  const _AddExerciseSheet({required this.exercises});

  final List<Map<String, dynamic>> exercises;

  @override
  State<_AddExerciseSheet> createState() => _AddExerciseSheetState();
}

class _AddExerciseSheetState extends State<_AddExerciseSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.exercises.where((exercise) {
      final info = Map<String, dynamic>.from(
        exercise['exercise'] as Map? ?? const {},
      );
      final name = info['name']?.toString().toLowerCase() ?? '';
      final group = info['muscle_group']?.toString().toLowerCase() ?? '';
      final query = _query.trim().toLowerCase();
      if (query.isEmpty) {
        return true;
      }
      return name.contains(query) || group.contains(query);
    }).toList();

    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.surface, AppColors.surfaceSoft],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          border: Border.all(color: AppColors.stroke.withValues(alpha: 0.82)),
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 54,
                height: 5,
                decoration: BoxDecoration(
                  color: AppColors.strokeStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.primaryBright.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.primaryBright.withValues(alpha: 0.14),
                      ),
                    ),
                    child: const Icon(
                      Icons.playlist_add_rounded,
                      color: AppColors.primaryBright,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add Exercise',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w900,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${filtered.length} available in your current library',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search exercise library',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: AppColors.primaryBright,
                  ),
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(color: AppColors.stroke),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: AppColors.stroke.withValues(alpha: 0.92),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: AppColors.primaryBright.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.56,
                child: filtered.isEmpty
                    ? const EmptyStateView(
                        title: 'No matching exercises',
                        message:
                            'Try a different search term or use the available assigned workout exercises.',
                        icon: Icons.search_off_rounded,
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final exercise = filtered[index];
                          final info = Map<String, dynamic>.from(
                            exercise['exercise'] as Map? ?? const {},
                          );
                          final muscleGroup =
                              info['muscle_group']?.toString() ?? 'General';
                          return Container(
                            margin: EdgeInsets.zero,
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppColors.stroke.withValues(alpha: 0.86),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.shadow.withValues(
                                    alpha: 0.05,
                                  ),
                                  blurRadius: 12,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => Navigator.of(context).pop(exercise),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        color: AppColors.primaryBright
                                            .withValues(alpha: 0.08),
                                        border: Border.all(
                                          color: AppColors.primaryBright
                                              .withValues(alpha: 0.14),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.fitness_center_rounded,
                                        color: AppColors.primaryBright,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            info['name']?.toString() ??
                                                'Exercise',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  color: AppColors.textPrimary,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: [
                                              StatusBadge(
                                                label: muscleGroup,
                                                color: AppColors.primaryBright,
                                              ),
                                              StatusBadge(
                                                label:
                                                    '${exercise['sets'] ?? 0} sets',
                                                color: AppColors.primary,
                                              ),
                                              StatusBadge(
                                                label:
                                                    '${exercise['reps'] ?? '--'} reps',
                                                color: AppColors.info,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceSoft,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppColors.stroke,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.chevron_right_rounded,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnreadBellAction extends StatelessWidget {
  const _UnreadBellAction({required this.unreadCount, required this.onPressed});

  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return PulseGlow(
      enabled: unreadCount > 0,
      pulseScale: 1.05,
      glowColor: Theme.of(context).colorScheme.secondary,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          IconButton(
            onPressed: onPressed,
            icon: Icon(
              unreadCount > 0
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_none_rounded,
            ),
          ),
          if (unreadCount > 0)
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18),
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: AppColors.success,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.background, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  unreadCount > 9 ? '9+' : '$unreadCount',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.black,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DiscoveryPage extends StatefulWidget {
  const _DiscoveryPage({
    required this.publicGyms,
    required this.savedGyms,
    required this.notifications,
    required this.onRefresh,
    required this.onRequestTrial,
    required this.onViewProfile,
    required this.onToggleSaved,
  });

  final List<Map<String, dynamic>> publicGyms;
  final List<Map<String, dynamic>> savedGyms;
  final List<Map<String, dynamic>> notifications;
  final Future<void> Function() onRefresh;
  final Future<void> Function(Map<String, dynamic> gym) onRequestTrial;
  final Future<void> Function(Map<String, dynamic> gym) onViewProfile;
  final Future<void> Function(Map<String, dynamic> gym) onToggleSaved;

  @override
  State<_DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends State<_DiscoveryPage> {
  final TextEditingController _searchController = TextEditingController();
  bool _openNowOnly = false;
  bool _trialOnly = false;
  bool _ptOnly = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final savedGymIds = widget.savedGyms
        .map((gym) => (gym['id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final query = _searchController.text.trim().toLowerCase();
    final filteredGyms = widget.publicGyms.where((gym) {
      final title = gym['name']?.toString().toLowerCase() ?? '';
      final city = gym['city']?.toString().toLowerCase() ?? '';
      final facilities = (gym['facilities'] as List<dynamic>? ?? const [])
          .map(
            (item) => item is Map
                ? (item['name']?.toString() ?? '').toLowerCase()
                : item.toString().toLowerCase(),
          )
          .join(' ');

      if (query.isNotEmpty &&
          !title.contains(query) &&
          !city.contains(query) &&
          !facilities.contains(query)) {
        return false;
      }

      if (_openNowOnly && gym['is_open_now'] != true) {
        return false;
      }

      if (_trialOnly && gym['trial_available'] != true) {
        return false;
      }

      if (_ptOnly && gym['personal_training_available'] != true) {
        return false;
      }

      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          RevealOnBuild(
            child: PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Public gym discovery',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search by gym, city, or facility',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          selected: _openNowOnly,
                          label: const Text('Open now'),
                          onSelected: (value) =>
                              setState(() => _openNowOnly = value),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          selected: _trialOnly,
                          label: const Text('Trial available'),
                          onSelected: (value) =>
                              setState(() => _trialOnly = value),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          selected: _ptOnly,
                          label: const Text('Personal Training'),
                          onSelected: (value) =>
                              setState(() => _ptOnly = value),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (widget.savedGyms.isNotEmpty) ...[
                    Text(
                      'Saved gyms',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 110,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.savedGyms.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final gym = widget.savedGyms[index];
                          return SizedBox(
                            width: 220,
                            child: PremiumCard(
                              child: InkWell(
                                onTap: () => widget.onViewProfile(gym),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      gym['name']?.toString() ?? 'Saved gym',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      gym['city']?.toString() ?? 'Nearby',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                    const Spacer(),
                                    const StatusBadge(
                                      label: 'Saved',
                                      icon: Icons.bookmark_rounded,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (filteredGyms.isEmpty)
                    SizedBox(
                      width: double.infinity,
                      child: EmptyStateView(
                        title:
                            query.isEmpty &&
                                !_openNowOnly &&
                                !_trialOnly &&
                                !_ptOnly
                            ? 'No gyms found'
                            : 'No gyms match these filters',
                        message:
                            'Try increasing distance or refreshing discovery to load more nearby gyms.',
                        icon: Icons.travel_explore_rounded,
                        action: SizedBox(
                          width: 220,
                          child: GradientButton(
                            label: 'Refresh Discovery',
                            icon: Icons.refresh_rounded,
                            expanded: true,
                            onPressed: widget.onRefresh,
                          ),
                        ),
                      ),
                    )
                  else
                    ...filteredGyms.asMap().entries.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: RevealOnBuild(
                          delay: Duration(milliseconds: 50 * entry.key),
                          child: _GymDiscoveryCard(
                            gym: entry.value,
                            isSaved: savedGymIds.contains(
                              (entry.value['id'] as num?)?.toInt(),
                            ),
                            onViewProfile: () =>
                                widget.onViewProfile(entry.value),
                            onRequestTrial: () =>
                                widget.onRequestTrial(entry.value),
                            onToggleSaved: () =>
                                widget.onToggleSaved(entry.value),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          RevealOnBuild(
            delay: const Duration(milliseconds: 120),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notifications',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    ...widget.notifications
                        .take(8)
                        .toList()
                        .asMap()
                        .entries
                        .map(
                          (entry) => RevealOnBuild(
                            delay: Duration(milliseconds: 40 * entry.key),
                            child: ListTile(
                              title: Text(
                                entry.value['title']?.toString() ??
                                    'Notification',
                              ),
                              subtitle: Text(
                                entry.value['body']?.toString() ?? '',
                              ),
                            ),
                          ),
                        ),
                    if (widget.notifications.isEmpty)
                      const EmptyStateView(
                        title: 'No notifications yet',
                        message:
                            'Membership reminders, dues updates, and gym announcements will show up here.',
                        icon: Icons.notifications_none_rounded,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GymDiscoveryCard extends StatelessWidget {
  const _GymDiscoveryCard({
    required this.gym,
    required this.isSaved,
    required this.onViewProfile,
    required this.onRequestTrial,
    required this.onToggleSaved,
  });

  final Map<String, dynamic> gym;
  final bool isSaved;
  final VoidCallback onViewProfile;
  final VoidCallback onRequestTrial;
  final VoidCallback onToggleSaved;

  @override
  Widget build(BuildContext context) {
    final feeSummary = Map<String, dynamic>.from(
      gym['fee_summary'] as Map? ?? const {},
    );
    final gallery = (gym['photo_urls'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .where((item) => item.isNotEmpty)
        .toList();
    final facilities = (gym['facilities'] as List<dynamic>? ?? const [])
        .map(
          (item) => item is Map
              ? (item['name']?.toString() ?? item.toString())
              : item.toString(),
        )
        .take(4)
        .toList();
    final isOpen = gym['is_open_now'] == true;
    final distance =
        gym['distance_km']?.toString() ?? gym['distance']?.toString();
    final showFees = gym['pricing_visible'] == true && feeSummary.isNotEmpty;
    final heroImage =
        gym['cover_image_url']?.toString() ??
        (gallery.isNotEmpty ? gallery.first : null) ??
        gym['logo_url']?.toString();

    return GlassCard(
      gradient: const LinearGradient(
        colors: [Color(0x221C3856), Color(0x33111A28)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppNetworkImage(
            imageUrl: heroImage,
            height: 160,
            width: double.infinity,
            borderRadius: 22,
            placeholderIcon: Icons.storefront_rounded,
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gym['name']?.toString() ?? 'Gym',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (gym['is_verified'] == true)
                          const StatusBadge(
                            label: 'Verified',
                            icon: Icons.verified_rounded,
                          ),
                        if (gym['is_featured'] == true)
                          const StatusBadge(
                            label: 'Featured',
                            icon: Icons.workspace_premium_rounded,
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      [
                        if (distance != null && distance.isNotEmpty)
                          '$distance away',
                        if (gym['city']?.toString().isNotEmpty == true)
                          gym['city'].toString(),
                      ].join(' • '),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: isOpen ? 'Open' : 'Closed',
                color: isOpen ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (showFees)
                StatusBadge(
                  label:
                      'From ${feeSummary['min_price']?.toString() ?? feeSummary['starting_fee']?.toString() ?? 'NA'}',
                  color: AppColors.primaryBright,
                  icon: Icons.currency_rupee_rounded,
                ),
              StatusBadge(
                label: gym['trial_available'] == true
                    ? 'Trial available'
                    : 'No trial',
                color: gym['trial_available'] == true
                    ? AppColors.accent
                    : AppColors.textSecondary,
              ),
              const StatusBadge(
                label: '4.8 rating',
                color: AppColors.warning,
                icon: Icons.star_rounded,
              ),
            ],
          ),
          if (facilities.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: facilities
                  .map(
                    (facility) => StatusBadge(
                      label: facility,
                      color: AppColors.textSecondary,
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onViewProfile,
                  icon: const Icon(Icons.remove_red_eye_rounded, size: 18),
                  label: const Text('View Profile'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              IconButton(
                onPressed: onToggleSaved,
                icon: Icon(
                  isSaved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: GradientButton(
                  onPressed: gym['trial_available'] == true
                      ? onRequestTrial
                      : null,
                  label: gym['trial_available'] == true
                      ? 'Start Trial'
                      : 'Trial unavailable',
                  icon: Icons.flash_on_rounded,
                  expanded: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _PublicGymProfileSheet extends StatelessWidget {
  const _PublicGymProfileSheet({
    required this.detail,
    required this.onRequestTrial,
  });

  final Map<String, dynamic> detail;
  final Future<void> Function() onRequestTrial;

  @override
  Widget build(BuildContext context) {
    final gallery = {
      if ((detail['cover_image_url']?.toString() ?? '').isNotEmpty)
        detail['cover_image_url'].toString(),
      ...((detail['photo_urls'] as List<dynamic>? ?? const [])
          .map((item) => item.toString())
          .where((item) => item.isNotEmpty)),
    }.toList();
    final facilities = (detail['facilities'] as List<dynamic>? ?? const [])
        .map(
          (item) => item is Map
              ? (item['name']?.toString() ?? item.toString())
              : item.toString(),
        )
        .where((item) => item.isNotEmpty)
        .toList();
    final trainers = (detail['trainers'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final plans = (detail['fees'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final whyJoin = (detail['why_join'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .where((item) => item.isNotEmpty)
        .toList();
    final isOpen = detail['is_open_now'] == true;
    final pricingVisible = detail['pricing_visible'] == true;
    final feeSummary = Map<String, dynamic>.from(
      detail['fee_summary'] as Map? ?? const {},
    );
    final contactAction = Map<String, dynamic>.from(
      detail['contact_action'] as Map? ?? const {},
    );
    final canRequestContact = contactAction['enabled'] == true;
    final distance = detail['distance_km']?.toString();

    return FractionallySizedBox(
      heightFactor: 0.94,
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF081018),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Container(
                  width: 48,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  children: [
                    RevealOnBuild(
                      child: GlassCard(
                        padding: EdgeInsets.zero,
                        gradient: const LinearGradient(
                          colors: [Color(0x551A3150), Color(0x55111A27)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Stack(
                              children: [
                                AppNetworkImage(
                                  imageUrl: gallery.isNotEmpty
                                      ? gallery.first
                                      : null,
                                  height: 228,
                                  width: double.infinity,
                                  borderRadius: 24,
                                  placeholderIcon: Icons.fitness_center_rounded,
                                ),
                                Positioned(
                                  left: 16,
                                  right: 16,
                                  bottom: 16,
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (detail['is_verified'] == true)
                                        const StatusBadge(
                                          label: 'Verified',
                                          icon: Icons.verified_rounded,
                                        ),
                                      StatusBadge(
                                        label: isOpen ? 'Open' : 'Closed',
                                        color: isOpen
                                            ? AppColors.success
                                            : AppColors.error,
                                      ),
                                      if (distance != null &&
                                          distance.isNotEmpty)
                                        StatusBadge(
                                          label: '$distance away',
                                          color: AppColors.primaryBright,
                                          icon: Icons.near_me_rounded,
                                        ),
                                      if (detail['trial_available'] == true)
                                        const StatusBadge(
                                          label: 'Trial',
                                          icon: Icons.flash_on_rounded,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    detail['name']?.toString() ?? 'Gym',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    [
                                          detail['address_line']?.toString() ??
                                              '',
                                          detail['city']?.toString() ?? '',
                                          detail['state']?.toString() ?? '',
                                        ]
                                        .where((item) => item.trim().isNotEmpty)
                                        .join(', '),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      if (pricingVisible &&
                                          feeSummary.isNotEmpty)
                                        _InlineInfoChip(
                                          icon: Icons.currency_rupee_rounded,
                                          label:
                                              'Starts at ${feeSummary['min_price'] ?? '--'}',
                                        ),
                                      _InlineInfoChip(
                                        icon: Icons.schedule_rounded,
                                        label: _timingSummary(
                                          detail['timings'],
                                        ),
                                      ),
                                      _InlineInfoChip(
                                        icon: Icons.event_busy_rounded,
                                        label: _weeklyOffSummary(
                                          detail['weekly_off'],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if ((detail['description']?.toString() ?? '')
                                      .trim()
                                      .isNotEmpty) ...[
                                    const SizedBox(height: AppSpacing.md),
                                    Text(
                                      detail['description'].toString(),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(height: 1.5),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (gallery.length > 1) ...[
                      const SizedBox(height: AppSpacing.lg),
                      _ProfileSection(
                        title: 'Gallery',
                        subtitle: 'A quick look inside the training space.',
                        child: SizedBox(
                          height: 98,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemBuilder: (context, index) => AppNetworkImage(
                              imageUrl: gallery[index],
                              height: 98,
                              width: 132,
                              borderRadius: 18,
                              placeholderIcon: Icons.photo_library_rounded,
                            ),
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: AppSpacing.sm),
                            itemCount: gallery.length,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    _ProfileSection(
                      title: 'Why join this gym?',
                      subtitle:
                          'Public highlights based on the current listing.',
                      child: whyJoin.isEmpty
                          ? const EmptyStateView(
                              title: 'More details coming soon',
                              message:
                                  'The gym has not added more public highlights yet.',
                              icon: Icons.auto_awesome_rounded,
                            )
                          : Column(
                              children: whyJoin
                                  .map(
                                    (reason) => Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.sm,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Padding(
                                            padding: EdgeInsets.only(top: 4),
                                            child: Icon(
                                              Icons.check_circle_rounded,
                                              color: AppColors.success,
                                              size: 18,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              reason,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.bodyMedium,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _ProfileSection(
                      title: 'Facilities',
                      subtitle: 'Amenities shown on the public listing.',
                      child: facilities.isEmpty
                          ? const EmptyStateView(
                              title: 'Facility details coming soon',
                              message:
                                  'This gym has not listed its facility highlights yet.',
                              icon: Icons.grid_view_rounded,
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: facilities
                                  .map(
                                    (facility) => StatusBadge(
                                      label: facility,
                                      color: AppColors.textSecondary,
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _ProfileSection(
                      title: 'Coaching team',
                      subtitle: 'Trainers currently visible on this profile.',
                      child: trainers.isEmpty
                          ? const EmptyStateView(
                              title: 'Trainer profiles coming soon',
                              message:
                                  'The gym has not added public trainer highlights yet.',
                              icon: Icons.groups_rounded,
                            )
                          : SizedBox(
                              height: 210,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: trainers.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: AppSpacing.md),
                                itemBuilder: (context, index) =>
                                    _TrainerPreviewCard(
                                      trainer: trainers[index],
                                    ),
                              ),
                            ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _ProfileSection(
                      title: 'Membership plans',
                      subtitle: pricingVisible
                          ? 'Visible pricing from the public listing.'
                          : 'Pricing is currently hidden by this gym.',
                      child: !pricingVisible
                          ? const EmptyStateView(
                              title: 'Pricing hidden',
                              message:
                                  'Use the trial action to connect with the gym and get the latest plan details.',
                              icon: Icons.visibility_off_rounded,
                            )
                          : plans.isEmpty
                          ? const EmptyStateView(
                              title: 'No public plans yet',
                              message:
                                  'The gym has not published membership plans yet.',
                              icon: Icons.sell_rounded,
                            )
                          : Column(
                              children: plans
                                  .map(
                                    (plan) => Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.sm,
                                      ),
                                      child: _PlanPreviewCard(plan: plan),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _ProfileSection(
                      title: 'Location',
                      subtitle: 'Map preview placeholder',
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: const LinearGradient(
                            colors: [Color(0x331B3A5A), Color(0x22131A26)],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.map_rounded,
                                  color: AppColors.primaryBright,
                                ),
                                SizedBox(width: 10),
                                Text('Map preview placeholder'),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              [
                                    detail['address_line']?.toString() ?? '',
                                    detail['city']?.toString() ?? '',
                                    detail['state']?.toString() ?? '',
                                    detail['country']?.toString() ?? '',
                                  ]
                                  .where((item) => item.trim().isNotEmpty)
                                  .join(', '),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            if (detail['latitude'] != null &&
                                detail['longitude'] != null) ...[
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                'Coordinates: ${detail['latitude']}, ${detail['longitude']}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _ProfileSection(
                      title: 'Reviews',
                      subtitle: 'Community feedback placeholder',
                      child: const EmptyStateView(
                        title: 'Reviews coming soon',
                        message:
                            'Ratings and member reviews will appear here in a future public listing update.',
                        icon: Icons.reviews_rounded,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: canRequestContact
                                ? onRequestTrial
                                : null,
                            icon: const Icon(Icons.call_rounded, size: 18),
                            label: const Text('Contact Gym'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: GradientButton(
                            onPressed: detail['trial_available'] == true
                                ? onRequestTrial
                                : null,
                            label: detail['trial_available'] == true
                                ? 'Start Trial'
                                : 'Trial unavailable',
                            icon: Icons.flash_on_rounded,
                            expanded: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _timingSummary(dynamic value) {
    if (value is! Map || value.isEmpty) {
      return 'Timing details soon';
    }

    final preferredKeys = [
      'all_days',
      'monday_to_saturday',
      'weekdays',
      'monday',
    ];

    for (final key in preferredKeys) {
      final slot = value[key];
      if (slot is Map && slot['open'] != null && slot['close'] != null) {
        return '${slot['open']} - ${slot['close']}';
      }
    }

    return 'See branch timings';
  }

  static String _weeklyOffSummary(dynamic value) {
    if (value is! List || value.isEmpty) {
      return 'No weekly off listed';
    }

    final labels = value
        .map((item) => item.toString())
        .where((item) => item.isNotEmpty);

    return 'Weekly off: ${labels.join(', ')}';
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RevealOnBuild(
      child: PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.md),
            child,
          ],
        ),
      ),
    );
  }
}

class _InlineInfoChip extends StatelessWidget {
  const _InlineInfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.white.withValues(alpha: 0.06),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.primaryBright),
          const SizedBox(width: 8),
          Text(label, style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
    );
  }
}

class _TrainerPreviewCard extends StatelessWidget {
  const _TrainerPreviewCard({required this.trainer});

  final Map<String, dynamic> trainer;

  @override
  Widget build(BuildContext context) {
    final specializations =
        (trainer['specializations'] as List<dynamic>? ?? const [])
            .map((item) => item.toString())
            .where((item) => item.isNotEmpty)
            .take(2)
            .toList();
    final branch = _recordMap(trainer['assigned_branch']);
    final availability =
        (trainer['availability_slots'] as List<dynamic>? ?? const [])
            .map((item) => item.toString())
            .where((item) => item.isNotEmpty)
            .take(2)
            .toList();
    final programs =
        (_recordMap(trainer['programs_offered_placeholder'])['items']
                    as List<dynamic>? ??
                const [])
            .map((item) => item.toString())
            .where((item) => item.isNotEmpty)
            .take(2)
            .toList();

    return SizedBox(
      width: 220,
      child: GlassCard(
        gradient: const LinearGradient(
          colors: [Color(0x221B3656), Color(0x22111822)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  backgroundImage:
                      ((trainer['profile_photo_url']?.toString() ?? '')
                                  .isNotEmpty
                              ? NetworkImage(
                                  trainer['profile_photo_url'].toString(),
                                )
                              : (trainer['photo']?.toString() ?? '').isNotEmpty
                              ? NetworkImage(trainer['photo'].toString())
                              : null)
                          as ImageProvider<Object>?,
                  child:
                      ((trainer['profile_photo_url']?.toString() ?? '')
                              .isEmpty &&
                          (trainer['photo']?.toString() ?? '').isEmpty)
                      ? const Icon(Icons.person_rounded)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    trainer['name']?.toString() ?? 'Trainer',
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              trainer['experience_label']?.toString() ??
                  '${trainer['experience_years'] ?? 0} yrs experience',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (branch.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                branch['name']?.toString() ?? 'Assigned branch',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (specializations.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: specializations
                    .map(
                      (item) => StatusBadge(
                        label: item,
                        color: AppColors.textSecondary,
                      ),
                    )
                    .toList(),
              ),
            ],
            if ((trainer['bio']?.toString() ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                trainer['bio'].toString(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (availability.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                availability.join(' • '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              trainer['rating_placeholder']?['label']?.toString() ??
                  'Rating coming soon',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (programs.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                programs.join(' • '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlanPreviewCard extends StatelessWidget {
  const _PlanPreviewCard({required this.plan});

  final Map<String, dynamic> plan;

  @override
  Widget build(BuildContext context) {
    final price = (plan['plan_price'] as num?)?.toDouble() ?? 0;
    final joiningFee = (plan['joining_fee'] as num?)?.toDouble() ?? 0;
    final durationDays = (plan['duration_days'] as num?)?.toInt() ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.white.withValues(alpha: 0.04),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  plan['name']?.toString() ?? 'Plan',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              StatusBadge(
                label:
                    '${_formatCurrency(price)} / ${_durationLabel(durationDays)}',
                color: AppColors.primaryBright,
                icon: Icons.currency_rupee_rounded,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusBadge(
                label: 'Joining ${_formatCurrency(joiningFee)}',
                color: AppColors.textSecondary,
              ),
              StatusBadge(
                label: plan['pt_included'] == true
                    ? 'PT included'
                    : 'PT optional',
                color: plan['pt_included'] == true
                    ? AppColors.success
                    : AppColors.warning,
              ),
            ],
          ),
          if ((plan['description']?.toString() ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              plan['description'].toString(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  static String _formatCurrency(double amount) {
    final formatter = NumberFormat.compactCurrency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: amount == amount.roundToDouble() ? 0 : 1,
    );

    return formatter.format(amount);
  }

  static String _durationLabel(int days) {
    if (days >= 365 && days % 365 == 0) {
      final years = days ~/ 365;
      return years == 1 ? '1 yr' : '$years yrs';
    }

    if (days >= 30 && days % 30 == 0) {
      final months = days ~/ 30;
      return months == 1 ? '1 mo' : '$months mos';
    }

    return '$days days';
  }
}
