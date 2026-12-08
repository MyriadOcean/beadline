// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'sharing_session.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$SharingSession {

 String get sessionToken; String get deviceId; String get deviceName; DateTime get connectedAt; SessionMode get mode; ConnectionState get connectionState;
/// Create a copy of SharingSession
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SharingSessionCopyWith<SharingSession> get copyWith => _$SharingSessionCopyWithImpl<SharingSession>(this as SharingSession, _$identity);

  /// Serializes this SharingSession to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as SharingSession;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SharingSession&&(identical(other.sessionToken, _this.sessionToken) || other.sessionToken == _this.sessionToken)&&(identical(other.deviceId, _this.deviceId) || other.deviceId == _this.deviceId)&&(identical(other.deviceName, _this.deviceName) || other.deviceName == _this.deviceName)&&(identical(other.connectedAt, _this.connectedAt) || other.connectedAt == _this.connectedAt)&&(identical(other.mode, _this.mode) || other.mode == _this.mode)&&(identical(other.connectionState, _this.connectionState) || other.connectionState == _this.connectionState));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as SharingSession;
  return Object.hash(runtimeType,_this.sessionToken,_this.deviceId,_this.deviceName,_this.connectedAt,_this.mode,_this.connectionState);
}

@override
String toString() {
  final _this = this as SharingSession;
  return 'SharingSession(sessionToken: ${_this.sessionToken}, deviceId: ${_this.deviceId}, deviceName: ${_this.deviceName}, connectedAt: ${_this.connectedAt}, mode: ${_this.mode}, connectionState: ${_this.connectionState})';
}


}

/// @nodoc
abstract mixin class $SharingSessionCopyWith<$Res>  {
  factory $SharingSessionCopyWith(SharingSession value, $Res Function(SharingSession) _then) = _$SharingSessionCopyWithImpl;
@useResult
$Res call({
 String sessionToken, String deviceId, String deviceName, DateTime connectedAt, SessionMode mode, ConnectionState connectionState
});




}
/// @nodoc
class _$SharingSessionCopyWithImpl<$Res>
    implements $SharingSessionCopyWith<$Res> {
  _$SharingSessionCopyWithImpl(this._self, this._then);

  final SharingSession _self;
  final $Res Function(SharingSession) _then;

/// Create a copy of SharingSession
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? sessionToken = null,Object? deviceId = null,Object? deviceName = null,Object? connectedAt = null,Object? mode = null,Object? connectionState = null,}) {
  return _then(SharingSession(
sessionToken: null == sessionToken ? _self.sessionToken : sessionToken // ignore: cast_nullable_to_non_nullable
as String,deviceId: null == deviceId ? _self.deviceId : deviceId // ignore: cast_nullable_to_non_nullable
as String,deviceName: null == deviceName ? _self.deviceName : deviceName // ignore: cast_nullable_to_non_nullable
as String,connectedAt: null == connectedAt ? _self.connectedAt : connectedAt // ignore: cast_nullable_to_non_nullable
as DateTime,mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as SessionMode,connectionState: null == connectionState ? _self.connectionState : connectionState // ignore: cast_nullable_to_non_nullable
as ConnectionState,
  ));
}

}


/// Adds pattern-matching-related methods to [SharingSession].
extension SharingSessionPatterns on SharingSession {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SharingSession value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SharingSession() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SharingSession value)  $default,){
final _that = this;
switch (_that) {
case _SharingSession():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SharingSession value)?  $default,){
final _that = this;
switch (_that) {
case _SharingSession() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String sessionToken,  String deviceId,  String deviceName,  DateTime connectedAt,  SessionMode mode,  ConnectionState connectionState)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SharingSession() when $default != null:
return $default(_that.sessionToken,_that.deviceId,_that.deviceName,_that.connectedAt,_that.mode,_that.connectionState);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String sessionToken,  String deviceId,  String deviceName,  DateTime connectedAt,  SessionMode mode,  ConnectionState connectionState)  $default,) {final _that = this;
switch (_that) {
case _SharingSession():
return $default(_that.sessionToken,_that.deviceId,_that.deviceName,_that.connectedAt,_that.mode,_that.connectionState);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String sessionToken,  String deviceId,  String deviceName,  DateTime connectedAt,  SessionMode mode,  ConnectionState connectionState)?  $default,) {final _that = this;
switch (_that) {
case _SharingSession() when $default != null:
return $default(_that.sessionToken,_that.deviceId,_that.deviceName,_that.connectedAt,_that.mode,_that.connectionState);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _SharingSession implements SharingSession {
  const _SharingSession({required this.sessionToken, required this.deviceId, required this.deviceName, required this.connectedAt, required this.mode, required this.connectionState});
  factory _SharingSession.fromJson(Map<String, dynamic> json) => _$SharingSessionFromJson(json);

@override final  String sessionToken;
@override final  String deviceId;
@override final  String deviceName;
@override final  DateTime connectedAt;
@override final  SessionMode mode;
@override final  ConnectionState connectionState;

/// Create a copy of SharingSession
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SharingSessionCopyWith<_SharingSession> get copyWith => __$SharingSessionCopyWithImpl<_SharingSession>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$SharingSessionToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SharingSession&&(identical(other.sessionToken, sessionToken) || other.sessionToken == sessionToken)&&(identical(other.deviceId, deviceId) || other.deviceId == deviceId)&&(identical(other.deviceName, deviceName) || other.deviceName == deviceName)&&(identical(other.connectedAt, connectedAt) || other.connectedAt == connectedAt)&&(identical(other.mode, mode) || other.mode == mode)&&(identical(other.connectionState, connectionState) || other.connectionState == connectionState));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,sessionToken,deviceId,deviceName,connectedAt,mode,connectionState);
}

@override
String toString() {
    return 'SharingSession(sessionToken: $sessionToken, deviceId: $deviceId, deviceName: $deviceName, connectedAt: $connectedAt, mode: $mode, connectionState: $connectionState)';
}


}

/// @nodoc
abstract mixin class _$SharingSessionCopyWith<$Res> implements $SharingSessionCopyWith<$Res> {
  factory _$SharingSessionCopyWith(_SharingSession value, $Res Function(_SharingSession) _then) = __$SharingSessionCopyWithImpl;
@override @useResult
$Res call({
 String sessionToken, String deviceId, String deviceName, DateTime connectedAt, SessionMode mode, ConnectionState connectionState
});




}
/// @nodoc
class __$SharingSessionCopyWithImpl<$Res>
    implements _$SharingSessionCopyWith<$Res> {
  __$SharingSessionCopyWithImpl(this._self, this._then);

  final _SharingSession _self;
  final $Res Function(_SharingSession) _then;

/// Create a copy of SharingSession
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? sessionToken = null,Object? deviceId = null,Object? deviceName = null,Object? connectedAt = null,Object? mode = null,Object? connectionState = null,}) {
  return _then(_SharingSession(
sessionToken: null == sessionToken ? _self.sessionToken : sessionToken // ignore: cast_nullable_to_non_nullable
as String,deviceId: null == deviceId ? _self.deviceId : deviceId // ignore: cast_nullable_to_non_nullable
as String,deviceName: null == deviceName ? _self.deviceName : deviceName // ignore: cast_nullable_to_non_nullable
as String,connectedAt: null == connectedAt ? _self.connectedAt : connectedAt // ignore: cast_nullable_to_non_nullable
as DateTime,mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as SessionMode,connectionState: null == connectionState ? _self.connectionState : connectionState // ignore: cast_nullable_to_non_nullable
as ConnectionState,
  ));
}


}

// dart format on
