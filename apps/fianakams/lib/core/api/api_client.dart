import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_session.dart';
import '../config/app_config.dart';
import '../errors/app_failure.dart';
import '../local/demo_identity.dart';

/// Ajoute `Authorization: Bearer` aux seules requêtes vers l'origine de l'API.
class BearerTokenInterceptor extends Interceptor {
  BearerTokenInterceptor({required this.apiBaseUrl, required this.accessToken});

  final Uri apiBaseUrl;
  final Future<String?> Function() accessToken;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final target = options.uri;
    if (target.scheme == apiBaseUrl.scheme && target.host == apiBaseUrl.host && target.port == apiBaseUrl.port) {
      final token = await accessToken();
      if (token != null && token.isNotEmpty) options.headers['authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }
}

/// Client HTTP du contrat `contracts/openapi.yaml`. Convertit toute erreur en [AppFailure].
class ApiClient {
  ApiClient(this._dio);

  factory ApiClient.create({
    required Uri baseUrl,
    Map<String, String> headers = const {},
    Future<String?> Function()? accessToken,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl.toString(),
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        headers: {'accept': 'application/json', ...headers},
        responseType: ResponseType.json,
      ),
    );
    if (accessToken != null) {
      dio.interceptors.add(BearerTokenInterceptor(apiBaseUrl: baseUrl, accessToken: accessToken));
    }
    return ApiClient(dio);
  }

  final Dio _dio;

  @visibleForTesting
  Dio get dio => _dio;

  static const maxPages = 50;

  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query}) async {
    try {
      final response = await _dio.get<Object?>(path, queryParameters: query);
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      throw const ServerFailure();
    } on DioException catch (error) {
      throw _toFailure(error);
    }
  }

  /// Parcourt toutes les pages d'une liste paginée par curseur.
  Future<List<Map<String, dynamic>>> getAllPages(String path, {Map<String, String>? query}) async {
    final items = <Map<String, dynamic>>[];
    String? cursor;
    for (var page = 0; page < maxPages; page++) {
      final json = await getJson(path, query: {...?query, 'limit': '100', 'cursor': ?cursor});
      final pageItems = json['items'];
      if (pageItems is! List) throw const ServerFailure();
      items.addAll(pageItems.whereType<Map<String, dynamic>>());
      cursor = json['nextCursor'] as String?;
      if (cursor == null) return items;
    }
    throw const ServerFailure();
  }

  AppFailure _toFailure(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.connectionError:
        return const NetworkFailure();
      case DioExceptionType.badResponse:
        return AppFailure.fromApiResponse(error.response?.statusCode, error.response?.data);
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return error.error is AppFailure ? error.error as AppFailure : const NetworkFailure();
    }
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(appConfigProvider);
  final baseUrl = config.apiBaseUrl;
  if (baseUrl == null) {
    throw const NotAvailableFailure('Aucune API configurée en mode local.');
  }
  return ApiClient.create(
    baseUrl: baseUrl,
    headers: config.mode == AppMode.localApi ? {localUserHeader: ref.watch(demoUserProvider)} : const {},
    accessToken: config.mode == AppMode.remote ? () => ref.read(authControllerProvider.notifier).bearer() : null,
  );
});
