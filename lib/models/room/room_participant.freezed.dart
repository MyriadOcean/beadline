// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'room_participant.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$RoomParticipant {

 String get deviceId; String get deviceName; RoomRole get role; ParticipantPermissions get permissions;
/// Create a copy of RoomParticipant
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RoomParticipantCopyWith<RoomParticipant> get copyWith => _$RoomParticipantCopyWithImpl<RoomParticipant>(this as RoomParticipant, _$identity);

  /// Serializes this RoomParticipant to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RoomParticipant&&(identical(other.deviceId, deviceId) || other.deviceId == deviceId)&&(identical(other.deviceName, deviceName) || other.deviceName == deviceName)&&(identical(other.role, role) || other.role == role)&&(identical(other.permissions, permissions) || other.permissions == permissions));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,deviceId,deviceName,role,permissions);

@override
String toString() {
  return 'RoomParticipant(deviceId: $deviceId, deviceName: $deviceName, role: $role, permissions: $permissions)';
}


}

/// @nodoc
abstract mixin class $RoomParticipantCopyWith<$Res>  {
  factory $RoomParticipantCopyWith(RoomParticipant value, $Res Function(RoomParticipant) _then) = _$RoomParticipantCopyWithImpl;
@useResult
$Res call({
 String deviceId, String deviceName, RoomRole role, ParticipantPermissions permissions
});


$ParticipantPermissionsCopyWith<$Res> get permissions;

}
/// @nodoc
class _$RoomParticipantCopyWithImpl<$Res>
    implements $RoomParticipantCopyWith<$Res> {
  _$RoomParticipantCopyWithImpl(this._self, this._then);

  final RoomParticipant _self;
  final $Res Function(RoomParticipant) _then;

/// Create a copy of RoomParticipant
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? deviceId = null,Object? deviceName = null,Object? role = null,Object? permissions = null,}) {
  return _then(_self.copyWith(
deviceId: null == deviceId ? _self.deviceId : deviceId // ignore: cast_nullable_to_non_nullable
as String,deviceName: null == deviceName ? _self.deviceName : deviceName // ignore: cast_nullable_to_non_nullable
as String,role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as RoomRole,permissions: null == permissions ? _self.permissions : permissions // ignore: cast_nullable_to_non_nullable
as ParticipantPermissions,
  ));
}
/// Create a copy of RoomParticipant
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ParticipantPermissionsCopyWith<$Res> get permissions {
  
  return $ParticipantPermissionsCopyWith<$Res>(_self.permissions, (value) {
    return _then(_self.copyWith(permissions: value));
  });
}
}


/// Adds pattern-matching-related methods to [RoomParticipant].
extension RoomParticipantPatterns on RoomParticipant {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _RoomParticipant value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _RoomParticipant() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _RoomParticipant value)  $default,){
final _that = this;
switch (_that) {
case _RoomParticipant():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _RoomParticipant value)?  $default,){
final _that = this;
switch (_that) {
case _RoomParticipant() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String deviceId,  String deviceName,  RoomRole role,  ParticipantPermissions permissions)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _RoomParticipant() when $default != null:
return $default(_that.deviceId,_that.deviceName,_that.role,_that.permissions);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String deviceId,  String deviceName,  RoomRole role,  ParticipantPermissions permissions)  $default,) {final _that = this;
switch (_that) {
case _RoomParticipant():
return $default(_that.deviceId,_that.deviceName,_that.role,_that.permissions);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String deviceId,  String deviceName,  RoomRole role,  ParticipantPermissions permissions)?  $default,) {final _that = this;
switch (_that) {
case _RoomParticipant() when $default != null:
return $default(_that.deviceId,_that.deviceName,_that.role,_that.permissions);case _:
  return null;

}
}

}

/// @nodoc

@JsonSerializable(explicitToJson: true)
class _RoomParticipant extends RoomParticipant {
  const _RoomParticipant({required this.deviceId, required this.deviceName, required this.role, required this.permissions}): super._();
  factory _RoomParticipant.fromJson(Map<String, dynamic> json) => _$RoomParticipantFromJson(json);

@override final  String deviceId;
@override final  String deviceName;
@override final  RoomRole role;
@override final  ParticipantPermissions permissions;

/// Create a copy of RoomParticipant
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RoomParticipantCopyWith<_RoomParticipant> get copyWith => __$RoomParticipantCopyWithImpl<_RoomParticipant>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$RoomParticipantToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _RoomParticipant&&(identical(other.deviceId, deviceId) || other.deviceId == deviceId)&&(identical(other.deviceName, deviceName) || other.deviceName == deviceName)&&(identical(other.role, role) || other.role == role)&&(identical(other.permissions, permissions) || other.permissions == permissions));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,deviceId,deviceName,role,permissions);

@override
String toString() {
  return 'RoomParticipant(deviceId: $deviceId, deviceName: $deviceName, role: $role, permissions: $permissions)';
}


}

/// @nodoc
abstract mixin class _$RoomParticipantCopyWith<$Res> implements $RoomParticipantCopyWith<$Res> {
  factory _$RoomParticipantCopyWith(_RoomParticipant value, $Res Function(_RoomParticipant) _then) = __$RoomParticipantCopyWithImpl;
@override @useResult
$Res call({
 String deviceId, String deviceName, RoomRole role, ParticipantPermissions permissions
});


@override $ParticipantPermissionsCopyWith<$Res> get permissions;

}
/// @nodoc
class __$RoomParticipantCopyWithImpl<$Res>
    implements _$RoomParticipantCopyWith<$Res> {
  __$RoomParticipantCopyWithImpl(this._self, this._then);

  final _RoomParticipant _self;
  final $Res Function(_RoomParticipant) _then;

/// Create a copy of RoomParticipant
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? deviceId = null,Object? deviceName = null,Object? role = null,Object? permissions = null,}) {
  return _then(_RoomParticipant(
deviceId: null == deviceId ? _self.deviceId : deviceId // ignore: cast_nullable_to_non_nullable
as String,deviceName: null == deviceName ? _self.deviceName : deviceName // ignore: cast_nullable_to_non_nullable
as String,role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as RoomRole,permissions: null == permissions ? _self.permissions : permissions // ignore: cast_nullable_to_non_nullable
as ParticipantPermissions,
  ));
}

/// Create a copy of RoomParticipant
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ParticipantPermissionsCopyWith<$Res> get permissions {
  
  return $ParticipantPermissionsCopyWith<$Res>(_self.permissions, (value) {
    return _then(_self.copyWith(permissions: value));
  });
}
}

// dart format on
