import 'package:dio/dio.dart';
import 'package:flutter_admin_app/core/user_facing_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('explains a rejected reviewer sign-in', () {
    final request = RequestOptions(path: '/public/auth/demo/login');
    final error = DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 403,
        data: const {
          'errors': {'code': 'demo_login_unavailable'},
        },
      ),
      type: DioExceptionType.badResponse,
    );
    expect(
      userFacingError(error),
      'Reviewer sign-in failed. Check the Admin demo email and access code.',
    );
  });

  test('hides server error details', () {
    final request = RequestOptions(path: '/admin/private');
    final error = DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 500,
        data: const {'message': 'Internal stack trace'},
      ),
      type: DioExceptionType.badResponse,
    );
    expect(userFacingError(error), 'Something went wrong. Please try again.');
  });
}
