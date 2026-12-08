// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'song_unit_editor_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SongUnitEditorState {

 String get name; String get album; String get time; List<String> get artistValues; String? get thumbnailPath; Map<String, String> get availableThumbnails; Map<String, String> get thumbnailToSourceId; bool get isExtractingThumbnails; List<SourceWithValidation> get displaySources; List<SourceWithValidation> get audioSources; List<SourceWithValidation> get accompanimentSources; List<SourceWithValidation> get hoverSources; Set<String> get selectedUserTagIds; bool get isLoading; bool get isEditing; SongUnit? get originalSongUnit; EditorMessage? get message; bool get shouldPop;
/// Create a copy of SongUnitEditorState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SongUnitEditorStateCopyWith<SongUnitEditorState> get copyWith => _$SongUnitEditorStateCopyWithImpl<SongUnitEditorState>(this as SongUnitEditorState, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as SongUnitEditorState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SongUnitEditorState&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.album, _this.album) || other.album == _this.album)&&(identical(other.time, _this.time) || other.time == _this.time)&&const DeepCollectionEquality().equals(other.artistValues, _this.artistValues)&&(identical(other.thumbnailPath, _this.thumbnailPath) || other.thumbnailPath == _this.thumbnailPath)&&const DeepCollectionEquality().equals(other.availableThumbnails, _this.availableThumbnails)&&const DeepCollectionEquality().equals(other.thumbnailToSourceId, _this.thumbnailToSourceId)&&(identical(other.isExtractingThumbnails, _this.isExtractingThumbnails) || other.isExtractingThumbnails == _this.isExtractingThumbnails)&&const DeepCollectionEquality().equals(other.displaySources, _this.displaySources)&&const DeepCollectionEquality().equals(other.audioSources, _this.audioSources)&&const DeepCollectionEquality().equals(other.accompanimentSources, _this.accompanimentSources)&&const DeepCollectionEquality().equals(other.hoverSources, _this.hoverSources)&&const DeepCollectionEquality().equals(other.selectedUserTagIds, _this.selectedUserTagIds)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.isEditing, _this.isEditing) || other.isEditing == _this.isEditing)&&(identical(other.originalSongUnit, _this.originalSongUnit) || other.originalSongUnit == _this.originalSongUnit)&&(identical(other.message, _this.message) || other.message == _this.message)&&(identical(other.shouldPop, _this.shouldPop) || other.shouldPop == _this.shouldPop));
}


@override
int get hashCode {
  final _this = this as SongUnitEditorState;
  return Object.hash(runtimeType,_this.name,_this.album,_this.time,const DeepCollectionEquality().hash(_this.artistValues),_this.thumbnailPath,const DeepCollectionEquality().hash(_this.availableThumbnails),const DeepCollectionEquality().hash(_this.thumbnailToSourceId),_this.isExtractingThumbnails,const DeepCollectionEquality().hash(_this.displaySources),const DeepCollectionEquality().hash(_this.audioSources),const DeepCollectionEquality().hash(_this.accompanimentSources),const DeepCollectionEquality().hash(_this.hoverSources),const DeepCollectionEquality().hash(_this.selectedUserTagIds),_this.isLoading,_this.isEditing,_this.originalSongUnit,_this.message,_this.shouldPop);
}

@override
String toString() {
  final _this = this as SongUnitEditorState;
  return 'SongUnitEditorState(name: ${_this.name}, album: ${_this.album}, time: ${_this.time}, artistValues: ${_this.artistValues}, thumbnailPath: ${_this.thumbnailPath}, availableThumbnails: ${_this.availableThumbnails}, thumbnailToSourceId: ${_this.thumbnailToSourceId}, isExtractingThumbnails: ${_this.isExtractingThumbnails}, displaySources: ${_this.displaySources}, audioSources: ${_this.audioSources}, accompanimentSources: ${_this.accompanimentSources}, hoverSources: ${_this.hoverSources}, selectedUserTagIds: ${_this.selectedUserTagIds}, isLoading: ${_this.isLoading}, isEditing: ${_this.isEditing}, originalSongUnit: ${_this.originalSongUnit}, message: ${_this.message}, shouldPop: ${_this.shouldPop})';
}


}

