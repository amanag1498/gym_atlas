import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/user_facing_error.dart';
import '../../core/api_client.dart';
import '../../core/background_step_sync.dart';
import '../../core/fcm_token_service.dart';
import '../../core/models.dart';
import '../../core/secure_storage_service.dart';
import 'auth_model.dart';
import 'auth_service.dart';

class MemberSessionController extends ChangeNotifier {
  MemberSessionController({
    required SecureStorageService storage,
    required MemberApiClient apiClient,
    required AuthService authService,
    MemberFcmTokenService? fcmTokenService,
    GoogleSignIn? googleSignIn,
  }) : _storage = storage,
       _apiClient = apiClient,
       _authService = authService,
       _fcmTokenService = fcmTokenService,
       _googleSignIn =
           googleSignIn ?? GoogleSignIn(scopes: const ['email', 'profile']) {
    _apiClient.updateUnauthorizedHandler(_handleUnauthorized);
  }

  final SecureStorageService _storage;
  final MemberApiClient _apiClient;
  final AuthService _authService;
  final MemberFcmTokenService? _fcmTokenService;
  final GoogleSignIn _googleSignIn;

  MemberUser? user;
  String? token;
  bool busy = false;
  bool initializing = true;
  String? error;
  Map<String, dynamic> consentState = const <String, dynamic>{};
  bool _unauthorizedLogoutInFlight = false;
  bool _loggingOut = false;

  bool get isAuthenticated => user != null && token != null;
  bool get allowsBackgroundSteps =>
      !_loggingOut &&
      hasRequiredConsent &&
      hasConsent('health_and_fitness_data');
  bool get hasRequiredConsent =>
      consentState['items'] is List &&
      (consentState['missing_required'] as List<dynamic>? ?? const []).isEmpty;
  bool hasConsent(String purpose) =>
      (consentState['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .any((item) => item['purpose'] == purpose && item['granted'] == true);
  MemberApiClient get client => _apiClient;

  Future<void> bootstrap() async {
    initializing = true;
    notifyListeners();

    final storedToken = await _storage.readToken();
    final storedUser = await _storage.readUser();

    if (storedToken == null || storedToken.isEmpty) {
      await _clearLocalState(notify: true);
      initializing = false;
      notifyListeners();
      return;
    }

    token = storedToken;
    user = storedUser;
    _apiClient.setBearerToken(storedToken);
    _apiClient.setGymContext(await _storage.readSelectedGymId());

    try {
      var me = await _authService.fetchMe();
      me = await _ensureMemberRole(me);
      _ensureEligibleMember(me);
      user = me;
      consentState = await _authService.fetchConsentState();
      if (!hasRequiredConsent || !hasConsent('health_and_fitness_data')) {
        await BackgroundStepSync.stop();
      }
      await _storage.saveSession(token: storedToken, user: me);
      if (hasRequiredConsent) {
        _registerAppPresence();
        _registerFcmToken();
      }
    } on DioException catch (exception) {
      if (exception.response?.statusCode == 401) {
        await _clearLocalState(notify: false);
      } else {
        error = _mapAuthError(exception);
      }
    } catch (exception) {
      await _clearLocalState(notify: false);
      error = userFacingError(exception).replaceFirst('Exception: ', '');
    }

    initializing = false;
    notifyListeners();
  }

  Future<void> login() async {
    busy = true;
    error = null;
    notifyListeners();

    try {
      debugPrint('[auth][session] Starting Google sign-in flow');
      final account = await _googleSignIn.signIn();
      if (account == null) {
        throw Exception('Google sign-in cancelled.');
      }
      debugPrint(
        '[auth][session] Google account selected '
        'email=${account.email} id=${account.id}',
      );

      final authentication = await account.authentication;
      debugPrint(
        '[auth][session] Google auth received '
        'idTokenPresent=${authentication.idToken?.isNotEmpty == true} '
        'accessTokenPresent=${authentication.accessToken?.isNotEmpty == true}',
      );
      final credential = firebase.GoogleAuthProvider.credential(
        idToken: authentication.idToken,
        accessToken: authentication.accessToken,
      );
      final firebaseUserCredential = await firebase.FirebaseAuth.instance
          .signInWithCredential(credential);
      debugPrint(
        '[auth][session] Firebase credential accepted '
        'uid=${firebaseUserCredential.user?.uid} '
        'email=${firebaseUserCredential.user?.email}',
      );
      await _completeFirebaseLogin(firebaseUserCredential);
    } on DioException catch (exception) {
      debugPrint(
        '[auth][session][dio-error] status=${exception.response?.statusCode} '
        'type=${exception.type} message=${exception.message} '
        'response=${exception.response?.data}',
      );
      await _googleSafeSignOut();
      await _clearLocalState(notify: false);
      error = _mapAuthError(exception);
    } catch (exception) {
      debugPrint('[auth][session][error] $exception');
      await _googleSafeSignOut();
      await _clearLocalState(notify: false);
      error = userFacingError(exception).replaceFirst('Exception: ', '');
    }

    busy = false;
    notifyListeners();
  }

  Future<void> loginWithApple() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      error = 'Sign in with Apple is available on iPhone and iPad.';
      notifyListeners();
      return;
    }

    busy = true;
    error = null;
    notifyListeners();

    try {
      final provider = firebase.AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');
      final firebaseUserCredential = await firebase.FirebaseAuth.instance
          .signInWithProvider(provider);
      await _completeFirebaseLogin(firebaseUserCredential);
    } on DioException catch (exception) {
      await _googleSafeSignOut();
      await _clearLocalState(notify: false);
      error = _mapAuthError(exception);
    } on firebase.FirebaseAuthException catch (exception) {
      await _googleSafeSignOut();
      await _clearLocalState(notify: false);
      error = _mapAppleAuthError(exception);
    } catch (exception) {
      await _googleSafeSignOut();
      await _clearLocalState(notify: false);
      error = userFacingError(exception).replaceFirst('Exception: ', '');
    }

    busy = false;
    notifyListeners();
  }

