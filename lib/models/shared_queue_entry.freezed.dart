// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'shared_queue_entry.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$SharedQueueEntry {

 String get id; String get songUnitId; String get addedByUserId; String get addedByDeviceName; DateTime get addedAt; int get order; String? get originServerUrl;
/// Create a copy of SharedQueueEntry
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SharedQueueEntryCopyWith<SharedQueueEntry> get copyWith => _$SharedQueueEntryCopyWithImpl<SharedQueueEntry>(this as SharedQueueEntry, _$identity);

  /// Serializes this SharedQueueEntry to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as SharedQueueEntry;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SharedQueueEntry&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.songUnitId, _this.songUnitId) || other.songUnitId == _this.songUnitId)&&(identical(other.addedByUserId, _this.addedByUserId) || other.addedByUserId == _this.addedByUserId)&&(identical(other.addedByDeviceName, _this.addedByDeviceName) || other.addedByDeviceName == _this.addedByDeviceName)&&(identical(other.addedAt, _this.addedAt) || other.addedAt == _this.addedAt)&&(identical(other.order, _this.order) || other.order == _this.order)&&(identical(other.originServerUrl, _this.originServerUrl) || other.originServerUrl == _this.originServerUrl));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as SharedQueueEntry;
  return Object.hash(runtimeType,_this.id,_this.songUnitId,_this.addedByUserId,_this.addedByDeviceName,_this.addedAt,_this.order,_this.originServerUrl);
}

@override
String toString() {
  final _this = this as SharedQueueEntry;
  return 'SharedQueueEntry(id: ${_this.id}, songUnitId: ${_this.songUnitId}, addedByUserId: ${_this.addedByUserId}, addedByDeviceName: ${_this.addedByDeviceName}, addedAt: ${_this.addedAt}, order: ${_this.order}, originServerUrl: ${_this.originServerUrl})';
}


}

