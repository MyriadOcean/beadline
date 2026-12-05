// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'playlist_metadata.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$PlaylistItem {

 String get id; PlaylistItemType get type; String get targetId; int get order; bool get inheritLock;
/// Create a copy of PlaylistItem
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlaylistItemCopyWith<PlaylistItem> get copyWith => _$PlaylistItemCopyWithImpl<PlaylistItem>(this as PlaylistItem, _$identity);

  /// Serializes this PlaylistItem to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as PlaylistItem;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PlaylistItem&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.type, _this.type) || other.type == _this.type)&&(identical(other.targetId, _this.targetId) || other.targetId == _this.targetId)&&(identical(other.order, _this.order) || other.order == _this.order)&&(identical(other.inheritLock, _this.inheritLock) || other.inheritLock == _this.inheritLock));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as PlaylistItem;
  return Object.hash(runtimeType,_this.id,_this.type,_this.targetId,_this.order,_this.inheritLock);
}

@override
String toString() {
  final _this = this as PlaylistItem;
  return 'PlaylistItem(id: ${_this.id}, type: ${_this.type}, targetId: ${_this.targetId}, order: ${_this.order}, inheritLock: ${_this.inheritLock})';
}


}

/// @nodoc
abstract mixin class $PlaylistItemCopyWith<$Res>  {
  factory $PlaylistItemCopyWith(PlaylistItem value, $Res Function(PlaylistItem) _then) = _$PlaylistItemCopyWithImpl;
@useResult
$Res call({
 String id, PlaylistItemType type, String targetId, int order, bool inheritLock
});




}
/// @nodoc
class _$PlaylistItemCopyWithImpl<$Res>
    implements $PlaylistItemCopyWith<$Res> {
  _$PlaylistItemCopyWithImpl(this._self, this._then);

  final PlaylistItem _self;
  final $Res Function(PlaylistItem) _then;

/// Create a copy of PlaylistItem
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? type = null,Object? targetId = null,Object? order = null,Object? inheritLock = null,}) {
  return _then(PlaylistItem(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as PlaylistItemType,targetId: null == targetId ? _self.targetId : targetId // ignore: cast_nullable_to_non_nullable
as String,order: null == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int,inheritLock: null == inheritLock ? _self.inheritLock : inheritLock // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [PlaylistItem].
extension PlaylistItemPatterns on PlaylistItem {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PlaylistItem value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PlaylistItem() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PlaylistItem value)  $default,){
final _that = this;
switch (_that) {
case _PlaylistItem():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PlaylistItem value)?  $default,){
final _that = this;
switch (_that) {
case _PlaylistItem() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  PlaylistItemType type,  String targetId,  int order,  bool inheritLock)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PlaylistItem() when $default != null:
return $default(_that.id,_that.type,_that.targetId,_that.order,_that.inheritLock);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  PlaylistItemType type,  String targetId,  int order,  bool inheritLock)  $default,) {final _that = this;
switch (_that) {
case _PlaylistItem():
return $default(_that.id,_that.type,_that.targetId,_that.order,_that.inheritLock);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  PlaylistItemType type,  String targetId,  int order,  bool inheritLock)?  $default,) {final _that = this;
switch (_that) {
case _PlaylistItem() when $default != null:
return $default(_that.id,_that.type,_that.targetId,_that.order,_that.inheritLock);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _PlaylistItem implements PlaylistItem {
  const _PlaylistItem({required this.id, required this.type, required this.targetId, required this.order, this.inheritLock = true});
  factory _PlaylistItem.fromJson(Map<String, dynamic> json) => _$PlaylistItemFromJson(json);

@override final  String id;
@override final  PlaylistItemType type;
@override final  String targetId;
@override final  int order;
@override@JsonKey() final  bool inheritLock;

/// Create a copy of PlaylistItem
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlaylistItemCopyWith<_PlaylistItem> get copyWith => __$PlaylistItemCopyWithImpl<_PlaylistItem>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$PlaylistItemToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _PlaylistItem&&(identical(other.id, id) || other.id == id)&&(identical(other.type, type) || other.type == type)&&(identical(other.targetId, targetId) || other.targetId == targetId)&&(identical(other.order, order) || other.order == order)&&(identical(other.inheritLock, inheritLock) || other.inheritLock == inheritLock));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,type,targetId,order,inheritLock);
}

@override
String toString() {
    return 'PlaylistItem(id: $id, type: $type, targetId: $targetId, order: $order, inheritLock: $inheritLock)';
}


}