  Future<bool> fetchDemoLoginEnabled() async {
    try {
      return await _authService.fetchDemoLoginEnabled();
    } catch (_) {
      return false;
    }
  }

  Future<void> loginWithDemoEmail(String email) async {
    if (busy) {
      return;
    }

    busy = true;
    error = null;
    notifyListeners();

    try {
      final session = await _authService.signInWithDemoEmail(
        email: email,
        appType: 'member',
      );
      await _completeAuthSession(session);
    } on DioException catch (exception) {
      await _clearLocalState(notify: false);
      error = _mapAuthError(exception);
    } catch (exception) {
      await _clearLocalState(notify: false);
      error = userFacingError(exception).replaceFirst('Exception: ', '');
    }

    busy = false;
    notifyListeners();
  }

  Future<void> _completeFirebaseLogin(
    firebase.UserCredential firebaseUserCredential,
  ) async {
    final idToken = await firebaseUserCredential.user?.getIdToken(true);
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Firebase ID token missing.');
    }

    final session = await _authService.signInWithFirebase(
      idToken: idToken,
      appType: 'member',
    );
    await _completeAuthSession(session);
  }

  Future<void> _completeAuthSession(AuthSessionModel session) async {
    if (session.token.isEmpty) {
      throw Exception('Authentication token missing from server response.');
    }

    _apiClient.setBearerToken(session.token);

    var me = await _authService.fetchMe();
    me = await _ensureMemberRole(me);
    _ensureEligibleMember(me);

    token = session.token;
    user = me;
    consentState = await _authService.fetchConsentState();
    await _storage.saveSession(token: session.token, user: me);
    _registerAppPresence();
    _registerFcmToken();
  }

  Future<void> logout({bool remote = true}) async {
    error = null;
    _loggingOut = true;

    try {
      await BackgroundStepSync.stop();
      final existingToken = token;
      if (remote && existingToken != null && existingToken.isNotEmpty) {
        try {
          await _fcmTokenService?.unregisterCurrentToken();
          await _authService.logout();
        } catch (_) {
          // Local logout should still complete even if the remote call fails.
        }
      }

      await _googleSafeSignOut();
      await _clearLocalState(notify: false);
    } finally {
      _loggingOut = false;
    }
    notifyListeners();
  }

  Future<void> updateCurrentUser(MemberUser updatedUser) async {
    user = updatedUser;
    final currentToken = token;
    if (currentToken != null && currentToken.isNotEmpty) {
      await _storage.saveSession(token: currentToken, user: updatedUser);
    }
    notifyListeners();
  }

  Future<void> selectGymContext(int? gymId) async {
    _apiClient.setGymContext(gymId);
    await _storage.saveSelectedGymId(gymId);
    notifyListeners();
  }

  Future<void> grantConsent(String purpose) async {
    consentState = await _authService.grantConsent(purpose);
    notifyListeners();
    if (purpose == 'core_account') {
      _registerAppPresence();
    }
    if (purpose == 'notifications' || purpose == 'core_account') {
      _registerFcmToken();
    }
  }

  Future<void> withdrawConsent(String purpose) async {
    consentState = await _authService.withdrawConsent(purpose);
    if (purpose == 'health_and_fitness_data' || purpose == 'core_account') {
      await BackgroundStepSync.stop();
    }
    notifyListeners();
    if (purpose == 'notifications' || purpose == 'core_account') {
      await _fcmTokenService?.stop(deleteNativeToken: true);
    }
  }

  Future<void> _handleUnauthorized(String rejectedToken, Uri requestUri) async {
    final currentToken = token;
    if (currentToken == null ||
        currentToken.isEmpty ||
        rejectedToken != currentToken ||
        _unauthorizedLogoutInFlight) {
      debugPrint(
        '[auth][session] Ignored stale or unauthenticated 401 from $requestUri',
      );
      return;
    }

    _unauthorizedLogoutInFlight = true;
    debugPrint(
      '[auth][session] Current session rejected with 401 by $requestUri; clearing local session.',
    );
    try {
      await logout(remote: false);
    } finally {
      _unauthorizedLogoutInFlight = false;
    }
  }

  Future<MemberUser> _ensureMemberRole(MemberUser currentUser) async {
    if (currentUser.activeRole == 'member') {
      return currentUser;
    }

    if (currentUser.roles.contains('member')) {
      final updated = await _authService.switchToMemberRole();
      return updated;
    }

    return currentUser;
  }

  void _registerAppPresence() {
    if (token == null || token!.isEmpty || !hasRequiredConsent) {
      return;
    }
    final service = _fcmTokenService;
    if (service != null) {
      unawaited(service.registerPresence(appRole: 'member'));
    }
  }

  void _registerFcmToken() {
    if (token == null ||
        token!.isEmpty ||
        !hasRequiredConsent ||
        !hasConsent('notifications')) {
      return;
    }
    final service = _fcmTokenService;
    if (service != null) {
      unawaited(service.registerToken(appRole: 'member'));
    }
  }

  void _ensureEligibleMember(MemberUser currentUser) {
    if (!currentUser.isActive) {
      throw Exception('Your account is inactive. Please contact support.');
    }

    if (currentUser.activeRole != 'member' &&
        !currentUser.roles.contains('member')) {
      throw Exception('This account is not allowed in the Member App.');
    }
  }

  Future<void> _clearLocalState({required bool notify}) async {
    await BackgroundStepSync.stop();
    await _fcmTokenService?.stop(deleteNativeToken: true);
    await _storage.clear();
    _apiClient.clearBearerToken();
    _apiClient.setGymContext(null);
    token = null;
    user = null;
    consentState = const <String, dynamic>{};
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> _googleSafeSignOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {
      // Ignore Google SDK sign-out failures during local cleanup.
    }
    try {
      await firebase.FirebaseAuth.instance.signOut();
    } catch (_) {
      // Ignore Firebase sign-out failures during local cleanup.
    }
  }

  @override
  void dispose() {
    _fcmTokenService?.dispose();
    super.dispose();
  }

  String _mapAuthError(DioException exception) {
    return userFacingError(exception);
  }

  String _mapAppleAuthError(firebase.FirebaseAuthException exception) {
    switch (exception.code) {
      case 'canceled':
      case 'web-context-canceled':
      case 'web-context-cancelled':
        return 'Apple sign-in cancelled.';
      case 'operation-not-allowed':
        return 'Sign in with Apple is not enabled yet.';
      case 'account-exists-with-different-credential':
        return 'An account already exists for this email. Sign in with Google first.';
      case 'network-request-failed':
        return 'Network error. Please check your connection and try again.';
      default:
        return 'Apple sign-in failed. Please try again.';
    }
  }
}