/// @nodoc
abstract mixin class $SharedQueueEntryCopyWith<$Res>  {
  factory $SharedQueueEntryCopyWith(SharedQueueEntry value, $Res Function(SharedQueueEntry) _then) = _$SharedQueueEntryCopyWithImpl;
@useResult
$Res call({
 String id, String songUnitId, String addedByUserId, String addedByDeviceName, DateTime addedAt, int order, String? originServerUrl
});




}
/// @nodoc
class _$SharedQueueEntryCopyWithImpl<$Res>
    implements $SharedQueueEntryCopyWith<$Res> {
  _$SharedQueueEntryCopyWithImpl(this._self, this._then);

  final SharedQueueEntry _self;
  final $Res Function(SharedQueueEntry) _then;

/// Create a copy of SharedQueueEntry
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? songUnitId = null,Object? addedByUserId = null,Object? addedByDeviceName = null,Object? addedAt = null,Object? order = null,Object? originServerUrl = freezed,}) {
  return _then(SharedQueueEntry(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,songUnitId: null == songUnitId ? _self.songUnitId : songUnitId // ignore: cast_nullable_to_non_nullable
as String,addedByUserId: null == addedByUserId ? _self.addedByUserId : addedByUserId // ignore: cast_nullable_to_non_nullable
as String,addedByDeviceName: null == addedByDeviceName ? _self.addedByDeviceName : addedByDeviceName // ignore: cast_nullable_to_non_nullable
as String,addedAt: null == addedAt ? _self.addedAt : addedAt // ignore: cast_nullable_to_non_nullable
as DateTime,order: null == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int,originServerUrl: freezed == originServerUrl ? _self.originServerUrl : originServerUrl // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [SharedQueueEntry].
extension SharedQueueEntryPatterns on SharedQueueEntry {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SharedQueueEntry value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SharedQueueEntry() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SharedQueueEntry value)  $default,){
final _that = this;
switch (_that) {
case _SharedQueueEntry():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SharedQueueEntry value)?  $default,){
final _that = this;
switch (_that) {
case _SharedQueueEntry() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String songUnitId,  String addedByUserId,  String addedByDeviceName,  DateTime addedAt,  int order,  String? originServerUrl)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SharedQueueEntry() when $default != null:
return $default(_that.id,_that.songUnitId,_that.addedByUserId,_that.addedByDeviceName,_that.addedAt,_that.order,_that.originServerUrl);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String songUnitId,  String addedByUserId,  String addedByDeviceName,  DateTime addedAt,  int order,  String? originServerUrl)  $default,) {final _that = this;
switch (_that) {
case _SharedQueueEntry():
return $default(_that.id,_that.songUnitId,_that.addedByUserId,_that.addedByDeviceName,_that.addedAt,_that.order,_that.originServerUrl);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String songUnitId,  String addedByUserId,  String addedByDeviceName,  DateTime addedAt,  int order,  String? originServerUrl)?  $default,) {final _that = this;
switch (_that) {
case _SharedQueueEntry() when $default != null:
return $default(_that.id,_that.songUnitId,_that.addedByUserId,_that.addedByDeviceName,_that.addedAt,_that.order,_that.originServerUrl);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _SharedQueueEntry implements SharedQueueEntry {
  const _SharedQueueEntry({required this.id, required this.songUnitId, required this.addedByUserId, required this.addedByDeviceName, required this.addedAt, required this.order, this.originServerUrl});
  factory _SharedQueueEntry.fromJson(Map<String, dynamic> json) => _$SharedQueueEntryFromJson(json);

@override final  String id;
@override final  String songUnitId;
@override final  String addedByUserId;
@override final  String addedByDeviceName;
@override final  DateTime addedAt;
@override final  int order;
@override final  String? originServerUrl;

/// Create a copy of SharedQueueEntry
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SharedQueueEntryCopyWith<_SharedQueueEntry> get copyWith => __$SharedQueueEntryCopyWithImpl<_SharedQueueEntry>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$SharedQueueEntryToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SharedQueueEntry&&(identical(other.id, id) || other.id == id)&&(identical(other.songUnitId, songUnitId) || other.songUnitId == songUnitId)&&(identical(other.addedByUserId, addedByUserId) || other.addedByUserId == addedByUserId)&&(identical(other.addedByDeviceName, addedByDeviceName) || other.addedByDeviceName == addedByDeviceName)&&(identical(other.addedAt, addedAt) || other.addedAt == addedAt)&&(identical(other.order, order) || other.order == order)&&(identical(other.originServerUrl, originServerUrl) || other.originServerUrl == originServerUrl));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,songUnitId,addedByUserId,addedByDeviceName,addedAt,order,originServerUrl);
}

@override
String toString() {
    return 'SharedQueueEntry(id: $id, songUnitId: $songUnitId, addedByUserId: $addedByUserId, addedByDeviceName: $addedByDeviceName, addedAt: $addedAt, order: $order, originServerUrl: $originServerUrl)';
}


}

/// @nodoc
abstract mixin class _$SharedQueueEntryCopyWith<$Res> implements $SharedQueueEntryCopyWith<$Res> {
  factory _$SharedQueueEntryCopyWith(_SharedQueueEntry value, $Res Function(_SharedQueueEntry) _then) = __$SharedQueueEntryCopyWithImpl;
@override @useResult
$Res call({
 String id, String songUnitId, String addedByUserId, String addedByDeviceName, DateTime addedAt, int order, String? originServerUrl
});




}
/// @nodoc
class __$SharedQueueEntryCopyWithImpl<$Res>
    implements _$SharedQueueEntryCopyWith<$Res> {
  __$SharedQueueEntryCopyWithImpl(this._self, this._then);

  final _SharedQueueEntry _self;
  final $Res Function(_SharedQueueEntry) _then;

/// Create a copy of SharedQueueEntry
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? songUnitId = null,Object? addedByUserId = null,Object? addedByDeviceName = null,Object? addedAt = null,Object? order = null,Object? originServerUrl = freezed,}) {
  return _then(_SharedQueueEntry(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,songUnitId: null == songUnitId ? _self.songUnitId : songUnitId // ignore: cast_nullable_to_non_nullable
as String,addedByUserId: null == addedByUserId ? _self.addedByUserId : addedByUserId // ignore: cast_nullable_to_non_nullable
as String,addedByDeviceName: null == addedByDeviceName ? _self.addedByDeviceName : addedByDeviceName // ignore: cast_nullable_to_non_nullable
as String,addedAt: null == addedAt ? _self.addedAt : addedAt // ignore: cast_nullable_to_non_nullable
as DateTime,order: null == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as int,originServerUrl: freezed == originServerUrl ? _self.originServerUrl : originServerUrl // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
