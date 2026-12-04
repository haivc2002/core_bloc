import 'dart:async';

import 'package:core_bloc/common/core_scroll_controller.dart';
import 'package:core_bloc/common/core_utils.dart';
import 'package:core_bloc/common/network_catching.dart';
import 'package:meta/meta.dart';

mixin Pagination<E> on NetworkCatching {
  void add(E event);
  bool get isClosed;

  CoreScrollController? _scrollController;
  static final _eventScopeKey = Object();
  static final _loadMoreDispatchKey = Object();
  final _pageEventTypes = <Type>{};
  final _eventVersions = <Type, int>{};
  final _latestEvents = <Type, _PaginationEventScope>{};
  E? _loadMoreEvent;
  bool _disposed = false;
  E? _refreshEvent;
  Completer<void>? _refreshCompletion;
  bool _isLoadMore = false;
  bool _isMoreEnable = true;
  bool withScrollController = false;

  bool get isMoreEnable => _isMoreEnable;

  set isMoreEnable(bool value) {
    _isMoreEnable = value;
    _scrollController?.isMoreEnable = value;
  }

  bool get isLoadMore => _isLoadMore;

  set isLoadMore(bool value) {
    _isLoadMore = value;
    _scrollController?.isLoadMore = value;
  }

  set setEnableScrollController(bool value) => withScrollController = value;

  /// Tự động khởi tạo lười (lazy) CoreScrollController và gắn listener lắng nghe cuộn
  CoreScrollController get scrollController {
    if (_scrollController == null) {
      _scrollController = CoreScrollController();
      _scrollController!.isMoreEnable = _isMoreEnable;
      _scrollController!.isLoadMore = _isLoadMore;
      _scrollController!.addListener(_scrollListener);
      withScrollController = true;
    }
    return _scrollController!;
  }

  bool get hasScrollController => _scrollController != null;

  void _scrollListener() {
    final controller = _scrollController;
    if (controller == null || !controller.hasClients) return;

    if (controller.position.pixels >= controller.position.maxScrollExtent &&
        !controller.position.outOfRange) {
      if (!_isLoadMore && _refreshCompletion == null && isMoreEnable) {
        _isLoadMore = true;
        controller.isLoadMore = true;
        try {
          runZoned(onLoadMore, zoneValues: {_loadMoreDispatchKey: this});
        } catch (_) {
          finishLoadMore(hasMore: isMoreEnable);
          rethrow;
        }
      }
    }
  }

  /// Hook được gọi tự động khi người dùng cuộn chạm đáy danh sách
  /// Override hàm này trong BLoC để gọi API trang tiếp theo
  void onLoadMore() {
    coreLog("ENABLE LOAD MORE");
  }

  /// Kết thúc một lượt load more.
  /// [hasMore]: Có còn trang tiếp theo hay không (nếu false sẽ tắt cờ isMoreEnable và ẩn loader)
  void finishLoadMore({bool hasMore = true}) {
    _isLoadMore = false;
    isMoreEnable = hasMore;
    if (_scrollController != null) {
      _scrollController!.isLoadMore = false;
      _scrollController!.isMoreEnable = hasMore;
    }
    coreLog("FINISH LOAD MORE (hasMore: $hasMore)");
  }

  /// Reset lại trạng thái phân trang khi Refresh danh sách từ đầu
  Future<void> onRefresh() async {
    resetPagination();
    coreLog("ENABLE REFRESH");
  }

  /// Dispatches a refresh and completes after its paginated request finishes.
  Future<void> refreshPage(E event) {
    if (_disposed || isClosed || viewState.isClosed) {
      return Future<void>.value();
    }
    final pending = _refreshCompletion;
    if (pending != null) return pending.future;

    withScrollController = true;
    _pageEventTypes.add(event.runtimeType);
    resetPagination();
    coreLog("ENABLE REFRESH");
    final completion = Completer<void>();
    _refreshEvent = event;
    _refreshCompletion = completion;
    try {
      add(event);
    } catch (_) {
      _completeRefresh();
      rethrow;
    }
    return completion.future;
  }

  /// Called by BaseBloc while the event is dispatched, before its handler runs.
  @protected
  void trackPaginationEvent(E event) {
    if (identical(Zone.current[_loadMoreDispatchKey], this)) {
      _loadMoreEvent = event;
      _pageEventTypes.add(event.runtimeType);
    }
  }

  /// Preserves the event identity across awaits without changing network syntax.
  @protected
  Future<void> runPaginationEvent(
    E event,
    FutureOr<void> Function() action,
  ) async {
    if (!withScrollController) {
      await action();
      return;
    }
    if (_disposed) return;
    final type = event.runtimeType;
    final isRefresh =
        _refreshCompletion != null && identical(_refreshEvent, event);
    if (_refreshCompletion != null &&
        _pageEventTypes.contains(type) &&
        !isRefresh) {
      return;
    }
    final scope = _PaginationEventScope(this, type, _eventVersions[type] ?? 0);
    final isMore = identical(_loadMoreEvent, event);
    _latestEvents[type] = scope;
    try {
      await runZoned(action, zoneValues: {_eventScopeKey: scope});
    } finally {
      if (_isCurrent(scope)) {
        _latestEvents.remove(type);
        if (isMore) {
          _loadMoreEvent = null;
          finishLoadMore(hasMore: isMoreEnable);
        }
        if (isRefresh) _completeRefresh();
      }
    }
  }

  bool _isCurrent(_PaginationEventScope scope) =>
      !_disposed &&
      identical(_latestEvents[scope.type], scope) &&
      (_eventVersions[scope.type] ?? 0) == scope.version;

  @override
  bool get canHandleNetworkResult {
    final scope = Zone.current[_eventScopeKey] as _PaginationEventScope?;
    if (_disposed && scope != null && identical(scope.owner, this)) {
      return false;
    }
    return super.canHandleNetworkResult &&
        (scope == null ||
            !identical(scope.owner, this) ||
            !_pageEventTypes.contains(scope.type) ||
            _isCurrent(scope));
  }

  void _completeRefresh() {
    _refreshCompletion?.complete();
    _refreshCompletion = null;
    _refreshEvent = null;
  }

  /// Đặt lại các cờ phân trang về trạng thái ban đầu
  void resetPagination() {
    for (final type in _pageEventTypes) {
      _eventVersions[type] = (_eventVersions[type] ?? 0) + 1;
      _latestEvents.remove(type);
    }
    _loadMoreEvent = null;
    _isLoadMore = false;
    isMoreEnable = true;
    if (_scrollController != null) {
      _scrollController!.isLoadMore = false;
      _scrollController!.isMoreEnable = true;
    }
  }

  /// Dọn dẹp listener và giải phóng ScrollController khi BLoC đóng
  void disposePagination() {
    _disposed = true;
    _latestEvents.clear();
    _eventVersions.clear();
    _pageEventTypes.clear();
    _loadMoreEvent = null;
    _isLoadMore = false;
    _completeRefresh();
    if (_scrollController != null) {
      _scrollController!.removeListener(_scrollListener);
      _scrollController!.dispose();
      _scrollController = null;
    }
  }
}

class _PaginationEventScope {
  const _PaginationEventScope(this.owner, this.type, this.version);
  final Object owner;
  final Type type;
  final int version;
}