/// @nodoc
abstract mixin class $SongUnitEditorStateCopyWith<$Res>  {
  factory $SongUnitEditorStateCopyWith(SongUnitEditorState value, $Res Function(SongUnitEditorState) _then) = _$SongUnitEditorStateCopyWithImpl;
@useResult
$Res call({
 String name, String album, String time, List<String> artistValues, String? thumbnailPath, Map<String, String> availableThumbnails, Map<String, String> thumbnailToSourceId, bool isExtractingThumbnails, List<SourceWithValidation> displaySources, List<SourceWithValidation> audioSources, List<SourceWithValidation> accompanimentSources, List<SourceWithValidation> hoverSources, Set<String> selectedUserTagIds, bool isLoading, bool isEditing, SongUnit? originalSongUnit, EditorMessage? message, bool shouldPop
});


$SongUnitCopyWith<$Res>? get originalSongUnit;

}
/// @nodoc
class _$SongUnitEditorStateCopyWithImpl<$Res>
    implements $SongUnitEditorStateCopyWith<$Res> {
  _$SongUnitEditorStateCopyWithImpl(this._self, this._then);

  final SongUnitEditorState _self;
  final $Res Function(SongUnitEditorState) _then;

/// Create a copy of SongUnitEditorState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,Object? album = null,Object? time = null,Object? artistValues = null,Object? thumbnailPath = freezed,Object? availableThumbnails = null,Object? thumbnailToSourceId = null,Object? isExtractingThumbnails = null,Object? displaySources = null,Object? audioSources = null,Object? accompanimentSources = null,Object? hoverSources = null,Object? selectedUserTagIds = null,Object? isLoading = null,Object? isEditing = null,Object? originalSongUnit = freezed,Object? message = freezed,Object? shouldPop = null,}) {
  return _then(SongUnitEditorState(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,album: null == album ? _self.album : album // ignore: cast_nullable_to_non_nullable
as String,time: null == time ? _self.time : time // ignore: cast_nullable_to_non_nullable
as String,artistValues: null == artistValues ? _self.artistValues : artistValues // ignore: cast_nullable_to_non_nullable
as List<String>,thumbnailPath: freezed == thumbnailPath ? _self.thumbnailPath : thumbnailPath // ignore: cast_nullable_to_non_nullable
as String?,availableThumbnails: null == availableThumbnails ? _self.availableThumbnails : availableThumbnails // ignore: cast_nullable_to_non_nullable
as Map<String, String>,thumbnailToSourceId: null == thumbnailToSourceId ? _self.thumbnailToSourceId : thumbnailToSourceId // ignore: cast_nullable_to_non_nullable
as Map<String, String>,isExtractingThumbnails: null == isExtractingThumbnails ? _self.isExtractingThumbnails : isExtractingThumbnails // ignore: cast_nullable_to_non_nullable
as bool,displaySources: null == displaySources ? _self.displaySources : displaySources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,audioSources: null == audioSources ? _self.audioSources : audioSources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,accompanimentSources: null == accompanimentSources ? _self.accompanimentSources : accompanimentSources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,hoverSources: null == hoverSources ? _self.hoverSources : hoverSources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,selectedUserTagIds: null == selectedUserTagIds ? _self.selectedUserTagIds : selectedUserTagIds // ignore: cast_nullable_to_non_nullable
as Set<String>,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,isEditing: null == isEditing ? _self.isEditing : isEditing // ignore: cast_nullable_to_non_nullable
as bool,originalSongUnit: freezed == originalSongUnit ? _self.originalSongUnit : originalSongUnit // ignore: cast_nullable_to_non_nullable
as SongUnit?,message: freezed == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as EditorMessage?,shouldPop: null == shouldPop ? _self.shouldPop : shouldPop // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of SongUnitEditorState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SongUnitCopyWith<$Res>? get originalSongUnit {
    if (_self.originalSongUnit == null) {
    return null;
  }

  return $SongUnitCopyWith<$Res>(_self.originalSongUnit!, (value) {
    return _then(_self.copyWith(originalSongUnit: value));
  });
}
}


/// Adds pattern-matching-related methods to [SongUnitEditorState].
extension SongUnitEditorStatePatterns on SongUnitEditorState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SongUnitEditorState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SongUnitEditorState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SongUnitEditorState value)  $default,){
final _that = this;
switch (_that) {
case _SongUnitEditorState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SongUnitEditorState value)?  $default,){
final _that = this;
switch (_that) {
case _SongUnitEditorState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name,  String album,  String time,  List<String> artistValues,  String? thumbnailPath,  Map<String, String> availableThumbnails,  Map<String, String> thumbnailToSourceId,  bool isExtractingThumbnails,  List<SourceWithValidation> displaySources,  List<SourceWithValidation> audioSources,  List<SourceWithValidation> accompanimentSources,  List<SourceWithValidation> hoverSources,  Set<String> selectedUserTagIds,  bool isLoading,  bool isEditing,  SongUnit? originalSongUnit,  EditorMessage? message,  bool shouldPop)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SongUnitEditorState() when $default != null:
return $default(_that.name,_that.album,_that.time,_that.artistValues,_that.thumbnailPath,_that.availableThumbnails,_that.thumbnailToSourceId,_that.isExtractingThumbnails,_that.displaySources,_that.audioSources,_that.accompanimentSources,_that.hoverSources,_that.selectedUserTagIds,_that.isLoading,_that.isEditing,_that.originalSongUnit,_that.message,_that.shouldPop);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name,  String album,  String time,  List<String> artistValues,  String? thumbnailPath,  Map<String, String> availableThumbnails,  Map<String, String> thumbnailToSourceId,  bool isExtractingThumbnails,  List<SourceWithValidation> displaySources,  List<SourceWithValidation> audioSources,  List<SourceWithValidation> accompanimentSources,  List<SourceWithValidation> hoverSources,  Set<String> selectedUserTagIds,  bool isLoading,  bool isEditing,  SongUnit? originalSongUnit,  EditorMessage? message,  bool shouldPop)  $default,) {final _that = this;
switch (_that) {
case _SongUnitEditorState():
return $default(_that.name,_that.album,_that.time,_that.artistValues,_that.thumbnailPath,_that.availableThumbnails,_that.thumbnailToSourceId,_that.isExtractingThumbnails,_that.displaySources,_that.audioSources,_that.accompanimentSources,_that.hoverSources,_that.selectedUserTagIds,_that.isLoading,_that.isEditing,_that.originalSongUnit,_that.message,_that.shouldPop);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name,  String album,  String time,  List<String> artistValues,  String? thumbnailPath,  Map<String, String> availableThumbnails,  Map<String, String> thumbnailToSourceId,  bool isExtractingThumbnails,  List<SourceWithValidation> displaySources,  List<SourceWithValidation> audioSources,  List<SourceWithValidation> accompanimentSources,  List<SourceWithValidation> hoverSources,  Set<String> selectedUserTagIds,  bool isLoading,  bool isEditing,  SongUnit? originalSongUnit,  EditorMessage? message,  bool shouldPop)?  $default,) {final _that = this;
switch (_that) {
case _SongUnitEditorState() when $default != null:
return $default(_that.name,_that.album,_that.time,_that.artistValues,_that.thumbnailPath,_that.availableThumbnails,_that.thumbnailToSourceId,_that.isExtractingThumbnails,_that.displaySources,_that.audioSources,_that.accompanimentSources,_that.hoverSources,_that.selectedUserTagIds,_that.isLoading,_that.isEditing,_that.originalSongUnit,_that.message,_that.shouldPop);case _:
  return null;

}
}

}

