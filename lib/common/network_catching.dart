import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:meta/meta.dart';
import 'package:core_bloc/common/view_status.dart';
import 'package:core_bloc/common/core_utils.dart';
import 'package:core_bloc/network/network_exception.dart';
import 'package:core_bloc/network/network_exception_handler.dart';

enum LoadingNetworkType { none, overlay, normal }

mixin NetworkCatching {
  ViewStateBloc get viewState;

  /// Internal result guard for event lifecycles such as pagination.
  @protected
  bool get canHandleNetworkResult => true;

  /// Runs an action and reports its result through callbacks or the view state.
  ///
  /// Set [enableListenError] to false to keep the normal content on failure.
  /// [onFailure] still handles failures when provided.
  ///
  /// [enableAutomaticConnectionRecovery] waits for a connection and retries
  /// transport failures until a response arrives or the view closes. A timeout
  /// starts recovery only when offline; HTTP failures are never retried here.
  /// Retries use a bounded backoff. Use it for actions safe to repeat.
  ///
  Future<void> runNetworkCatching<T>({
    required Future<Result<T>> Function() onAction,
    void Function(T data)? onSuccess,
    void Function(int code, String message, dynamic res)? onFailure,
    LoadingNetworkType loadingType = LoadingNetworkType.normal,
    bool enableListenError = true,
    bool enableAutomaticConnectionRecovery = false,
  }) async {
    if (viewState.isClosed || !canHandleNetworkResult) return;
    if (loadingType == LoadingNetworkType.normal) {
      viewState.add(ViewStateEventLoading());
    }

    Future<Result<T>> runAction() async {
      final response = await onAction();
      if (enableAutomaticConnectionRecovery &&
          _canRecoverConnection &&
          await _needsConnectionRecovery(response)) {
        return viewState.trackConnectionWait(
          () => _recoverConnection(onAction, response),
        );
      }
      return response;
    }

    final Result<T> response;
    try {
      response = loadingType == LoadingNetworkType.overlay
          ? await runWithLoadingOverlay(runAction)
          : await runAction();
    } on SessionExpiredException {
      if (!viewState.isClosed &&
          canHandleNetworkResult &&
          loadingType == LoadingNetworkType.normal) {
        viewState.add(
          enableListenError ? ViewStateEventFailure() : ViewStateEventSuccess(),
        );
      }
      return;
    }

    if (viewState.isClosed || !canHandleNetworkResult) return;
    switch (response) {
      case Success(value: final data):
        onSuccess?.call(data);
        if (!viewState.isClosed && canHandleNetworkResult) {
          viewState.add(ViewStateEventSuccess());
        }
      case Failure(code: final code, message: final msg, res: final res):
        if (onFailure != null) onFailure(code, msg, res);
        if (viewState.isClosed || !canHandleNetworkResult) return;
        if (enableListenError && onFailure == null) {
          viewState.add(ViewStateEventFailure(code, msg, res));
        } else if (loadingType == LoadingNetworkType.normal) {
          viewState.add(ViewStateEventSuccess());
        }
    }
  }

  bool get _canRecoverConnection =>
      !viewState.isClosed && canHandleNetworkResult;

  Future<bool> _needsConnectionRecovery<T>(
    Result<T> response, {
    bool recovering = false,
  }) async {
    if (response is! Failure<T>) return false;
    if (response.code == Result.isNotConnect) return true;
    if (response.code != Result.isTimeOut) return false;
    // A timed-out request with working connectivity can be a slow server.
    // During recovery, however, an interface becoming available is not yet
    // proof the connection can serve the pending request.
    if (recovering) return true;
    try {
      final results = await Connectivity().checkConnectivity();
      return !results.any((result) => result != ConnectivityResult.none);
    } on Exception {
      return false;
    }
  }

  Future<Result<T>> _recoverConnection<T>(
    Future<Result<T>> Function() onAction,
    Result<T> initial,
  ) async {
    var response = initial;
    var retrySeconds = 1;
    while (_canRecoverConnection) {
      final connected = await _waitForConnection();
      if (!connected || !_canRecoverConnection) return response;
      response = await onAction();
      if (!_canRecoverConnection ||
          !await _needsConnectionRecovery(response, recovering: true)) {
        return response;
      }
      // Connectivity reports network interfaces, not usable internet access.
      // Avoid a tight retry loop when Wi-Fi is up but requests still fail.
      if (!await _waitBeforeConnectionRetry(Duration(seconds: retrySeconds))) {
        return response;
      }
      retrySeconds = retrySeconds < 8 ? retrySeconds * 2 : 8;
    }
    return response;
  }

  Future<bool> _waitBeforeConnectionRetry(Duration duration) async {
    if (!_canRecoverConnection) return false;
    final ready = Completer<bool>();
    void complete(bool value) {
      if (!ready.isCompleted) ready.complete(value);
    }

    final closed = viewState.stream.listen(null, onDone: () => complete(false));
    final timer = Timer(duration, () => complete(_canRecoverConnection));
    try {
      return await ready.future;
    } finally {
      timer.cancel();
      await closed.cancel();
    }
  }

  Future<bool> _waitForConnection() async {
    final connectivity = Connectivity();
    final ready = Completer<bool>();

    void complete(bool connected) {
      if (!ready.isCompleted) ready.complete(connected);
    }

    void check(List<ConnectivityResult> results) {
      if (results.any((result) => result != ConnectivityResult.none)) {
        complete(true);
      }
    }

    final closed = viewState.stream.listen(null, onDone: () => complete(false));
    StreamSubscription<List<ConnectivityResult>>? changes;
    try {
      changes = connectivity.onConnectivityChanged.listen(
        check,
        onError: (Object error, StackTrace stackTrace) => complete(false),
        onDone: () => complete(false),
      );
      unawaited(
        connectivity.checkConnectivity().then<void>(
          check,
          onError: (Object error, StackTrace stackTrace) => complete(false),
        ),
      );
      return await ready.future;
    } on Exception {
      return false;
    } finally {
      await closed.cancel();
      await changes?.cancel();
    }
  }
}
