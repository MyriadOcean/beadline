// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'playback_preferences.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$PlaybackPreferences {

 bool get preferAccompaniment; String? get preferredDisplaySourceId; String? get preferredAudioSourceId; String? get preferredAccompanimentSourceId; String? get preferredHoverSourceId;
/// Create a copy of PlaybackPreferences
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlaybackPreferencesCopyWith<PlaybackPreferences> get copyWith => _$PlaybackPreferencesCopyWithImpl<PlaybackPreferences>(this as PlaybackPreferences, _$identity);

  /// Serializes this PlaybackPreferences to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as PlaybackPreferences;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PlaybackPreferences&&(identical(other.preferAccompaniment, _this.preferAccompaniment) || other.preferAccompaniment == _this.preferAccompaniment)&&(identical(other.preferredDisplaySourceId, _this.preferredDisplaySourceId) || other.preferredDisplaySourceId == _this.preferredDisplaySourceId)&&(identical(other.preferredAudioSourceId, _this.preferredAudioSourceId) || other.preferredAudioSourceId == _this.preferredAudioSourceId)&&(identical(other.preferredAccompanimentSourceId, _this.preferredAccompanimentSourceId) || other.preferredAccompanimentSourceId == _this.preferredAccompanimentSourceId)&&(identical(other.preferredHoverSourceId, _this.preferredHoverSourceId) || other.preferredHoverSourceId == _this.preferredHoverSourceId));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as PlaybackPreferences;
  return Object.hash(runtimeType,_this.preferAccompaniment,_this.preferredDisplaySourceId,_this.preferredAudioSourceId,_this.preferredAccompanimentSourceId,_this.preferredHoverSourceId);
}

@override
String toString() {
  final _this = this as PlaybackPreferences;
  return 'PlaybackPreferences(preferAccompaniment: ${_this.preferAccompaniment}, preferredDisplaySourceId: ${_this.preferredDisplaySourceId}, preferredAudioSourceId: ${_this.preferredAudioSourceId}, preferredAccompanimentSourceId: ${_this.preferredAccompanimentSourceId}, preferredHoverSourceId: ${_this.preferredHoverSourceId})';
}


}

