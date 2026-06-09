// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'tag_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TagState implements DiagnosticableTreeMixin {

 List<Tag> get allTags; List<Tag> get builtInTags; List<Tag> get userTags; List<Tag> get automaticTags; String get activeQueueId; List<SongUnit> get currentQueueSongs; List<QueueDisplayItem> get queueDisplayItems; int get cachedCurrentIndex; bool get cachedRemoveAfterPlay; PlaybackMode get playbackMode; bool get isLoading; String? get error; Set<String> get selectedItemIds; bool get selectionModeActive;
/// Create a copy of TagState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TagStateCopyWith<TagState> get copyWith => _$TagStateCopyWithImpl<TagState>(this as TagState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  properties
    ..add(DiagnosticsProperty('type', 'TagState'))
    ..add(DiagnosticsProperty('allTags', allTags))..add(DiagnosticsProperty('builtInTags', builtInTags))..add(DiagnosticsProperty('userTags', userTags))..add(DiagnosticsProperty('automaticTags', automaticTags))..add(DiagnosticsProperty('activeQueueId', activeQueueId))..add(DiagnosticsProperty('currentQueueSongs', currentQueueSongs))..add(DiagnosticsProperty('queueDisplayItems', queueDisplayItems))..add(DiagnosticsProperty('cachedCurrentIndex', cachedCurrentIndex))..add(DiagnosticsProperty('cachedRemoveAfterPlay', cachedRemoveAfterPlay))..add(DiagnosticsProperty('playbackMode', playbackMode))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('error', error))..add(DiagnosticsProperty('selectedItemIds', selectedItemIds))..add(DiagnosticsProperty('selectionModeActive', selectionModeActive));
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TagState&&const DeepCollectionEquality().equals(other.allTags, allTags)&&const DeepCollectionEquality().equals(other.builtInTags, builtInTags)&&const DeepCollectionEquality().equals(other.userTags, userTags)&&const DeepCollectionEquality().equals(other.automaticTags, automaticTags)&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId)&&const DeepCollectionEquality().equals(other.currentQueueSongs, currentQueueSongs)&&const DeepCollectionEquality().equals(other.queueDisplayItems, queueDisplayItems)&&(identical(other.cachedCurrentIndex, cachedCurrentIndex) || other.cachedCurrentIndex == cachedCurrentIndex)&&(identical(other.cachedRemoveAfterPlay, cachedRemoveAfterPlay) || other.cachedRemoveAfterPlay == cachedRemoveAfterPlay)&&(identical(other.playbackMode, playbackMode) || other.playbackMode == playbackMode)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.error, error) || other.error == error)&&const DeepCollectionEquality().equals(other.selectedItemIds, selectedItemIds)&&(identical(other.selectionModeActive, selectionModeActive) || other.selectionModeActive == selectionModeActive));
}


@override
int get hashCode => Object.hash(runtimeType,const DeepCollectionEquality().hash(allTags),const DeepCollectionEquality().hash(builtInTags),const DeepCollectionEquality().hash(userTags),const DeepCollectionEquality().hash(automaticTags),activeQueueId,const DeepCollectionEquality().hash(currentQueueSongs),const DeepCollectionEquality().hash(queueDisplayItems),cachedCurrentIndex,cachedRemoveAfterPlay,playbackMode,isLoading,error,const DeepCollectionEquality().hash(selectedItemIds),selectionModeActive);

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  return 'TagState(allTags: $allTags, builtInTags: $builtInTags, userTags: $userTags, automaticTags: $automaticTags, activeQueueId: $activeQueueId, currentQueueSongs: $currentQueueSongs, queueDisplayItems: $queueDisplayItems, cachedCurrentIndex: $cachedCurrentIndex, cachedRemoveAfterPlay: $cachedRemoveAfterPlay, playbackMode: $playbackMode, isLoading: $isLoading, error: $error, selectedItemIds: $selectedItemIds, selectionModeActive: $selectionModeActive)';
}


}

