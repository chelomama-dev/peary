import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_state.dart';
import '../auth/authenticator.dart';
import '../config.dart';
import 'api_exception.dart';

const String _authRetriedExtraKey = '_pearyAuthRetried';
const String _bestEffortAuthExtraKey = '_pearyBestEffortAuth';
const String _endsAccountExtraKey = '_pearyEndsAccount';

/// Closed from the moment the account is being deleted until somebody signs in
/// again: a call with the deleted user's token, still valid for a while, would
/// create them anew (docs/api.md, "Delete my account").
///
/// It also knows the requests on their way, so the deletion can wait for them
/// ([settle]): one handled after it would create the user again too.
class ApiGate {
  ApiGate({this.settleTimeout = const Duration(seconds: 3)});

  /// How long [settle] waits before giving up on what is still on its way.
  final Duration settleTimeout;

  bool _closed = false;
  final _inFlight = <_Flight>{};

  bool get isClosed => _closed;

  /// Only the request that deletes the account gets through from now on.
  void close() => _closed = true;

  /// Somebody signed in, or the deletion definitely failed.
  void open() => _closed = false;

  /// Waits for the requests already on their way, up to [settleTimeout], and
  /// aborts those still waiting then.
  ///
  /// An aborted request may still have reached the server and be handled
  /// after the deletion. That is the window ADR 0007 accepts while the token
  /// lives: nothing else is sent, and it can only be narrowed, not closed.
  Future<void> settle() async {
    if (_inFlight.isEmpty) return;
    await Future.wait([
      for (final flight in _inFlight) flight.done,
    ]).timeout(settleTimeout, onTimeout: () => const []);
    for (final flight in _inFlight.toList()) {
      flight.abort();
    }
  }

  Future<ResponseBody> _track(
    RequestOptions options,
    Future<ResponseBody> Function(Future<void> aborted) send,
  ) async {
    final flight = _Flight();
    _inFlight.add(flight);
    try {
      return await Future.any([
        send(flight.aborted),
        flight.aborted.then<ResponseBody>(
          (_) => throw DioException(
            requestOptions: options,
            type: DioExceptionType.cancel,
            error: const ApiException(message: _closedMessage),
          ),
        ),
      ]);
    } finally {
      _inFlight.remove(flight);
      flight.finish();
    }
  }
}

const String _closedMessage = 'La cuenta se está eliminando o ya no existe.';

class _Flight {
  final _done = Completer<void>();
  final _aborted = Completer<void>();

  Future<void> get done => _done.future;
  Future<void> get aborted => _aborted.future;

  void finish() {
    if (!_done.isCompleted) _done.complete();
  }

  void abort() {
    if (!_aborted.isCompleted) _aborted.complete();
  }
}

/// Lets [ApiGate] follow, and abort, every request but the deletion itself.
class _GatedAdapter implements HttpClientAdapter {
  _GatedAdapter(this._inner, this._gate);

  final HttpClientAdapter _inner;
  final ApiGate _gate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (options.extra[_endsAccountExtraKey] == true) {
      return _inner.fetch(options, requestStream, cancelFuture);
    }
    return _gate._track(
      options,
      (aborted) => _inner.fetch(
        options,
        requestStream,
        cancelFuture == null ? aborted : Future.any([cancelFuture, aborted]),
      ),
    );
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

final apiGateProvider = Provider<ApiGate>((ref) => ApiGate());

/// A file of up to 10 MB on a slow network: dio's send timeout covers the whole
/// body, and the answer comes once the server has stored it.
const Duration _uploadSendTimeout = Duration(minutes: 5);
const Duration _uploadReceiveTimeout = Duration(minutes: 2);

/// Between two chunks of a download, not for the whole of it.
const Duration _downloadReceiveTimeout = Duration(minutes: 1);

/// Builds the configured [Dio] instance.
///
/// This is the single place that attaches `Authorization: Bearer <token>`,
/// tries one silent refresh on HTTP `401`, and triggers [onUnauthorized] when
/// the session cannot be recovered.
Dio createDio({
  required String baseUrl,
  required Authenticator authenticator,
  Future<void> Function()? onUnauthorized,
  ApiGate? gate,
  HttpClientAdapter? httpClientAdapter,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      headers: const {
        'Accept': 'application/json',
      },
    ),
  );

