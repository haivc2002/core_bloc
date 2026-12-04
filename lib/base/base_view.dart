import 'package:core_bloc/common/scaffold_extension.dart';
import 'package:core_bloc/core_bloc.dart';
import 'package:flutter/material.dart';
import 'package:meta/meta.dart';

abstract class BaseView extends StatefulWidget {
  final Object? args;
  const BaseView({super.key, this.args});
}

abstract class BaseViewState<V extends BaseView, B extends BaseBloc, S>
    extends State<V> {
  late        S state;
  late final  B bloc;

  bool _isArgsInitialized = false;
  VoidCallback? _closeConnectionSnackBar;

  // ───────── Args ─────────

  Object? get args => widget.args ?? ModalRoute.of(context)?.settings.arguments;

  T? getArgs<T>() {
    final current = args;
    return current is T ? current : null;
  }

  void onInitArgs(Object? args) {}

  // ───────── Config & view status ─────────

  bool get enableListenBuilderLoading => true;
  bool get enableListenBuilderError => true;

  bool get viewIsLoading => bloc.viewState.state is ViewStateLoading;
  bool get viewIsFailure => bloc.viewState.state is ViewStateFailure;
  bool get viewIsSuccess => bloc.viewState.state is ViewStateSuccess;

  void emitEvent(Object event) {
    if (!context.mounted) return;
    context.read<B>().add(event);
  }

  // ───────── Lifecycle ─────────

  @override
  void initState() {
    super.initState();
    bloc = context.read<B>();
    state = (bloc as BlocBase<S>).state;
    bloc.viewState.waitingForConnection.addListener(_updateConnectionSnackBar);
    _updateConnectionSnackBar();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isArgsInitialized) return;
    _isArgsInitialized = true;
    onInitArgs(args);
  }

  @override
  void dispose() {
    bloc.viewState.waitingForConnection
        .removeListener(_updateConnectionSnackBar);
    final close = _closeConnectionSnackBar;
    if (close != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => close());
    }
    super.dispose();
  }

  @override
  @nonVirtual
  void setState(VoidCallback fn) {
    throw UnsupportedError('To ensure consistency across the codebase, '
        '`setState` should no longer be used. All state management and '
        'UI updates must be handled through BLoC.');
  }

  // ───────── Connection snackbar ─────────

  void _updateConnectionSnackBar() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!mounted) return;

      if (!bloc.viewState.waitingForConnection.value) {
        _closeConnectionSnackBar?.call();
        _closeConnectionSnackBar = null;
        return;
      }
      _closeConnectionSnackBar ??= showPersistentSnackBar(
        context.coreMessage.networkDisconnected,
        context,
      );
    });
    binding.ensureVisualUpdate();
  }

  // ───────── Views để subclass override ─────────

  Widget buildLoadingView() => const WidgetWait();

  Widget buildFailureView(ViewStateFailure error) {
    final defaultMessage = context.coreMessage.unknownError;
    return Center(child: Text(error.message ?? defaultMessage));
  }

  Widget buildSuccessView();

  // ───────── Build ─────────

  @override
  @nonVirtual
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      behavior: HitTestBehavior.opaque,
      child: BlocBuilder<BlocBase<S>, S>(
        bloc: bloc as BlocBase<S>,
        builder: (context, blocState) {
          state = blocState;
          return BlocBuilder<ViewStateBloc, ViewStatusState>(
            bloc: bloc.viewState,
            builder: (_, viewState) =>
                _buildWithStatus(_statusViewOf(viewState)),
          );
        },
      ),
    );
  }

  Widget? _statusViewOf(ViewStatusState viewState) => switch (viewState) {
    ViewStateLoading() when enableListenBuilderLoading =>
        buildLoadingView(),
    ViewStateFailure() when enableListenBuilderError =>
        buildFailureView(viewState),
    _ => null,
  };

  Widget _buildWithStatus(Widget? statusView) {
    final content = buildSuccessView();
    if (content is! Scaffold) return _stackStatus(content, statusView);
    return _buildScaffold(content, statusView);
  }

  Widget _buildScaffold(Scaffold scaffold, Widget? statusView) {
    final autoExtend = roleUi.canExtendScaffoldBody(scaffold.body);
    final extendBody = scaffold.extendBody ||
        (autoExtend && roleUi.extendBodyFor(scaffold.bottomNavigationBar));
    final extendBehindAppBar = scaffold.extendBodyBehindAppBar ||
        (autoExtend && roleUi.extendBodyBehindAppBarFor(scaffold.appBar));
    final body = scaffold.body;
    final paddedBody = body is WidgetListView ? _padListBody(
      body,
      addTopInset: extendBehindAppBar && scaffold.appBar != null,
    ) : body;

    return scaffold.copyWith(
      extendBody: extendBody,
      extendBodyBehindAppBar: extendBehindAppBar,
      body: ScaffoldListInsets(
        avoidBottomBar: (extendBody && scaffold.bottomNavigationBar != null) ||
            ScaffoldListInsets.avoidBottomBarOf(context),
        child: _stackStatus(paddedBody, statusView),
      ),
    );
  }

  Widget _padListBody(WidgetListView list, {required bool addTopInset}) {
    return Builder(
      builder: (context) => list.copyWith(
        padding: (list.padding ?? defPaddingListView).add(
          EdgeInsets.only(
            top: addTopInset ? MediaQuery.paddingOf(context).top : 0,
            bottom: ScaffoldListInsets.bottomPaddingOf(context),
          ),
        ),
      ),
    );
  }

  Widget _stackStatus(Widget? body, Widget? statusView) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Visibility(
          visible: statusView == null,
          maintainState: true,
          child: body ?? const SizedBox.shrink(),
        ),
        if (statusView != null) Center(child: statusView),
      ],
    );
  }
}