/// @nodoc
abstract mixin class $TagStateCopyWith<$Res>  {
  factory $TagStateCopyWith(TagState value, $Res Function(TagState) _then) = _$TagStateCopyWithImpl;
@useResult
$Res call({
 List<Tag> allTags, List<Tag> builtInTags, List<Tag> userTags, List<Tag> automaticTags, String activeQueueId, List<SongUnit> currentQueueSongs, List<QueueDisplayItem> queueDisplayItems, int cachedCurrentIndex, bool cachedRemoveAfterPlay, PlaybackMode playbackMode, bool isLoading, String? error, Set<String> selectedItemIds, bool selectionModeActive
});




}
/// @nodoc
class _$TagStateCopyWithImpl<$Res>
    implements $TagStateCopyWith<$Res> {
  _$TagStateCopyWithImpl(this._self, this._then);

  final TagState _self;
  final $Res Function(TagState) _then;

/// Create a copy of TagState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? allTags = null,Object? builtInTags = null,Object? userTags = null,Object? automaticTags = null,Object? activeQueueId = null,Object? currentQueueSongs = null,Object? queueDisplayItems = null,Object? cachedCurrentIndex = null,Object? cachedRemoveAfterPlay = null,Object? playbackMode = null,Object? isLoading = null,Object? error = freezed,Object? selectedItemIds = null,Object? selectionModeActive = null,}) {
  return _then(_self.copyWith(
allTags: null == allTags ? _self.allTags : allTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,builtInTags: null == builtInTags ? _self.builtInTags : builtInTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,userTags: null == userTags ? _self.userTags : userTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,automaticTags: null == automaticTags ? _self.automaticTags : automaticTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,activeQueueId: null == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String,currentQueueSongs: null == currentQueueSongs ? _self.currentQueueSongs : currentQueueSongs // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,queueDisplayItems: null == queueDisplayItems ? _self.queueDisplayItems : queueDisplayItems // ignore: cast_nullable_to_non_nullable
as List<QueueDisplayItem>,cachedCurrentIndex: null == cachedCurrentIndex ? _self.cachedCurrentIndex : cachedCurrentIndex // ignore: cast_nullable_to_non_nullable
as int,cachedRemoveAfterPlay: null == cachedRemoveAfterPlay ? _self.cachedRemoveAfterPlay : cachedRemoveAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,playbackMode: null == playbackMode ? _self.playbackMode : playbackMode // ignore: cast_nullable_to_non_nullable
as PlaybackMode,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,selectedItemIds: null == selectedItemIds ? _self.selectedItemIds : selectedItemIds // ignore: cast_nullable_to_non_nullable
as Set<String>,selectionModeActive: null == selectionModeActive ? _self.selectionModeActive : selectionModeActive // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [TagState].
extension TagStatePatterns on TagState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TagState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TagState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TagState value)  $default,){
final _that = this;
switch (_that) {
case _TagState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TagState value)?  $default,){
final _that = this;
switch (_that) {
case _TagState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<Tag> allTags,  List<Tag> builtInTags,  List<Tag> userTags,  List<Tag> automaticTags,  String activeQueueId,  List<SongUnit> currentQueueSongs,  List<QueueDisplayItem> queueDisplayItems,  int cachedCurrentIndex,  bool cachedRemoveAfterPlay,  PlaybackMode playbackMode,  bool isLoading,  String? error,  Set<String> selectedItemIds,  bool selectionModeActive)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TagState() when $default != null:
return $default(_that.allTags,_that.builtInTags,_that.userTags,_that.automaticTags,_that.activeQueueId,_that.currentQueueSongs,_that.queueDisplayItems,_that.cachedCurrentIndex,_that.cachedRemoveAfterPlay,_that.playbackMode,_that.isLoading,_that.error,_that.selectedItemIds,_that.selectionModeActive);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<Tag> allTags,  List<Tag> builtInTags,  List<Tag> userTags,  List<Tag> automaticTags,  String activeQueueId,  List<SongUnit> currentQueueSongs,  List<QueueDisplayItem> queueDisplayItems,  int cachedCurrentIndex,  bool cachedRemoveAfterPlay,  PlaybackMode playbackMode,  bool isLoading,  String? error,  Set<String> selectedItemIds,  bool selectionModeActive)  $default,) {final _that = this;
switch (_that) {
case _TagState():
return $default(_that.allTags,_that.builtInTags,_that.userTags,_that.automaticTags,_that.activeQueueId,_that.currentQueueSongs,_that.queueDisplayItems,_that.cachedCurrentIndex,_that.cachedRemoveAfterPlay,_that.playbackMode,_that.isLoading,_that.error,_that.selectedItemIds,_that.selectionModeActive);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<Tag> allTags,  List<Tag> builtInTags,  List<Tag> userTags,  List<Tag> automaticTags,  String activeQueueId,  List<SongUnit> currentQueueSongs,  List<QueueDisplayItem> queueDisplayItems,  int cachedCurrentIndex,  bool cachedRemoveAfterPlay,  PlaybackMode playbackMode,  bool isLoading,  String? error,  Set<String> selectedItemIds,  bool selectionModeActive)?  $default,) {final _that = this;
switch (_that) {
case _TagState() when $default != null:
return $default(_that.allTags,_that.builtInTags,_that.userTags,_that.automaticTags,_that.activeQueueId,_that.currentQueueSongs,_that.queueDisplayItems,_that.cachedCurrentIndex,_that.cachedRemoveAfterPlay,_that.playbackMode,_that.isLoading,_that.error,_that.selectedItemIds,_that.selectionModeActive);case _:
  return null;

}
}

}

