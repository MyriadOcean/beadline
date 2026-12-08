// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'library_location.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$LibraryLocation {

 String get id; String get name; String get rootPath; bool get isDefault; DateTime get addedAt;@JsonKey(includeFromJson: false, includeToJson: false) bool get isAccessible; ConfigurationMode? get configMode;
/// Create a copy of LibraryLocation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LibraryLocationCopyWith<LibraryLocation> get copyWith => _$LibraryLocationCopyWithImpl<LibraryLocation>(this as LibraryLocation, _$identity);

  /// Serializes this LibraryLocation to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as LibraryLocation;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LibraryLocation&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.rootPath, _this.rootPath) || other.rootPath == _this.rootPath)&&(identical(other.isDefault, _this.isDefault) || other.isDefault == _this.isDefault)&&(identical(other.addedAt, _this.addedAt) || other.addedAt == _this.addedAt)&&(identical(other.isAccessible, _this.isAccessible) || other.isAccessible == _this.isAccessible)&&(identical(other.configMode, _this.configMode) || other.configMode == _this.configMode));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as LibraryLocation;
  return Object.hash(runtimeType,_this.id,_this.name,_this.rootPath,_this.isDefault,_this.addedAt,_this.isAccessible,_this.configMode);
}

@override
String toString() {
  final _this = this as LibraryLocation;
  return 'LibraryLocation(id: ${_this.id}, name: ${_this.name}, rootPath: ${_this.rootPath}, isDefault: ${_this.isDefault}, addedAt: ${_this.addedAt}, isAccessible: ${_this.isAccessible}, configMode: ${_this.configMode})';
}


}

/// @nodoc
abstract mixin class $LibraryLocationCopyWith<$Res>  {
  factory $LibraryLocationCopyWith(LibraryLocation value, $Res Function(LibraryLocation) _then) = _$LibraryLocationCopyWithImpl;
@useResult
$Res call({
 String id, String name, String rootPath, bool isDefault, DateTime addedAt,@JsonKey(includeFromJson: false, includeToJson: false) bool isAccessible, ConfigurationMode? configMode
});




}
/// @nodoc
class _$LibraryLocationCopyWithImpl<$Res>
    implements $LibraryLocationCopyWith<$Res> {
  _$LibraryLocationCopyWithImpl(this._self, this._then);

  final LibraryLocation _self;
  final $Res Function(LibraryLocation) _then;

/// Create a copy of LibraryLocation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? name = null,Object? rootPath = null,Object? isDefault = null,Object? addedAt = null,Object? isAccessible = null,Object? configMode = freezed,}) {
  return _then(LibraryLocation(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,rootPath: null == rootPath ? _self.rootPath : rootPath // ignore: cast_nullable_to_non_nullable
as String,isDefault: null == isDefault ? _self.isDefault : isDefault // ignore: cast_nullable_to_non_nullable
as bool,addedAt: null == addedAt ? _self.addedAt : addedAt // ignore: cast_nullable_to_non_nullable
as DateTime,isAccessible: null == isAccessible ? _self.isAccessible : isAccessible // ignore: cast_nullable_to_non_nullable
as bool,configMode: freezed == configMode ? _self.configMode : configMode // ignore: cast_nullable_to_non_nullable
as ConfigurationMode?,
  ));
}

}


