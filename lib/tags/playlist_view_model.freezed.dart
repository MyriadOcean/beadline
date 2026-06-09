// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'playlist_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PlaylistState {

 String get activeQueueId; List<SongUnit> get currentQueueSongs; bool get isLoading; String? get error; PlaybackMode get playbackMode; int get cachedCurrentIndex; bool get cachedRemoveAfterPlay;
/// Create a copy of PlaylistState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlaylistStateCopyWith<PlaylistState> get copyWith => _$PlaylistStateCopyWithImpl<PlaylistState>(this as PlaylistState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PlaylistState&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId)&&const DeepCollectionEquality().equals(other.currentQueueSongs, currentQueueSongs)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.error, error) || other.error == error)&&(identical(other.playbackMode, playbackMode) || other.playbackMode == playbackMode)&&(identical(other.cachedCurrentIndex, cachedCurrentIndex) || other.cachedCurrentIndex == cachedCurrentIndex)&&(identical(other.cachedRemoveAfterPlay, cachedRemoveAfterPlay) || other.cachedRemoveAfterPlay == cachedRemoveAfterPlay));
}


@override
int get hashCode => Object.hash(runtimeType,activeQueueId,const DeepCollectionEquality().hash(currentQueueSongs),isLoading,error,playbackMode,cachedCurrentIndex,cachedRemoveAfterPlay);

@override
String toString() {
  return 'PlaylistState(activeQueueId: $activeQueueId, currentQueueSongs: $currentQueueSongs, isLoading: $isLoading, error: $error, playbackMode: $playbackMode, cachedCurrentIndex: $cachedCurrentIndex, cachedRemoveAfterPlay: $cachedRemoveAfterPlay)';
}


}

/// @nodoc
abstract mixin class $PlaylistStateCopyWith<$Res>  {
  factory $PlaylistStateCopyWith(PlaylistState value, $Res Function(PlaylistState) _then) = _$PlaylistStateCopyWithImpl;
@useResult
$Res call({
 String activeQueueId, List<SongUnit> currentQueueSongs, bool isLoading, String? error, PlaybackMode playbackMode, int cachedCurrentIndex, bool cachedRemoveAfterPlay
});




}
/// @nodoc
class _$PlaylistStateCopyWithImpl<$Res>
    implements $PlaylistStateCopyWith<$Res> {
  _$PlaylistStateCopyWithImpl(this._self, this._then);

  final PlaylistState _self;
  final $Res Function(PlaylistState) _then;

/// Create a copy of PlaylistState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? activeQueueId = null,Object? currentQueueSongs = null,Object? isLoading = null,Object? error = freezed,Object? playbackMode = null,Object? cachedCurrentIndex = null,Object? cachedRemoveAfterPlay = null,}) {
  return _then(_self.copyWith(
activeQueueId: null == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String,currentQueueSongs: null == currentQueueSongs ? _self.currentQueueSongs : currentQueueSongs // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,playbackMode: null == playbackMode ? _self.playbackMode : playbackMode // ignore: cast_nullable_to_non_nullable
as PlaybackMode,cachedCurrentIndex: null == cachedCurrentIndex ? _self.cachedCurrentIndex : cachedCurrentIndex // ignore: cast_nullable_to_non_nullable
as int,cachedRemoveAfterPlay: null == cachedRemoveAfterPlay ? _self.cachedRemoveAfterPlay : cachedRemoveAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [PlaylistState].
extension PlaylistStatePatterns on PlaylistState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PlaylistState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PlaylistState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PlaylistState value)  $default,){
final _that = this;
switch (_that) {
case _PlaylistState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PlaylistState value)?  $default,){
final _that = this;
switch (_that) {
case _PlaylistState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String activeQueueId,  List<SongUnit> currentQueueSongs,  bool isLoading,  String? error,  PlaybackMode playbackMode,  int cachedCurrentIndex,  bool cachedRemoveAfterPlay)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PlaylistState() when $default != null:
return $default(_that.activeQueueId,_that.currentQueueSongs,_that.isLoading,_that.error,_that.playbackMode,_that.cachedCurrentIndex,_that.cachedRemoveAfterPlay);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String activeQueueId,  List<SongUnit> currentQueueSongs,  bool isLoading,  String? error,  PlaybackMode playbackMode,  int cachedCurrentIndex,  bool cachedRemoveAfterPlay)  $default,) {final _that = this;
switch (_that) {
case _PlaylistState():
return $default(_that.activeQueueId,_that.currentQueueSongs,_that.isLoading,_that.error,_that.playbackMode,_that.cachedCurrentIndex,_that.cachedRemoveAfterPlay);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String activeQueueId,  List<SongUnit> currentQueueSongs,  bool isLoading,  String? error,  PlaybackMode playbackMode,  int cachedCurrentIndex,  bool cachedRemoveAfterPlay)?  $default,) {final _that = this;
switch (_that) {
case _PlaylistState() when $default != null:
return $default(_that.activeQueueId,_that.currentQueueSongs,_that.isLoading,_that.error,_that.playbackMode,_that.cachedCurrentIndex,_that.cachedRemoveAfterPlay);case _:
  return null;

}
}

}

