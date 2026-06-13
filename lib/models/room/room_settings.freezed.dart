// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'room_settings.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$RoomSettings {

 LyricsMode get lyricsMode; DisplayMode get displayMode; bool get enableLyricsProgress; PlaybackDeviceRouting get playbackDeviceRouting; ParticipantPermissions get defaultParticipantPermissions; String? get activeQueueId;/// Diameter (px) of the countdown dot indicator.
 double get countdownDotSize;/// Gap in seconds required to trigger the countdown indicator.
 int get countdownThreshold;/// How many seconds of countdown dots to show before the next line.
 int get countdownDisplaySeconds;/// Gap in seconds to show the next lyric line preview.
/// When gap <= threshold, show next line as preview on the opposite side.
 int get nextLyricPreviewThreshold;/// Seconds to keep a completed lyric line visible before it disappears.
 int get lyricFadeDelay;/// Skip intro breaks (first break event) during playback.
 bool get skipIntro;/// Skip bridge breaks during playback.
 bool get skipBridge;/// Skip outro breaks (last break event) during playback.
 bool get skipOutro;/// Seconds of break to play before jumping (keeps the beginning of the break).
 int get breakKeepBeginning;/// Seconds before break end to jump to (keeps the end of the break).
 int get breakKeepEnd;
/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RoomSettingsCopyWith<RoomSettings> get copyWith => _$RoomSettingsCopyWithImpl<RoomSettings>(this as RoomSettings, _$identity);

  /// Serializes this RoomSettings to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RoomSettings&&(identical(other.lyricsMode, lyricsMode) || other.lyricsMode == lyricsMode)&&(identical(other.displayMode, displayMode) || other.displayMode == displayMode)&&(identical(other.enableLyricsProgress, enableLyricsProgress) || other.enableLyricsProgress == enableLyricsProgress)&&(identical(other.playbackDeviceRouting, playbackDeviceRouting) || other.playbackDeviceRouting == playbackDeviceRouting)&&(identical(other.defaultParticipantPermissions, defaultParticipantPermissions) || other.defaultParticipantPermissions == defaultParticipantPermissions)&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId)&&(identical(other.countdownDotSize, countdownDotSize) || other.countdownDotSize == countdownDotSize)&&(identical(other.countdownThreshold, countdownThreshold) || other.countdownThreshold == countdownThreshold)&&(identical(other.countdownDisplaySeconds, countdownDisplaySeconds) || other.countdownDisplaySeconds == countdownDisplaySeconds)&&(identical(other.nextLyricPreviewThreshold, nextLyricPreviewThreshold) || other.nextLyricPreviewThreshold == nextLyricPreviewThreshold)&&(identical(other.lyricFadeDelay, lyricFadeDelay) || other.lyricFadeDelay == lyricFadeDelay)&&(identical(other.skipIntro, skipIntro) || other.skipIntro == skipIntro)&&(identical(other.skipBridge, skipBridge) || other.skipBridge == skipBridge)&&(identical(other.skipOutro, skipOutro) || other.skipOutro == skipOutro)&&(identical(other.breakKeepBeginning, breakKeepBeginning) || other.breakKeepBeginning == breakKeepBeginning)&&(identical(other.breakKeepEnd, breakKeepEnd) || other.breakKeepEnd == breakKeepEnd));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,lyricsMode,displayMode,enableLyricsProgress,playbackDeviceRouting,defaultParticipantPermissions,activeQueueId,countdownDotSize,countdownThreshold,countdownDisplaySeconds,nextLyricPreviewThreshold,lyricFadeDelay,skipIntro,skipBridge,skipOutro,breakKeepBeginning,breakKeepEnd);