/// Adds pattern-matching-related methods to [LibraryLocation].
extension LibraryLocationPatterns on LibraryLocation {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _LibraryLocation value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _LibraryLocation() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _LibraryLocation value)  $default,){
final _that = this;
switch (_that) {
case _LibraryLocation():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _LibraryLocation value)?  $default,){
final _that = this;
switch (_that) {
case _LibraryLocation() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String name,  String rootPath,  bool isDefault,  DateTime addedAt, @JsonKey(includeFromJson: false, includeToJson: false)  bool isAccessible,  ConfigurationMode? configMode)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _LibraryLocation() when $default != null:
return $default(_that.id,_that.name,_that.rootPath,_that.isDefault,_that.addedAt,_that.isAccessible,_that.configMode);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String name,  String rootPath,  bool isDefault,  DateTime addedAt, @JsonKey(includeFromJson: false, includeToJson: false)  bool isAccessible,  ConfigurationMode? configMode)  $default,) {final _that = this;
switch (_that) {
case _LibraryLocation():
return $default(_that.id,_that.name,_that.rootPath,_that.isDefault,_that.addedAt,_that.isAccessible,_that.configMode);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String name,  String rootPath,  bool isDefault,  DateTime addedAt, @JsonKey(includeFromJson: false, includeToJson: false)  bool isAccessible,  ConfigurationMode? configMode)?  $default,) {final _that = this;
switch (_that) {
case _LibraryLocation() when $default != null:
return $default(_that.id,_that.name,_that.rootPath,_that.isDefault,_that.addedAt,_that.isAccessible,_that.configMode);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _LibraryLocation implements LibraryLocation {
  const _LibraryLocation({required this.id, required this.name, required this.rootPath, this.isDefault = false, required this.addedAt, @JsonKey(includeFromJson: false, includeToJson: false) this.isAccessible = true, this.configMode});
  factory _LibraryLocation.fromJson(Map<String, dynamic> json) => _$LibraryLocationFromJson(json);

@override final  String id;
@override final  String name;
@override final  String rootPath;
@override@JsonKey() final  bool isDefault;
@override final  DateTime addedAt;
@override@JsonKey(includeFromJson: false, includeToJson: false) final  bool isAccessible;
@override final  ConfigurationMode? configMode;

/// Create a copy of LibraryLocation
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$LibraryLocationCopyWith<_LibraryLocation> get copyWith => __$LibraryLocationCopyWithImpl<_LibraryLocation>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$LibraryLocationToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _LibraryLocation&&(identical(other.id, id) || other.id == id)&&(identical(other.name, name) || other.name == name)&&(identical(other.rootPath, rootPath) || other.rootPath == rootPath)&&(identical(other.isDefault, isDefault) || other.isDefault == isDefault)&&(identical(other.addedAt, addedAt) || other.addedAt == addedAt)&&(identical(other.isAccessible, isAccessible) || other.isAccessible == isAccessible)&&(identical(other.configMode, configMode) || other.configMode == configMode));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,name,rootPath,isDefault,addedAt,isAccessible,configMode);
}

@override
String toString() {
    return 'LibraryLocation(id: $id, name: $name, rootPath: $rootPath, isDefault: $isDefault, addedAt: $addedAt, isAccessible: $isAccessible, configMode: $configMode)';
}


}

/// @nodoc
abstract mixin class _$LibraryLocationCopyWith<$Res> implements $LibraryLocationCopyWith<$Res> {
  factory _$LibraryLocationCopyWith(_LibraryLocation value, $Res Function(_LibraryLocation) _then) = __$LibraryLocationCopyWithImpl;
@override @useResult
$Res call({
 String id, String name, String rootPath, bool isDefault, DateTime addedAt,@JsonKey(includeFromJson: false, includeToJson: false) bool isAccessible, ConfigurationMode? configMode
});




}
/// @nodoc
class __$LibraryLocationCopyWithImpl<$Res>
    implements _$LibraryLocationCopyWith<$Res> {
  __$LibraryLocationCopyWithImpl(this._self, this._then);

  final _LibraryLocation _self;
  final $Res Function(_LibraryLocation) _then;

/// Create a copy of LibraryLocation
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? name = null,Object? rootPath = null,Object? isDefault = null,Object? addedAt = null,Object? isAccessible = null,Object? configMode = freezed,}) {
  return _then(_LibraryLocation(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,rootPath: null == rootPath ? _self.rootPath : rootPath // ignore: cast_nullable_to_non_nullable
as String,isDefault: null == isDefault ? _self.isDefault : isDefault // ignore: cast_nullable_to_non_nullable
as bool,addedAt: null == addedAt ? _self.addedAt : addedAt // ignore: cast_nullable_to_non_nullable
as DateTime,isAccessible: null == isAccessible ? _self.isAccessible : isAccessible // ignore: cast_nullable_to_non_nullable
as bool,configMode: freezed == configMode ? _self.configMode : configMode // ignore: cast_nullable_to_non_nullable
as ConfigurationMode?,
  ));
}


}

// dart format on
