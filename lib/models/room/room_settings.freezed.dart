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

 LyricsMode get lyricsMode; DisplayMode get displayMode; bool get ktvMode; bool get enableLyricsProgress; PlaybackDeviceRouting get playbackDeviceRouting; ParticipantPermissions get defaultParticipantPermissions; String? get activeQueueId;
/// Create a copy of RoomSettings
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RoomSettingsCopyWith<RoomSettings> get copyWith => _$RoomSettingsCopyWithImpl<RoomSettings>(this as RoomSettings, _$identity);

  /// Serializes this RoomSettings to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RoomSettings&&(identical(other.lyricsMode, lyricsMode) || other.lyricsMode == lyricsMode)&&(identical(other.displayMode, displayMode) || other.displayMode == displayMode)&&(identical(other.ktvMode, ktvMode) || other.ktvMode == ktvMode)&&(identical(other.enableLyricsProgress, enableLyricsProgress) || other.enableLyricsProgress == enableLyricsProgress)&&(identical(other.playbackDeviceRouting, playbackDeviceRouting) || other.playbackDeviceRouting == playbackDeviceRouting)&&(identical(other.defaultParticipantPermissions, defaultParticipantPermissions) || other.defaultParticipantPermissions == defaultParticipantPermissions)&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,lyricsMode,displayMode,ktvMode,enableLyricsProgress,playbackDeviceRouting,defaultParticipantPermissions,activeQueueId);

@override
String toString() {
  return 'RoomSettings(lyricsMode: $lyricsMode, displayMode: $displayMode, ktvMode: $ktvMode, enableLyricsProgress: $enableLyricsProgress, playbackDeviceRouting: $playbackDeviceRouting, defaultParticipantPermissions: $defaultParticipantPermissions, activeQueueId: $activeQueueId)';
}


}

