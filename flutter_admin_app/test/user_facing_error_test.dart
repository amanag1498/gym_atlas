import 'package:dio/dio.dart';
import 'package:flutter_admin_app/core/user_facing_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const accessRequired =
      'This account doesn’t have Gym Atlas Admin access. Sign in with your gym owner, branch manager, or gym staff account.';

  DioException validationError(String path, Map<String, dynamic> errors) {
    final request = RequestOptions(path: path);
    return DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 422,
        data: {'errors': errors},
      ),
      type: DioExceptionType.badResponse,
    );
  }

  test('explains why a member or trainer account cannot sign into Admin', () {
    final error = validationError('/public/auth/firebase/login', {
      'email': ['This account does not have Admin app access.'],
    });
    expect(userFacingError(error), accessRequired);
    expect(
      userFacingError(AdminAccountAccessException.missingAccess),
      accessRequired,
    );
  });

  test('explains an email that is not linked to a gym admin account', () {
    final error = validationError('/public/auth/firebase/login', {
      'email': [
        'No web panel account is linked to this Google email. Ask an admin to create or assign your gym panel account first.',
      ],
    });
    expect(userFacingError(error), contains('No Gym Atlas Admin account'));
  });

  test('keeps other validation errors generic', () {
    final error = validationError('/public/auth/firebase/login', {
      'id_token': ['Internal token verification details'],
    });
    expect(userFacingError(error), 'Please check your details and try again.');
  });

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
