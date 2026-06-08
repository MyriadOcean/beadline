// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'remote_song_unit.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$RemoteSongUnit {

 String get id; Metadata get metadata; SourceCollection get sources; String get originUserId; String get originServerUrl; bool get offlineSavePermitted; List<String> get tagIds; PlaybackPreferences get preferences;
/// Create a copy of RemoteSongUnit
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteSongUnitCopyWith<RemoteSongUnit> get copyWith => _$RemoteSongUnitCopyWithImpl<RemoteSongUnit>(this as RemoteSongUnit, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSongUnit&&(identical(other.id, id) || other.id == id)&&(identical(other.metadata, metadata) || other.metadata == metadata)&&(identical(other.sources, sources) || other.sources == sources)&&(identical(other.originUserId, originUserId) || other.originUserId == originUserId)&&(identical(other.originServerUrl, originServerUrl) || other.originServerUrl == originServerUrl)&&(identical(other.offlineSavePermitted, offlineSavePermitted) || other.offlineSavePermitted == offlineSavePermitted)&&const DeepCollectionEquality().equals(other.tagIds, tagIds)&&(identical(other.preferences, preferences) || other.preferences == preferences));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,id,metadata,sources,originUserId,originServerUrl,offlineSavePermitted,const DeepCollectionEquality().hash(tagIds),preferences);

@override
String toString() {
  return 'RemoteSongUnit(id: $id, metadata: $metadata, sources: $sources, originUserId: $originUserId, originServerUrl: $originServerUrl, offlineSavePermitted: $offlineSavePermitted, tagIds: $tagIds, preferences: $preferences)';
}


}

/// @nodoc
abstract mixin class $RemoteSongUnitCopyWith<$Res>  {
  factory $RemoteSongUnitCopyWith(RemoteSongUnit value, $Res Function(RemoteSongUnit) _then) = _$RemoteSongUnitCopyWithImpl;
@useResult
$Res call({
 String id, Metadata metadata, SourceCollection sources, String originUserId, String originServerUrl, bool offlineSavePermitted, List<String> tagIds, PlaybackPreferences preferences
});




}
/// @nodoc
class _$RemoteSongUnitCopyWithImpl<$Res>
    implements $RemoteSongUnitCopyWith<$Res> {
  _$RemoteSongUnitCopyWithImpl(this._self, this._then);

  final RemoteSongUnit _self;
  final $Res Function(RemoteSongUnit) _then;

/// Create a copy of RemoteSongUnit
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? metadata = null,Object? sources = null,Object? originUserId = null,Object? originServerUrl = null,Object? offlineSavePermitted = null,Object? tagIds = null,Object? preferences = null,}) {
  return _then(RemoteSongUnit(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,metadata: null == metadata ? _self.metadata : metadata // ignore: cast_nullable_to_non_nullable
as Metadata,sources: null == sources ? _self.sources : sources // ignore: cast_nullable_to_non_nullable
as SourceCollection,originUserId: null == originUserId ? _self.originUserId : originUserId // ignore: cast_nullable_to_non_nullable
as String,originServerUrl: null == originServerUrl ? _self.originServerUrl : originServerUrl // ignore: cast_nullable_to_non_nullable
as String,offlineSavePermitted: null == offlineSavePermitted ? _self.offlineSavePermitted : offlineSavePermitted // ignore: cast_nullable_to_non_nullable
as bool,tagIds: null == tagIds ? _self.tagIds : tagIds // ignore: cast_nullable_to_non_nullable
as List<String>,preferences: null == preferences ? _self.preferences : preferences // ignore: cast_nullable_to_non_nullable
as PlaybackPreferences,
  ));
}

}


/// Adds pattern-matching-related methods to [RemoteSongUnit].
extension RemoteSongUnitPatterns on RemoteSongUnit {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({required TResult orElse(),}){
final _that = this;
switch (_that) {
case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>(){
final _that = this;
switch (_that) {
case _:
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(){
final _that = this;
switch (_that) {
case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({required TResult orElse(),}) {final _that = this;
switch (_that) {
case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>() {final _that = this;
switch (_that) {
case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>() {final _that = this;
switch (_that) {
case _:
  return null;

}
}

}

// dart format on
