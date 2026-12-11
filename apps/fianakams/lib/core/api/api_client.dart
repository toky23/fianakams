import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_session.dart';
import '../config/app_config.dart';
import '../errors/app_failure.dart';
import '../local/demo_identity.dart';
import 'binary_put_transport.dart';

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
  ApiClient(this._dio, {Dio? binaryDio, BinaryPutTransport? webBinaryPut, BinaryGetTransport? webBinaryGet})
    : _binaryDio =
          binaryDio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 15),
              responseType: ResponseType.plain,
            ),
          ),
      _webBinaryPut = webBinaryPut ?? createWebBinaryPutTransport(),
      _webBinaryGet = webBinaryGet ?? createWebBinaryGetTransport();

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
  final Dio _binaryDio;
  final BinaryPutTransport? _webBinaryPut;
  final BinaryGetTransport? _webBinaryGet;

  Uri? get apiBaseUrl => _dio.options.baseUrl.isEmpty ? null : Uri.tryParse(_dio.options.baseUrl);

  @visibleForTesting
  Dio get dio => _dio;

  @visibleForTesting
  Dio get binaryDio => _binaryDio;

  static const maxPages = 50;

  static bool isLoopbackHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == '127.0.0.1' || normalized == 'localhost';
  }

  /// Vrai uniquement si [apiBaseUrl] désigne explicitement un serveur d'API local loopback
  /// (`http://127.0.0.1:<port>` ou `http://localhost:<port>`, sans userInfo ni fragment).
  /// Tout hôte non loopback est refusé pour le lot de synchronisation `local-api`.
  static bool isAllowedLocalApiBaseUrl(Uri? apiBaseUrl) {
    if (apiBaseUrl == null) return false;
    if (apiBaseUrl.scheme != 'http') return false;
    if (apiBaseUrl.host.isEmpty || apiBaseUrl.userInfo.isNotEmpty || apiBaseUrl.hasFragment) return false;
    return isLoopbackHost(apiBaseUrl.host);
  }

  /// Valide qu'une URL présignée PUT respecte le schéma, l'absence de userInfo/fragment
  /// et l'origine loopback locale attendue par rapport à [apiBaseUrl].
  ///
  /// En mode `local-api`, l'API locale et le listener privé PR 26 écoutent sur le loopback
  /// (`127.0.0.1` / `localhost`, ports distincts > 0). Tout hôte non loopback est strictement refusé.
  static bool isAllowedUploadUri({required Uri uploadUri, required Uri? apiBaseUrl}) {
    if (!isAllowedLocalApiBaseUrl(apiBaseUrl)) return false;
    if (uploadUri.scheme != 'http') return false;
    if (uploadUri.host.isEmpty || uploadUri.userInfo.isNotEmpty || uploadUri.hasFragment) return false;
    return isLoopbackHost(uploadUri.host) && uploadUri.port > 0;
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? query,
    BinaryRequestCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const NetworkFailure();
    }
    final dioCancel = cancelToken == null ? null : CancelToken();
    cancelToken?.onCancel(() => dioCancel?.cancel('cancelled'));
    try {
      final response = await _dio.get<Object?>(path, queryParameters: query, cancelToken: dioCancel);
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      throw const ServerFailure();
    } on DioException catch (error) {
      throw _toFailure(error);
    }
  }

  Future<Map<String, dynamic>> postJson(String path, {Object? body, Map<String, String>? headers}) async {
    try {
      final response = await _dio.post<Object?>(
        path,
        data: body,
        options: Options(headers: {'content-type': 'application/json', ...?headers}),
      );
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      throw const ServerFailure();
    } on DioException catch (error) {
      throw _toFailure(error);
    }
  }

  /// Construit la liste blanche stricte des en-têtes pour un `PUT` binaire présigné.
  ///
  /// - N'accepte que `image/jpeg` et `image/png`.
  /// - Valide la cohérence de `content-length` lorsqu'il est fourni.
  /// - Omet `content-length` lorsque [omitContentLength] est vrai (navigateur Web, qui le calcule).
  /// - Ignore tout autre en-tête (aucune fuite possible de jeton ou d'en-tête inattendu).
  static ({String contentType, Map<String, String> headers}) buildBinaryUploadHeaders({
    required Map<String, String> rawHeaders,
    required int byteLength,
    required bool omitContentLength,
  }) {
    String? contentType;
    String? contentLength;
    for (final entry in rawHeaders.entries) {
      final key = entry.key.toLowerCase();
      if (key == 'content-type') contentType = entry.value.trim().toLowerCase();
      if (key == 'content-length') contentLength = entry.value.trim();
    }
    if (contentType != 'image/jpeg' && contentType != 'image/png') {
      throw const ServerFailure();
    }
    if (contentLength != null && contentLength != '$byteLength') {
      throw const ServerFailure();
    }
    return (contentType: contentType!, headers: {if (!omitContentLength) 'content-length': '$byteLength'});
  }

  /// Transfère des octets binaires vers une URL présignée (stockage privé local PR 26)
  /// sans jamais transmettre de jeton Bearer ni d'en-tête d'identité applicative :
  /// - valide le schéma et l'origine loopback locale attendue ;
  /// - sur le Web, utilise Fetch API (`redirect: 'error'`, `credentials: 'omit'`) afin de garantir
  ///   le refus de redirection (contrairement à XHR/Dio Web) et laisser le navigateur calculer `Content-Length` ;
  /// - hors Web (VM/mobile/desktop), utilise `_binaryDio` avec `followRedirects: false` et `Content-Length` explicite.
  Future<void> putBinary(
    Uri url, {
    required Uint8List bytes,
    required Map<String, String> headers,
    @visibleForTesting bool? omitContentLength,
  }) async {
    if (!isAllowedUploadUri(uploadUri: url, apiBaseUrl: apiBaseUrl)) {
      throw const ServerFailure();
    }
    final webTransport = _webBinaryPut;
    final prepared = buildBinaryUploadHeaders(
      rawHeaders: headers,
      byteLength: bytes.length,
      omitContentLength: omitContentLength ?? (webTransport != null || kIsWeb),
    );
    if (webTransport != null) {
      await webTransport(url: url, bytes: bytes, contentType: prepared.contentType);
      return;
    }
    try {
      await _binaryDio.putUri<Object?>(
        url,
        data: bytes,
        options: Options(
          contentType: prepared.contentType,
          headers: prepared.headers,
          responseType: ResponseType.plain,
          followRedirects: false,
          maxRedirects: 0,
          validateStatus: (status) => status != null && status >= 200 && status < 300,
        ),
      );
    } on DioException catch (error) {
      throw _toFailure(error);
    }
  }

  /// Télécharge des octets binaires depuis une URL présignée locale (stockage privé PR 26)
  /// sans jamais transmettre de jeton Bearer ni d'en-tête d'identité applicative :
  /// - valide strictement le schéma et l'origine loopback locale attendue ;
  /// - refuse toute redirection 3xx (`redirect: 'error'` sur Web, `followRedirects: false` hors Web) ;
  /// - borne le flux **avant** accumulation en mémoire (`Content-Length` puis lecture par morceaux)
  ///   et annule immédiatement le flux si [maxBytes] est dépassé ou si [cancelToken] est annulé ;
  /// - convertit toute coupure réseau après réception des en-têtes en [AppFailure].
  Future<Uint8List> getBinary(Uri url, {required int maxBytes, BinaryRequestCancelToken? cancelToken}) async {
    if (maxBytes <= 0 || !isAllowedUploadUri(uploadUri: url, apiBaseUrl: apiBaseUrl)) {
      throw const ServerFailure();
    }
    if (cancelToken?.isCancelled ?? false) {
      throw const NetworkFailure();
    }
    final webTransport = _webBinaryGet;
    if (webTransport != null) {
      return webTransport(url: url, maxBytes: maxBytes, cancelToken: cancelToken);
    }
    final dioCancel = CancelToken();
    cancelToken?.onCancel(() => dioCancel.cancel('cancelled'));
    try {
      final response = await _binaryDio.getUri<ResponseBody>(
        url,
        cancelToken: dioCancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          maxRedirects: 0,
          validateStatus: (status) => status != null && status >= 200 && status < 300,
        ),
      );
      final body = response.data;
      if (body == null) {
        dioCancel.cancel('empty-body');
        throw const ServerFailure();
      }
      final rawContentLength = response.headers.value('content-length')?.trim();
      if (rawContentLength != null && rawContentLength.isNotEmpty) {
        final declared = int.tryParse(rawContentLength);
        if (declared == null || declared <= 0 || declared > maxBytes) {
          dioCancel.cancel('content-length-exceeded');
          await body.stream.listen((_) {}, onError: (_) {}).cancel();
          throw const ServerFailure();
        }
      }
      return await _readBoundedStream(
        stream: body.stream,
        maxBytes: maxBytes,
        dioCancel: dioCancel,
        cancelToken: cancelToken,
      );
    } on AppFailure {
      rethrow;
    } on DioException catch (error) {
      throw _toFailure(error);
    } catch (_) {
      throw const NetworkFailure();
    }
  }

  Future<Uint8List> _readBoundedStream({
    required Stream<Uint8List> stream,
    required int maxBytes,
    required CancelToken dioCancel,
    BinaryRequestCancelToken? cancelToken,
  }) {
    final completer = Completer<Uint8List>();
    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;
    late final StreamSubscription<Uint8List> subscription;

    void fail(AppFailure failure) {
      if (completer.isCompleted) return;
      if (!dioCancel.isCancelled) dioCancel.cancel('stream-aborted');
      unawaited(subscription.cancel());
      completer.completeError(failure);
    }

    subscription = stream.listen(
      (chunk) {
        if (completer.isCompleted) return;
        if (cancelToken?.isCancelled ?? false) {
          fail(const NetworkFailure());
          return;
        }
        if (chunk.isEmpty) return;
        if (totalBytes + chunk.length > maxBytes) {
          fail(const ServerFailure());
          return;
        }
        builder.add(chunk);
        totalBytes += chunk.length;
      },
      onError: (Object error, StackTrace _) {
        fail(error is AppFailure ? error : const NetworkFailure());
      },
      onDone: () {
        if (completer.isCompleted) return;
        if (cancelToken?.isCancelled ?? false) {
          completer.completeError(const NetworkFailure());
          return;
        }
        if (totalBytes == 0) {
          completer.completeError(const ServerFailure());
          return;
        }
        completer.complete(builder.takeBytes());
      },
      cancelOnError: true,
    );

    cancelToken?.onCancel(() => fail(const NetworkFailure()));
    return completer.future;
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
