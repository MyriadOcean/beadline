// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'library_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$LibraryState implements DiagnosticableTreeMixin {

 List<SongUnit> get songUnits; List<LibraryItem> get libraryItems; bool get isLoading; String? get error; OperationProgress? get operationProgress; bool get isOperationInProgress; bool get hasInitialSync; Map<String, String> get pathToSongUnitId;
/// Create a copy of LibraryState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LibraryStateCopyWith<LibraryState> get copyWith => _$LibraryStateCopyWithImpl<LibraryState>(this as LibraryState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as LibraryState;
  properties
    ..add(DiagnosticsProperty('type', 'LibraryState'))
    ..add(DiagnosticsProperty('songUnits', _this.songUnits))..add(DiagnosticsProperty('libraryItems', _this.libraryItems))..add(DiagnosticsProperty('isLoading', _this.isLoading))..add(DiagnosticsProperty('error', _this.error))..add(DiagnosticsProperty('operationProgress', _this.operationProgress))..add(DiagnosticsProperty('isOperationInProgress', _this.isOperationInProgress))..add(DiagnosticsProperty('hasInitialSync', _this.hasInitialSync))..add(DiagnosticsProperty('pathToSongUnitId', _this.pathToSongUnitId));
}

@override
bool operator ==(Object other) {
  final _this = this as LibraryState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LibraryState&&const DeepCollectionEquality().equals(other.songUnits, _this.songUnits)&&const DeepCollectionEquality().equals(other.libraryItems, _this.libraryItems)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.error, _this.error) || other.error == _this.error)&&(identical(other.operationProgress, _this.operationProgress) || other.operationProgress == _this.operationProgress)&&(identical(other.isOperationInProgress, _this.isOperationInProgress) || other.isOperationInProgress == _this.isOperationInProgress)&&(identical(other.hasInitialSync, _this.hasInitialSync) || other.hasInitialSync == _this.hasInitialSync)&&const DeepCollectionEquality().equals(other.pathToSongUnitId, _this.pathToSongUnitId));
}


@override
int get hashCode {
  final _this = this as LibraryState;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.songUnits),const DeepCollectionEquality().hash(_this.libraryItems),_this.isLoading,_this.error,_this.operationProgress,_this.isOperationInProgress,_this.hasInitialSync,const DeepCollectionEquality().hash(_this.pathToSongUnitId));
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as LibraryState;
  return 'LibraryState(songUnits: ${_this.songUnits}, libraryItems: ${_this.libraryItems}, isLoading: ${_this.isLoading}, error: ${_this.error}, operationProgress: ${_this.operationProgress}, isOperationInProgress: ${_this.isOperationInProgress}, hasInitialSync: ${_this.hasInitialSync}, pathToSongUnitId: ${_this.pathToSongUnitId})';
}


}

/// @nodoc
abstract mixin class $LibraryStateCopyWith<$Res>  {
  factory $LibraryStateCopyWith(LibraryState value, $Res Function(LibraryState) _then) = _$LibraryStateCopyWithImpl;
@useResult
$Res call({
 List<SongUnit> songUnits, List<LibraryItem> libraryItems, bool isLoading, String? error, OperationProgress? operationProgress, bool isOperationInProgress, bool hasInitialSync, Map<String, String> pathToSongUnitId
});




}
/// @nodoc
class _$LibraryStateCopyWithImpl<$Res>
    implements $LibraryStateCopyWith<$Res> {
  _$LibraryStateCopyWithImpl(this._self, this._then);

  final LibraryState _self;
  final $Res Function(LibraryState) _then;

/// Create a copy of LibraryState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? songUnits = null,Object? libraryItems = null,Object? isLoading = null,Object? error = freezed,Object? operationProgress = freezed,Object? isOperationInProgress = null,Object? hasInitialSync = null,Object? pathToSongUnitId = null,}) {
  return _then(LibraryState(
songUnits: null == songUnits ? _self.songUnits : songUnits // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,libraryItems: null == libraryItems ? _self.libraryItems : libraryItems // ignore: cast_nullable_to_non_nullable
as List<LibraryItem>,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,operationProgress: freezed == operationProgress ? _self.operationProgress : operationProgress // ignore: cast_nullable_to_non_nullable
as OperationProgress?,isOperationInProgress: null == isOperationInProgress ? _self.isOperationInProgress : isOperationInProgress // ignore: cast_nullable_to_non_nullable
as bool,hasInitialSync: null == hasInitialSync ? _self.hasInitialSync : hasInitialSync // ignore: cast_nullable_to_non_nullable
as bool,pathToSongUnitId: null == pathToSongUnitId ? _self.pathToSongUnitId : pathToSongUnitId // ignore: cast_nullable_to_non_nullable
as Map<String, String>,
  ));
}

}