/// @nodoc
abstract mixin class $PlaybackPreferencesCopyWith<$Res>  {
  factory $PlaybackPreferencesCopyWith(PlaybackPreferences value, $Res Function(PlaybackPreferences) _then) = _$PlaybackPreferencesCopyWithImpl;
@useResult
$Res call({
 bool preferAccompaniment, String? preferredDisplaySourceId, String? preferredAudioSourceId, String? preferredAccompanimentSourceId, String? preferredHoverSourceId
});




}
/// @nodoc
class _$PlaybackPreferencesCopyWithImpl<$Res>
    implements $PlaybackPreferencesCopyWith<$Res> {
  _$PlaybackPreferencesCopyWithImpl(this._self, this._then);

  final PlaybackPreferences _self;
  final $Res Function(PlaybackPreferences) _then;

/// Create a copy of PlaybackPreferences
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? preferAccompaniment = null,Object? preferredDisplaySourceId = freezed,Object? preferredAudioSourceId = freezed,Object? preferredAccompanimentSourceId = freezed,Object? preferredHoverSourceId = freezed,}) {
  return _then(PlaybackPreferences(
preferAccompaniment: null == preferAccompaniment ? _self.preferAccompaniment : preferAccompaniment // ignore: cast_nullable_to_non_nullable
as bool,preferredDisplaySourceId: freezed == preferredDisplaySourceId ? _self.preferredDisplaySourceId : preferredDisplaySourceId // ignore: cast_nullable_to_non_nullable
as String?,preferredAudioSourceId: freezed == preferredAudioSourceId ? _self.preferredAudioSourceId : preferredAudioSourceId // ignore: cast_nullable_to_non_nullable
as String?,preferredAccompanimentSourceId: freezed == preferredAccompanimentSourceId ? _self.preferredAccompanimentSourceId : preferredAccompanimentSourceId // ignore: cast_nullable_to_non_nullable
as String?,preferredHoverSourceId: freezed == preferredHoverSourceId ? _self.preferredHoverSourceId : preferredHoverSourceId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [PlaybackPreferences].
extension PlaybackPreferencesPatterns on PlaybackPreferences {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PlaybackPreferences value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PlaybackPreferences() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PlaybackPreferences value)  $default,){
final _that = this;
switch (_that) {
case _PlaybackPreferences():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PlaybackPreferences value)?  $default,){
final _that = this;
switch (_that) {
case _PlaybackPreferences() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool preferAccompaniment,  String? preferredDisplaySourceId,  String? preferredAudioSourceId,  String? preferredAccompanimentSourceId,  String? preferredHoverSourceId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PlaybackPreferences() when $default != null:
return $default(_that.preferAccompaniment,_that.preferredDisplaySourceId,_that.preferredAudioSourceId,_that.preferredAccompanimentSourceId,_that.preferredHoverSourceId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool preferAccompaniment,  String? preferredDisplaySourceId,  String? preferredAudioSourceId,  String? preferredAccompanimentSourceId,  String? preferredHoverSourceId)  $default,) {final _that = this;
switch (_that) {
case _PlaybackPreferences():
return $default(_that.preferAccompaniment,_that.preferredDisplaySourceId,_that.preferredAudioSourceId,_that.preferredAccompanimentSourceId,_that.preferredHoverSourceId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool preferAccompaniment,  String? preferredDisplaySourceId,  String? preferredAudioSourceId,  String? preferredAccompanimentSourceId,  String? preferredHoverSourceId)?  $default,) {final _that = this;
switch (_that) {
case _PlaybackPreferences() when $default != null:
return $default(_that.preferAccompaniment,_that.preferredDisplaySourceId,_that.preferredAudioSourceId,_that.preferredAccompanimentSourceId,_that.preferredHoverSourceId);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _PlaybackPreferences implements PlaybackPreferences {
  const _PlaybackPreferences({this.preferAccompaniment = false, this.preferredDisplaySourceId, this.preferredAudioSourceId, this.preferredAccompanimentSourceId, this.preferredHoverSourceId});
  factory _PlaybackPreferences.fromJson(Map<String, dynamic> json) => _$PlaybackPreferencesFromJson(json);

@override@JsonKey() final  bool preferAccompaniment;
@override final  String? preferredDisplaySourceId;
@override final  String? preferredAudioSourceId;
@override final  String? preferredAccompanimentSourceId;
@override final  String? preferredHoverSourceId;

/// Create a copy of PlaybackPreferences
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlaybackPreferencesCopyWith<_PlaybackPreferences> get copyWith => __$PlaybackPreferencesCopyWithImpl<_PlaybackPreferences>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$PlaybackPreferencesToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _PlaybackPreferences&&(identical(other.preferAccompaniment, preferAccompaniment) || other.preferAccompaniment == preferAccompaniment)&&(identical(other.preferredDisplaySourceId, preferredDisplaySourceId) || other.preferredDisplaySourceId == preferredDisplaySourceId)&&(identical(other.preferredAudioSourceId, preferredAudioSourceId) || other.preferredAudioSourceId == preferredAudioSourceId)&&(identical(other.preferredAccompanimentSourceId, preferredAccompanimentSourceId) || other.preferredAccompanimentSourceId == preferredAccompanimentSourceId)&&(identical(other.preferredHoverSourceId, preferredHoverSourceId) || other.preferredHoverSourceId == preferredHoverSourceId));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,preferAccompaniment,preferredDisplaySourceId,preferredAudioSourceId,preferredAccompanimentSourceId,preferredHoverSourceId);
}

@override
String toString() {
    return 'PlaybackPreferences(preferAccompaniment: $preferAccompaniment, preferredDisplaySourceId: $preferredDisplaySourceId, preferredAudioSourceId: $preferredAudioSourceId, preferredAccompanimentSourceId: $preferredAccompanimentSourceId, preferredHoverSourceId: $preferredHoverSourceId)';
}


}

/// @nodoc
abstract mixin class _$PlaybackPreferencesCopyWith<$Res> implements $PlaybackPreferencesCopyWith<$Res> {
  factory _$PlaybackPreferencesCopyWith(_PlaybackPreferences value, $Res Function(_PlaybackPreferences) _then) = __$PlaybackPreferencesCopyWithImpl;
@override @useResult
$Res call({
 bool preferAccompaniment, String? preferredDisplaySourceId, String? preferredAudioSourceId, String? preferredAccompanimentSourceId, String? preferredHoverSourceId
});




}
/// @nodoc
class __$PlaybackPreferencesCopyWithImpl<$Res>
    implements _$PlaybackPreferencesCopyWith<$Res> {
  __$PlaybackPreferencesCopyWithImpl(this._self, this._then);

  final _PlaybackPreferences _self;
  final $Res Function(_PlaybackPreferences) _then;

/// Create a copy of PlaybackPreferences
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? preferAccompaniment = null,Object? preferredDisplaySourceId = freezed,Object? preferredAudioSourceId = freezed,Object? preferredAccompanimentSourceId = freezed,Object? preferredHoverSourceId = freezed,}) {
  return _then(_PlaybackPreferences(
preferAccompaniment: null == preferAccompaniment ? _self.preferAccompaniment : preferAccompaniment // ignore: cast_nullable_to_non_nullable
as bool,preferredDisplaySourceId: freezed == preferredDisplaySourceId ? _self.preferredDisplaySourceId : preferredDisplaySourceId // ignore: cast_nullable_to_non_nullable
as String?,preferredAudioSourceId: freezed == preferredAudioSourceId ? _self.preferredAudioSourceId : preferredAudioSourceId // ignore: cast_nullable_to_non_nullable
as String?,preferredAccompanimentSourceId: freezed == preferredAccompanimentSourceId ? _self.preferredAccompanimentSourceId : preferredAccompanimentSourceId // ignore: cast_nullable_to_non_nullable
as String?,preferredHoverSourceId: freezed == preferredHoverSourceId ? _self.preferredHoverSourceId : preferredHoverSourceId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
