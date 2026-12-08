// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'player_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PlayerState implements DiagnosticableTreeMixin {

 PlaybackState get currentState; String? get error; bool get isLoading; LyricsDocument? get currentLyrics; int get version;
/// Create a copy of PlayerState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayerStateCopyWith<PlayerState> get copyWith => _$PlayerStateCopyWithImpl<PlayerState>(this as PlayerState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as PlayerState;
  properties
    ..add(DiagnosticsProperty('type', 'PlayerState'))
    ..add(DiagnosticsProperty('currentState', _this.currentState))..add(DiagnosticsProperty('error', _this.error))..add(DiagnosticsProperty('isLoading', _this.isLoading))..add(DiagnosticsProperty('currentLyrics', _this.currentLyrics))..add(DiagnosticsProperty('version', _this.version));
}

@override
bool operator ==(Object other) {
  final _this = this as PlayerState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayerState&&(identical(other.currentState, _this.currentState) || other.currentState == _this.currentState)&&(identical(other.error, _this.error) || other.error == _this.error)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.currentLyrics, _this.currentLyrics) || other.currentLyrics == _this.currentLyrics)&&(identical(other.version, _this.version) || other.version == _this.version));
}


@override
int get hashCode {
  final _this = this as PlayerState;
  return Object.hash(runtimeType,_this.currentState,_this.error,_this.isLoading,_this.currentLyrics,_this.version);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as PlayerState;
  return 'PlayerState(currentState: ${_this.currentState}, error: ${_this.error}, isLoading: ${_this.isLoading}, currentLyrics: ${_this.currentLyrics}, version: ${_this.version})';
}


}

/// @nodoc
abstract mixin class $PlayerStateCopyWith<$Res>  {
  factory $PlayerStateCopyWith(PlayerState value, $Res Function(PlayerState) _then) = _$PlayerStateCopyWithImpl;
@useResult
$Res call({
 PlaybackState currentState, String? error, bool isLoading, LyricsDocument? currentLyrics, int version
});




}
/// @nodoc
class _$PlayerStateCopyWithImpl<$Res>
    implements $PlayerStateCopyWith<$Res> {
  _$PlayerStateCopyWithImpl(this._self, this._then);

  final PlayerState _self;
  final $Res Function(PlayerState) _then;

/// Create a copy of PlayerState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? currentState = null,Object? error = freezed,Object? isLoading = null,Object? currentLyrics = freezed,Object? version = null,}) {
  return _then(PlayerState(
currentState: null == currentState ? _self.currentState : currentState // ignore: cast_nullable_to_non_nullable
as PlaybackState,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,currentLyrics: freezed == currentLyrics ? _self.currentLyrics : currentLyrics // ignore: cast_nullable_to_non_nullable
as LyricsDocument?,version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [PlayerState].
extension PlayerStatePatterns on PlayerState {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PlayerState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PlayerState() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PlayerState value)  $default,){
final _that = this;
switch (_that) {
case _PlayerState():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PlayerState value)?  $default,){
final _that = this;
switch (_that) {
case _PlayerState() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( PlaybackState currentState,  String? error,  bool isLoading,  LyricsDocument? currentLyrics,  int version)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PlayerState() when $default != null:
return $default(_that.currentState,_that.error,_that.isLoading,_that.currentLyrics,_that.version);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( PlaybackState currentState,  String? error,  bool isLoading,  LyricsDocument? currentLyrics,  int version)  $default,) {final _that = this;
switch (_that) {
case _PlayerState():
return $default(_that.currentState,_that.error,_that.isLoading,_that.currentLyrics,_that.version);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( PlaybackState currentState,  String? error,  bool isLoading,  LyricsDocument? currentLyrics,  int version)?  $default,) {final _that = this;
switch (_that) {
case _PlayerState() when $default != null:
return $default(_that.currentState,_that.error,_that.isLoading,_that.currentLyrics,_that.version);case _:
  return null;

}
}

}

/// @nodoc


class _PlayerState extends PlayerState with DiagnosticableTreeMixin {
  const _PlayerState({this.currentState = const PlaybackState(), this.error, this.isLoading = false, this.currentLyrics, this.version = 0}): super._();
  

@override@JsonKey() final  PlaybackState currentState;
@override final  String? error;
@override@JsonKey() final  bool isLoading;
@override final  LyricsDocument? currentLyrics;
@override@JsonKey() final  int version;

/// Create a copy of PlayerState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlayerStateCopyWith<_PlayerState> get copyWith => __$PlayerStateCopyWithImpl<_PlayerState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'PlayerState'))
    ..add(DiagnosticsProperty('currentState', currentState))..add(DiagnosticsProperty('error', error))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('currentLyrics', currentLyrics))..add(DiagnosticsProperty('version', version));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _PlayerState&&(identical(other.currentState, currentState) || other.currentState == currentState)&&(identical(other.error, error) || other.error == error)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.currentLyrics, currentLyrics) || other.currentLyrics == currentLyrics)&&(identical(other.version, version) || other.version == version));
}


@override
int get hashCode {
    return Object.hash(runtimeType,currentState,error,isLoading,currentLyrics,version);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'PlayerState(currentState: $currentState, error: $error, isLoading: $isLoading, currentLyrics: $currentLyrics, version: $version)';
}


}

/// @nodoc
abstract mixin class _$PlayerStateCopyWith<$Res> implements $PlayerStateCopyWith<$Res> {
  factory _$PlayerStateCopyWith(_PlayerState value, $Res Function(_PlayerState) _then) = __$PlayerStateCopyWithImpl;
@override @useResult
$Res call({
 PlaybackState currentState, String? error, bool isLoading, LyricsDocument? currentLyrics, int version
});




}
/// @nodoc
class __$PlayerStateCopyWithImpl<$Res>
    implements _$PlayerStateCopyWith<$Res> {
  __$PlayerStateCopyWithImpl(this._self, this._then);

  final _PlayerState _self;
  final $Res Function(_PlayerState) _then;

/// Create a copy of PlayerState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? currentState = null,Object? error = freezed,Object? isLoading = null,Object? currentLyrics = freezed,Object? version = null,}) {
  return _then(_PlayerState(
currentState: null == currentState ? _self.currentState : currentState // ignore: cast_nullable_to_non_nullable
as PlaybackState,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,currentLyrics: freezed == currentLyrics ? _self.currentLyrics : currentLyrics // ignore: cast_nullable_to_non_nullable
as LyricsDocument?,version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
