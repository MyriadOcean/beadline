// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'allowed_device.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AllowedDevice {

 String get deviceId; String get deviceName; DateTime get firstAllowedAt; DateTime get lastConnectedAt;
/// Create a copy of AllowedDevice
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AllowedDeviceCopyWith<AllowedDevice> get copyWith => _$AllowedDeviceCopyWithImpl<AllowedDevice>(this as AllowedDevice, _$identity);

  /// Serializes this AllowedDevice to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AllowedDevice&&(identical(other.deviceId, deviceId) || other.deviceId == deviceId)&&(identical(other.deviceName, deviceName) || other.deviceName == deviceName)&&(identical(other.firstAllowedAt, firstAllowedAt) || other.firstAllowedAt == firstAllowedAt)&&(identical(other.lastConnectedAt, lastConnectedAt) || other.lastConnectedAt == lastConnectedAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,deviceId,deviceName,firstAllowedAt,lastConnectedAt);

@override
String toString() {
  return 'AllowedDevice(deviceId: $deviceId, deviceName: $deviceName, firstAllowedAt: $firstAllowedAt, lastConnectedAt: $lastConnectedAt)';
}


}

/// @nodoc
abstract mixin class $AllowedDeviceCopyWith<$Res>  {
  factory $AllowedDeviceCopyWith(AllowedDevice value, $Res Function(AllowedDevice) _then) = _$AllowedDeviceCopyWithImpl;
@useResult
$Res call({
 String deviceId, String deviceName, DateTime firstAllowedAt, DateTime lastConnectedAt
});




}
/// @nodoc
class _$AllowedDeviceCopyWithImpl<$Res>
    implements $AllowedDeviceCopyWith<$Res> {
  _$AllowedDeviceCopyWithImpl(this._self, this._then);

  final AllowedDevice _self;
  final $Res Function(AllowedDevice) _then;

/// Create a copy of AllowedDevice
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? deviceId = null,Object? deviceName = null,Object? firstAllowedAt = null,Object? lastConnectedAt = null,}) {
  return _then(_self.copyWith(
deviceId: null == deviceId ? _self.deviceId : deviceId // ignore: cast_nullable_to_non_nullable
as String,deviceName: null == deviceName ? _self.deviceName : deviceName // ignore: cast_nullable_to_non_nullable
as String,firstAllowedAt: null == firstAllowedAt ? _self.firstAllowedAt : firstAllowedAt // ignore: cast_nullable_to_non_nullable
as DateTime,lastConnectedAt: null == lastConnectedAt ? _self.lastConnectedAt : lastConnectedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}

}


/// Adds pattern-matching-related methods to [AllowedDevice].
extension AllowedDevicePatterns on AllowedDevice {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AllowedDevice value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AllowedDevice() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AllowedDevice value)  $default,){
final _that = this;
switch (_that) {
case _AllowedDevice():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AllowedDevice value)?  $default,){
final _that = this;
switch (_that) {
case _AllowedDevice() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String deviceId,  String deviceName,  DateTime firstAllowedAt,  DateTime lastConnectedAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AllowedDevice() when $default != null:
return $default(_that.deviceId,_that.deviceName,_that.firstAllowedAt,_that.lastConnectedAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String deviceId,  String deviceName,  DateTime firstAllowedAt,  DateTime lastConnectedAt)  $default,) {final _that = this;
switch (_that) {
case _AllowedDevice():
return $default(_that.deviceId,_that.deviceName,_that.firstAllowedAt,_that.lastConnectedAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String deviceId,  String deviceName,  DateTime firstAllowedAt,  DateTime lastConnectedAt)?  $default,) {final _that = this;
switch (_that) {
case _AllowedDevice() when $default != null:
return $default(_that.deviceId,_that.deviceName,_that.firstAllowedAt,_that.lastConnectedAt);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AllowedDevice implements AllowedDevice {
  const _AllowedDevice({required this.deviceId, required this.deviceName, required this.firstAllowedAt, required this.lastConnectedAt});
  factory _AllowedDevice.fromJson(Map<String, dynamic> json) => _$AllowedDeviceFromJson(json);

@override final  String deviceId;
@override final  String deviceName;
@override final  DateTime firstAllowedAt;
@override final  DateTime lastConnectedAt;

/// Create a copy of AllowedDevice
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AllowedDeviceCopyWith<_AllowedDevice> get copyWith => __$AllowedDeviceCopyWithImpl<_AllowedDevice>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AllowedDeviceToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AllowedDevice&&(identical(other.deviceId, deviceId) || other.deviceId == deviceId)&&(identical(other.deviceName, deviceName) || other.deviceName == deviceName)&&(identical(other.firstAllowedAt, firstAllowedAt) || other.firstAllowedAt == firstAllowedAt)&&(identical(other.lastConnectedAt, lastConnectedAt) || other.lastConnectedAt == lastConnectedAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,deviceId,deviceName,firstAllowedAt,lastConnectedAt);

@override
String toString() {
  return 'AllowedDevice(deviceId: $deviceId, deviceName: $deviceName, firstAllowedAt: $firstAllowedAt, lastConnectedAt: $lastConnectedAt)';
}


}

/// @nodoc
abstract mixin class _$AllowedDeviceCopyWith<$Res> implements $AllowedDeviceCopyWith<$Res> {
  factory _$AllowedDeviceCopyWith(_AllowedDevice value, $Res Function(_AllowedDevice) _then) = __$AllowedDeviceCopyWithImpl;
@override @useResult
$Res call({
 String deviceId, String deviceName, DateTime firstAllowedAt, DateTime lastConnectedAt
});




}
/// @nodoc
class __$AllowedDeviceCopyWithImpl<$Res>
    implements _$AllowedDeviceCopyWith<$Res> {
  __$AllowedDeviceCopyWithImpl(this._self, this._then);

  final _AllowedDevice _self;
  final $Res Function(_AllowedDevice) _then;

/// Create a copy of AllowedDevice
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? deviceId = null,Object? deviceName = null,Object? firstAllowedAt = null,Object? lastConnectedAt = null,}) {
  return _then(_AllowedDevice(
deviceId: null == deviceId ? _self.deviceId : deviceId // ignore: cast_nullable_to_non_nullable
as String,deviceName: null == deviceName ? _self.deviceName : deviceName // ignore: cast_nullable_to_non_nullable
as String,firstAllowedAt: null == firstAllowedAt ? _self.firstAllowedAt : firstAllowedAt // ignore: cast_nullable_to_non_nullable
as DateTime,lastConnectedAt: null == lastConnectedAt ? _self.lastConnectedAt : lastConnectedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}


}

// dart format on