@override
String toString() {
  return 'RoomSettings(lyricsMode: $lyricsMode, displayMode: $displayMode, enableLyricsProgress: $enableLyricsProgress, playbackDeviceRouting: $playbackDeviceRouting, defaultParticipantPermissions: $defaultParticipantPermissions, activeQueueId: $activeQueueId, countdownDotSize: $countdownDotSize, countdownThreshold: $countdownThreshold, countdownDisplaySeconds: $countdownDisplaySeconds, nextLyricPreviewThreshold: $nextLyricPreviewThreshold, lyricFadeDelay: $lyricFadeDelay, skipIntro: $skipIntro, skipBridge: $skipBridge, skipOutro: $skipOutro, breakKeepBeginning: $breakKeepBeginning, breakKeepEnd: $breakKeepEnd)';
}


}

/// @nodoc
abstract mixin class $RoomSettingsCopyWith<$Res>  {
  factory $RoomSettingsCopyWith(RoomSettings value, $Res Function(RoomSettings) _then) = _$RoomSettingsCopyWithImpl;
@useResult
$Res call({
 LyricsMode lyricsMode, DisplayMode displayMode, bool enableLyricsProgress, PlaybackDeviceRouting playbackDeviceRouting, ParticipantPermissions defaultParticipantPermissions, String? activeQueueId, double countdownDotSize, int countdownThreshold, int countdownDisplaySeconds, int nextLyricPreviewThreshold, int lyricFadeDelay, bool skipIntro, bool skipBridge, bool skipOutro, int breakKeepBeginning, int breakKeepEnd
});


$PlaybackDeviceRoutingCopyWith<$Res> get playbackDeviceRouting;$ParticipantPermissionsCopyWith<$Res> get defaultParticipantPermissions;

}
/// @nodoc
class _$RoomSettingsCopyWithImpl<$Res>
    implements $RoomSettingsCopyWith<$Res> {
  _$RoomSettingsCopyWithImpl(this._self, this._then);

  final RoomSettings _self;
  final $Res Function(RoomSettings) _then;

/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? lyricsMode = null,Object? displayMode = null,Object? enableLyricsProgress = null,Object? playbackDeviceRouting = null,Object? defaultParticipantPermissions = null,Object? activeQueueId = freezed,Object? countdownDotSize = null,Object? countdownThreshold = null,Object? countdownDisplaySeconds = null,Object? nextLyricPreviewThreshold = null,Object? lyricFadeDelay = null,Object? skipIntro = null,Object? skipBridge = null,Object? skipOutro = null,Object? breakKeepBeginning = null,Object? breakKeepEnd = null,}) {
  return _then(_self.copyWith(
lyricsMode: null == lyricsMode ? _self.lyricsMode : lyricsMode // ignore: cast_nullable_to_non_nullable
as LyricsMode,displayMode: null == displayMode ? _self.displayMode : displayMode // ignore: cast_nullable_to_non_nullable
as DisplayMode,enableLyricsProgress: null == enableLyricsProgress ? _self.enableLyricsProgress : enableLyricsProgress // ignore: cast_nullable_to_non_nullable
as bool,playbackDeviceRouting: null == playbackDeviceRouting ? _self.playbackDeviceRouting : playbackDeviceRouting // ignore: cast_nullable_to_non_nullable
as PlaybackDeviceRouting,defaultParticipantPermissions: null == defaultParticipantPermissions ? _self.defaultParticipantPermissions : defaultParticipantPermissions // ignore: cast_nullable_to_non_nullable
as ParticipantPermissions,activeQueueId: freezed == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String?,countdownDotSize: null == countdownDotSize ? _self.countdownDotSize : countdownDotSize // ignore: cast_nullable_to_non_nullable
as double,countdownThreshold: null == countdownThreshold ? _self.countdownThreshold : countdownThreshold // ignore: cast_nullable_to_non_nullable
as int,countdownDisplaySeconds: null == countdownDisplaySeconds ? _self.countdownDisplaySeconds : countdownDisplaySeconds // ignore: cast_nullable_to_non_nullable
as int,nextLyricPreviewThreshold: null == nextLyricPreviewThreshold ? _self.nextLyricPreviewThreshold : nextLyricPreviewThreshold // ignore: cast_nullable_to_non_nullable
as int,lyricFadeDelay: null == lyricFadeDelay ? _self.lyricFadeDelay : lyricFadeDelay // ignore: cast_nullable_to_non_nullable
as int,skipIntro: null == skipIntro ? _self.skipIntro : skipIntro // ignore: cast_nullable_to_non_nullable
as bool,skipBridge: null == skipBridge ? _self.skipBridge : skipBridge // ignore: cast_nullable_to_non_nullable
as bool,skipOutro: null == skipOutro ? _self.skipOutro : skipOutro // ignore: cast_nullable_to_non_nullable
as bool,breakKeepBeginning: null == breakKeepBeginning ? _self.breakKeepBeginning : breakKeepBeginning // ignore: cast_nullable_to_non_nullable
as int,breakKeepEnd: null == breakKeepEnd ? _self.breakKeepEnd : breakKeepEnd // ignore: cast_nullable_to_non_nullable
as int,
  ));
}
/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaybackDeviceRoutingCopyWith<$Res> get playbackDeviceRouting {
  
  return $PlaybackDeviceRoutingCopyWith<$Res>(_self.playbackDeviceRouting, (value) {
    return _then(_self.copyWith(playbackDeviceRouting: value));
  });
}/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ParticipantPermissionsCopyWith<$Res> get defaultParticipantPermissions {
  
  return $ParticipantPermissionsCopyWith<$Res>(_self.defaultParticipantPermissions, (value) {
    return _then(_self.copyWith(defaultParticipantPermissions: value));
  });
}
}