/// @nodoc


class _SongUnitEditorState implements SongUnitEditorState {
  const _SongUnitEditorState({this.name = '', this.album = '', this.time = '',  List<String> artistValues = const [], this.thumbnailPath,  Map<String, String> availableThumbnails = const {},  Map<String, String> thumbnailToSourceId = const {}, this.isExtractingThumbnails = false,  List<SourceWithValidation> displaySources = const [],  List<SourceWithValidation> audioSources = const [],  List<SourceWithValidation> accompanimentSources = const [],  List<SourceWithValidation> hoverSources = const [],  Set<String> selectedUserTagIds = const {}, this.isLoading = false, this.isEditing = false, this.originalSongUnit, this.message, this.shouldPop = false}): _artistValues = artistValues,_availableThumbnails = availableThumbnails,_thumbnailToSourceId = thumbnailToSourceId,_displaySources = displaySources,_audioSources = audioSources,_accompanimentSources = accompanimentSources,_hoverSources = hoverSources,_selectedUserTagIds = selectedUserTagIds;
  

@override@JsonKey() final  String name;
@override@JsonKey() final  String album;
@override@JsonKey() final  String time;
 final  List<String> _artistValues;
@override@JsonKey() List<String> get artistValues {
  if (_artistValues is EqualUnmodifiableListView) return _artistValues;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_artistValues);
}

@override final  String? thumbnailPath;
 final  Map<String, String> _availableThumbnails;
@override@JsonKey() Map<String, String> get availableThumbnails {
  if (_availableThumbnails is EqualUnmodifiableMapView) return _availableThumbnails;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_availableThumbnails);
}

 final  Map<String, String> _thumbnailToSourceId;
