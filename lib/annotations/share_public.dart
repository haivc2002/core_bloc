/// Marks an event class as public so it can be exposed outside its module.
///
/// The optional [name] sets a custom name for the event. If omitted,
/// the name of the annotated event class is used.
///
/// ```dart
/// @PublicEvent()               // name defaults to "loginRequested"
/// class LoginRequested extends AuthEvent {}
///
/// @PublicEvent('user_login')   // custom name: "user_login"
/// class LoginRequested extends AuthEvent {}
/// ```
class PublicEvent {
  /// Custom name for the event, or `null` to use the annotated class name.
  final String? name;

  const PublicEvent([this.name]);
}

/// Marks a field of a state as public so it can be exposed outside its module.
///
/// The optional [name] sets a custom name for the field. If omitted,
/// the name of the annotated field is used.
///
/// ```dart
/// @freezed
/// abstract class MainLayoutState with _$MainLayoutState {
///   const factory MainLayoutState({
///     @Default(0) int pageIndex,
///     @PublicState()               // name defaults to "user"
///     UserEntity? user,
///     @PublicState('current_tab')  // custom name: "current_tab"
///     int? tab,
///   }) = _MainLayoutState;
/// }
/// ```
class PublicState {
  /// Custom name for the state, or `null` to use the annotated class name.
  final String? name;

  const PublicState([this.name]);
}