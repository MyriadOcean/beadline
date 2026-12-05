// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'source_collection.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$SourceCollection {

 List<DisplaySource> get displaySources; List<AudioSource> get audioSources; List<AccompanimentSource> get accompanimentSources; List<HoverSource> get hoverSources;
/// Create a copy of SourceCollection
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SourceCollectionCopyWith<SourceCollection> get copyWith => _$SourceCollectionCopyWithImpl<SourceCollection>(this as SourceCollection, _$identity);

  /// Serializes this SourceCollection to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as SourceCollection;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SourceCollection&&const DeepCollectionEquality().equals(other.displaySources, _this.displaySources)&&const DeepCollectionEquality().equals(other.audioSources, _this.audioSources)&&const DeepCollectionEquality().equals(other.accompanimentSources, _this.accompanimentSources)&&const DeepCollectionEquality().equals(other.hoverSources, _this.hoverSources));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as SourceCollection;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.displaySources),const DeepCollectionEquality().hash(_this.audioSources),const DeepCollectionEquality().hash(_this.accompanimentSources),const DeepCollectionEquality().hash(_this.hoverSources));
}

@override
String toString() {
  final _this = this as SourceCollection;
  return 'SourceCollection(displaySources: ${_this.displaySources}, audioSources: ${_this.audioSources}, accompanimentSources: ${_this.accompanimentSources}, hoverSources: ${_this.hoverSources})';
}


}

/// @nodoc
abstract mixin class $SourceCollectionCopyWith<$Res>  {
  factory $SourceCollectionCopyWith(SourceCollection value, $Res Function(SourceCollection) _then) = _$SourceCollectionCopyWithImpl;
@useResult
$Res call({
 List<DisplaySource> displaySources, List<AudioSource> audioSources, List<AccompanimentSource> accompanimentSources, List<HoverSource> hoverSources
});




}
/// @nodoc
class _$SourceCollectionCopyWithImpl<$Res>
    implements $SourceCollectionCopyWith<$Res> {
  _$SourceCollectionCopyWithImpl(this._self, this._then);

  final SourceCollection _self;
  final $Res Function(SourceCollection) _then;

/// Create a copy of SourceCollection
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? displaySources = null,Object? audioSources = null,Object? accompanimentSources = null,Object? hoverSources = null,}) {
  return _then(SourceCollection(
displaySources: null == displaySources ? _self.displaySources : displaySources // ignore: cast_nullable_to_non_nullable
as List<DisplaySource>,audioSources: null == audioSources ? _self.audioSources : audioSources // ignore: cast_nullable_to_non_nullable
as List<AudioSource>,accompanimentSources: null == accompanimentSources ? _self.accompanimentSources : accompanimentSources // ignore: cast_nullable_to_non_nullable
as List<AccompanimentSource>,hoverSources: null == hoverSources ? _self.hoverSources : hoverSources // ignore: cast_nullable_to_non_nullable
as List<HoverSource>,
  ));
}

}


/// Adds pattern-matching-related methods to [SourceCollection].
extension SourceCollectionPatterns on SourceCollection {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SourceCollection value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SourceCollection() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SourceCollection value)  $default,){
final _that = this;
switch (_that) {
case _SourceCollection():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SourceCollection value)?  $default,){
final _that = this;
switch (_that) {
case _SourceCollection() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<DisplaySource> displaySources,  List<AudioSource> audioSources,  List<AccompanimentSource> accompanimentSources,  List<HoverSource> hoverSources)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SourceCollection() when $default != null:
return $default(_that.displaySources,_that.audioSources,_that.accompanimentSources,_that.hoverSources);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<DisplaySource> displaySources,  List<AudioSource> audioSources,  List<AccompanimentSource> accompanimentSources,  List<HoverSource> hoverSources)  $default,) {final _that = this;
switch (_that) {
case _SourceCollection():
return $default(_that.displaySources,_that.audioSources,_that.accompanimentSources,_that.hoverSources);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<DisplaySource> displaySources,  List<AudioSource> audioSources,  List<AccompanimentSource> accompanimentSources,  List<HoverSource> hoverSources)?  $default,) {final _that = this;
switch (_that) {
case _SourceCollection() when $default != null:
return $default(_that.displaySources,_that.audioSources,_that.accompanimentSources,_that.hoverSources);case _:
  return null;

}
}

}

