// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'participant_permissions.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$ParticipantPermissions {

 bool get canAddToQueue; bool get canViewLibrary; bool get canViewPlaylists; bool get canControlPlayback; bool get canSkip; bool get canSeek; bool get canRemoveFromQueue; bool get canRearrangeQueue; bool get canShuffleQueue; bool get canUseRemoveAfterPlay;
/// Create a copy of ParticipantPermissions
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ParticipantPermissionsCopyWith<ParticipantPermissions> get copyWith => _$ParticipantPermissionsCopyWithImpl<ParticipantPermissions>(this as ParticipantPermissions, _$identity);

  /// Serializes this ParticipantPermissions to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ParticipantPermissions&&(identical(other.canAddToQueue, canAddToQueue) || other.canAddToQueue == canAddToQueue)&&(identical(other.canViewLibrary, canViewLibrary) || other.canViewLibrary == canViewLibrary)&&(identical(other.canViewPlaylists, canViewPlaylists) || other.canViewPlaylists == canViewPlaylists)&&(identical(other.canControlPlayback, canControlPlayback) || other.canControlPlayback == canControlPlayback)&&(identical(other.canSkip, canSkip) || other.canSkip == canSkip)&&(identical(other.canSeek, canSeek) || other.canSeek == canSeek)&&(identical(other.canRemoveFromQueue, canRemoveFromQueue) || other.canRemoveFromQueue == canRemoveFromQueue)&&(identical(other.canRearrangeQueue, canRearrangeQueue) || other.canRearrangeQueue == canRearrangeQueue)&&(identical(other.canShuffleQueue, canShuffleQueue) || other.canShuffleQueue == canShuffleQueue)&&(identical(other.canUseRemoveAfterPlay, canUseRemoveAfterPlay) || other.canUseRemoveAfterPlay == canUseRemoveAfterPlay));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,canAddToQueue,canViewLibrary,canViewPlaylists,canControlPlayback,canSkip,canSeek,canRemoveFromQueue,canRearrangeQueue,canShuffleQueue,canUseRemoveAfterPlay);

@override
String toString() {
  return 'ParticipantPermissions(canAddToQueue: $canAddToQueue, canViewLibrary: $canViewLibrary, canViewPlaylists: $canViewPlaylists, canControlPlayback: $canControlPlayback, canSkip: $canSkip, canSeek: $canSeek, canRemoveFromQueue: $canRemoveFromQueue, canRearrangeQueue: $canRearrangeQueue, canShuffleQueue: $canShuffleQueue, canUseRemoveAfterPlay: $canUseRemoveAfterPlay)';
}


}

