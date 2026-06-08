// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'sharing_permissions.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$SharingPermissions {

 Map<String, bool> get libraryLocationPermissions; Map<String, bool> get queuePermissions; bool get allowOfflineSave;
/// Create a copy of SharingPermissions
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SharingPermissionsCopyWith<SharingPermissions> get copyWith => _$SharingPermissionsCopyWithImpl<SharingPermissions>(this as SharingPermissions, _$identity);

  /// Serializes this SharingPermissions to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SharingPermissions&&const DeepCollectionEquality().equals(other.libraryLocationPermissions, libraryLocationPermissions)&&const DeepCollectionEquality().equals(other.queuePermissions, queuePermissions)&&(identical(other.allowOfflineSave, allowOfflineSave) || other.allowOfflineSave == allowOfflineSave));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,const DeepCollectionEquality().hash(libraryLocationPermissions),const DeepCollectionEquality().hash(queuePermissions),allowOfflineSave);

@override
String toString() {
  return 'SharingPermissions(libraryLocationPermissions: $libraryLocationPermissions, queuePermissions: $queuePermissions, allowOfflineSave: $allowOfflineSave)';
}


}

/// @nodoc
abstract mixin class $SharingPermissionsCopyWith<$Res>  {
  factory $SharingPermissionsCopyWith(SharingPermissions value, $Res Function(SharingPermissions) _then) = _$SharingPermissionsCopyWithImpl;
@useResult
$Res call({
 Map<String, bool> libraryLocationPermissions, Map<String, bool> queuePermissions, bool allowOfflineSave
});




}
/// @nodoc
class _$SharingPermissionsCopyWithImpl<$Res>
    implements $SharingPermissionsCopyWith<$Res> {
  _$SharingPermissionsCopyWithImpl(this._self, this._then);

  final SharingPermissions _self;
  final $Res Function(SharingPermissions) _then;

/// Create a copy of SharingPermissions
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? libraryLocationPermissions = null,Object? queuePermissions = null,Object? allowOfflineSave = null,}) {
  return _then(_self.copyWith(
libraryLocationPermissions: null == libraryLocationPermissions ? _self.libraryLocationPermissions : libraryLocationPermissions // ignore: cast_nullable_to_non_nullable
as Map<String, bool>,queuePermissions: null == queuePermissions ? _self.queuePermissions : queuePermissions // ignore: cast_nullable_to_non_nullable
as Map<String, bool>,allowOfflineSave: null == allowOfflineSave ? _self.allowOfflineSave : allowOfflineSave // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [SharingPermissions].
extension SharingPermissionsPatterns on SharingPermissions {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SharingPermissions value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SharingPermissions() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SharingPermissions value)  $default,){
final _that = this;
switch (_that) {
case _SharingPermissions():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SharingPermissions value)?  $default,){
final _that = this;
switch (_that) {
case _SharingPermissions() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( Map<String, bool> libraryLocationPermissions,  Map<String, bool> queuePermissions,  bool allowOfflineSave)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SharingPermissions() when $default != null:
return $default(_that.libraryLocationPermissions,_that.queuePermissions,_that.allowOfflineSave);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( Map<String, bool> libraryLocationPermissions,  Map<String, bool> queuePermissions,  bool allowOfflineSave)  $default,) {final _that = this;
switch (_that) {
case _SharingPermissions():
return $default(_that.libraryLocationPermissions,_that.queuePermissions,_that.allowOfflineSave);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( Map<String, bool> libraryLocationPermissions,  Map<String, bool> queuePermissions,  bool allowOfflineSave)?  $default,) {final _that = this;
switch (_that) {
case _SharingPermissions() when $default != null:
return $default(_that.libraryLocationPermissions,_that.queuePermissions,_that.allowOfflineSave);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _SharingPermissions implements SharingPermissions {
  const _SharingPermissions({final  Map<String, bool> libraryLocationPermissions = const {}, final  Map<String, bool> queuePermissions = const {}, this.allowOfflineSave = false}): _libraryLocationPermissions = libraryLocationPermissions,_queuePermissions = queuePermissions;
  factory _SharingPermissions.fromJson(Map<String, dynamic> json) => _$SharingPermissionsFromJson(json);

 final  Map<String, bool> _libraryLocationPermissions;
@override@JsonKey() Map<String, bool> get libraryLocationPermissions {
  if (_libraryLocationPermissions is EqualUnmodifiableMapView) return _libraryLocationPermissions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_libraryLocationPermissions);
}

 final  Map<String, bool> _queuePermissions;
@override@JsonKey() Map<String, bool> get queuePermissions {
  if (_queuePermissions is EqualUnmodifiableMapView) return _queuePermissions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_queuePermissions);
}

@override@JsonKey() final  bool allowOfflineSave;

/// Create a copy of SharingPermissions
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SharingPermissionsCopyWith<_SharingPermissions> get copyWith => __$SharingPermissionsCopyWithImpl<_SharingPermissions>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$SharingPermissionsToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _SharingPermissions&&const DeepCollectionEquality().equals(other._libraryLocationPermissions, _libraryLocationPermissions)&&const DeepCollectionEquality().equals(other._queuePermissions, _queuePermissions)&&(identical(other.allowOfflineSave, allowOfflineSave) || other.allowOfflineSave == allowOfflineSave));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,const DeepCollectionEquality().hash(_libraryLocationPermissions),const DeepCollectionEquality().hash(_queuePermissions),allowOfflineSave);

@override
String toString() {
  return 'SharingPermissions(libraryLocationPermissions: $libraryLocationPermissions, queuePermissions: $queuePermissions, allowOfflineSave: $allowOfflineSave)';
}


}

/// @nodoc
abstract mixin class _$SharingPermissionsCopyWith<$Res> implements $SharingPermissionsCopyWith<$Res> {
  factory _$SharingPermissionsCopyWith(_SharingPermissions value, $Res Function(_SharingPermissions) _then) = __$SharingPermissionsCopyWithImpl;
@override @useResult
$Res call({
 Map<String, bool> libraryLocationPermissions, Map<String, bool> queuePermissions, bool allowOfflineSave
});




}
/// @nodoc
class __$SharingPermissionsCopyWithImpl<$Res>
    implements _$SharingPermissionsCopyWith<$Res> {
  __$SharingPermissionsCopyWithImpl(this._self, this._then);

  final _SharingPermissions _self;
  final $Res Function(_SharingPermissions) _then;

/// Create a copy of SharingPermissions
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? libraryLocationPermissions = null,Object? queuePermissions = null,Object? allowOfflineSave = null,}) {
  return _then(_SharingPermissions(
libraryLocationPermissions: null == libraryLocationPermissions ? _self._libraryLocationPermissions : libraryLocationPermissions // ignore: cast_nullable_to_non_nullable
as Map<String, bool>,queuePermissions: null == queuePermissions ? _self._queuePermissions : queuePermissions // ignore: cast_nullable_to_non_nullable
as Map<String, bool>,allowOfflineSave: null == allowOfflineSave ? _self.allowOfflineSave : allowOfflineSave // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
