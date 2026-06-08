// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'tag.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$Tag {

 String get id; String get name; TagType get type; String? get parentId; List<String> get aliasNames; bool get includeChildren; PlaylistMetadata? get playlistMetadata; bool get isGroup;
/// Create a copy of Tag
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TagCopyWith<Tag> get copyWith => _$TagCopyWithImpl<Tag>(this as Tag, _$identity);

  /// Serializes this Tag to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Tag&&(identical(other.id, id) || other.id == id)&&(identical(other.name, name) || other.name == name)&&(identical(other.type, type) || other.type == type)&&(identical(other.parentId, parentId) || other.parentId == parentId)&&const DeepCollectionEquality().equals(other.aliasNames, aliasNames)&&(identical(other.includeChildren, includeChildren) || other.includeChildren == includeChildren)&&(identical(other.playlistMetadata, playlistMetadata) || other.playlistMetadata == playlistMetadata)&&(identical(other.isGroup, isGroup) || other.isGroup == isGroup));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,id,name,type,parentId,const DeepCollectionEquality().hash(aliasNames),includeChildren,playlistMetadata,isGroup);

@override
String toString() {
  return 'Tag(id: $id, name: $name, type: $type, parentId: $parentId, aliasNames: $aliasNames, includeChildren: $includeChildren, playlistMetadata: $playlistMetadata, isGroup: $isGroup)';
}


}

/// @nodoc
abstract mixin class $TagCopyWith<$Res>  {
  factory $TagCopyWith(Tag value, $Res Function(Tag) _then) = _$TagCopyWithImpl;
@useResult
$Res call({
 String id, String name, TagType type, String? parentId, List<String> aliasNames, bool includeChildren, PlaylistMetadata? playlistMetadata, bool isGroup
});


$PlaylistMetadataCopyWith<$Res>? get playlistMetadata;

}
/// @nodoc
class _$TagCopyWithImpl<$Res>
    implements $TagCopyWith<$Res> {
  _$TagCopyWithImpl(this._self, this._then);

  final Tag _self;
  final $Res Function(Tag) _then;

/// Create a copy of Tag
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? name = null,Object? type = null,Object? parentId = freezed,Object? aliasNames = null,Object? includeChildren = null,Object? playlistMetadata = freezed,Object? isGroup = null,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as TagType,parentId: freezed == parentId ? _self.parentId : parentId // ignore: cast_nullable_to_non_nullable
as String?,aliasNames: null == aliasNames ? _self.aliasNames : aliasNames // ignore: cast_nullable_to_non_nullable
as List<String>,includeChildren: null == includeChildren ? _self.includeChildren : includeChildren // ignore: cast_nullable_to_non_nullable
as bool,playlistMetadata: freezed == playlistMetadata ? _self.playlistMetadata : playlistMetadata // ignore: cast_nullable_to_non_nullable
as PlaylistMetadata?,isGroup: null == isGroup ? _self.isGroup : isGroup // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of Tag
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaylistMetadataCopyWith<$Res>? get playlistMetadata {
    if (_self.playlistMetadata == null) {
    return null;
  }

  return $PlaylistMetadataCopyWith<$Res>(_self.playlistMetadata!, (value) {
    return _then(_self.copyWith(playlistMetadata: value));
  });
}
}