/// @nodoc


class _PlaylistState implements PlaylistState {
  const _PlaylistState({this.activeQueueId = 'default', final  List<SongUnit> currentQueueSongs = const [], this.isLoading = false, this.error, this.playbackMode = PlaybackMode.sequential, this.cachedCurrentIndex = -1, this.cachedRemoveAfterPlay = false}): _currentQueueSongs = currentQueueSongs;
  

@override@JsonKey() final  String activeQueueId;
 final  List<SongUnit> _currentQueueSongs;
@override@JsonKey() List<SongUnit> get currentQueueSongs {
  if (_currentQueueSongs is EqualUnmodifiableListView) return _currentQueueSongs;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_currentQueueSongs);
}

@override@JsonKey() final  bool isLoading;
@override final  String? error;
@override@JsonKey() final  PlaybackMode playbackMode;
@override@JsonKey() final  int cachedCurrentIndex;
@override@JsonKey() final  bool cachedRemoveAfterPlay;

/// Create a copy of PlaylistState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlaylistStateCopyWith<_PlaylistState> get copyWith => __$PlaylistStateCopyWithImpl<_PlaylistState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PlaylistState&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId)&&const DeepCollectionEquality().equals(other._currentQueueSongs, _currentQueueSongs)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.error, error) || other.error == error)&&(identical(other.playbackMode, playbackMode) || other.playbackMode == playbackMode)&&(identical(other.cachedCurrentIndex, cachedCurrentIndex) || other.cachedCurrentIndex == cachedCurrentIndex)&&(identical(other.cachedRemoveAfterPlay, cachedRemoveAfterPlay) || other.cachedRemoveAfterPlay == cachedRemoveAfterPlay));
}


@override
int get hashCode => Object.hash(runtimeType,activeQueueId,const DeepCollectionEquality().hash(_currentQueueSongs),isLoading,error,playbackMode,cachedCurrentIndex,cachedRemoveAfterPlay);

@override
String toString() {
  return 'PlaylistState(activeQueueId: $activeQueueId, currentQueueSongs: $currentQueueSongs, isLoading: $isLoading, error: $error, playbackMode: $playbackMode, cachedCurrentIndex: $cachedCurrentIndex, cachedRemoveAfterPlay: $cachedRemoveAfterPlay)';
}


}

/// @nodoc
abstract mixin class _$PlaylistStateCopyWith<$Res> implements $PlaylistStateCopyWith<$Res> {
  factory _$PlaylistStateCopyWith(_PlaylistState value, $Res Function(_PlaylistState) _then) = __$PlaylistStateCopyWithImpl;
@override @useResult
$Res call({
 String activeQueueId, List<SongUnit> currentQueueSongs, bool isLoading, String? error, PlaybackMode playbackMode, int cachedCurrentIndex, bool cachedRemoveAfterPlay
});




}
/// @nodoc
class __$PlaylistStateCopyWithImpl<$Res>
    implements _$PlaylistStateCopyWith<$Res> {
  __$PlaylistStateCopyWithImpl(this._self, this._then);

  final _PlaylistState _self;
  final $Res Function(_PlaylistState) _then;

/// Create a copy of PlaylistState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? activeQueueId = null,Object? currentQueueSongs = null,Object? isLoading = null,Object? error = freezed,Object? playbackMode = null,Object? cachedCurrentIndex = null,Object? cachedRemoveAfterPlay = null,}) {
  return _then(_PlaylistState(
activeQueueId: null == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String,currentQueueSongs: null == currentQueueSongs ? _self._currentQueueSongs : currentQueueSongs // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,playbackMode: null == playbackMode ? _self.playbackMode : playbackMode // ignore: cast_nullable_to_non_nullable
as PlaybackMode,cachedCurrentIndex: null == cachedCurrentIndex ? _self.cachedCurrentIndex : cachedCurrentIndex // ignore: cast_nullable_to_non_nullable
as int,cachedRemoveAfterPlay: null == cachedRemoveAfterPlay ? _self.cachedRemoveAfterPlay : cachedRemoveAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