/// @nodoc
abstract mixin class $ParticipantPermissionsCopyWith<$Res>  {
  factory $ParticipantPermissionsCopyWith(ParticipantPermissions value, $Res Function(ParticipantPermissions) _then) = _$ParticipantPermissionsCopyWithImpl;
@useResult
$Res call({
 bool canAddToQueue, bool canViewLibrary, bool canViewPlaylists, bool canControlPlayback, bool canSkip, bool canSeek, bool canRemoveFromQueue, bool canRearrangeQueue, bool canShuffleQueue, bool canUseRemoveAfterPlay
});




}
/// @nodoc
class _$ParticipantPermissionsCopyWithImpl<$Res>
    implements $ParticipantPermissionsCopyWith<$Res> {
  _$ParticipantPermissionsCopyWithImpl(this._self, this._then);

  final ParticipantPermissions _self;
  final $Res Function(ParticipantPermissions) _then;

/// Create a copy of ParticipantPermissions
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? canAddToQueue = null,Object? canViewLibrary = null,Object? canViewPlaylists = null,Object? canControlPlayback = null,Object? canSkip = null,Object? canSeek = null,Object? canRemoveFromQueue = null,Object? canRearrangeQueue = null,Object? canShuffleQueue = null,Object? canUseRemoveAfterPlay = null,}) {
  return _then(_self.copyWith(
canAddToQueue: null == canAddToQueue ? _self.canAddToQueue : canAddToQueue // ignore: cast_nullable_to_non_nullable
as bool,canViewLibrary: null == canViewLibrary ? _self.canViewLibrary : canViewLibrary // ignore: cast_nullable_to_non_nullable
as bool,canViewPlaylists: null == canViewPlaylists ? _self.canViewPlaylists : canViewPlaylists // ignore: cast_nullable_to_non_nullable
as bool,canControlPlayback: null == canControlPlayback ? _self.canControlPlayback : canControlPlayback // ignore: cast_nullable_to_non_nullable
as bool,canSkip: null == canSkip ? _self.canSkip : canSkip // ignore: cast_nullable_to_non_nullable
as bool,canSeek: null == canSeek ? _self.canSeek : canSeek // ignore: cast_nullable_to_non_nullable
as bool,canRemoveFromQueue: null == canRemoveFromQueue ? _self.canRemoveFromQueue : canRemoveFromQueue // ignore: cast_nullable_to_non_nullable
as bool,canRearrangeQueue: null == canRearrangeQueue ? _self.canRearrangeQueue : canRearrangeQueue // ignore: cast_nullable_to_non_nullable
as bool,canShuffleQueue: null == canShuffleQueue ? _self.canShuffleQueue : canShuffleQueue // ignore: cast_nullable_to_non_nullable
as bool,canUseRemoveAfterPlay: null == canUseRemoveAfterPlay ? _self.canUseRemoveAfterPlay : canUseRemoveAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [ParticipantPermissions].
extension ParticipantPermissionsPatterns on ParticipantPermissions {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ParticipantPermissions value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ParticipantPermissions() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ParticipantPermissions value)  $default,){
final _that = this;
switch (_that) {
case _ParticipantPermissions():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ParticipantPermissions value)?  $default,){
final _that = this;
switch (_that) {
case _ParticipantPermissions() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool canAddToQueue,  bool canViewLibrary,  bool canViewPlaylists,  bool canControlPlayback,  bool canSkip,  bool canSeek,  bool canRemoveFromQueue,  bool canRearrangeQueue,  bool canShuffleQueue,  bool canUseRemoveAfterPlay)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ParticipantPermissions() when $default != null:
return $default(_that.canAddToQueue,_that.canViewLibrary,_that.canViewPlaylists,_that.canControlPlayback,_that.canSkip,_that.canSeek,_that.canRemoveFromQueue,_that.canRearrangeQueue,_that.canShuffleQueue,_that.canUseRemoveAfterPlay);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool canAddToQueue,  bool canViewLibrary,  bool canViewPlaylists,  bool canControlPlayback,  bool canSkip,  bool canSeek,  bool canRemoveFromQueue,  bool canRearrangeQueue,  bool canShuffleQueue,  bool canUseRemoveAfterPlay)  $default,) {final _that = this;
switch (_that) {
case _ParticipantPermissions():
return $default(_that.canAddToQueue,_that.canViewLibrary,_that.canViewPlaylists,_that.canControlPlayback,_that.canSkip,_that.canSeek,_that.canRemoveFromQueue,_that.canRearrangeQueue,_that.canShuffleQueue,_that.canUseRemoveAfterPlay);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool canAddToQueue,  bool canViewLibrary,  bool canViewPlaylists,  bool canControlPlayback,  bool canSkip,  bool canSeek,  bool canRemoveFromQueue,  bool canRearrangeQueue,  bool canShuffleQueue,  bool canUseRemoveAfterPlay)?  $default,) {final _that = this;
switch (_that) {
case _ParticipantPermissions() when $default != null:
return $default(_that.canAddToQueue,_that.canViewLibrary,_that.canViewPlaylists,_that.canControlPlayback,_that.canSkip,_that.canSeek,_that.canRemoveFromQueue,_that.canRearrangeQueue,_that.canShuffleQueue,_that.canUseRemoveAfterPlay);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _ParticipantPermissions implements ParticipantPermissions {
  const _ParticipantPermissions({this.canAddToQueue = true, this.canViewLibrary = true, this.canViewPlaylists = true, this.canControlPlayback = true, this.canSkip = true, this.canSeek = true, this.canRemoveFromQueue = true, this.canRearrangeQueue = true, this.canShuffleQueue = true, this.canUseRemoveAfterPlay = true});
  factory _ParticipantPermissions.fromJson(Map<String, dynamic> json) => _$ParticipantPermissionsFromJson(json);

@override@JsonKey() final  bool canAddToQueue;
@override@JsonKey() final  bool canViewLibrary;
@override@JsonKey() final  bool canViewPlaylists;
@override@JsonKey() final  bool canControlPlayback;
@override@JsonKey() final  bool canSkip;
@override@JsonKey() final  bool canSeek;
@override@JsonKey() final  bool canRemoveFromQueue;
@override@JsonKey() final  bool canRearrangeQueue;
@override@JsonKey() final  bool canShuffleQueue;
@override@JsonKey() final  bool canUseRemoveAfterPlay;

/// Create a copy of ParticipantPermissions
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ParticipantPermissionsCopyWith<_ParticipantPermissions> get copyWith => __$ParticipantPermissionsCopyWithImpl<_ParticipantPermissions>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$ParticipantPermissionsToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ParticipantPermissions&&(identical(other.canAddToQueue, canAddToQueue) || other.canAddToQueue == canAddToQueue)&&(identical(other.canViewLibrary, canViewLibrary) || other.canViewLibrary == canViewLibrary)&&(identical(other.canViewPlaylists, canViewPlaylists) || other.canViewPlaylists == canViewPlaylists)&&(identical(other.canControlPlayback, canControlPlayback) || other.canControlPlayback == canControlPlayback)&&(identical(other.canSkip, canSkip) || other.canSkip == canSkip)&&(identical(other.canSeek, canSeek) || other.canSeek == canSeek)&&(identical(other.canRemoveFromQueue, canRemoveFromQueue) || other.canRemoveFromQueue == canRemoveFromQueue)&&(identical(other.canRearrangeQueue, canRearrangeQueue) || other.canRearrangeQueue == canRearrangeQueue)&&(identical(other.canShuffleQueue, canShuffleQueue) || other.canShuffleQueue == canShuffleQueue)&&(identical(other.canUseRemoveAfterPlay, canUseRemoveAfterPlay) || other.canUseRemoveAfterPlay == canUseRemoveAfterPlay));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,canAddToQueue,canViewLibrary,canViewPlaylists,canControlPlayback,canSkip,canSeek,canRemoveFromQueue,canRearrangeQueue,canShuffleQueue,canUseRemoveAfterPlay);

@override
String toString() {
  return 'ParticipantPermissions(canAddToQueue: $canAddToQueue, canViewLibrary: $canViewLibrary, canViewPlaylists: $canViewPlaylists, canControlPlayback: $canControlPlayback, canSkip: $canSkip, canSeek: $canSeek, canRemoveFromQueue: $canRemoveFromQueue, canRearrangeQueue: $canRearrangeQueue, canShuffleQueue: $canShuffleQueue, canUseRemoveAfterPlay: $canUseRemoveAfterPlay)';
}


}

/// @nodoc
abstract mixin class _$ParticipantPermissionsCopyWith<$Res> implements $ParticipantPermissionsCopyWith<$Res> {
  factory _$ParticipantPermissionsCopyWith(_ParticipantPermissions value, $Res Function(_ParticipantPermissions) _then) = __$ParticipantPermissionsCopyWithImpl;
@override @useResult
$Res call({
 bool canAddToQueue, bool canViewLibrary, bool canViewPlaylists, bool canControlPlayback, bool canSkip, bool canSeek, bool canRemoveFromQueue, bool canRearrangeQueue, bool canShuffleQueue, bool canUseRemoveAfterPlay
});




}
/// @nodoc
class __$ParticipantPermissionsCopyWithImpl<$Res>
    implements _$ParticipantPermissionsCopyWith<$Res> {
  __$ParticipantPermissionsCopyWithImpl(this._self, this._then);

  final _ParticipantPermissions _self;
  final $Res Function(_ParticipantPermissions) _then;

/// Create a copy of ParticipantPermissions
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? canAddToQueue = null,Object? canViewLibrary = null,Object? canViewPlaylists = null,Object? canControlPlayback = null,Object? canSkip = null,Object? canSeek = null,Object? canRemoveFromQueue = null,Object? canRearrangeQueue = null,Object? canShuffleQueue = null,Object? canUseRemoveAfterPlay = null,}) {
  return _then(_ParticipantPermissions(
canAddToQueue: null == canAddToQueue ? _self.canAddToQueue : canAddToQueue // ignore: cast_nullable_to_non_nullable
as bool,canViewLibrary: null == canViewLibrary ? _self.canViewLibrary : canViewLibrary // ignore: cast_nullable_to_non_nullable
as bool,canViewPlaylists: null == canViewPlaylists ? _self.canViewPlaylists : canViewPlaylists // ignore: cast_nullable_to_non_nullable
as bool,canControlPlayback: null == canControlPlayback ? _self.canControlPlayback : canControlPlayback // ignore: cast_nullable_to_non_nullable
as bool,canSkip: null == canSkip ? _self.canSkip : canSkip // ignore: cast_nullable_to_non_nullable
as bool,canSeek: null == canSeek ? _self.canSeek : canSeek // ignore: cast_nullable_to_non_nullable
as bool,canRemoveFromQueue: null == canRemoveFromQueue ? _self.canRemoveFromQueue : canRemoveFromQueue // ignore: cast_nullable_to_non_nullable
as bool,canRearrangeQueue: null == canRearrangeQueue ? _self.canRearrangeQueue : canRearrangeQueue // ignore: cast_nullable_to_non_nullable
as bool,canShuffleQueue: null == canShuffleQueue ? _self.canShuffleQueue : canShuffleQueue // ignore: cast_nullable_to_non_nullable
as bool,canUseRemoveAfterPlay: null == canUseRemoveAfterPlay ? _self.canUseRemoveAfterPlay : canUseRemoveAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
