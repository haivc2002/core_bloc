import 'dart:convert';

import 'package:core_bloc/common/core_utils.dart';
import 'package:core_bloc/common/k.dart';
import 'package:core_bloc/network/network_auth_config.dart';
import 'package:core_bloc/network/network_dev_logger.dart';
import 'package:core_bloc/network/network_exception_handler.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class NetworkAuthHandle extends QueuedInterceptor {
  NetworkAuthHandle(
    this._dio,
    this._authConfig,
    this._timeOut,
    this._showTokenValue,
  );

  final Dio _dio;
  final NetworkAuthConfig _authConfig;
  final Duration _timeOut;
  final bool _showTokenValue;

  String? _failedToken;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_requiresToken(options)) return handler.next(options);

    try {
      if (_failedToken != null && _failedToken != await _getAccessToken()) {
        _failedToken = null;
      }
      final canAttachToken = await _validateAuthentication();
      if (canAttachToken) await _attachAccessToken(options);
    } on FormatException catch (error) {
      return handler.reject(
        DioException(requestOptions: options, error: error),
      );
    } on SessionExpiredException catch (error) {
      return handler.reject(
        DioException(requestOptions: options, error: error),
      );
    } catch (e) {
      coreLog(
        'Error during token preprocessing in request header: $e',
        name: K.nameNetwork,
      );
    }

    handler.next(options);
  }

  Future<bool> _validateAuthentication() async {
    if (await _isRefreshTokenExpired()) {
      _triggerAuthErrorAndThrowIfNeeded(await _getAccessToken());
      return false;
    }
    if (!await _isAccessTokenExpired()) return true;
    return _refreshIfPossible();
  }

  Future<bool> _isRefreshTokenExpired() {
    return _isExpiredBy(_authConfig.refreshTokenExpiresAt);
  }

  Future<bool> _isAccessTokenExpired() async {
    if (await _isExpiredBy(_authConfig.expirationAt)) return true;
    final token = await _getAccessToken();
    return _isJwtExpired(token);
  }

  bool _isJwtExpired(String token, {int bufferSeconds = 45}) {
    if (token.isEmpty) return false;
    final parts = token.split('.');
    if (parts.length != 3) return false;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map && payload['exp'] is num) {
        final expMs = (payload['exp'] as num).toInt() * 1000;
        return DateTime.now().millisecondsSinceEpoch >=
            expMs - (bufferSeconds * 1000);
      }
    } catch (_) {}
    return false;
  }

  bool _isTerminalRefreshFailure(Object error) {
    if (error is StateError) return true;
    if (error is DioException) {
      final code = error.response?.statusCode;
      return code == 400 || code == 401 || code == 403 || code == 422;
    }
    return false;
  }

  Future<bool> _isExpiredBy(Future<String?> Function()? expiresAt) async {
    if (expiresAt == null) return false;

    final value = await expiresAt();
    if (value == null || value.isEmpty) return false;

    return DateTime.now().isAfter(_parseDate(value));
  }

  Future<bool> _refreshIfPossible() async {
    if (_authConfig.endpoint == null) {
      _triggerAuthErrorAndThrowIfNeeded(await _getAccessToken());
      return false;
    }

    try {
      await _onRefreshToken();
    } catch (e) {
      if (_isTerminalRefreshFailure(e)) {
        _triggerAuthErrorAndThrowIfNeeded(await _getAccessToken());
        return false;
      }
    }

    return true;
  }

  Future<void> _attachAccessToken(RequestOptions options) async {
    final accessToken = _authConfig.accessToken;
    if (accessToken == null) return;

    final token = await accessToken();
    if (token == null || token.isEmpty) return;

    options.headers['Authorization'] = 'Bearer $token';
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (!_shouldHandleAuthError(err)) return handler.next(err);

    final reqToken = _extractToken(err.requestOptions);
    if ((reqToken.isNotEmpty && _failedToken == reqToken) ||
        _authConfig.endpoint == null) {
      return _handleAuthenticationError(err, handler);
    }

    final String token;
    try {
      token = await _getValidToken(err.requestOptions);
    } catch (e) {
      if (_isTerminalRefreshFailure(e)) {
        return _handleAuthenticationError(err, handler);
      }
      return handler.next(err);
    }

    try {
      return handler.resolve(await _retryRequest(err.requestOptions, token));
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        return _handleAuthenticationError(error, handler);
      }
      return handler.next(error);
    } catch (_) {
      return handler.next(err);
    }
  }

  bool _requiresToken(RequestOptions options) {
    return options.extra['withToken'] == true;
  }

  bool _shouldHandleAuthError(DioException err) {
    return _requiresToken(err.requestOptions) &&
        err.response?.statusCode == 401;
  }

  Future<String> _getValidToken(RequestOptions options) async {
    final originalToken = _extractToken(options);
    final currentToken = await _getAccessToken();
    if (_isTokenAlreadyRefreshed(originalToken, currentToken)) {
      return currentToken;
    }
    await _onRefreshToken();
    return _getAccessToken();
  }

  Future<String> _getAccessToken() async {
    return await _authConfig.accessToken?.call() ?? '';
  }

  bool _isTokenAlreadyRefreshed(String originalToken, String currentToken) {
    return currentToken.isNotEmpty && originalToken != currentToken;
  }

  String _extractToken(RequestOptions options) {
    final authorization = options.headers['Authorization']?.toString();

    return authorization?.replaceFirst(RegExp(r'^Bearer\s+'), '').trim() ?? '';
  }

  Future<Response<dynamic>> _retryRequest(
    RequestOptions options,
    String token,
  ) async {
    options.headers['Authorization'] = 'Bearer $token';

    final dio = _createDio(baseUrl: options.baseUrl);
    try {
      return await dio.fetch(options);
    } finally {
      dio.close();
    }
  }

  Future<void> _onRefreshToken() async {
    final refreshToken = (await _authConfig.refreshToken?.call() ?? '').trim();
    if (refreshToken.isEmpty) {
      throw StateError('Missing refresh token');
    }
    final body = _authConfig.buildRequestBody?.call(refreshToken);

    final dio = _createDio();
    final Response<dynamic> response;
    try {
      response = await dio.post(_authConfig.endpoint!, data: body);
    } finally {
      dio.close();
    }

    if (response.data == null) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
      );
    }

    await _authConfig.onRefreshSuccess?.call(response.data);
    _failedToken = null;
  }

  Dio _createDio({String? baseUrl}) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl ?? _dio.options.baseUrl,
        connectTimeout: _timeOut,
        receiveTimeout: _timeOut,
        sendTimeout: _timeOut,
      ),
    );

    if (kDebugMode) {
      dio.interceptors.add(NetworkDevLogger(showTokenValue: _showTokenValue));
    }

    return dio;
  }

  void _triggerAuthErrorAndThrowIfNeeded(String token) {
    if (token.isNotEmpty && _failedToken != token) {
      _failedToken = token;
      _authConfig.onAuthenticationError?.call();
    } else if (token.isEmpty) {
      _authConfig.onAuthenticationError?.call();
    }

    if (_authConfig.blockOnAuthenticationError) {
      throw SessionExpiredException();
    }
  }

  void _handleAuthenticationError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) {
    try {
      _triggerAuthErrorAndThrowIfNeeded(_extractToken(err.requestOptions));
    } on SessionExpiredException catch (error) {
      return handler.reject(err.copyWith(error: error));
    }
    handler.next(err);
  }

  DateTime _parseDate(String value) {
    final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4}) (\d{1,2}):(\d{1,2})$')
        .firstMatch(value.trim());

    if (match == null) {
      throw FormatException(
        "Invalid token time format 'dd/MM/yyyy HH:mm': $value",
      );
    }

    return DateTime(
      int.parse(match.group(3)!), // yyyy
      int.parse(match.group(2)!), // MM
      int.parse(match.group(1)!), // dd
      int.parse(match.group(4)!), // HH
      int.parse(match.group(5)!), // mm
    );
  }
}
