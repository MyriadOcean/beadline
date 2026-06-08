// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'playback_device_routing.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$PlaybackDeviceRouting {

 PlaybackRoutingMode get mode; List<String> get customDeviceIds;
/// Create a copy of PlaybackDeviceRouting
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlaybackDeviceRoutingCopyWith<PlaybackDeviceRouting> get copyWith => _$PlaybackDeviceRoutingCopyWithImpl<PlaybackDeviceRouting>(this as PlaybackDeviceRouting, _$identity);

  /// Serializes this PlaybackDeviceRouting to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PlaybackDeviceRouting&&(identical(other.mode, mode) || other.mode == mode)&&const DeepCollectionEquality().equals(other.customDeviceIds, customDeviceIds));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,mode,const DeepCollectionEquality().hash(customDeviceIds));

@override
String toString() {
  return 'PlaybackDeviceRouting(mode: $mode, customDeviceIds: $customDeviceIds)';
}


}

/// @nodoc
abstract mixin class $PlaybackDeviceRoutingCopyWith<$Res>  {
  factory $PlaybackDeviceRoutingCopyWith(PlaybackDeviceRouting value, $Res Function(PlaybackDeviceRouting) _then) = _$PlaybackDeviceRoutingCopyWithImpl;
@useResult
$Res call({
 PlaybackRoutingMode mode, List<String> customDeviceIds
});




}
/// @nodoc
class _$PlaybackDeviceRoutingCopyWithImpl<$Res>
    implements $PlaybackDeviceRoutingCopyWith<$Res> {
  _$PlaybackDeviceRoutingCopyWithImpl(this._self, this._then);

  final PlaybackDeviceRouting _self;
  final $Res Function(PlaybackDeviceRouting) _then;

/// Create a copy of PlaybackDeviceRouting
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? mode = null,Object? customDeviceIds = null,}) {
  return _then(_self.copyWith(
mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as PlaybackRoutingMode,customDeviceIds: null == customDeviceIds ? _self.customDeviceIds : customDeviceIds // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [PlaybackDeviceRouting].
extension PlaybackDeviceRoutingPatterns on PlaybackDeviceRouting {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PlaybackDeviceRouting value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PlaybackDeviceRouting() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PlaybackDeviceRouting value)  $default,){
final _that = this;
switch (_that) {
case _PlaybackDeviceRouting():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PlaybackDeviceRouting value)?  $default,){
final _that = this;
switch (_that) {
case _PlaybackDeviceRouting() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( PlaybackRoutingMode mode,  List<String> customDeviceIds)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PlaybackDeviceRouting() when $default != null:
return $default(_that.mode,_that.customDeviceIds);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( PlaybackRoutingMode mode,  List<String> customDeviceIds)  $default,) {final _that = this;
switch (_that) {
case _PlaybackDeviceRouting():
return $default(_that.mode,_that.customDeviceIds);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( PlaybackRoutingMode mode,  List<String> customDeviceIds)?  $default,) {final _that = this;
switch (_that) {
case _PlaybackDeviceRouting() when $default != null:
return $default(_that.mode,_that.customDeviceIds);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _PlaybackDeviceRouting implements PlaybackDeviceRouting {
  const _PlaybackDeviceRouting({this.mode = PlaybackRoutingMode.hostOnly, final  List<String> customDeviceIds = const []}): _customDeviceIds = customDeviceIds;
  factory _PlaybackDeviceRouting.fromJson(Map<String, dynamic> json) => _$PlaybackDeviceRoutingFromJson(json);

@override@JsonKey() final  PlaybackRoutingMode mode;
 final  List<String> _customDeviceIds;
@override@JsonKey() List<String> get customDeviceIds {
  if (_customDeviceIds is EqualUnmodifiableListView) return _customDeviceIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_customDeviceIds);
}


/// Create a copy of PlaybackDeviceRouting
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlaybackDeviceRoutingCopyWith<_PlaybackDeviceRouting> get copyWith => __$PlaybackDeviceRoutingCopyWithImpl<_PlaybackDeviceRouting>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$PlaybackDeviceRoutingToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PlaybackDeviceRouting&&(identical(other.mode, mode) || other.mode == mode)&&const DeepCollectionEquality().equals(other._customDeviceIds, _customDeviceIds));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,mode,const DeepCollectionEquality().hash(_customDeviceIds));

@override
String toString() {
  return 'PlaybackDeviceRouting(mode: $mode, customDeviceIds: $customDeviceIds)';
}


}

/// @nodoc
abstract mixin class _$PlaybackDeviceRoutingCopyWith<$Res> implements $PlaybackDeviceRoutingCopyWith<$Res> {
  factory _$PlaybackDeviceRoutingCopyWith(_PlaybackDeviceRouting value, $Res Function(_PlaybackDeviceRouting) _then) = __$PlaybackDeviceRoutingCopyWithImpl;
@override @useResult
$Res call({
 PlaybackRoutingMode mode, List<String> customDeviceIds
});




}
/// @nodoc
class __$PlaybackDeviceRoutingCopyWithImpl<$Res>
    implements _$PlaybackDeviceRoutingCopyWith<$Res> {
  __$PlaybackDeviceRoutingCopyWithImpl(this._self, this._then);

  final _PlaybackDeviceRouting _self;
  final $Res Function(_PlaybackDeviceRouting) _then;

/// Create a copy of PlaybackDeviceRouting
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? mode = null,Object? customDeviceIds = null,}) {
  return _then(_PlaybackDeviceRouting(
mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as PlaybackRoutingMode,customDeviceIds: null == customDeviceIds ? _self._customDeviceIds : customDeviceIds // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}


}

// dart format on
