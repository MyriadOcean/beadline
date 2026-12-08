// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'remote_library_location.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$RemoteLibraryLocation {

 String get id; String get name;@BeadlineUrlJsonConverter() BeadlineUrl get beadlineUrl;
/// Create a copy of RemoteLibraryLocation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteLibraryLocationCopyWith<RemoteLibraryLocation> get copyWith => _$RemoteLibraryLocationCopyWithImpl<RemoteLibraryLocation>(this as RemoteLibraryLocation, _$identity);

  /// Serializes this RemoteLibraryLocation to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as RemoteLibraryLocation;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteLibraryLocation&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.beadlineUrl, _this.beadlineUrl) || other.beadlineUrl == _this.beadlineUrl));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as RemoteLibraryLocation;
  return Object.hash(runtimeType,_this.id,_this.name,_this.beadlineUrl);
}

@override
String toString() {
  final _this = this as RemoteLibraryLocation;
  return 'RemoteLibraryLocation(id: ${_this.id}, name: ${_this.name}, beadlineUrl: ${_this.beadlineUrl})';
}


}

/// @nodoc
abstract mixin class $RemoteLibraryLocationCopyWith<$Res>  {
  factory $RemoteLibraryLocationCopyWith(RemoteLibraryLocation value, $Res Function(RemoteLibraryLocation) _then) = _$RemoteLibraryLocationCopyWithImpl;
@useResult
$Res call({
 String id, String name,@BeadlineUrlJsonConverter() BeadlineUrl beadlineUrl
});




}
/// @nodoc
class _$RemoteLibraryLocationCopyWithImpl<$Res>
    implements $RemoteLibraryLocationCopyWith<$Res> {
  _$RemoteLibraryLocationCopyWithImpl(this._self, this._then);

  final RemoteLibraryLocation _self;
  final $Res Function(RemoteLibraryLocation) _then;

/// Create a copy of RemoteLibraryLocation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? name = null,Object? beadlineUrl = null,}) {
  return _then(RemoteLibraryLocation(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,beadlineUrl: null == beadlineUrl ? _self.beadlineUrl : beadlineUrl // ignore: cast_nullable_to_non_nullable
as BeadlineUrl,
  ));
}

}


/// Adds pattern-matching-related methods to [RemoteLibraryLocation].
extension RemoteLibraryLocationPatterns on RemoteLibraryLocation {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _RemoteLibraryLocation value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _RemoteLibraryLocation() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _RemoteLibraryLocation value)  $default,){
final _that = this;
switch (_that) {
case _RemoteLibraryLocation():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _RemoteLibraryLocation value)?  $default,){
final _that = this;
switch (_that) {
case _RemoteLibraryLocation() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String name, @BeadlineUrlJsonConverter()  BeadlineUrl beadlineUrl)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _RemoteLibraryLocation() when $default != null:
return $default(_that.id,_that.name,_that.beadlineUrl);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String name, @BeadlineUrlJsonConverter()  BeadlineUrl beadlineUrl)  $default,) {final _that = this;
switch (_that) {
case _RemoteLibraryLocation():
return $default(_that.id,_that.name,_that.beadlineUrl);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String name, @BeadlineUrlJsonConverter()  BeadlineUrl beadlineUrl)?  $default,) {final _that = this;
switch (_that) {
case _RemoteLibraryLocation() when $default != null:
return $default(_that.id,_that.name,_that.beadlineUrl);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _RemoteLibraryLocation implements RemoteLibraryLocation {
  const _RemoteLibraryLocation({required this.id, required this.name, @BeadlineUrlJsonConverter() required this.beadlineUrl});
  factory _RemoteLibraryLocation.fromJson(Map<String, dynamic> json) => _$RemoteLibraryLocationFromJson(json);

@override final  String id;
@override final  String name;
@override@BeadlineUrlJsonConverter() final  BeadlineUrl beadlineUrl;

/// Create a copy of RemoteLibraryLocation
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RemoteLibraryLocationCopyWith<_RemoteLibraryLocation> get copyWith => __$RemoteLibraryLocationCopyWithImpl<_RemoteLibraryLocation>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$RemoteLibraryLocationToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _RemoteLibraryLocation&&(identical(other.id, id) || other.id == id)&&(identical(other.name, name) || other.name == name)&&(identical(other.beadlineUrl, beadlineUrl) || other.beadlineUrl == beadlineUrl));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,name,beadlineUrl);
}

@override
String toString() {
    return 'RemoteLibraryLocation(id: $id, name: $name, beadlineUrl: $beadlineUrl)';
}


}

/// @nodoc
abstract mixin class _$RemoteLibraryLocationCopyWith<$Res> implements $RemoteLibraryLocationCopyWith<$Res> {
  factory _$RemoteLibraryLocationCopyWith(_RemoteLibraryLocation value, $Res Function(_RemoteLibraryLocation) _then) = __$RemoteLibraryLocationCopyWithImpl;
@override @useResult
$Res call({
 String id, String name,@BeadlineUrlJsonConverter() BeadlineUrl beadlineUrl
});




}
/// @nodoc
class __$RemoteLibraryLocationCopyWithImpl<$Res>
    implements _$RemoteLibraryLocationCopyWith<$Res> {
  __$RemoteLibraryLocationCopyWithImpl(this._self, this._then);

  final _RemoteLibraryLocation _self;
  final $Res Function(_RemoteLibraryLocation) _then;

/// Create a copy of RemoteLibraryLocation
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? name = null,Object? beadlineUrl = null,}) {
  return _then(_RemoteLibraryLocation(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,beadlineUrl: null == beadlineUrl ? _self.beadlineUrl : beadlineUrl // ignore: cast_nullable_to_non_nullable
as BeadlineUrl,
  ));
}


}

// dart format on