/// @nodoc

@JsonSerializable(explicitToJson: true)
class _SourceCollection extends SourceCollection {
  const _SourceCollection({ List<DisplaySource> displaySources = const [],  List<AudioSource> audioSources = const [],  List<AccompanimentSource> accompanimentSources = const [],  List<HoverSource> hoverSources = const []}): _displaySources = displaySources,_audioSources = audioSources,_accompanimentSources = accompanimentSources,_hoverSources = hoverSources,super._();
  factory _SourceCollection.fromJson(Map<String, dynamic> json) => _$SourceCollectionFromJson(json);

 final  List<DisplaySource> _displaySources;
@override@JsonKey() List<DisplaySource> get displaySources {
  if (_displaySources is EqualUnmodifiableListView) return _displaySources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_displaySources);
}

 final  List<AudioSource> _audioSources;
@override@JsonKey() List<AudioSource> get audioSources {
  if (_audioSources is EqualUnmodifiableListView) return _audioSources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_audioSources);
}

 final  List<AccompanimentSource> _accompanimentSources;
@override@JsonKey() List<AccompanimentSource> get accompanimentSources {
  if (_accompanimentSources is EqualUnmodifiableListView) return _accompanimentSources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_accompanimentSources);
}

 final  List<HoverSource> _hoverSources;
@override@JsonKey() List<HoverSource> get hoverSources {
  if (_hoverSources is EqualUnmodifiableListView) return _hoverSources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_hoverSources);
}


/// Create a copy of SourceCollection
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SourceCollectionCopyWith<_SourceCollection> get copyWith => __$SourceCollectionCopyWithImpl<_SourceCollection>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$SourceCollectionToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SourceCollection&&const DeepCollectionEquality().equals(other.displaySources, _displaySources)&&const DeepCollectionEquality().equals(other.audioSources, _audioSources)&&const DeepCollectionEquality().equals(other.accompanimentSources, _accompanimentSources)&&const DeepCollectionEquality().equals(other.hoverSources, _hoverSources));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_displaySources),const DeepCollectionEquality().hash(_audioSources),const DeepCollectionEquality().hash(_accompanimentSources),const DeepCollectionEquality().hash(_hoverSources));
}

@override
String toString() {
    return 'SourceCollection(displaySources: $displaySources, audioSources: $audioSources, accompanimentSources: $accompanimentSources, hoverSources: $hoverSources)';
}


}

/// @nodoc
abstract mixin class _$SourceCollectionCopyWith<$Res> implements $SourceCollectionCopyWith<$Res> {
  factory _$SourceCollectionCopyWith(_SourceCollection value, $Res Function(_SourceCollection) _then) = __$SourceCollectionCopyWithImpl;
@override @useResult
$Res call({
 List<DisplaySource> displaySources, List<AudioSource> audioSources, List<AccompanimentSource> accompanimentSources, List<HoverSource> hoverSources
});




}
/// @nodoc
class __$SourceCollectionCopyWithImpl<$Res>
    implements _$SourceCollectionCopyWith<$Res> {
  __$SourceCollectionCopyWithImpl(this._self, this._then);

  final _SourceCollection _self;
  final $Res Function(_SourceCollection) _then;

/// Create a copy of SourceCollection
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? displaySources = null,Object? audioSources = null,Object? accompanimentSources = null,Object? hoverSources = null,}) {
  return _then(_SourceCollection(
displaySources: null == displaySources ? _self._displaySources : displaySources // ignore: cast_nullable_to_non_nullable
as List<DisplaySource>,audioSources: null == audioSources ? _self._audioSources : audioSources // ignore: cast_nullable_to_non_nullable
as List<AudioSource>,accompanimentSources: null == accompanimentSources ? _self._accompanimentSources : accompanimentSources // ignore: cast_nullable_to_non_nullable
as List<AccompanimentSource>,hoverSources: null == hoverSources ? _self._hoverSources : hoverSources // ignore: cast_nullable_to_non_nullable
as List<HoverSource>,
  ));
}


}

// dart format on