/// @nodoc
abstract mixin class _$PlaylistItemCopyWith<$Res> implements $PlaylistItemCopyWith<$Res> {
  factory _$PlaylistItemCopyWith(_PlaylistItem value, $Res Function(_PlaylistItem) _then) = __$PlaylistItemCopyWithImpl;
@override @useResult
$Res call({
 String id, PlaylistItemType type, String targetId, int order, bool inheritLock
});




}
/// @nodoc
class __$PlaylistItemCopyWithImpl<$Res>
    implements _$PlaylistItemCopyWith<$Res> {
  __$PlaylistItemCopyWithImpl(this._self, this._then);

  final _PlaylistItem _self;
  final $Res Function(_PlaylistItem) _then;

/// Create a copy of PlaylistItem
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? type = null,Object? targetId = null,Object? order = null,Object? inheritLock = null,}) {
  return _then(_PlaylistItem(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as PlaylistItemType,targetId: null == targetId ? _self.targetId : targetId // ignore: cast_nullable_to_non_nullable
as String,order: null == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int,inheritLock: null == inheritLock ? _self.inheritLock : inheritLock // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}


/// @nodoc
mixin _$PlaylistMetadata {

 bool get isLocked; int get displayOrder; List<PlaylistItem> get items; DateTime get createdAt; DateTime get updatedAt; int get currentIndex; int get playbackPositionMs; bool get wasPlaying; bool get removeAfterPlay; bool get isQueue;
/// Create a copy of PlaylistMetadata
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlaylistMetadataCopyWith<PlaylistMetadata> get copyWith => _$PlaylistMetadataCopyWithImpl<PlaylistMetadata>(this as PlaylistMetadata, _$identity);

  /// Serializes this PlaylistMetadata to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as PlaylistMetadata;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PlaylistMetadata&&(identical(other.isLocked, _this.isLocked) || other.isLocked == _this.isLocked)&&(identical(other.displayOrder, _this.displayOrder) || other.displayOrder == _this.displayOrder)&&const DeepCollectionEquality().equals(other.items, _this.items)&&(identical(other.createdAt, _this.createdAt) || other.createdAt == _this.createdAt)&&(identical(other.updatedAt, _this.updatedAt) || other.updatedAt == _this.updatedAt)&&(identical(other.currentIndex, _this.currentIndex) || other.currentIndex == _this.currentIndex)&&(identical(other.playbackPositionMs, _this.playbackPositionMs) || other.playbackPositionMs == _this.playbackPositionMs)&&(identical(other.wasPlaying, _this.wasPlaying) || other.wasPlaying == _this.wasPlaying)&&(identical(other.removeAfterPlay, _this.removeAfterPlay) || other.removeAfterPlay == _this.removeAfterPlay)&&(identical(other.isQueue, _this.isQueue) || other.isQueue == _this.isQueue));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as PlaylistMetadata;
  return Object.hash(runtimeType,_this.isLocked,_this.displayOrder,const DeepCollectionEquality().hash(_this.items),_this.createdAt,_this.updatedAt,_this.currentIndex,_this.playbackPositionMs,_this.wasPlaying,_this.removeAfterPlay,_this.isQueue);
}

@override
String toString() {
  final _this = this as PlaylistMetadata;
  return 'PlaylistMetadata(isLocked: ${_this.isLocked}, displayOrder: ${_this.displayOrder}, items: ${_this.items}, createdAt: ${_this.createdAt}, updatedAt: ${_this.updatedAt}, currentIndex: ${_this.currentIndex}, playbackPositionMs: ${_this.playbackPositionMs}, wasPlaying: ${_this.wasPlaying}, removeAfterPlay: ${_this.removeAfterPlay}, isQueue: ${_this.isQueue})';
}


}

/// @nodoc
abstract mixin class $PlaylistMetadataCopyWith<$Res>  {
  factory $PlaylistMetadataCopyWith(PlaylistMetadata value, $Res Function(PlaylistMetadata) _then) = _$PlaylistMetadataCopyWithImpl;
@useResult
$Res call({
 bool isLocked, int displayOrder, List<PlaylistItem> items, DateTime createdAt, DateTime updatedAt, int currentIndex, int playbackPositionMs, bool wasPlaying, bool removeAfterPlay, bool isQueue
});




}
/// @nodoc
class _$PlaylistMetadataCopyWithImpl<$Res>
    implements $PlaylistMetadataCopyWith<$Res> {
  _$PlaylistMetadataCopyWithImpl(this._self, this._then);

  final PlaylistMetadata _self;
  final $Res Function(PlaylistMetadata) _then;

/// Create a copy of PlaylistMetadata
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? isLocked = null,Object? displayOrder = null,Object? items = null,Object? createdAt = null,Object? updatedAt = null,Object? currentIndex = null,Object? playbackPositionMs = null,Object? wasPlaying = null,Object? removeAfterPlay = null,Object? isQueue = null,}) {
  return _then(PlaylistMetadata(
isLocked: null == isLocked ? _self.isLocked : isLocked // ignore: cast_nullable_to_non_nullable
as bool,displayOrder: null == displayOrder ? _self.displayOrder : displayOrder // ignore: cast_nullable_to_non_nullable
as int,items: null == items ? _self.items : items // ignore: cast_nullable_to_non_nullable
as List<PlaylistItem>,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,updatedAt: null == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime,currentIndex: null == currentIndex ? _self.currentIndex : currentIndex // ignore: cast_nullable_to_non_nullable
as int,playbackPositionMs: null == playbackPositionMs ? _self.playbackPositionMs : playbackPositionMs // ignore: cast_nullable_to_non_nullable
as int,wasPlaying: null == wasPlaying ? _self.wasPlaying : wasPlaying // ignore: cast_nullable_to_non_nullable
as bool,removeAfterPlay: null == removeAfterPlay ? _self.removeAfterPlay : removeAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,isQueue: null == isQueue ? _self.isQueue : isQueue // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [PlaylistMetadata].
extension PlaylistMetadataPatterns on PlaylistMetadata {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PlaylistMetadata value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PlaylistMetadata() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PlaylistMetadata value)  $default,){
final _that = this;
switch (_that) {
case _PlaylistMetadata():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PlaylistMetadata value)?  $default,){
final _that = this;
switch (_that) {
case _PlaylistMetadata() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool isLocked,  int displayOrder,  List<PlaylistItem> items,  DateTime createdAt,  DateTime updatedAt,  int currentIndex,  int playbackPositionMs,  bool wasPlaying,  bool removeAfterPlay,  bool isQueue)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PlaylistMetadata() when $default != null:
return $default(_that.isLocked,_that.displayOrder,_that.items,_that.createdAt,_that.updatedAt,_that.currentIndex,_that.playbackPositionMs,_that.wasPlaying,_that.removeAfterPlay,_that.isQueue);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool isLocked,  int displayOrder,  List<PlaylistItem> items,  DateTime createdAt,  DateTime updatedAt,  int currentIndex,  int playbackPositionMs,  bool wasPlaying,  bool removeAfterPlay,  bool isQueue)  $default,) {final _that = this;
switch (_that) {
case _PlaylistMetadata():
return $default(_that.isLocked,_that.displayOrder,_that.items,_that.createdAt,_that.updatedAt,_that.currentIndex,_that.playbackPositionMs,_that.wasPlaying,_that.removeAfterPlay,_that.isQueue);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool isLocked,  int displayOrder,  List<PlaylistItem> items,  DateTime createdAt,  DateTime updatedAt,  int currentIndex,  int playbackPositionMs,  bool wasPlaying,  bool removeAfterPlay,  bool isQueue)?  $default,) {final _that = this;
switch (_that) {
case _PlaylistMetadata() when $default != null:
return $default(_that.isLocked,_that.displayOrder,_that.items,_that.createdAt,_that.updatedAt,_that.currentIndex,_that.playbackPositionMs,_that.wasPlaying,_that.removeAfterPlay,_that.isQueue);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _PlaylistMetadata extends PlaylistMetadata {
  const _PlaylistMetadata({required this.isLocked, required this.displayOrder, required  List<PlaylistItem> items, required this.createdAt, required this.updatedAt, this.currentIndex = -1, this.playbackPositionMs = 0, this.wasPlaying = false, this.removeAfterPlay = false, this.isQueue = false}): _items = items,super._();
  factory _PlaylistMetadata.fromJson(Map<String, dynamic> json) => _$PlaylistMetadataFromJson(json);

@override final  bool isLocked;
@override final  int displayOrder;
 final  List<PlaylistItem> _items;
@override List<PlaylistItem> get items {
  if (_items is EqualUnmodifiableListView) return _items;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_items);
}

@override final  DateTime createdAt;
@override final  DateTime updatedAt;
@override@JsonKey() final  int currentIndex;
@override@JsonKey() final  int playbackPositionMs;
@override@JsonKey() final  bool wasPlaying;
@override@JsonKey() final  bool removeAfterPlay;
@override@JsonKey() final  bool isQueue;

/// Create a copy of PlaylistMetadata
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PlaylistMetadataCopyWith<_PlaylistMetadata> get copyWith => __$PlaylistMetadataCopyWithImpl<_PlaylistMetadata>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$PlaylistMetadataToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _PlaylistMetadata&&(identical(other.isLocked, isLocked) || other.isLocked == isLocked)&&(identical(other.displayOrder, displayOrder) || other.displayOrder == displayOrder)&&const DeepCollectionEquality().equals(other.items, _items)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.updatedAt, updatedAt) || other.updatedAt == updatedAt)&&(identical(other.currentIndex, currentIndex) || other.currentIndex == currentIndex)&&(identical(other.playbackPositionMs, playbackPositionMs) || other.playbackPositionMs == playbackPositionMs)&&(identical(other.wasPlaying, wasPlaying) || other.wasPlaying == wasPlaying)&&(identical(other.removeAfterPlay, removeAfterPlay) || other.removeAfterPlay == removeAfterPlay)&&(identical(other.isQueue, isQueue) || other.isQueue == isQueue));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,isLocked,displayOrder,const DeepCollectionEquality().hash(_items),createdAt,updatedAt,currentIndex,playbackPositionMs,wasPlaying,removeAfterPlay,isQueue);
}