/// Adds pattern-matching-related methods to [RoomSettings].
extension RoomSettingsPatterns on RoomSettings {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _RoomSettings value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _RoomSettings() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _RoomSettings value)  $default,){
final _that = this;
switch (_that) {
case _RoomSettings():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _RoomSettings value)?  $default,){
final _that = this;
switch (_that) {
case _RoomSettings() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( LyricsMode lyricsMode,  DisplayMode displayMode,  bool enableLyricsProgress,  PlaybackDeviceRouting playbackDeviceRouting,  ParticipantPermissions defaultParticipantPermissions,  String? activeQueueId,  double countdownDotSize,  int countdownThreshold,  int countdownDisplaySeconds,  int nextLyricPreviewThreshold,  int lyricFadeDelay,  bool skipIntro,  bool skipBridge,  bool skipOutro,  int breakKeepBeginning,  int breakKeepEnd)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _RoomSettings() when $default != null:
return $default(_that.lyricsMode,_that.displayMode,_that.enableLyricsProgress,_that.playbackDeviceRouting,_that.defaultParticipantPermissions,_that.activeQueueId,_that.countdownDotSize,_that.countdownThreshold,_that.countdownDisplaySeconds,_that.nextLyricPreviewThreshold,_that.lyricFadeDelay,_that.skipIntro,_that.skipBridge,_that.skipOutro,_that.breakKeepBeginning,_that.breakKeepEnd);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( LyricsMode lyricsMode,  DisplayMode displayMode,  bool enableLyricsProgress,  PlaybackDeviceRouting playbackDeviceRouting,  ParticipantPermissions defaultParticipantPermissions,  String? activeQueueId,  double countdownDotSize,  int countdownThreshold,  int countdownDisplaySeconds,  int nextLyricPreviewThreshold,  int lyricFadeDelay,  bool skipIntro,  bool skipBridge,  bool skipOutro,  int breakKeepBeginning,  int breakKeepEnd)  $default,) {final _that = this;
switch (_that) {
case _RoomSettings():
return $default(_that.lyricsMode,_that.displayMode,_that.enableLyricsProgress,_that.playbackDeviceRouting,_that.defaultParticipantPermissions,_that.activeQueueId,_that.countdownDotSize,_that.countdownThreshold,_that.countdownDisplaySeconds,_that.nextLyricPreviewThreshold,_that.lyricFadeDelay,_that.skipIntro,_that.skipBridge,_that.skipOutro,_that.breakKeepBeginning,_that.breakKeepEnd);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( LyricsMode lyricsMode,  DisplayMode displayMode,  bool enableLyricsProgress,  PlaybackDeviceRouting playbackDeviceRouting,  ParticipantPermissions defaultParticipantPermissions,  String? activeQueueId,  double countdownDotSize,  int countdownThreshold,  int countdownDisplaySeconds,  int nextLyricPreviewThreshold,  int lyricFadeDelay,  bool skipIntro,  bool skipBridge,  bool skipOutro,  int breakKeepBeginning,  int breakKeepEnd)?  $default,) {final _that = this;
switch (_that) {
case _RoomSettings() when $default != null:
return $default(_that.lyricsMode,_that.displayMode,_that.enableLyricsProgress,_that.playbackDeviceRouting,_that.defaultParticipantPermissions,_that.activeQueueId,_that.countdownDotSize,_that.countdownThreshold,_that.countdownDisplaySeconds,_that.nextLyricPreviewThreshold,_that.lyricFadeDelay,_that.skipIntro,_that.skipBridge,_that.skipOutro,_that.breakKeepBeginning,_that.breakKeepEnd);case _:
  return null;

}
}

}

/// @nodoc

@JsonSerializable(explicitToJson: true)
class _RoomSettings implements RoomSettings {
  const _RoomSettings({this.lyricsMode = LyricsMode.off, this.displayMode = DisplayMode.enabled, this.enableLyricsProgress = false, this.playbackDeviceRouting = const PlaybackDeviceRouting(), this.defaultParticipantPermissions = const ParticipantPermissions(), this.activeQueueId, this.countdownDotSize = 20, this.countdownThreshold = 5, this.countdownDisplaySeconds = 3, this.nextLyricPreviewThreshold = 10, this.lyricFadeDelay = 3, this.skipIntro = false, this.skipBridge = false, this.skipOutro = false, this.breakKeepBeginning = 1, this.breakKeepEnd = 5});
  factory _RoomSettings.fromJson(Map<String, dynamic> json) => _$RoomSettingsFromJson(json);

@override@JsonKey() final  LyricsMode lyricsMode;
@override@JsonKey() final  DisplayMode displayMode;
@override@JsonKey() final  bool enableLyricsProgress;
@override@JsonKey() final  PlaybackDeviceRouting playbackDeviceRouting;
@override@JsonKey() final  ParticipantPermissions defaultParticipantPermissions;
@override final  String? activeQueueId;
/// Diameter (px) of the countdown dot indicator.
@override@JsonKey() final  double countdownDotSize;
/// Gap in seconds required to trigger the countdown indicator.
@override@JsonKey() final  int countdownThreshold;
/// How many seconds of countdown dots to show before the next line.
@override@JsonKey() final  int countdownDisplaySeconds;
/// Gap in seconds to show the next lyric line preview.
/// When gap <= threshold, show next line as preview on the opposite side.
@override@JsonKey() final  int nextLyricPreviewThreshold;
/// Seconds to keep a completed lyric line visible before it disappears.
@override@JsonKey() final  int lyricFadeDelay;
/// Skip intro breaks (first break event) during playback.
@override@JsonKey() final  bool skipIntro;
/// Skip bridge breaks during playback.
@override@JsonKey() final  bool skipBridge;
/// Skip outro breaks (last break event) during playback.
@override@JsonKey() final  bool skipOutro;
/// Seconds of break to play before jumping (keeps the beginning of the break).
@override@JsonKey() final  int breakKeepBeginning;
/// Seconds before break end to jump to (keeps the end of the break).
@override@JsonKey() final  int breakKeepEnd;

/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RoomSettingsCopyWith<_RoomSettings> get copyWith => __$RoomSettingsCopyWithImpl<_RoomSettings>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$RoomSettingsToJson(this, );
}

@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _RoomSettings&&(identical(other.lyricsMode, lyricsMode) || other.lyricsMode == lyricsMode)&&(identical(other.displayMode, displayMode) || other.displayMode == displayMode)&&(identical(other.enableLyricsProgress, enableLyricsProgress) || other.enableLyricsProgress == enableLyricsProgress)&&(identical(other.playbackDeviceRouting, playbackDeviceRouting) || other.playbackDeviceRouting == playbackDeviceRouting)&&(identical(other.defaultParticipantPermissions, defaultParticipantPermissions) || other.defaultParticipantPermissions == defaultParticipantPermissions)&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId)&&(identical(other.countdownDotSize, countdownDotSize) || other.countdownDotSize == countdownDotSize)&&(identical(other.countdownThreshold, countdownThreshold) || other.countdownThreshold == countdownThreshold)&&(identical(other.countdownDisplaySeconds, countdownDisplaySeconds) || other.countdownDisplaySeconds == countdownDisplaySeconds)&&(identical(other.nextLyricPreviewThreshold, nextLyricPreviewThreshold) || other.nextLyricPreviewThreshold == nextLyricPreviewThreshold)&&(identical(other.lyricFadeDelay, lyricFadeDelay) || other.lyricFadeDelay == lyricFadeDelay)&&(identical(other.skipIntro, skipIntro) || other.skipIntro == skipIntro)&&(identical(other.skipBridge, skipBridge) || other.skipBridge == skipBridge)&&(identical(other.skipOutro, skipOutro) || other.skipOutro == skipOutro)&&(identical(other.breakKeepBeginning, breakKeepBeginning) || other.breakKeepBeginning == breakKeepBeginning)&&(identical(other.breakKeepEnd, breakKeepEnd) || other.breakKeepEnd == breakKeepEnd));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,lyricsMode,displayMode,enableLyricsProgress,playbackDeviceRouting,defaultParticipantPermissions,activeQueueId,countdownDotSize,countdownThreshold,countdownDisplaySeconds,nextLyricPreviewThreshold,lyricFadeDelay,skipIntro,skipBridge,skipOutro,breakKeepBeginning,breakKeepEnd);