@override@JsonKey() Map<String, String> get thumbnailToSourceId {
  if (_thumbnailToSourceId is EqualUnmodifiableMapView) return _thumbnailToSourceId;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_thumbnailToSourceId);
}

@override@JsonKey() final  bool isExtractingThumbnails;
 final  List<SourceWithValidation> _displaySources;
@override@JsonKey() List<SourceWithValidation> get displaySources {
  if (_displaySources is EqualUnmodifiableListView) return _displaySources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_displaySources);
}

 final  List<SourceWithValidation> _audioSources;
@override@JsonKey() List<SourceWithValidation> get audioSources {
  if (_audioSources is EqualUnmodifiableListView) return _audioSources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_audioSources);
}

 final  List<SourceWithValidation> _accompanimentSources;
@override@JsonKey() List<SourceWithValidation> get accompanimentSources {
  if (_accompanimentSources is EqualUnmodifiableListView) return _accompanimentSources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_accompanimentSources);
}

 final  List<SourceWithValidation> _hoverSources;
@override@JsonKey() List<SourceWithValidation> get hoverSources {
  if (_hoverSources is EqualUnmodifiableListView) return _hoverSources;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_hoverSources);
}

 final  Set<String> _selectedUserTagIds;
@override@JsonKey() Set<String> get selectedUserTagIds {
  if (_selectedUserTagIds is EqualUnmodifiableSetView) return _selectedUserTagIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_selectedUserTagIds);
}

@override@JsonKey() final  bool isLoading;
@override@JsonKey() final  bool isEditing;
@override final  SongUnit? originalSongUnit;
@override final  EditorMessage? message;
@override@JsonKey() final  bool shouldPop;

/// Create a copy of SongUnitEditorState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SongUnitEditorStateCopyWith<_SongUnitEditorState> get copyWith => __$SongUnitEditorStateCopyWithImpl<_SongUnitEditorState>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SongUnitEditorState&&(identical(other.name, name) || other.name == name)&&(identical(other.album, album) || other.album == album)&&(identical(other.time, time) || other.time == time)&&const DeepCollectionEquality().equals(other.artistValues, _artistValues)&&(identical(other.thumbnailPath, thumbnailPath) || other.thumbnailPath == thumbnailPath)&&const DeepCollectionEquality().equals(other.availableThumbnails, _availableThumbnails)&&const DeepCollectionEquality().equals(other.thumbnailToSourceId, _thumbnailToSourceId)&&(identical(other.isExtractingThumbnails, isExtractingThumbnails) || other.isExtractingThumbnails == isExtractingThumbnails)&&const DeepCollectionEquality().equals(other.displaySources, _displaySources)&&const DeepCollectionEquality().equals(other.audioSources, _audioSources)&&const DeepCollectionEquality().equals(other.accompanimentSources, _accompanimentSources)&&const DeepCollectionEquality().equals(other.hoverSources, _hoverSources)&&const DeepCollectionEquality().equals(other.selectedUserTagIds, _selectedUserTagIds)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.isEditing, isEditing) || other.isEditing == isEditing)&&(identical(other.originalSongUnit, originalSongUnit) || other.originalSongUnit == originalSongUnit)&&(identical(other.message, message) || other.message == message)&&(identical(other.shouldPop, shouldPop) || other.shouldPop == shouldPop));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name,album,time,const DeepCollectionEquality().hash(_artistValues),thumbnailPath,const DeepCollectionEquality().hash(_availableThumbnails),const DeepCollectionEquality().hash(_thumbnailToSourceId),isExtractingThumbnails,const DeepCollectionEquality().hash(_displaySources),const DeepCollectionEquality().hash(_audioSources),const DeepCollectionEquality().hash(_accompanimentSources),const DeepCollectionEquality().hash(_hoverSources),const DeepCollectionEquality().hash(_selectedUserTagIds),isLoading,isEditing,originalSongUnit,message,shouldPop);
}

@override
String toString() {
    return 'SongUnitEditorState(name: $name, album: $album, time: $time, artistValues: $artistValues, thumbnailPath: $thumbnailPath, availableThumbnails: $availableThumbnails, thumbnailToSourceId: $thumbnailToSourceId, isExtractingThumbnails: $isExtractingThumbnails, displaySources: $displaySources, audioSources: $audioSources, accompanimentSources: $accompanimentSources, hoverSources: $hoverSources, selectedUserTagIds: $selectedUserTagIds, isLoading: $isLoading, isEditing: $isEditing, originalSongUnit: $originalSongUnit, message: $message, shouldPop: $shouldPop)';
}


}