  if (httpClientAdapter != null) {
    dio.httpClientAdapter = httpClientAdapter;
  }
  if (gate != null) {
    dio.httpClientAdapter = _GatedAdapter(dio.httpClientAdapter, gate);
  }

  /// Only the request that deletes the account gets through a closed API.
  bool refuse(RequestOptions options, RequestInterceptorHandler handler) {
    if (gate?.isClosed != true ||
        options.extra[_endsAccountExtraKey] == true) {
      return false;
    }
    handler.reject(
      DioException(
        requestOptions: options,
        error: const ApiException(message: _closedMessage),
      ),
    );
    return true;
  }

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        if (refuse(options, handler)) return;
        if (options.extra[_authRetriedExtraKey] == true) {
          handler.next(options);
          return;
        }
        final bestEffort = options.extra[_bestEffortAuthExtraKey] == true;
        try {
          final token = await authenticator.getAccessToken(
            allowRefresh: !bestEffort,
          );
          if (bestEffort && (token == null || token.isEmpty)) {
            handler.reject(
              DioException(
                requestOptions: options,
                error: const ApiException(
                  statusCode: 401,
                  message: 'No hay una sesión activa.',
                ),
              ),
            );
            return;
          }
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          // It may have closed while the token was being fetched.
          if (refuse(options, handler)) return;
          handler.next(options);
        } on AuthException catch (error) {
          handler.reject(
            DioException(
              requestOptions: options,
              error: ApiException(message: error.message),
            ),
          );
        } on AuthConfigurationException catch (error) {
          handler.reject(
            DioException(
              requestOptions: options,
              error: ApiException(message: error.message),
            ),
          );
        }
      },
      onError: (error, handler) async {
        if (error.response?.statusCode != 401 ||
            error.requestOptions.extra[_bestEffortAuthExtraKey] == true) {
          handler.next(error);
          return;
        }

        final alreadyRetried =
            error.requestOptions.extra[_authRetriedExtraKey] == true;
        if (alreadyRetried) {
          await onUnauthorized?.call();
          handler.next(error);
          return;
        }

        String? refreshedToken;
        try {
          refreshedToken =
              await authenticator.getAccessToken(forceRefresh: true);
        } on AuthException catch (authError) {
          if (authError.isSessionExpired) {
            await onUnauthorized?.call();
            handler.next(error);
            return;
          }
          handler.next(
            DioException(
              requestOptions: error.requestOptions,
              error: ApiException(message: authError.message),
            ),
          );
          return;
        } on AuthConfigurationException catch (configError) {
          handler.next(
            DioException(
              requestOptions: error.requestOptions,
              error: ApiException(message: configError.message),
            ),
          );
          return;
        } on DioException catch (refreshError) {
          handler.next(refreshError);
          return;
        } on Object catch (refreshError, stackTrace) {
          handler.next(
            DioException(
              requestOptions: error.requestOptions,
              error: refreshError,
              stackTrace: stackTrace,
            ),
          );
          return;
        }

        if (refreshedToken == null || refreshedToken.isEmpty) {
          await onUnauthorized?.call();
          handler.next(error);
          return;
        }

        final data = error.requestOptions.data;
        final retryOptions = error.requestOptions.copyWith(
          // A multipart body can only be sent once.
          data: data is FormData ? data.clone() : data,
          headers: <String, dynamic>{
            ...error.requestOptions.headers,
            'Authorization': 'Bearer $refreshedToken',
          },
          extra: <String, dynamic>{
            ...error.requestOptions.extra,
            _authRetriedExtraKey: true,
          },
        );

        try {
          final response = await dio.fetch<dynamic>(retryOptions);
          handler.resolve(response);
        } on DioException catch (retryError) {
          handler.next(retryError);
        }
      },
    ),
  );

  return dio;
}

/// Decoded JSON object together with its HTTP status code.
class JsonResponse {
  const JsonResponse({
    required this.data,
    required this.statusCode,
  });

  final Map<String, dynamic> data;
  final int? statusCode;
}

/// Thin HTTP client wrapping [Dio] so every transport or ProblemDetails error
/// surfaces consistently as an [ApiException].
class ApiClient {
  const ApiClient(this.dio);

