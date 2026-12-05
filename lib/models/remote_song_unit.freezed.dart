// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'remote_song_unit.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$RemoteSongUnit {


/// Create a copy of RemoteSongUnit
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteSongUnitCopyWith<RemoteSongUnit> get copyWith => _$RemoteSongUnitCopyWithImpl<RemoteSongUnit>(this as RemoteSongUnit, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as RemoteSongUnit;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSongUnit&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.metadata, _this.metadata) || other.metadata == _this.metadata)&&(identical(other.sources, _this.sources) || other.sources == _this.sources)&&(identical(other.originUserId, _this.originUserId) || other.originUserId == _this.originUserId)&&(identical(other.originServerUrl, _this.originServerUrl) || other.originServerUrl == _this.originServerUrl)&&(identical(other.offlineSavePermitted, _this.offlineSavePermitted) || other.offlineSavePermitted == _this.offlineSavePermitted)&&const DeepCollectionEquality().equals(other.tagIds, _this.tagIds)&&(identical(other.preferences, _this.preferences) || other.preferences == _this.preferences));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as RemoteSongUnit;
  return Object.hash(runtimeType,_this.id,_this.metadata,_this.sources,_this.originUserId,_this.originServerUrl,_this.offlineSavePermitted,const DeepCollectionEquality().hash(_this.tagIds),_this.preferences);
}

@override
String toString() {
  final _this = this as RemoteSongUnit;
  return 'RemoteSongUnit(id: ${_this.id}, metadata: ${_this.metadata}, sources: ${_this.sources}, originUserId: ${_this.originUserId}, originServerUrl: ${_this.originServerUrl}, offlineSavePermitted: ${_this.offlineSavePermitted}, tagIds: ${_this.tagIds}, preferences: ${_this.preferences})';
}


}

/// @nodoc
abstract mixin class $RemoteSongUnitCopyWith<$Res>  {
  factory $RemoteSongUnitCopyWith(RemoteSongUnit value, $Res Function(RemoteSongUnit) _then) = _$RemoteSongUnitCopyWithImpl;
@useResult
$Res call({
 String id, Metadata metadata, SourceCollection sources, String originUserId, String originServerUrl, bool offlineSavePermitted, List<String> tagIds, PlaybackPreferences preferences
});


$MetadataCopyWith<$Res> get metadata;$SourceCollectionCopyWith<$Res> get sources;$PlaybackPreferencesCopyWith<$Res> get preferences;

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
/// Create a copy of RemoteSongUnit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MetadataCopyWith<$Res> get metadata {
  
  return $MetadataCopyWith<$Res>(_self.metadata, (value) {
    return _then(_self.copyWith(metadata: value));
  });
}/// Create a copy of RemoteSongUnit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SourceCollectionCopyWith<$Res> get sources {
  
  return $SourceCollectionCopyWith<$Res>(_self.sources, (value) {
    return _then(_self.copyWith(sources: value));
  });
}/// Create a copy of RemoteSongUnit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaybackPreferencesCopyWith<$Res> get preferences {
  
  return $PlaybackPreferencesCopyWith<$Res>(_self.preferences, (value) {
    return _then(_self.copyWith(preferences: value));
  });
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