/// @nodoc
abstract mixin class _$SongUnitEditorStateCopyWith<$Res> implements $SongUnitEditorStateCopyWith<$Res> {
  factory _$SongUnitEditorStateCopyWith(_SongUnitEditorState value, $Res Function(_SongUnitEditorState) _then) = __$SongUnitEditorStateCopyWithImpl;
@override @useResult
$Res call({
 String name, String album, String time, List<String> artistValues, String? thumbnailPath, Map<String, String> availableThumbnails, Map<String, String> thumbnailToSourceId, bool isExtractingThumbnails, List<SourceWithValidation> displaySources, List<SourceWithValidation> audioSources, List<SourceWithValidation> accompanimentSources, List<SourceWithValidation> hoverSources, Set<String> selectedUserTagIds, bool isLoading, bool isEditing, SongUnit? originalSongUnit, EditorMessage? message, bool shouldPop
});


@override $SongUnitCopyWith<$Res>? get originalSongUnit;

}
/// @nodoc
class __$SongUnitEditorStateCopyWithImpl<$Res>
    implements _$SongUnitEditorStateCopyWith<$Res> {
  __$SongUnitEditorStateCopyWithImpl(this._self, this._then);

  final _SongUnitEditorState _self;
  final $Res Function(_SongUnitEditorState) _then;

/// Create a copy of SongUnitEditorState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = null,Object? album = null,Object? time = null,Object? artistValues = null,Object? thumbnailPath = freezed,Object? availableThumbnails = null,Object? thumbnailToSourceId = null,Object? isExtractingThumbnails = null,Object? displaySources = null,Object? audioSources = null,Object? accompanimentSources = null,Object? hoverSources = null,Object? selectedUserTagIds = null,Object? isLoading = null,Object? isEditing = null,Object? originalSongUnit = freezed,Object? message = freezed,Object? shouldPop = null,}) {
  return _then(_SongUnitEditorState(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,album: null == album ? _self.album : album // ignore: cast_nullable_to_non_nullable
as String,time: null == time ? _self.time : time // ignore: cast_nullable_to_non_nullable
as String,artistValues: null == artistValues ? _self._artistValues : artistValues // ignore: cast_nullable_to_non_nullable
as List<String>,thumbnailPath: freezed == thumbnailPath ? _self.thumbnailPath : thumbnailPath // ignore: cast_nullable_to_non_nullable
as String?,availableThumbnails: null == availableThumbnails ? _self._availableThumbnails : availableThumbnails // ignore: cast_nullable_to_non_nullable
as Map<String, String>,thumbnailToSourceId: null == thumbnailToSourceId ? _self._thumbnailToSourceId : thumbnailToSourceId // ignore: cast_nullable_to_non_nullable
as Map<String, String>,isExtractingThumbnails: null == isExtractingThumbnails ? _self.isExtractingThumbnails : isExtractingThumbnails // ignore: cast_nullable_to_non_nullable
as bool,displaySources: null == displaySources ? _self._displaySources : displaySources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,audioSources: null == audioSources ? _self._audioSources : audioSources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,accompanimentSources: null == accompanimentSources ? _self._accompanimentSources : accompanimentSources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,hoverSources: null == hoverSources ? _self._hoverSources : hoverSources // ignore: cast_nullable_to_non_nullable
as List<SourceWithValidation>,selectedUserTagIds: null == selectedUserTagIds ? _self._selectedUserTagIds : selectedUserTagIds // ignore: cast_nullable_to_non_nullable
as Set<String>,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,isEditing: null == isEditing ? _self.isEditing : isEditing // ignore: cast_nullable_to_non_nullable
as bool,originalSongUnit: freezed == originalSongUnit ? _self.originalSongUnit : originalSongUnit // ignore: cast_nullable_to_non_nullable
as SongUnit?,message: freezed == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as EditorMessage?,shouldPop: null == shouldPop ? _self.shouldPop : shouldPop // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of SongUnitEditorState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SongUnitCopyWith<$Res>? get originalSongUnit {
    if (_self.originalSongUnit == null) {
    return null;
  }

  return $SongUnitCopyWith<$Res>(_self.originalSongUnit!, (value) {
    return _then(_self.copyWith(originalSongUnit: value));
  });
}
}

// dart format on