  final Dio dio;

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    return _guard(() async {
      final response = await dio.get<Map<String, dynamic>>(
        path,
        queryParameters: queryParameters,
      );
      return _requireJsonMap(response);
    });
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Object? data,
  }) async {
    final response = await postJsonWithResponse(path, data: data);
    return response.data;
  }

  Future<JsonResponse> postJsonWithResponse(
    String path, {
    Object? data,
  }) async {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        path,
        data: data,
      );
      return JsonResponse(
        data: _requireJsonMap(response),
        statusCode: response.statusCode,
      );
    });
  }

  Future<void> postNoContent(
    String path, {
    Object? data,
  }) async {
    return _guard(() async {
      await dio.post<void>(path, data: data);
    });
  }

  Future<Map<String, dynamic>> patchJson(
    String path, {
    Object? data,
  }) async {
    return _guard(() async {
      final response = await dio.patch<Map<String, dynamic>>(
        path,
        data: data,
      );
      return _requireJsonMap(response);
    });
  }

  Future<Map<String, dynamic>> putJson(
    String path, {
    Object? data,
  }) async {
    return _guard(() async {
      final response = await dio.put<Map<String, dynamic>>(path, data: data);
      return _requireJsonMap(response);
    });
  }

  Future<void> putNoContent(
    String path, {
    Object? data,
  }) async {
    return _guard(() async {
      await dio.put<void>(path, data: data);
    });
  }

  Future<Map<String, dynamic>> postMultipart(
    String path,
    FormData data, {
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        path,
        data: data,
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: _uploadSendTimeout,
          receiveTimeout: _uploadReceiveTimeout,
        ),
      );
      return _requireJsonMap(response);
    });
  }

  /// The body of a file, whatever its type.
  Future<Uint8List> getBytes(
    String path, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dio.get<List<int>>(
        path,
        onReceiveProgress: onReceiveProgress,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: _downloadReceiveTimeout,
          headers: const {'Accept': '*/*'},
        ),
      );
      final data = response.data;
      if (data == null) {
        throw ApiException(
          statusCode: response.statusCode,
          message: 'La respuesta del servidor llegó vacía.',
        );
      }
      return data is Uint8List ? data : Uint8List.fromList(data);
    } on DioException catch (error) {
      _decodeProblem(error.response);
      throw ApiException.fromDioException(error);
    }
  }

  /// With a bytes response, an error's ProblemDetails arrives as bytes too.
  void _decodeProblem(Response<dynamic>? response) {
    final data = response?.data;
    if (response == null || data is! List<int>) return;
    try {
      response.data = jsonDecode(utf8.decode(data));
    } on FormatException {
      // Not ProblemDetails: the status says enough.
      response.data = null;
    }
  }

  /// [endsAccount] marks the request that deletes the account, the only one
  /// sent while [ApiGate] is closed.
  Future<void> deleteNoContent(
    String path, {
    bool bestEffortAuth = false,
    bool endsAccount = false,
  }) async {
    try {
      await dio.delete<void>(
        path,
        options: Options(
          extra: {
            if (bestEffortAuth) _bestEffortAuthExtraKey: true,
            if (endsAccount) _endsAccountExtraKey: true,
          },
        ),
      );
    } on DioException catch (error) {
      final mapped = ApiException.fromDioException(error);
      if (endsAccount && _mayHaveBeenHandled(error)) {
        throw ApiOutcomeUnknownException(message: mapped.message);
      }
      throw mapped;
    }
  }

  /// No answer came, and it was not the app that kept the request from leaving;
  /// or a gateway answered for the API (408, 502, 504), which may already have
  /// committed the deletion behind it.
  static bool _mayHaveBeenHandled(DioException error) {
    final status = error.response?.statusCode;
    if (status != null) return const {408, 502, 504}.contains(status);
    return error.error is! ApiException;
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Map<String, dynamic> _requireJsonMap(Response<Map<String, dynamic>> response) {
    final data = response.data;
    if (data == null) {
      throw ApiException(
        statusCode: response.statusCode,
        message: 'La respuesta del servidor llegó vacía.',
      );
    }
    return data;
  }
}

final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final authenticator = ref.watch(authenticatorProvider);
  final gate = ref.watch(apiGateProvider);
  return createDio(
    baseUrl: config.apiBaseUrl,
    authenticator: authenticator,
    gate: gate,
    onUnauthorized: () =>
        ref.read(authStateProvider.notifier).handleSessionExpired(),
  );
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(dioProvider));
});
