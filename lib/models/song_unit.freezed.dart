// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'song_unit.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$SongUnit {


/// Create a copy of SongUnit
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SongUnitCopyWith<SongUnit> get copyWith => _$SongUnitCopyWithImpl<SongUnit>(this as SongUnit, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as SongUnit;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SongUnit&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.metadata, _this.metadata) || other.metadata == _this.metadata)&&(identical(other.sources, _this.sources) || other.sources == _this.sources)&&const DeepCollectionEquality().equals(other.tagIds, _this.tagIds)&&(identical(other.preferences, _this.preferences) || other.preferences == _this.preferences)&&(identical(other.libraryLocationId, _this.libraryLocationId) || other.libraryLocationId == _this.libraryLocationId)&&(identical(other.isTemporary, _this.isTemporary) || other.isTemporary == _this.isTemporary)&&(identical(other.discoveredAt, _this.discoveredAt) || other.discoveredAt == _this.discoveredAt)&&(identical(other.originalFilePath, _this.originalFilePath) || other.originalFilePath == _this.originalFilePath));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as SongUnit;
  return Object.hash(runtimeType,_this.id,_this.metadata,_this.sources,const DeepCollectionEquality().hash(_this.tagIds),_this.preferences,_this.libraryLocationId,_this.isTemporary,_this.discoveredAt,_this.originalFilePath);
}

@override
String toString() {
  final _this = this as SongUnit;
  return 'SongUnit(id: ${_this.id}, metadata: ${_this.metadata}, sources: ${_this.sources}, tagIds: ${_this.tagIds}, preferences: ${_this.preferences}, libraryLocationId: ${_this.libraryLocationId}, isTemporary: ${_this.isTemporary}, discoveredAt: ${_this.discoveredAt}, originalFilePath: ${_this.originalFilePath})';
}


}

/// @nodoc
abstract mixin class $SongUnitCopyWith<$Res>  {
  factory $SongUnitCopyWith(SongUnit value, $Res Function(SongUnit) _then) = _$SongUnitCopyWithImpl;
@useResult
$Res call({
 String id, Metadata metadata, SourceCollection sources, List<String> tagIds, PlaybackPreferences preferences, String? libraryLocationId, bool isTemporary, DateTime? discoveredAt, String? originalFilePath
});


$MetadataCopyWith<$Res> get metadata;$SourceCollectionCopyWith<$Res> get sources;$PlaybackPreferencesCopyWith<$Res> get preferences;

}
/// @nodoc
class _$SongUnitCopyWithImpl<$Res>
    implements $SongUnitCopyWith<$Res> {
  _$SongUnitCopyWithImpl(this._self, this._then);

  final SongUnit _self;
  final $Res Function(SongUnit) _then;

/// Create a copy of SongUnit
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? metadata = null,Object? sources = null,Object? tagIds = null,Object? preferences = null,Object? libraryLocationId = freezed,Object? isTemporary = null,Object? discoveredAt = freezed,Object? originalFilePath = freezed,}) {
  return _then(SongUnit(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,metadata: null == metadata ? _self.metadata : metadata // ignore: cast_nullable_to_non_nullable
as Metadata,sources: null == sources ? _self.sources : sources // ignore: cast_nullable_to_non_nullable
as SourceCollection,tagIds: null == tagIds ? _self.tagIds : tagIds // ignore: cast_nullable_to_non_nullable
as List<String>,preferences: null == preferences ? _self.preferences : preferences // ignore: cast_nullable_to_non_nullable
as PlaybackPreferences,libraryLocationId: freezed == libraryLocationId ? _self.libraryLocationId : libraryLocationId // ignore: cast_nullable_to_non_nullable
as String?,isTemporary: null == isTemporary ? _self.isTemporary : isTemporary // ignore: cast_nullable_to_non_nullable
as bool,discoveredAt: freezed == discoveredAt ? _self.discoveredAt : discoveredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,originalFilePath: freezed == originalFilePath ? _self.originalFilePath : originalFilePath // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}
/// Create a copy of SongUnit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MetadataCopyWith<$Res> get metadata {
  
  return $MetadataCopyWith<$Res>(_self.metadata, (value) {
    return _then(_self.copyWith(metadata: value));
  });
}/// Create a copy of SongUnit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SourceCollectionCopyWith<$Res> get sources {
  
  return $SourceCollectionCopyWith<$Res>(_self.sources, (value) {
    return _then(_self.copyWith(sources: value));
  });
}/// Create a copy of SongUnit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaybackPreferencesCopyWith<$Res> get preferences {
  
  return $PlaybackPreferencesCopyWith<$Res>(_self.preferences, (value) {
    return _then(_self.copyWith(preferences: value));
  });
}
}


/// Adds pattern-matching-related methods to [SongUnit].
extension SongUnitPatterns on SongUnit {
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