@override
String toString() {
    return 'PlaylistMetadata(isLocked: $isLocked, displayOrder: $displayOrder, items: $items, createdAt: $createdAt, updatedAt: $updatedAt, currentIndex: $currentIndex, playbackPositionMs: $playbackPositionMs, wasPlaying: $wasPlaying, removeAfterPlay: $removeAfterPlay, isQueue: $isQueue)';
}


}

/// @nodoc
abstract mixin class _$PlaylistMetadataCopyWith<$Res> implements $PlaylistMetadataCopyWith<$Res> {
  factory _$PlaylistMetadataCopyWith(_PlaylistMetadata value, $Res Function(_PlaylistMetadata) _then) = __$PlaylistMetadataCopyWithImpl;
@override @useResult
$Res call({
 bool isLocked, int displayOrder, List<PlaylistItem> items, DateTime createdAt, DateTime updatedAt, int currentIndex, int playbackPositionMs, bool wasPlaying, bool removeAfterPlay, bool isQueue
});




}
/// @nodoc
class __$PlaylistMetadataCopyWithImpl<$Res>
    implements _$PlaylistMetadataCopyWith<$Res> {
  __$PlaylistMetadataCopyWithImpl(this._self, this._then);

  final _PlaylistMetadata _self;
  final $Res Function(_PlaylistMetadata) _then;

/// Create a copy of PlaylistMetadata
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? isLocked = null,Object? displayOrder = null,Object? items = null,Object? createdAt = null,Object? updatedAt = null,Object? currentIndex = null,Object? playbackPositionMs = null,Object? wasPlaying = null,Object? removeAfterPlay = null,Object? isQueue = null,}) {
  return _then(_PlaylistMetadata(
isLocked: null == isLocked ? _self.isLocked : isLocked // ignore: cast_nullable_to_non_nullable
as bool,displayOrder: null == displayOrder ? _self.displayOrder : displayOrder // ignore: cast_nullable_to_non_nullable
as int,items: null == items ? _self._items : items // ignore: cast_nullable_to_non_nullable
as List<PlaylistItem>,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,updatedAt: null == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime,currentIndex: null == currentIndex ? _self.currentIndex : currentIndex // ignore: cast_nullable_to_non_nullable
as int,playbackPositionMs: null == playbackPositionMs ? _self.playbackPositionMs : playbackPositionMs // ignore: cast_nullable_to_non_nullable
as int,wasPlaying: null == wasPlaying ? _self.wasPlaying : wasPlaying // ignore: cast_nullable_to_non_nullable
as bool,removeAfterPlay: null == removeAfterPlay ? _self.removeAfterPlay : removeAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,isQueue: null == isQueue ? _self.isQueue : isQueue // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
