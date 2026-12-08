import 'package:dio/dio.dart';

enum AdminAccountAccessException implements Exception {
  missingAccess,
  inactive,
}

const _adminAccessRequired =
    'This account doesn’t have Gym Atlas Admin access. Sign in with your gym owner, branch manager, or gym staff account.';
const _adminAccountInactive =
    'This account is inactive. Please contact support.';

/// Keeps server and framework details out of messages shown in the admin app.
String userFacingError(Object error) {
  if (error is AdminAccountAccessException) {
    return switch (error) {
      AdminAccountAccessException.missingAccess => _adminAccessRequired,
      AdminAccountAccessException.inactive => _adminAccountInactive,
    };
  }
  if (error is DioException) {
    final data = error.response?.data;
    final details = data is Map ? data['errors'] : null;
    if (details is Map && details['code'] == 'demo_login_unavailable') {
      return 'Reviewer sign-in failed. Check the Admin demo email and access code.';
    }
    switch (error.response?.statusCode) {
      case 401:
        return 'Please sign in again to continue.';
      case 403:
        return "You don't have access to this right now.";
      case 404:
        return 'This is no longer available. Please refresh and try again.';
      case 422:
        if (error.requestOptions.path == '/public/auth/firebase/login' &&
            details is Map) {
          final emailErrors = details['email'];
          if (emailErrors is List && emailErrors.isNotEmpty) {
            switch (emailErrors.first) {
              case 'This account does not have Admin app access.':
                return _adminAccessRequired;
              case 'No web panel account is linked to this Google email. Ask an admin to create or assign your gym panel account first.':
                return 'No Gym Atlas Admin account is linked to this email. Use your gym admin or staff account, or ask your gym owner to grant access.';
              case 'This account is inactive. Please contact support.':
                return _adminAccountInactive;
            }
          }
        }
        return 'Please check your details and try again.';
      case 429:
        return 'Too many attempts. Please wait a moment and try again.';
    }
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'Check your internet connection and try again.';
      default:
        break;
    }
  }
  return 'Something went wrong. Please try again.';
}
