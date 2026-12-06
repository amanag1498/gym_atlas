import 'package:dio/dio.dart';

/// Keeps server and framework details out of messages shown in the admin app.
String userFacingError(Object error) {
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