/// Adds pattern-matching-related methods to [LibraryState].
extension LibraryStatePatterns on LibraryState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _LibraryState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _LibraryState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _LibraryState value)  $default,){
final _that = this;
switch (_that) {
case _LibraryState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _LibraryState value)?  $default,){
final _that = this;
switch (_that) {
case _LibraryState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<SongUnit> songUnits,  List<LibraryItem> libraryItems,  bool isLoading,  String? error,  OperationProgress? operationProgress,  bool isOperationInProgress,  bool hasInitialSync,  Map<String, String> pathToSongUnitId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _LibraryState() when $default != null:
return $default(_that.songUnits,_that.libraryItems,_that.isLoading,_that.error,_that.operationProgress,_that.isOperationInProgress,_that.hasInitialSync,_that.pathToSongUnitId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<SongUnit> songUnits,  List<LibraryItem> libraryItems,  bool isLoading,  String? error,  OperationProgress? operationProgress,  bool isOperationInProgress,  bool hasInitialSync,  Map<String, String> pathToSongUnitId)  $default,) {final _that = this;
switch (_that) {
case _LibraryState():
return $default(_that.songUnits,_that.libraryItems,_that.isLoading,_that.error,_that.operationProgress,_that.isOperationInProgress,_that.hasInitialSync,_that.pathToSongUnitId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<SongUnit> songUnits,  List<LibraryItem> libraryItems,  bool isLoading,  String? error,  OperationProgress? operationProgress,  bool isOperationInProgress,  bool hasInitialSync,  Map<String, String> pathToSongUnitId)?  $default,) {final _that = this;
switch (_that) {
case _LibraryState() when $default != null:
return $default(_that.songUnits,_that.libraryItems,_that.isLoading,_that.error,_that.operationProgress,_that.isOperationInProgress,_that.hasInitialSync,_that.pathToSongUnitId);case _:
  return null;

}
}

}

/// @nodoc


class _LibraryState extends LibraryState with DiagnosticableTreeMixin {
  const _LibraryState({ List<SongUnit> songUnits = const [],  List<LibraryItem> libraryItems = const [], this.isLoading = false, this.error, this.operationProgress, this.isOperationInProgress = false, this.hasInitialSync = false,  Map<String, String> pathToSongUnitId = const {}}): _songUnits = songUnits,_libraryItems = libraryItems,_pathToSongUnitId = pathToSongUnitId,super._();
  

 final  List<SongUnit> _songUnits;
@override@JsonKey() List<SongUnit> get songUnits {
  if (_songUnits is EqualUnmodifiableListView) return _songUnits;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_songUnits);
}

 final  List<LibraryItem> _libraryItems;
@override@JsonKey() List<LibraryItem> get libraryItems {
  if (_libraryItems is EqualUnmodifiableListView) return _libraryItems;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_libraryItems);
}

@override@JsonKey() final  bool isLoading;
@override final  String? error;
@override final  OperationProgress? operationProgress;
@override@JsonKey() final  bool isOperationInProgress;
@override@JsonKey() final  bool hasInitialSync;
 final  Map<String, String> _pathToSongUnitId;