/// @nodoc


class _TagState with DiagnosticableTreeMixin implements TagState {
  const _TagState({final  List<Tag> allTags = const [], final  List<Tag> builtInTags = const [], final  List<Tag> userTags = const [], final  List<Tag> automaticTags = const [], this.activeQueueId = 'default', final  List<SongUnit> currentQueueSongs = const [], final  List<QueueDisplayItem> queueDisplayItems = const [], this.cachedCurrentIndex = -1, this.cachedRemoveAfterPlay = false, this.playbackMode = PlaybackMode.sequential, this.isLoading = false, this.error, final  Set<String> selectedItemIds = const {}, this.selectionModeActive = false}): _allTags = allTags,_builtInTags = builtInTags,_userTags = userTags,_automaticTags = automaticTags,_currentQueueSongs = currentQueueSongs,_queueDisplayItems = queueDisplayItems,_selectedItemIds = selectedItemIds;
  

 final  List<Tag> _allTags;
@override@JsonKey() List<Tag> get allTags {
  if (_allTags is EqualUnmodifiableListView) return _allTags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_allTags);
}

 final  List<Tag> _builtInTags;
@override@JsonKey() List<Tag> get builtInTags {
  if (_builtInTags is EqualUnmodifiableListView) return _builtInTags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_builtInTags);
}

 final  List<Tag> _userTags;
@override@JsonKey() List<Tag> get userTags {
  if (_userTags is EqualUnmodifiableListView) return _userTags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_userTags);
}

 final  List<Tag> _automaticTags;
@override@JsonKey() List<Tag> get automaticTags {
  if (_automaticTags is EqualUnmodifiableListView) return _automaticTags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_automaticTags);
}

@override@JsonKey() final  String activeQueueId;
 final  List<SongUnit> _currentQueueSongs;
@override@JsonKey() List<SongUnit> get currentQueueSongs {
  if (_currentQueueSongs is EqualUnmodifiableListView) return _currentQueueSongs;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_currentQueueSongs);
}

 final  List<QueueDisplayItem> _queueDisplayItems;
@override@JsonKey() List<QueueDisplayItem> get queueDisplayItems {
  if (_queueDisplayItems is EqualUnmodifiableListView) return _queueDisplayItems;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_queueDisplayItems);
}

@override@JsonKey() final  int cachedCurrentIndex;
@override@JsonKey() final  bool cachedRemoveAfterPlay;
@override@JsonKey() final  PlaybackMode playbackMode;
@override@JsonKey() final  bool isLoading;
@override final  String? error;
 final  Set<String> _selectedItemIds;
@override@JsonKey() Set<String> get selectedItemIds {
  if (_selectedItemIds is EqualUnmodifiableSetView) return _selectedItemIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_selectedItemIds);
}

@override@JsonKey() final  bool selectionModeActive;

/// Create a copy of TagState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TagStateCopyWith<_TagState> get copyWith => __$TagStateCopyWithImpl<_TagState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  properties
    ..add(DiagnosticsProperty('type', 'TagState'))
    ..add(DiagnosticsProperty('allTags', allTags))..add(DiagnosticsProperty('builtInTags', builtInTags))..add(DiagnosticsProperty('userTags', userTags))..add(DiagnosticsProperty('automaticTags', automaticTags))..add(DiagnosticsProperty('activeQueueId', activeQueueId))..add(DiagnosticsProperty('currentQueueSongs', currentQueueSongs))..add(DiagnosticsProperty('queueDisplayItems', queueDisplayItems))..add(DiagnosticsProperty('cachedCurrentIndex', cachedCurrentIndex))..add(DiagnosticsProperty('cachedRemoveAfterPlay', cachedRemoveAfterPlay))..add(DiagnosticsProperty('playbackMode', playbackMode))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('error', error))..add(DiagnosticsProperty('selectedItemIds', selectedItemIds))..add(DiagnosticsProperty('selectionModeActive', selectionModeActive));
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _TagState&&const DeepCollectionEquality().equals(other._allTags, _allTags)&&const DeepCollectionEquality().equals(other._builtInTags, _builtInTags)&&const DeepCollectionEquality().equals(other._userTags, _userTags)&&const DeepCollectionEquality().equals(other._automaticTags, _automaticTags)&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId)&&const DeepCollectionEquality().equals(other._currentQueueSongs, _currentQueueSongs)&&const DeepCollectionEquality().equals(other._queueDisplayItems, _queueDisplayItems)&&(identical(other.cachedCurrentIndex, cachedCurrentIndex) || other.cachedCurrentIndex == cachedCurrentIndex)&&(identical(other.cachedRemoveAfterPlay, cachedRemoveAfterPlay) || other.cachedRemoveAfterPlay == cachedRemoveAfterPlay)&&(identical(other.playbackMode, playbackMode) || other.playbackMode == playbackMode)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.error, error) || other.error == error)&&const DeepCollectionEquality().equals(other._selectedItemIds, _selectedItemIds)&&(identical(other.selectionModeActive, selectionModeActive) || other.selectionModeActive == selectionModeActive));
}


