import 'package:gym_flutter_core/india_time.dart';
import 'package:flutter/foundation.dart';

import '../../../core/user_facing_error.dart';
import '../health/step_health_service.dart';
import '../health/step_health_types.dart';
import '../member_repository.dart';

class StepSyncService {
  StepSyncService({
    required MemberRepository repository,
    StepHealthService? healthService,
  }) : _repository = repository,
       _healthService = healthService ?? StepHealthService();

  final MemberRepository _repository;
  final StepHealthService _healthService;
  DateTime? _lastSyncedAt;
  StepHealthSnapshot? _lastSnapshot;

  Future<StepSyncResult> syncToday({bool force = false}) async {
    if (!force && _isThrottled()) {
      return StepSyncResult(
        synced: false,
        throttled: true,
        snapshot:
            _lastSnapshot ??
            const StepHealthSnapshot(
              steps: 0,
              distanceMeters: 0,
              caloriesEstimated: 0,
              source: 'health_connect',
              permissionStatus: StepPermissionStatus.unknown,
            ),
        readAt: indiaNow(),
      );
    }

    final readAt = indiaNow();
    final snapshot = await _healthService.readTodaySummary(readAt);
    _lastSnapshot = snapshot;
    if (!snapshot.canSync) {
      return StepSyncResult(
        synced: false,
        throttled: false,
        snapshot: snapshot,
        readAt: indiaNow(),
      );
    }

    try {
      await _repository.syncDailySteps(snapshot.toApiPayload(readAt));
      _lastSyncedAt = indiaNow();
      return StepSyncResult(
        synced: true,
        throttled: false,
        snapshot: snapshot,
        readAt: _lastSyncedAt!,
      );
    } catch (exception, stackTrace) {
      debugPrint('[steps][sync] failed to sync daily steps: $exception');
      debugPrintStack(stackTrace: stackTrace);
      return StepSyncResult(
        synced: false,
        throttled: false,
        snapshot: snapshot,
        readAt: indiaNow(),
        errorMessage: _resolveErrorMessage(exception),
      );
    }
  }

  Future<StepHealthSnapshot> requestPermission() async {
    final snapshot = await _healthService.requestStepPermission();
    _lastSnapshot = snapshot;
    return snapshot;
  }

  Future<bool> prepareBackgroundRead() => _healthService.prepareBackgroundRead();

  bool _isThrottled() {
    final lastSyncedAt = _lastSyncedAt;
    if (lastSyncedAt == null) {
      return false;
    }

    final now = indiaNow();
    return now.year == lastSyncedAt.year &&
        now.month == lastSyncedAt.month &&
        now.day == lastSyncedAt.day &&
        now.difference(lastSyncedAt) < const Duration(minutes: 15);
  }

  String? _resolveErrorMessage(Object exception) {
    return userFacingError(exception);
  }
}