@override
String toString() {
  return 'RoomSettings(lyricsMode: $lyricsMode, displayMode: $displayMode, enableLyricsProgress: $enableLyricsProgress, playbackDeviceRouting: $playbackDeviceRouting, defaultParticipantPermissions: $defaultParticipantPermissions, activeQueueId: $activeQueueId, countdownDotSize: $countdownDotSize, countdownThreshold: $countdownThreshold, countdownDisplaySeconds: $countdownDisplaySeconds, nextLyricPreviewThreshold: $nextLyricPreviewThreshold, lyricFadeDelay: $lyricFadeDelay, skipIntro: $skipIntro, skipBridge: $skipBridge, skipOutro: $skipOutro, breakKeepBeginning: $breakKeepBeginning, breakKeepEnd: $breakKeepEnd)';
}


}

/// @nodoc
abstract mixin class _$RoomSettingsCopyWith<$Res> implements $RoomSettingsCopyWith<$Res> {
  factory _$RoomSettingsCopyWith(_RoomSettings value, $Res Function(_RoomSettings) _then) = __$RoomSettingsCopyWithImpl;
@override @useResult
$Res call({
 LyricsMode lyricsMode, DisplayMode displayMode, bool enableLyricsProgress, PlaybackDeviceRouting playbackDeviceRouting, ParticipantPermissions defaultParticipantPermissions, String? activeQueueId, double countdownDotSize, int countdownThreshold, int countdownDisplaySeconds, int nextLyricPreviewThreshold, int lyricFadeDelay, bool skipIntro, bool skipBridge, bool skipOutro, int breakKeepBeginning, int breakKeepEnd
});


@override $PlaybackDeviceRoutingCopyWith<$Res> get playbackDeviceRouting;@override $ParticipantPermissionsCopyWith<$Res> get defaultParticipantPermissions;

}
/// @nodoc
class __$RoomSettingsCopyWithImpl<$Res>
    implements _$RoomSettingsCopyWith<$Res> {
  __$RoomSettingsCopyWithImpl(this._self, this._then);

  final _RoomSettings _self;
  final $Res Function(_RoomSettings) _then;

/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? lyricsMode = null,Object? displayMode = null,Object? enableLyricsProgress = null,Object? playbackDeviceRouting = null,Object? defaultParticipantPermissions = null,Object? activeQueueId = freezed,Object? countdownDotSize = null,Object? countdownThreshold = null,Object? countdownDisplaySeconds = null,Object? nextLyricPreviewThreshold = null,Object? lyricFadeDelay = null,Object? skipIntro = null,Object? skipBridge = null,Object? skipOutro = null,Object? breakKeepBeginning = null,Object? breakKeepEnd = null,}) {
  return _then(_RoomSettings(
lyricsMode: null == lyricsMode ? _self.lyricsMode : lyricsMode // ignore: cast_nullable_to_non_nullable
as LyricsMode,displayMode: null == displayMode ? _self.displayMode : displayMode // ignore: cast_nullable_to_non_nullable
as DisplayMode,enableLyricsProgress: null == enableLyricsProgress ? _self.enableLyricsProgress : enableLyricsProgress // ignore: cast_nullable_to_non_nullable
as bool,playbackDeviceRouting: null == playbackDeviceRouting ? _self.playbackDeviceRouting : playbackDeviceRouting // ignore: cast_nullable_to_non_nullable
as PlaybackDeviceRouting,defaultParticipantPermissions: null == defaultParticipantPermissions ? _self.defaultParticipantPermissions : defaultParticipantPermissions // ignore: cast_nullable_to_non_nullable
as ParticipantPermissions,activeQueueId: freezed == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String?,countdownDotSize: null == countdownDotSize ? _self.countdownDotSize : countdownDotSize // ignore: cast_nullable_to_non_nullable
as double,countdownThreshold: null == countdownThreshold ? _self.countdownThreshold : countdownThreshold // ignore: cast_nullable_to_non_nullable
as int,countdownDisplaySeconds: null == countdownDisplaySeconds ? _self.countdownDisplaySeconds : countdownDisplaySeconds // ignore: cast_nullable_to_non_nullable
as int,nextLyricPreviewThreshold: null == nextLyricPreviewThreshold ? _self.nextLyricPreviewThreshold : nextLyricPreviewThreshold // ignore: cast_nullable_to_non_nullable
as int,lyricFadeDelay: null == lyricFadeDelay ? _self.lyricFadeDelay : lyricFadeDelay // ignore: cast_nullable_to_non_nullable
as int,skipIntro: null == skipIntro ? _self.skipIntro : skipIntro // ignore: cast_nullable_to_non_nullable
as bool,skipBridge: null == skipBridge ? _self.skipBridge : skipBridge // ignore: cast_nullable_to_non_nullable
as bool,skipOutro: null == skipOutro ? _self.skipOutro : skipOutro // ignore: cast_nullable_to_non_nullable
as bool,breakKeepBeginning: null == breakKeepBeginning ? _self.breakKeepBeginning : breakKeepBeginning // ignore: cast_nullable_to_non_nullable
as int,breakKeepEnd: null == breakKeepEnd ? _self.breakKeepEnd : breakKeepEnd // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PlaybackDeviceRoutingCopyWith<$Res> get playbackDeviceRouting {
  
  return $PlaybackDeviceRoutingCopyWith<$Res>(_self.playbackDeviceRouting, (value) {
    return _then(_self.copyWith(playbackDeviceRouting: value));
  });
}/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ParticipantPermissionsCopyWith<$Res> get defaultParticipantPermissions {
  
  return $ParticipantPermissionsCopyWith<$Res>(_self.defaultParticipantPermissions, (value) {
    return _then(_self.copyWith(defaultParticipantPermissions: value));
  });
}
}

// dart format on