@override@JsonKey() Map<String, String> get pathToSongUnitId {
  if (_pathToSongUnitId is EqualUnmodifiableMapView) return _pathToSongUnitId;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_pathToSongUnitId);
}


/// Create a copy of LibraryState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$LibraryStateCopyWith<_LibraryState> get copyWith => __$LibraryStateCopyWithImpl<_LibraryState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'LibraryState'))
    ..add(DiagnosticsProperty('songUnits', songUnits))..add(DiagnosticsProperty('libraryItems', libraryItems))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('error', error))..add(DiagnosticsProperty('operationProgress', operationProgress))..add(DiagnosticsProperty('isOperationInProgress', isOperationInProgress))..add(DiagnosticsProperty('hasInitialSync', hasInitialSync))..add(DiagnosticsProperty('pathToSongUnitId', pathToSongUnitId));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _LibraryState&&const DeepCollectionEquality().equals(other.songUnits, _songUnits)&&const DeepCollectionEquality().equals(other.libraryItems, _libraryItems)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.error, error) || other.error == error)&&(identical(other.operationProgress, operationProgress) || other.operationProgress == operationProgress)&&(identical(other.isOperationInProgress, isOperationInProgress) || other.isOperationInProgress == isOperationInProgress)&&(identical(other.hasInitialSync, hasInitialSync) || other.hasInitialSync == hasInitialSync)&&const DeepCollectionEquality().equals(other.pathToSongUnitId, _pathToSongUnitId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_songUnits),const DeepCollectionEquality().hash(_libraryItems),isLoading,error,operationProgress,isOperationInProgress,hasInitialSync,const DeepCollectionEquality().hash(_pathToSongUnitId));
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'LibraryState(songUnits: $songUnits, libraryItems: $libraryItems, isLoading: $isLoading, error: $error, operationProgress: $operationProgress, isOperationInProgress: $isOperationInProgress, hasInitialSync: $hasInitialSync, pathToSongUnitId: $pathToSongUnitId)';
}


}

/// @nodoc
abstract mixin class _$LibraryStateCopyWith<$Res> implements $LibraryStateCopyWith<$Res> {
  factory _$LibraryStateCopyWith(_LibraryState value, $Res Function(_LibraryState) _then) = __$LibraryStateCopyWithImpl;
@override @useResult
$Res call({
 List<SongUnit> songUnits, List<LibraryItem> libraryItems, bool isLoading, String? error, OperationProgress? operationProgress, bool isOperationInProgress, bool hasInitialSync, Map<String, String> pathToSongUnitId
});




}
/// @nodoc
class __$LibraryStateCopyWithImpl<$Res>
    implements _$LibraryStateCopyWith<$Res> {
  __$LibraryStateCopyWithImpl(this._self, this._then);

  final _LibraryState _self;
  final $Res Function(_LibraryState) _then;

/// Create a copy of LibraryState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? songUnits = null,Object? libraryItems = null,Object? isLoading = null,Object? error = freezed,Object? operationProgress = freezed,Object? isOperationInProgress = null,Object? hasInitialSync = null,Object? pathToSongUnitId = null,}) {
  return _then(_LibraryState(
songUnits: null == songUnits ? _self._songUnits : songUnits // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,libraryItems: null == libraryItems ? _self._libraryItems : libraryItems // ignore: cast_nullable_to_non_nullable
as List<LibraryItem>,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,operationProgress: freezed == operationProgress ? _self.operationProgress : operationProgress // ignore: cast_nullable_to_non_nullable
as OperationProgress?,isOperationInProgress: null == isOperationInProgress ? _self.isOperationInProgress : isOperationInProgress // ignore: cast_nullable_to_non_nullable
as bool,hasInitialSync: null == hasInitialSync ? _self.hasInitialSync : hasInitialSync // ignore: cast_nullable_to_non_nullable
as bool,pathToSongUnitId: null == pathToSongUnitId ? _self._pathToSongUnitId : pathToSongUnitId // ignore: cast_nullable_to_non_nullable
as Map<String, String>,
  ));
}


}

// dart format on
