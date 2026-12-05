// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'entry_point_file.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$SourceReference {


/// Create a copy of SourceReference
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SourceReferenceCopyWith<SourceReference> get copyWith => _$SourceReferenceCopyWithImpl<SourceReference>(this as SourceReference, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as SourceReference;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SourceReference&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.sourceType, _this.sourceType) || other.sourceType == _this.sourceType)&&(identical(other.originType, _this.originType) || other.originType == _this.originType)&&(identical(other.path, _this.path) || other.path == _this.path)&&(identical(other.priority, _this.priority) || other.priority == _this.priority)&&const DeepCollectionEquality().equals(other.metadata, _this.metadata));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as SourceReference;
  return Object.hash(runtimeType,_this.id,_this.sourceType,_this.originType,_this.path,_this.priority,const DeepCollectionEquality().hash(_this.metadata));
}

@override
String toString() {
  final _this = this as SourceReference;
  return 'SourceReference(id: ${_this.id}, sourceType: ${_this.sourceType}, originType: ${_this.originType}, path: ${_this.path}, priority: ${_this.priority}, metadata: ${_this.metadata})';
}


}

/// @nodoc
abstract mixin class $SourceReferenceCopyWith<$Res>  {
  factory $SourceReferenceCopyWith(SourceReference value, $Res Function(SourceReference) _then) = _$SourceReferenceCopyWithImpl;
@useResult
$Res call({
 String id, String sourceType, String originType, String path, int priority, Map<String, dynamic> metadata
});




}
/// @nodoc
class _$SourceReferenceCopyWithImpl<$Res>
    implements $SourceReferenceCopyWith<$Res> {
  _$SourceReferenceCopyWithImpl(this._self, this._then);

  final SourceReference _self;
  final $Res Function(SourceReference) _then;

/// Create a copy of SourceReference
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? sourceType = null,Object? originType = null,Object? path = null,Object? priority = null,Object? metadata = null,}) {
  return _then(SourceReference(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,sourceType: null == sourceType ? _self.sourceType : sourceType // ignore: cast_nullable_to_non_nullable
as String,originType: null == originType ? _self.originType : originType // ignore: cast_nullable_to_non_nullable
as String,path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,priority: null == priority ? _self.priority : priority // ignore: cast_nullable_to_non_nullable
as int,metadata: null == metadata ? _self.metadata : metadata // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>,
  ));
}

}


/// Adds pattern-matching-related methods to [SourceReference].
extension SourceReferencePatterns on SourceReference {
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


/// @nodoc
mixin _$EntryPointFile {


/// Create a copy of EntryPointFile
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EntryPointFileCopyWith<EntryPointFile> get copyWith => _$EntryPointFileCopyWithImpl<EntryPointFile>(this as EntryPointFile, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as EntryPointFile;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EntryPointFile&&(identical(other.version, _this.version) || other.version == _this.version)&&(identical(other.songUnitId, _this.songUnitId) || other.songUnitId == _this.songUnitId)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.metadata, _this.metadata) || other.metadata == _this.metadata)&&const DeepCollectionEquality().equals(other.sources, _this.sources)&&const DeepCollectionEquality().equals(other.tagIds, _this.tagIds)&&const DeepCollectionEquality().equals(other.tagNames, _this.tagNames)&&(identical(other.playbackPreferences, _this.playbackPreferences) || other.playbackPreferences == _this.playbackPreferences)&&(identical(other.createdAt, _this.createdAt) || other.createdAt == _this.createdAt)&&(identical(other.modifiedAt, _this.modifiedAt) || other.modifiedAt == _this.modifiedAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as EntryPointFile;
  return Object.hash(runtimeType,_this.version,_this.songUnitId,_this.name,_this.metadata,const DeepCollectionEquality().hash(_this.sources),const DeepCollectionEquality().hash(_this.tagIds),const DeepCollectionEquality().hash(_this.tagNames),_this.playbackPreferences,_this.createdAt,_this.modifiedAt);
}

@override
String toString() {
  final _this = this as EntryPointFile;
  return 'EntryPointFile(version: ${_this.version}, songUnitId: ${_this.songUnitId}, name: ${_this.name}, metadata: ${_this.metadata}, sources: ${_this.sources}, tagIds: ${_this.tagIds}, tagNames: ${_this.tagNames}, playbackPreferences: ${_this.playbackPreferences}, createdAt: ${_this.createdAt}, modifiedAt: ${_this.modifiedAt})';
}


}

/// @nodoc
abstract mixin class $EntryPointFileCopyWith<$Res>  {
  factory $EntryPointFileCopyWith(EntryPointFile value, $Res Function(EntryPointFile) _then) = _$EntryPointFileCopyWithImpl;
@useResult
$Res call({
 int version, String songUnitId, String name, Metadata metadata, List<SourceReference> sources, List<String> tagIds, List<String> tagNames, PlaybackPreferences? playbackPreferences, DateTime createdAt, DateTime modifiedAt
});


$MetadataCopyWith<$Res> get metadata;$PlaybackPreferencesCopyWith<$Res>? get playbackPreferences;

}
/// @nodoc
class _$EntryPointFileCopyWithImpl<$Res>
    implements $EntryPointFileCopyWith<$Res> {
  _$EntryPointFileCopyWithImpl(this._self, this._then);

  final EntryPointFile _self;
  final $Res Function(EntryPointFile) _then;

/// Create a copy of EntryPointFile
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? version = null,Object? songUnitId = null,Object? name = null,Object? metadata = null,Object? sources = null,Object? tagIds = null,Object? tagNames = null,Object? playbackPreferences = freezed,Object? createdAt = null,Object? modifiedAt = null,}) {
  return _then(EntryPointFile(
version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as int,songUnitId: null == songUnitId ? _self.songUnitId : songUnitId // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,metadata: null == metadata ? _self.metadata : metadata // ignore: cast_nullable_to_non_nullable
as Metadata,sources: null == sources ? _self.sources : sources // ignore: cast_nullable_to_non_nullable
as List<SourceReference>,tagIds: null == tagIds ? _self.tagIds : tagIds // ignore: cast_nullable_to_non_nullable
as List<String>,tagNames: null == tagNames ? _self.tagNames : tagNames // ignore: cast_nullable_to_non_nullable
as List<String>,playbackPreferences: freezed == playbackPreferences ? _self.playbackPreferences : playbackPreferences // ignore: cast_nullable_to_non_nullable
as PlaybackPreferences?,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,modifiedAt: null == modifiedAt ? _self.modifiedAt : modifiedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}
/// Create a copy of EntryPointFile
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MetadataCopyWith<$Res> get metadata {
  
  return $MetadataCopyWith<$Res>(_self.metadata, (value) {
    return _then(_self.copyWith(metadata: value));
  });
}/// Create a copy of EntryPointFile
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaybackPreferencesCopyWith<$Res>? get playbackPreferences {
    if (_self.playbackPreferences == null) {
    return null;
  }

  return $PlaybackPreferencesCopyWith<$Res>(_self.playbackPreferences!, (value) {
    return _then(_self.copyWith(playbackPreferences: value));
  });
}
}


/// Adds pattern-matching-related methods to [EntryPointFile].
extension EntryPointFilePatterns on EntryPointFile {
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