/// Adds pattern-matching-related methods to [Tag].
extension TagPatterns on Tag {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Tag value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Tag() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Tag value)  $default,){
final _that = this;
switch (_that) {
case _Tag():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Tag value)?  $default,){
final _that = this;
switch (_that) {
case _Tag() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String name,  TagType type,  String? parentId,  List<String> aliasNames,  bool includeChildren,  PlaylistMetadata? playlistMetadata,  bool isGroup)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Tag() when $default != null:
return $default(_that.id,_that.name,_that.type,_that.parentId,_that.aliasNames,_that.includeChildren,_that.playlistMetadata,_that.isGroup);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String name,  TagType type,  String? parentId,  List<String> aliasNames,  bool includeChildren,  PlaylistMetadata? playlistMetadata,  bool isGroup)  $default,) {final _that = this;
switch (_that) {
case _Tag():
return $default(_that.id,_that.name,_that.type,_that.parentId,_that.aliasNames,_that.includeChildren,_that.playlistMetadata,_that.isGroup);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String name,  TagType type,  String? parentId,  List<String> aliasNames,  bool includeChildren,  PlaylistMetadata? playlistMetadata,  bool isGroup)?  $default,) {final _that = this;
switch (_that) {
case _Tag() when $default != null:
return $default(_that.id,_that.name,_that.type,_that.parentId,_that.aliasNames,_that.includeChildren,_that.playlistMetadata,_that.isGroup);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _Tag extends Tag {
  const _Tag({required this.id, required this.name, this.type = TagType.builtIn, this.parentId, final  List<String> aliasNames = const [], this.includeChildren = true, this.playlistMetadata, this.isGroup = false}): _aliasNames = aliasNames,super._();
  factory _Tag.fromJson(Map<String, dynamic> json) => _$TagFromJson(json);

@override final  String id;
@override final  String name;
@override@JsonKey() final  TagType type;
@override final  String? parentId;
 final  List<String> _aliasNames;
@override@JsonKey() List<String> get aliasNames {
  if (_aliasNames is EqualUnmodifiableListView) return _aliasNames;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_aliasNames);
}

@override@JsonKey() final  bool includeChildren;
@override final  PlaylistMetadata? playlistMetadata;
@override@JsonKey() final  bool isGroup;

/// Create a copy of Tag
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TagCopyWith<_Tag> get copyWith => __$TagCopyWithImpl<_Tag>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$TagToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _Tag&&(identical(other.id, id) || other.id == id)&&(identical(other.name, name) || other.name == name)&&(identical(other.type, type) || other.type == type)&&(identical(other.parentId, parentId) || other.parentId == parentId)&&const DeepCollectionEquality().equals(other._aliasNames, _aliasNames)&&(identical(other.includeChildren, includeChildren) || other.includeChildren == includeChildren)&&(identical(other.playlistMetadata, playlistMetadata) || other.playlistMetadata == playlistMetadata)&&(identical(other.isGroup, isGroup) || other.isGroup == isGroup));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,id,name,type,parentId,const DeepCollectionEquality().hash(_aliasNames),includeChildren,playlistMetadata,isGroup);

@override
String toString() {
  return 'Tag(id: $id, name: $name, type: $type, parentId: $parentId, aliasNames: $aliasNames, includeChildren: $includeChildren, playlistMetadata: $playlistMetadata, isGroup: $isGroup)';
}


}

/// @nodoc
abstract mixin class _$TagCopyWith<$Res> implements $TagCopyWith<$Res> {
  factory _$TagCopyWith(_Tag value, $Res Function(_Tag) _then) = __$TagCopyWithImpl;
@override @useResult
$Res call({
 String id, String name, TagType type, String? parentId, List<String> aliasNames, bool includeChildren, PlaylistMetadata? playlistMetadata, bool isGroup
});


@override $PlaylistMetadataCopyWith<$Res>? get playlistMetadata;

}
/// @nodoc
class __$TagCopyWithImpl<$Res>
    implements _$TagCopyWith<$Res> {
  __$TagCopyWithImpl(this._self, this._then);

  final _Tag _self;
  final $Res Function(_Tag) _then;

/// Create a copy of Tag
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? name = null,Object? type = null,Object? parentId = freezed,Object? aliasNames = null,Object? includeChildren = null,Object? playlistMetadata = freezed,Object? isGroup = null,}) {
  return _then(_Tag(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as TagType,parentId: freezed == parentId ? _self.parentId : parentId // ignore: cast_nullable_to_non_nullable
as String?,aliasNames: null == aliasNames ? _self._aliasNames : aliasNames // ignore: cast_nullable_to_non_nullable
as List<String>,includeChildren: null == includeChildren ? _self.includeChildren : includeChildren // ignore: cast_nullable_to_non_nullable
as bool,playlistMetadata: freezed == playlistMetadata ? _self.playlistMetadata : playlistMetadata // ignore: cast_nullable_to_non_nullable
as PlaylistMetadata?,isGroup: null == isGroup ? _self.isGroup : isGroup // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of Tag
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaylistMetadataCopyWith<$Res>? get playlistMetadata {
    if (_self.playlistMetadata == null) {
    return null;
  }

  return $PlaylistMetadataCopyWith<$Res>(_self.playlistMetadata!, (value) {
    return _then(_self.copyWith(playlistMetadata: value));
  });
}
}

// dart format on
