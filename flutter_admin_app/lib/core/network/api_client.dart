import 'package:dio/dio.dart';
import 'dart:typed_data';

import '../config/app_config.dart';

class ApiClient {
  ApiClient({
    required String? token,
    required Future<void> Function() onUnauthorized,
  }) : _dio = Dio(
         BaseOptions(
           baseUrl: AppConfig.apiBaseUrl,
           connectTimeout: const Duration(seconds: 20),
           receiveTimeout: const Duration(seconds: 20),
           headers: {
             'Accept': 'application/json',
             if (token != null && token.isNotEmpty)
               'Authorization': 'Bearer $token',
           },
         ),
       ),
       _onUnauthorized = onUnauthorized {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.path;
          final isGymScopedPath =
              path.startsWith('/gym/') && path != '/gym/context';
          final dataMap = options.data is Map ? options.data as Map : null;
          final formFields = options.data is FormData
              ? (options.data as FormData).fields
              : null;
          bool hasFormKey(String key) =>
              formFields != null && formFields.any((e) => e.key == key);
          String? formValue(String key) {
            if (formFields == null) return null;
            for (final entry in formFields) {
              if (entry.key == key) return entry.value;
            }
            return null;
          }

          if (isGymScopedPath && _activeGymId != null) {
            final queryGym = options.queryParameters['gym_id'];
            final bodyGym = dataMap != null
                ? dataMap['gym_id']
                : formValue('gym_id');
            if (queryGym == null && (bodyGym == null || bodyGym.toString().isEmpty)) {
              options.headers['X-Gym-Id'] = _activeGymId.toString();
              if (options.method.toUpperCase() == 'GET' &&
                  !options.queryParameters.containsKey('gym_id')) {
                options.queryParameters = {
                  ...options.queryParameters,
                  'gym_id': _activeGymId,
                };
              }
            }
          }
          final isBranchEligiblePath =
              isGymScopedPath &&
              !path.contains('/branches') &&
              path != '/gym/profile' &&
              path != '/gym/public-listing-settings' &&
              path != '/gym/facilities' &&
              path != '/gym/cities' &&
              !path.startsWith('/gym/rewards');
          final hasExplicitQueryBranch =
              options.queryParameters.containsKey('branch_id');
          if (hasExplicitQueryBranch) {
            final rawBranch = options.queryParameters['branch_id'];
            if (rawBranch == null || rawBranch.toString().trim().isEmpty) {
              final cleaned = Map<String, dynamic>.from(options.queryParameters)
                ..remove('branch_id');
              options.queryParameters = cleaned;
            }
          }
          if (isBranchEligiblePath && _activeBranchId != null) {
            final hasExplicitBodyBranch =
                (dataMap != null && dataMap.containsKey('branch_id')) ||
                hasFormKey('branch_id');
            if (!hasExplicitQueryBranch && !hasExplicitBodyBranch) {
              options.headers['X-Branch-Id'] = _activeBranchId.toString();
              if (options.method.toUpperCase() == 'GET') {
                options.queryParameters = {
                  ...options.queryParameters,
                  'branch_id': _activeBranchId,
                };
              }
            }
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          if (error.response?.statusCode == 401) {
            await _onUnauthorized();
          }
          handler.next(error);
        },
      ),
    );
  }

  final Dio _dio;
  Future<void> Function() _onUnauthorized;
  int? _activeGymId;
  int? _activeBranchId;

  Dio get dio => _dio;
  int? get activeGymId => _activeGymId;
  int? get activeBranchId => _activeBranchId;

  void setScope({int? gymId, int? branchId}) {
    _activeGymId = gymId;
    _activeBranchId = branchId;
  }

  void clearScope() {
    _activeGymId = null;
    _activeBranchId = null;
  }

  void updateUnauthorizedHandler(Future<void> Function() handler) {
    _onUnauthorized = handler;
  }

  void setBearerToken(String? token) {
    if (token == null || token.isEmpty) {
      _dio.options.headers.remove('Authorization');
      return;
    }
    _dio.options.headers['Authorization'] = 'Bearer $token';
  }

  void clearBearerToken() {
    _dio.options.headers.remove('Authorization');
    clearScope();
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _dio.get<dynamic>(
      path,
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Uint8List> getBytes(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _dio.get<List<int>>(
      path,
      queryParameters: queryParameters,
      options: Options(
        responseType: ResponseType.bytes,
        headers: const {'Accept': '*/*'},
      ),
    );
    return Uint8List.fromList(response.data ?? const <int>[]);
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _dio.post<dynamic>(
      path,
      data: data,
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> put(String path, {Object? data}) async {
    final response = await _dio.put<dynamic>(path, data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> patch(String path, {Object? data}) async {
    final response = await _dio.patch<dynamic>(path, data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> delete(String path, {Object? data}) async {
    await _dio.delete<dynamic>(path, data: data);
  }
}