/// @nodoc
abstract mixin class $RoomSettingsCopyWith<$Res>  {
  factory $RoomSettingsCopyWith(RoomSettings value, $Res Function(RoomSettings) _then) = _$RoomSettingsCopyWithImpl;
@useResult
$Res call({
 LyricsMode lyricsMode, DisplayMode displayMode, bool ktvMode, bool enableLyricsProgress, PlaybackDeviceRouting playbackDeviceRouting, ParticipantPermissions defaultParticipantPermissions, String? activeQueueId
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
@pragma('vm:prefer-inline') @override $Res call({Object? lyricsMode = null,Object? displayMode = null,Object? ktvMode = null,Object? enableLyricsProgress = null,Object? playbackDeviceRouting = null,Object? defaultParticipantPermissions = null,Object? activeQueueId = freezed,}) {
  return _then(_self.copyWith(
lyricsMode: null == lyricsMode ? _self.lyricsMode : lyricsMode // ignore: cast_nullable_to_non_nullable
as LyricsMode,displayMode: null == displayMode ? _self.displayMode : displayMode // ignore: cast_nullable_to_non_nullable
as DisplayMode,ktvMode: null == ktvMode ? _self.ktvMode : ktvMode // ignore: cast_nullable_to_non_nullable
as bool,enableLyricsProgress: null == enableLyricsProgress ? _self.enableLyricsProgress : enableLyricsProgress // ignore: cast_nullable_to_non_nullable
as bool,playbackDeviceRouting: null == playbackDeviceRouting ? _self.playbackDeviceRouting : playbackDeviceRouting // ignore: cast_nullable_to_non_nullable
as PlaybackDeviceRouting,defaultParticipantPermissions: null == defaultParticipantPermissions ? _self.defaultParticipantPermissions : defaultParticipantPermissions // ignore: cast_nullable_to_non_nullable
as ParticipantPermissions,activeQueueId: freezed == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String?,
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( LyricsMode lyricsMode,  DisplayMode displayMode,  bool ktvMode,  bool enableLyricsProgress,  PlaybackDeviceRouting playbackDeviceRouting,  ParticipantPermissions defaultParticipantPermissions,  String? activeQueueId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _RoomSettings() when $default != null:
return $default(_that.lyricsMode,_that.displayMode,_that.ktvMode,_that.enableLyricsProgress,_that.playbackDeviceRouting,_that.defaultParticipantPermissions,_that.activeQueueId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( LyricsMode lyricsMode,  DisplayMode displayMode,  bool ktvMode,  bool enableLyricsProgress,  PlaybackDeviceRouting playbackDeviceRouting,  ParticipantPermissions defaultParticipantPermissions,  String? activeQueueId)  $default,) {final _that = this;
switch (_that) {
case _RoomSettings():
return $default(_that.lyricsMode,_that.displayMode,_that.ktvMode,_that.enableLyricsProgress,_that.playbackDeviceRouting,_that.defaultParticipantPermissions,_that.activeQueueId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( LyricsMode lyricsMode,  DisplayMode displayMode,  bool ktvMode,  bool enableLyricsProgress,  PlaybackDeviceRouting playbackDeviceRouting,  ParticipantPermissions defaultParticipantPermissions,  String? activeQueueId)?  $default,) {final _that = this;
switch (_that) {
case _RoomSettings() when $default != null:
return $default(_that.lyricsMode,_that.displayMode,_that.ktvMode,_that.enableLyricsProgress,_that.playbackDeviceRouting,_that.defaultParticipantPermissions,_that.activeQueueId);case _:
  return null;

}
}

}

/// @nodoc

@JsonSerializable(explicitToJson: true)
class _RoomSettings implements RoomSettings {
  const _RoomSettings({this.lyricsMode = LyricsMode.off, this.displayMode = DisplayMode.enabled, this.ktvMode = false, this.enableLyricsProgress = false, this.playbackDeviceRouting = const PlaybackDeviceRouting(), this.defaultParticipantPermissions = const ParticipantPermissions(), this.activeQueueId});
  factory _RoomSettings.fromJson(Map<String, dynamic> json) => _$RoomSettingsFromJson(json);

@override@JsonKey() final  LyricsMode lyricsMode;
@override@JsonKey() final  DisplayMode displayMode;
@override@JsonKey() final  bool ktvMode;
@override@JsonKey() final  bool enableLyricsProgress;
@override@JsonKey() final  PlaybackDeviceRouting playbackDeviceRouting;
@override@JsonKey() final  ParticipantPermissions defaultParticipantPermissions;
@override final  String? activeQueueId;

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
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _RoomSettings&&(identical(other.lyricsMode, lyricsMode) || other.lyricsMode == lyricsMode)&&(identical(other.displayMode, displayMode) || other.displayMode == displayMode)&&(identical(other.ktvMode, ktvMode) || other.ktvMode == ktvMode)&&(identical(other.enableLyricsProgress, enableLyricsProgress) || other.enableLyricsProgress == enableLyricsProgress)&&(identical(other.playbackDeviceRouting, playbackDeviceRouting) || other.playbackDeviceRouting == playbackDeviceRouting)&&(identical(other.defaultParticipantPermissions, defaultParticipantPermissions) || other.defaultParticipantPermissions == defaultParticipantPermissions)&&(identical(other.activeQueueId, activeQueueId) || other.activeQueueId == activeQueueId));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,lyricsMode,displayMode,ktvMode,enableLyricsProgress,playbackDeviceRouting,defaultParticipantPermissions,activeQueueId);

@override
String toString() {
  return 'RoomSettings(lyricsMode: $lyricsMode, displayMode: $displayMode, ktvMode: $ktvMode, enableLyricsProgress: $enableLyricsProgress, playbackDeviceRouting: $playbackDeviceRouting, defaultParticipantPermissions: $defaultParticipantPermissions, activeQueueId: $activeQueueId)';
}


}

/// @nodoc
abstract mixin class _$RoomSettingsCopyWith<$Res> implements $RoomSettingsCopyWith<$Res> {
  factory _$RoomSettingsCopyWith(_RoomSettings value, $Res Function(_RoomSettings) _then) = __$RoomSettingsCopyWithImpl;
@override @useResult
$Res call({
 LyricsMode lyricsMode, DisplayMode displayMode, bool ktvMode, bool enableLyricsProgress, PlaybackDeviceRouting playbackDeviceRouting, ParticipantPermissions defaultParticipantPermissions, String? activeQueueId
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
@override @pragma('vm:prefer-inline') $Res call({Object? lyricsMode = null,Object? displayMode = null,Object? ktvMode = null,Object? enableLyricsProgress = null,Object? playbackDeviceRouting = null,Object? defaultParticipantPermissions = null,Object? activeQueueId = freezed,}) {
  return _then(_RoomSettings(
lyricsMode: null == lyricsMode ? _self.lyricsMode : lyricsMode // ignore: cast_nullable_to_non_nullable
as LyricsMode,displayMode: null == displayMode ? _self.displayMode : displayMode // ignore: cast_nullable_to_non_nullable
as DisplayMode,ktvMode: null == ktvMode ? _self.ktvMode : ktvMode // ignore: cast_nullable_to_non_nullable
as bool,enableLyricsProgress: null == enableLyricsProgress ? _self.enableLyricsProgress : enableLyricsProgress // ignore: cast_nullable_to_non_nullable
as bool,playbackDeviceRouting: null == playbackDeviceRouting ? _self.playbackDeviceRouting : playbackDeviceRouting // ignore: cast_nullable_to_non_nullable
as PlaybackDeviceRouting,defaultParticipantPermissions: null == defaultParticipantPermissions ? _self.defaultParticipantPermissions : defaultParticipantPermissions // ignore: cast_nullable_to_non_nullable
as ParticipantPermissions,activeQueueId: freezed == activeQueueId ? _self.activeQueueId : activeQueueId // ignore: cast_nullable_to_non_nullable
as String?,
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