@override
int get hashCode => Object.hash(runtimeType,const DeepCollectionEquality().hash(_allTags),const DeepCollectionEquality().hash(_builtInTags),const DeepCollectionEquality().hash(_userTags),const DeepCollectionEquality().hash(_automaticTags),activeQueueId,const DeepCollectionEquality().hash(_currentQueueSongs),const DeepCollectionEquality().hash(_queueDisplayItems),cachedCurrentIndex,cachedRemoveAfterPlay,playbackMode,isLoading,error,const DeepCollectionEquality().hash(_selectedItemIds),selectionModeActive);

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  return 'TagState(allTags: $allTags, builtInTags: $builtInTags, userTags: $userTags, automaticTags: $automaticTags, activeQueueId: $activeQueueId, currentQueueSongs: $currentQueueSongs, queueDisplayItems: $queueDisplayItems, cachedCurrentIndex: $cachedCurrentIndex, cachedRemoveAfterPlay: $cachedRemoveAfterPlay, playbackMode: $playbackMode, isLoading: $isLoading, error: $error, selectedItemIds: $selectedItemIds, selectionModeActive: $selectionModeActive)';
}


}

/// @nodoc
abstract mixin class _$TagStateCopyWith<$Res> implements $TagStateCopyWith<$Res> {
  factory _$TagStateCopyWith(_TagState value, $Res Function(_TagState) _then) = __$TagStateCopyWithImpl;
@override @useResult
$Res call({
 List<Tag> allTags, List<Tag> builtInTags, List<Tag> userTags, List<Tag> automaticTags, String activeQueueId, List<SongUnit> currentQueueSongs, List<QueueDisplayItem> queueDisplayItems, int cachedCurrentIndex, bool cachedRemoveAfterPlay, PlaybackMode playbackMode, bool isLoading, String? error, Set<String> selectedItemIds, bool selectionModeActive
});




}
/// @nodoc
class __$TagStateCopyWithImpl<$Res>
    implements _$TagStateCopyWith<$Res> {
  __$TagStateCopyWithImpl(this._self, this._then);

  final _TagState _self;
  final $Res Function(_TagState) _then;

/// Create a copy of TagState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? allTags = null,Object? builtInTags = null,Object? userTags = null,Object? automaticTags = null,Object? activeQueueId = null,Object? currentQueueSongs = null,Object? queueDisplayItems = null,Object? cachedCurrentIndex = null,Object? cachedRemoveAfterPlay = null,Object? playbackMode = null,Object? isLoading = null,Object? error = freezed,Object? selectedItemIds = null,Object? selectionModeActive = null,}) {
  return _then(_TagState(
allTags: null == allTags ? _self._allTags : allTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,builtInTags: null == builtInTags ? _self._builtInTags : builtInTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,userTags: null == userTags ? _self._userTags : userTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,automaticTags: null == automaticTags ? _self._automaticTags : automaticTags // ignore: cast_nullable_to_non_nullable
as List<Tag>,activeQueueId: null == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String,currentQueueSongs: null == currentQueueSongs ? _self._currentQueueSongs : currentQueueSongs // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,queueDisplayItems: null == queueDisplayItems ? _self._queueDisplayItems : queueDisplayItems // ignore: cast_nullable_to_non_nullable
as List<QueueDisplayItem>,cachedCurrentIndex: null == cachedCurrentIndex ? _self.cachedCurrentIndex : cachedCurrentIndex // ignore: cast_nullable_to_non_nullable
as int,cachedRemoveAfterPlay: null == cachedRemoveAfterPlay ? _self.cachedRemoveAfterPlay : cachedRemoveAfterPlay // ignore: cast_nullable_to_non_nullable
as bool,playbackMode: null == playbackMode ? _self.playbackMode : playbackMode // ignore: cast_nullable_to_non_nullable
as PlaybackMode,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,selectedItemIds: null == selectedItemIds ? _self._selectedItemIds : selectedItemIds // ignore: cast_nullable_to_non_nullable
as Set<String>,selectionModeActive: null == selectionModeActive ? _self.selectionModeActive : selectionModeActive // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
