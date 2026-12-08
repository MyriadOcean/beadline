// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'app_settings.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AppSettings {

 String get libraryPath; bool get metadataWriteBack; String get themeMode; String? get languageCode; String get username; int? get primaryColorSeed; ConfigurationMode get configMode; List<LibraryLocation> get libraryLocations; bool get isConfigured; List<OnlineProviderConfig> get onlineProviders; bool get autoDiscoverAudioFiles; bool get nameAutoSearch; String? get activeRoomId;/// Guest consent: share this device's songs with the current room when
/// the host grants it. Device-local, never room settings.
 bool get providerShareSongs;/// Guest consent: share this device's playlists (and their songs).
 bool get providerSharePlaylists;/// Fixed TCP port the cast media HTTP server binds. `0` = automatic
/// (ephemeral, or `BEADLINE_CAST_PORT` when set); otherwise the port is
/// pinned. Defaults to [kDefaultCastMediaPort] so the port is stable and
/// a firewall can allow-list it. Non-nullable so a real port (including
/// the `0` sentinel) survives a JSON round-trip — a nullable field with a
/// default cannot distinguish "absent" from an explicit "automatic".
 int get castMediaPort;/// Cache rendered videos at all (lookups, writes, look-ahead).
 bool get videoCacheEnabled;/// Cache automatically after a cast/export when the song has one local
/// display source.
 bool get videoCacheAuto;/// Maximum bytes on disk; 0 = unlimited.
 int get videoCacheMaxBytes;/// Cache rendition height cap; 0 = source height (capped at 2160).
 int get videoCacheMaxHeight;/// Cache/export output codec: 'avc' (implemented) or 'av1' (seam only).
 String get videoCacheCodec;/// While casting, pre-render the first N queued songs (0 = off).
 int get videoCachePreRenderNextCount;/// Seconds of each queued song to pre-render (look-ahead prefix).
 int get videoCachePreRenderPrefixSeconds;
/// Create a copy of AppSettings
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppSettingsCopyWith<AppSettings> get copyWith => _$AppSettingsCopyWithImpl<AppSettings>(this as AppSettings, _$identity);

  /// Serializes this AppSettings to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppSettings;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppSettings&&(identical(other.libraryPath, _this.libraryPath) || other.libraryPath == _this.libraryPath)&&(identical(other.metadataWriteBack, _this.metadataWriteBack) || other.metadataWriteBack == _this.metadataWriteBack)&&(identical(other.themeMode, _this.themeMode) || other.themeMode == _this.themeMode)&&(identical(other.languageCode, _this.languageCode) || other.languageCode == _this.languageCode)&&(identical(other.username, _this.username) || other.username == _this.username)&&(identical(other.primaryColorSeed, _this.primaryColorSeed) || other.primaryColorSeed == _this.primaryColorSeed)&&(identical(other.configMode, _this.configMode) || other.configMode == _this.configMode)&&const DeepCollectionEquality().equals(other.libraryLocations, _this.libraryLocations)&&(identical(other.isConfigured, _this.isConfigured) || other.isConfigured == _this.isConfigured)&&const DeepCollectionEquality().equals(other.onlineProviders, _this.onlineProviders)&&(identical(other.autoDiscoverAudioFiles, _this.autoDiscoverAudioFiles) || other.autoDiscoverAudioFiles == _this.autoDiscoverAudioFiles)&&(identical(other.nameAutoSearch, _this.nameAutoSearch) || other.nameAutoSearch == _this.nameAutoSearch)&&(identical(other.activeRoomId, _this.activeRoomId) || other.activeRoomId == _this.activeRoomId)&&(identical(other.providerShareSongs, _this.providerShareSongs) || other.providerShareSongs == _this.providerShareSongs)&&(identical(other.providerSharePlaylists, _this.providerSharePlaylists) || other.providerSharePlaylists == _this.providerSharePlaylists)&&(identical(other.castMediaPort, _this.castMediaPort) || other.castMediaPort == _this.castMediaPort)&&(identical(other.videoCacheEnabled, _this.videoCacheEnabled) || other.videoCacheEnabled == _this.videoCacheEnabled)&&(identical(other.videoCacheAuto, _this.videoCacheAuto) || other.videoCacheAuto == _this.videoCacheAuto)&&(identical(other.videoCacheMaxBytes, _this.videoCacheMaxBytes) || other.videoCacheMaxBytes == _this.videoCacheMaxBytes)&&(identical(other.videoCacheMaxHeight, _this.videoCacheMaxHeight) || other.videoCacheMaxHeight == _this.videoCacheMaxHeight)&&(identical(other.videoCacheCodec, _this.videoCacheCodec) || other.videoCacheCodec == _this.videoCacheCodec)&&(identical(other.videoCachePreRenderNextCount, _this.videoCachePreRenderNextCount) || other.videoCachePreRenderNextCount == _this.videoCachePreRenderNextCount)&&(identical(other.videoCachePreRenderPrefixSeconds, _this.videoCachePreRenderPrefixSeconds) || other.videoCachePreRenderPrefixSeconds == _this.videoCachePreRenderPrefixSeconds));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppSettings;
  return Object.hashAll([runtimeType,_this.libraryPath,_this.metadataWriteBack,_this.themeMode,_this.languageCode,_this.username,_this.primaryColorSeed,_this.configMode,const DeepCollectionEquality().hash(_this.libraryLocations),_this.isConfigured,const DeepCollectionEquality().hash(_this.onlineProviders),_this.autoDiscoverAudioFiles,_this.nameAutoSearch,_this.activeRoomId,_this.providerShareSongs,_this.providerSharePlaylists,_this.castMediaPort,_this.videoCacheEnabled,_this.videoCacheAuto,_this.videoCacheMaxBytes,_this.videoCacheMaxHeight,_this.videoCacheCodec,_this.videoCachePreRenderNextCount,_this.videoCachePreRenderPrefixSeconds]);
}

@override
String toString() {
  final _this = this as AppSettings;
  return 'AppSettings(libraryPath: ${_this.libraryPath}, metadataWriteBack: ${_this.metadataWriteBack}, themeMode: ${_this.themeMode}, languageCode: ${_this.languageCode}, username: ${_this.username}, primaryColorSeed: ${_this.primaryColorSeed}, configMode: ${_this.configMode}, libraryLocations: ${_this.libraryLocations}, isConfigured: ${_this.isConfigured}, onlineProviders: ${_this.onlineProviders}, autoDiscoverAudioFiles: ${_this.autoDiscoverAudioFiles}, nameAutoSearch: ${_this.nameAutoSearch}, activeRoomId: ${_this.activeRoomId}, providerShareSongs: ${_this.providerShareSongs}, providerSharePlaylists: ${_this.providerSharePlaylists}, castMediaPort: ${_this.castMediaPort}, videoCacheEnabled: ${_this.videoCacheEnabled}, videoCacheAuto: ${_this.videoCacheAuto}, videoCacheMaxBytes: ${_this.videoCacheMaxBytes}, videoCacheMaxHeight: ${_this.videoCacheMaxHeight}, videoCacheCodec: ${_this.videoCacheCodec}, videoCachePreRenderNextCount: ${_this.videoCachePreRenderNextCount}, videoCachePreRenderPrefixSeconds: ${_this.videoCachePreRenderPrefixSeconds})';
}


}

/// @nodoc
abstract mixin class $AppSettingsCopyWith<$Res>  {
  factory $AppSettingsCopyWith(AppSettings value, $Res Function(AppSettings) _then) = _$AppSettingsCopyWithImpl;
@useResult
$Res call({
 String libraryPath, bool metadataWriteBack, String themeMode, String? languageCode, String username, int? primaryColorSeed, ConfigurationMode configMode, List<LibraryLocation> libraryLocations, bool isConfigured, List<OnlineProviderConfig> onlineProviders, bool autoDiscoverAudioFiles, bool nameAutoSearch, String? activeRoomId, bool providerShareSongs, bool providerSharePlaylists, int castMediaPort, bool videoCacheEnabled, bool videoCacheAuto, int videoCacheMaxBytes, int videoCacheMaxHeight, String videoCacheCodec, int videoCachePreRenderNextCount, int videoCachePreRenderPrefixSeconds
});




}
/// @nodoc
class _$AppSettingsCopyWithImpl<$Res>
    implements $AppSettingsCopyWith<$Res> {
  _$AppSettingsCopyWithImpl(this._self, this._then);

  final AppSettings _self;
  final $Res Function(AppSettings) _then;

/// Create a copy of AppSettings
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? libraryPath = null,Object? metadataWriteBack = null,Object? themeMode = null,Object? languageCode = freezed,Object? username = null,Object? primaryColorSeed = freezed,Object? configMode = null,Object? libraryLocations = null,Object? isConfigured = null,Object? onlineProviders = null,Object? autoDiscoverAudioFiles = null,Object? nameAutoSearch = null,Object? activeRoomId = freezed,Object? providerShareSongs = null,Object? providerSharePlaylists = null,Object? castMediaPort = null,Object? videoCacheEnabled = null,Object? videoCacheAuto = null,Object? videoCacheMaxBytes = null,Object? videoCacheMaxHeight = null,Object? videoCacheCodec = null,Object? videoCachePreRenderNextCount = null,Object? videoCachePreRenderPrefixSeconds = null,}) {
  return _then(AppSettings(
libraryPath: null == libraryPath ? _self.libraryPath : libraryPath // ignore: cast_nullable_to_non_nullable
as String,metadataWriteBack: null == metadataWriteBack ? _self.metadataWriteBack : metadataWriteBack // ignore: cast_nullable_to_non_nullable
as bool,themeMode: null == themeMode ? _self.themeMode : themeMode // ignore: cast_nullable_to_non_nullable
as String,languageCode: freezed == languageCode ? _self.languageCode : languageCode // ignore: cast_nullable_to_non_nullable
as String?,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,primaryColorSeed: freezed == primaryColorSeed ? _self.primaryColorSeed : primaryColorSeed // ignore: cast_nullable_to_non_nullable
as int?,configMode: null == configMode ? _self.configMode : configMode // ignore: cast_nullable_to_non_nullable
as ConfigurationMode,libraryLocations: null == libraryLocations ? _self.libraryLocations : libraryLocations // ignore: cast_nullable_to_non_nullable
as List<LibraryLocation>,isConfigured: null == isConfigured ? _self.isConfigured : isConfigured // ignore: cast_nullable_to_non_nullable
as bool,onlineProviders: null == onlineProviders ? _self.onlineProviders : onlineProviders // ignore: cast_nullable_to_non_nullable
as List<OnlineProviderConfig>,autoDiscoverAudioFiles: null == autoDiscoverAudioFiles ? _self.autoDiscoverAudioFiles : autoDiscoverAudioFiles // ignore: cast_nullable_to_non_nullable
as bool,nameAutoSearch: null == nameAutoSearch ? _self.nameAutoSearch : nameAutoSearch // ignore: cast_nullable_to_non_nullable
as bool,activeRoomId: freezed == activeRoomId ? _self.activeRoomId : activeRoomId // ignore: cast_nullable_to_non_nullable
as String?,providerShareSongs: null == providerShareSongs ? _self.providerShareSongs : providerShareSongs // ignore: cast_nullable_to_non_nullable
as bool,providerSharePlaylists: null == providerSharePlaylists ? _self.providerSharePlaylists : providerSharePlaylists // ignore: cast_nullable_to_non_nullable
as bool,castMediaPort: null == castMediaPort ? _self.castMediaPort : castMediaPort // ignore: cast_nullable_to_non_nullable
as int,videoCacheEnabled: null == videoCacheEnabled ? _self.videoCacheEnabled : videoCacheEnabled // ignore: cast_nullable_to_non_nullable
as bool,videoCacheAuto: null == videoCacheAuto ? _self.videoCacheAuto : videoCacheAuto // ignore: cast_nullable_to_non_nullable
as bool,videoCacheMaxBytes: null == videoCacheMaxBytes ? _self.videoCacheMaxBytes : videoCacheMaxBytes // ignore: cast_nullable_to_non_nullable
as int,videoCacheMaxHeight: null == videoCacheMaxHeight ? _self.videoCacheMaxHeight : videoCacheMaxHeight // ignore: cast_nullable_to_non_nullable
as int,videoCacheCodec: null == videoCacheCodec ? _self.videoCacheCodec : videoCacheCodec // ignore: cast_nullable_to_non_nullable
as String,videoCachePreRenderNextCount: null == videoCachePreRenderNextCount ? _self.videoCachePreRenderNextCount : videoCachePreRenderNextCount // ignore: cast_nullable_to_non_nullable
as int,videoCachePreRenderPrefixSeconds: null == videoCachePreRenderPrefixSeconds ? _self.videoCachePreRenderPrefixSeconds : videoCachePreRenderPrefixSeconds // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [AppSettings].
extension AppSettingsPatterns on AppSettings {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppSettings value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppSettings() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppSettings value)  $default,){
final _that = this;
switch (_that) {
case _AppSettings():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppSettings value)?  $default,){
final _that = this;
switch (_that) {
case _AppSettings() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String libraryPath,  bool metadataWriteBack,  String themeMode,  String? languageCode,  String username,  int? primaryColorSeed,  ConfigurationMode configMode,  List<LibraryLocation> libraryLocations,  bool isConfigured,  List<OnlineProviderConfig> onlineProviders,  bool autoDiscoverAudioFiles,  bool nameAutoSearch,  String? activeRoomId,  bool providerShareSongs,  bool providerSharePlaylists,  int castMediaPort,  bool videoCacheEnabled,  bool videoCacheAuto,  int videoCacheMaxBytes,  int videoCacheMaxHeight,  String videoCacheCodec,  int videoCachePreRenderNextCount,  int videoCachePreRenderPrefixSeconds)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppSettings() when $default != null:
return $default(_that.libraryPath,_that.metadataWriteBack,_that.themeMode,_that.languageCode,_that.username,_that.primaryColorSeed,_that.configMode,_that.libraryLocations,_that.isConfigured,_that.onlineProviders,_that.autoDiscoverAudioFiles,_that.nameAutoSearch,_that.activeRoomId,_that.providerShareSongs,_that.providerSharePlaylists,_that.castMediaPort,_that.videoCacheEnabled,_that.videoCacheAuto,_that.videoCacheMaxBytes,_that.videoCacheMaxHeight,_that.videoCacheCodec,_that.videoCachePreRenderNextCount,_that.videoCachePreRenderPrefixSeconds);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String libraryPath,  bool metadataWriteBack,  String themeMode,  String? languageCode,  String username,  int? primaryColorSeed,  ConfigurationMode configMode,  List<LibraryLocation> libraryLocations,  bool isConfigured,  List<OnlineProviderConfig> onlineProviders,  bool autoDiscoverAudioFiles,  bool nameAutoSearch,  String? activeRoomId,  bool providerShareSongs,  bool providerSharePlaylists,  int castMediaPort,  bool videoCacheEnabled,  bool videoCacheAuto,  int videoCacheMaxBytes,  int videoCacheMaxHeight,  String videoCacheCodec,  int videoCachePreRenderNextCount,  int videoCachePreRenderPrefixSeconds)  $default,) {final _that = this;
switch (_that) {
case _AppSettings():
return $default(_that.libraryPath,_that.metadataWriteBack,_that.themeMode,_that.languageCode,_that.username,_that.primaryColorSeed,_that.configMode,_that.libraryLocations,_that.isConfigured,_that.onlineProviders,_that.autoDiscoverAudioFiles,_that.nameAutoSearch,_that.activeRoomId,_that.providerShareSongs,_that.providerSharePlaylists,_that.castMediaPort,_that.videoCacheEnabled,_that.videoCacheAuto,_that.videoCacheMaxBytes,_that.videoCacheMaxHeight,_that.videoCacheCodec,_that.videoCachePreRenderNextCount,_that.videoCachePreRenderPrefixSeconds);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String libraryPath,  bool metadataWriteBack,  String themeMode,  String? languageCode,  String username,  int? primaryColorSeed,  ConfigurationMode configMode,  List<LibraryLocation> libraryLocations,  bool isConfigured,  List<OnlineProviderConfig> onlineProviders,  bool autoDiscoverAudioFiles,  bool nameAutoSearch,  String? activeRoomId,  bool providerShareSongs,  bool providerSharePlaylists,  int castMediaPort,  bool videoCacheEnabled,  bool videoCacheAuto,  int videoCacheMaxBytes,  int videoCacheMaxHeight,  String videoCacheCodec,  int videoCachePreRenderNextCount,  int videoCachePreRenderPrefixSeconds)?  $default,) {final _that = this;
switch (_that) {
case _AppSettings() when $default != null:
return $default(_that.libraryPath,_that.metadataWriteBack,_that.themeMode,_that.languageCode,_that.username,_that.primaryColorSeed,_that.configMode,_that.libraryLocations,_that.isConfigured,_that.onlineProviders,_that.autoDiscoverAudioFiles,_that.nameAutoSearch,_that.activeRoomId,_that.providerShareSongs,_that.providerSharePlaylists,_that.castMediaPort,_that.videoCacheEnabled,_that.videoCacheAuto,_that.videoCacheMaxBytes,_that.videoCacheMaxHeight,_that.videoCacheCodec,_that.videoCachePreRenderNextCount,_that.videoCachePreRenderPrefixSeconds);case _:
  return null;

}
}

}

/// @nodoc

@JsonSerializable(explicitToJson: true)
class _AppSettings extends AppSettings {
  const _AppSettings({required this.libraryPath, this.metadataWriteBack = false, this.themeMode = 'system', this.languageCode, this.username = 'User', this.primaryColorSeed, this.configMode = ConfigurationMode.centralized,  List<LibraryLocation> libraryLocations = const [], this.isConfigured = false,  List<OnlineProviderConfig> onlineProviders = const [], this.autoDiscoverAudioFiles = false, this.nameAutoSearch = true, this.activeRoomId, this.providerShareSongs = false, this.providerSharePlaylists = false, this.castMediaPort = kDefaultCastMediaPort, this.videoCacheEnabled = true, this.videoCacheAuto = false, this.videoCacheMaxBytes = 2147483648, this.videoCacheMaxHeight = 0, this.videoCacheCodec = 'avc', this.videoCachePreRenderNextCount = 0, this.videoCachePreRenderPrefixSeconds = 20}): _libraryLocations = libraryLocations,_onlineProviders = onlineProviders,super._();
  factory _AppSettings.fromJson(Map<String, dynamic> json) => _$AppSettingsFromJson(json);

@override final  String libraryPath;
@override@JsonKey() final  bool metadataWriteBack;
@override@JsonKey() final  String themeMode;
@override final  String? languageCode;
@override@JsonKey() final  String username;
@override final  int? primaryColorSeed;
@override@JsonKey() final  ConfigurationMode configMode;
 final  List<LibraryLocation> _libraryLocations;
@override@JsonKey() List<LibraryLocation> get libraryLocations {
  if (_libraryLocations is EqualUnmodifiableListView) return _libraryLocations;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_libraryLocations);
}

@override@JsonKey() final  bool isConfigured;
 final  List<OnlineProviderConfig> _onlineProviders;
@override@JsonKey() List<OnlineProviderConfig> get onlineProviders {
  if (_onlineProviders is EqualUnmodifiableListView) return _onlineProviders;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_onlineProviders);
}

@override@JsonKey() final  bool autoDiscoverAudioFiles;
@override@JsonKey() final  bool nameAutoSearch;
@override final  String? activeRoomId;
/// Guest consent: share this device's songs with the current room when
/// the host grants it. Device-local, never room settings.
@override@JsonKey() final  bool providerShareSongs;
/// Guest consent: share this device's playlists (and their songs).
@override@JsonKey() final  bool providerSharePlaylists;
/// Fixed TCP port the cast media HTTP server binds. `0` = automatic
/// (ephemeral, or `BEADLINE_CAST_PORT` when set); otherwise the port is
/// pinned. Defaults to [kDefaultCastMediaPort] so the port is stable and
/// a firewall can allow-list it. Non-nullable so a real port (including
/// the `0` sentinel) survives a JSON round-trip — a nullable field with a
/// default cannot distinguish "absent" from an explicit "automatic".
@override@JsonKey() final  int castMediaPort;
/// Cache rendered videos at all (lookups, writes, look-ahead).
@override@JsonKey() final  bool videoCacheEnabled;
/// Cache automatically after a cast/export when the song has one local
/// display source.
@override@JsonKey() final  bool videoCacheAuto;
/// Maximum bytes on disk; 0 = unlimited.
@override@JsonKey() final  int videoCacheMaxBytes;
/// Cache rendition height cap; 0 = source height (capped at 2160).
@override@JsonKey() final  int videoCacheMaxHeight;
/// Cache/export output codec: 'avc' (implemented) or 'av1' (seam only).
@override@JsonKey() final  String videoCacheCodec;
/// While casting, pre-render the first N queued songs (0 = off).
@override@JsonKey() final  int videoCachePreRenderNextCount;
/// Seconds of each queued song to pre-render (look-ahead prefix).
@override@JsonKey() final  int videoCachePreRenderPrefixSeconds;

/// Create a copy of AppSettings
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppSettingsCopyWith<_AppSettings> get copyWith => __$AppSettingsCopyWithImpl<_AppSettings>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppSettingsToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppSettings&&(identical(other.libraryPath, libraryPath) || other.libraryPath == libraryPath)&&(identical(other.metadataWriteBack, metadataWriteBack) || other.metadataWriteBack == metadataWriteBack)&&(identical(other.themeMode, themeMode) || other.themeMode == themeMode)&&(identical(other.languageCode, languageCode) || other.languageCode == languageCode)&&(identical(other.username, username) || other.username == username)&&(identical(other.primaryColorSeed, primaryColorSeed) || other.primaryColorSeed == primaryColorSeed)&&(identical(other.configMode, configMode) || other.configMode == configMode)&&const DeepCollectionEquality().equals(other.libraryLocations, _libraryLocations)&&(identical(other.isConfigured, isConfigured) || other.isConfigured == isConfigured)&&const DeepCollectionEquality().equals(other.onlineProviders, _onlineProviders)&&(identical(other.autoDiscoverAudioFiles, autoDiscoverAudioFiles) || other.autoDiscoverAudioFiles == autoDiscoverAudioFiles)&&(identical(other.nameAutoSearch, nameAutoSearch) || other.nameAutoSearch == nameAutoSearch)&&(identical(other.activeRoomId, activeRoomId) || other.activeRoomId == activeRoomId)&&(identical(other.providerShareSongs, providerShareSongs) || other.providerShareSongs == providerShareSongs)&&(identical(other.providerSharePlaylists, providerSharePlaylists) || other.providerSharePlaylists == providerSharePlaylists)&&(identical(other.castMediaPort, castMediaPort) || other.castMediaPort == castMediaPort)&&(identical(other.videoCacheEnabled, videoCacheEnabled) || other.videoCacheEnabled == videoCacheEnabled)&&(identical(other.videoCacheAuto, videoCacheAuto) || other.videoCacheAuto == videoCacheAuto)&&(identical(other.videoCacheMaxBytes, videoCacheMaxBytes) || other.videoCacheMaxBytes == videoCacheMaxBytes)&&(identical(other.videoCacheMaxHeight, videoCacheMaxHeight) || other.videoCacheMaxHeight == videoCacheMaxHeight)&&(identical(other.videoCacheCodec, videoCacheCodec) || other.videoCacheCodec == videoCacheCodec)&&(identical(other.videoCachePreRenderNextCount, videoCachePreRenderNextCount) || other.videoCachePreRenderNextCount == videoCachePreRenderNextCount)&&(identical(other.videoCachePreRenderPrefixSeconds, videoCachePreRenderPrefixSeconds) || other.videoCachePreRenderPrefixSeconds == videoCachePreRenderPrefixSeconds));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hashAll([runtimeType,libraryPath,metadataWriteBack,themeMode,languageCode,username,primaryColorSeed,configMode,const DeepCollectionEquality().hash(_libraryLocations),isConfigured,const DeepCollectionEquality().hash(_onlineProviders),autoDiscoverAudioFiles,nameAutoSearch,activeRoomId,providerShareSongs,providerSharePlaylists,castMediaPort,videoCacheEnabled,videoCacheAuto,videoCacheMaxBytes,videoCacheMaxHeight,videoCacheCodec,videoCachePreRenderNextCount,videoCachePreRenderPrefixSeconds]);
}

@override
String toString() {
    return 'AppSettings(libraryPath: $libraryPath, metadataWriteBack: $metadataWriteBack, themeMode: $themeMode, languageCode: $languageCode, username: $username, primaryColorSeed: $primaryColorSeed, configMode: $configMode, libraryLocations: $libraryLocations, isConfigured: $isConfigured, onlineProviders: $onlineProviders, autoDiscoverAudioFiles: $autoDiscoverAudioFiles, nameAutoSearch: $nameAutoSearch, activeRoomId: $activeRoomId, providerShareSongs: $providerShareSongs, providerSharePlaylists: $providerSharePlaylists, castMediaPort: $castMediaPort, videoCacheEnabled: $videoCacheEnabled, videoCacheAuto: $videoCacheAuto, videoCacheMaxBytes: $videoCacheMaxBytes, videoCacheMaxHeight: $videoCacheMaxHeight, videoCacheCodec: $videoCacheCodec, videoCachePreRenderNextCount: $videoCachePreRenderNextCount, videoCachePreRenderPrefixSeconds: $videoCachePreRenderPrefixSeconds)';
}


}

/// @nodoc
abstract mixin class _$AppSettingsCopyWith<$Res> implements $AppSettingsCopyWith<$Res> {
  factory _$AppSettingsCopyWith(_AppSettings value, $Res Function(_AppSettings) _then) = __$AppSettingsCopyWithImpl;
@override @useResult
$Res call({
 String libraryPath, bool metadataWriteBack, String themeMode, String? languageCode, String username, int? primaryColorSeed, ConfigurationMode configMode, List<LibraryLocation> libraryLocations, bool isConfigured, List<OnlineProviderConfig> onlineProviders, bool autoDiscoverAudioFiles, bool nameAutoSearch, String? activeRoomId, bool providerShareSongs, bool providerSharePlaylists, int castMediaPort, bool videoCacheEnabled, bool videoCacheAuto, int videoCacheMaxBytes, int videoCacheMaxHeight, String videoCacheCodec, int videoCachePreRenderNextCount, int videoCachePreRenderPrefixSeconds
});




}
/// @nodoc
class __$AppSettingsCopyWithImpl<$Res>
    implements _$AppSettingsCopyWith<$Res> {
  __$AppSettingsCopyWithImpl(this._self, this._then);

  final _AppSettings _self;
  final $Res Function(_AppSettings) _then;

/// Create a copy of AppSettings
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? libraryPath = null,Object? metadataWriteBack = null,Object? themeMode = null,Object? languageCode = freezed,Object? username = null,Object? primaryColorSeed = freezed,Object? configMode = null,Object? libraryLocations = null,Object? isConfigured = null,Object? onlineProviders = null,Object? autoDiscoverAudioFiles = null,Object? nameAutoSearch = null,Object? activeRoomId = freezed,Object? providerShareSongs = null,Object? providerSharePlaylists = null,Object? castMediaPort = null,Object? videoCacheEnabled = null,Object? videoCacheAuto = null,Object? videoCacheMaxBytes = null,Object? videoCacheMaxHeight = null,Object? videoCacheCodec = null,Object? videoCachePreRenderNextCount = null,Object? videoCachePreRenderPrefixSeconds = null,}) {
  return _then(_AppSettings(
libraryPath: null == libraryPath ? _self.libraryPath : libraryPath // ignore: cast_nullable_to_non_nullable
as String,metadataWriteBack: null == metadataWriteBack ? _self.metadataWriteBack : metadataWriteBack // ignore: cast_nullable_to_non_nullable
as bool,themeMode: null == themeMode ? _self.themeMode : themeMode // ignore: cast_nullable_to_non_nullable
as String,languageCode: freezed == languageCode ? _self.languageCode : languageCode // ignore: cast_nullable_to_non_nullable
as String?,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,primaryColorSeed: freezed == primaryColorSeed ? _self.primaryColorSeed : primaryColorSeed // ignore: cast_nullable_to_non_nullable
as int?,configMode: null == configMode ? _self.configMode : configMode // ignore: cast_nullable_to_non_nullable
as ConfigurationMode,libraryLocations: null == libraryLocations ? _self._libraryLocations : libraryLocations // ignore: cast_nullable_to_non_nullable
as List<LibraryLocation>,isConfigured: null == isConfigured ? _self.isConfigured : isConfigured // ignore: cast_nullable_to_non_nullable
as bool,onlineProviders: null == onlineProviders ? _self._onlineProviders : onlineProviders // ignore: cast_nullable_to_non_nullable
as List<OnlineProviderConfig>,autoDiscoverAudioFiles: null == autoDiscoverAudioFiles ? _self.autoDiscoverAudioFiles : autoDiscoverAudioFiles // ignore: cast_nullable_to_non_nullable
as bool,nameAutoSearch: null == nameAutoSearch ? _self.nameAutoSearch : nameAutoSearch // ignore: cast_nullable_to_non_nullable
as bool,activeRoomId: freezed == activeRoomId ? _self.activeRoomId : activeRoomId // ignore: cast_nullable_to_non_nullable
as String?,providerShareSongs: null == providerShareSongs ? _self.providerShareSongs : providerShareSongs // ignore: cast_nullable_to_non_nullable
as bool,providerSharePlaylists: null == providerSharePlaylists ? _self.providerSharePlaylists : providerSharePlaylists // ignore: cast_nullable_to_non_nullable
as bool,castMediaPort: null == castMediaPort ? _self.castMediaPort : castMediaPort // ignore: cast_nullable_to_non_nullable
as int,videoCacheEnabled: null == videoCacheEnabled ? _self.videoCacheEnabled : videoCacheEnabled // ignore: cast_nullable_to_non_nullable
as bool,videoCacheAuto: null == videoCacheAuto ? _self.videoCacheAuto : videoCacheAuto // ignore: cast_nullable_to_non_nullable
as bool,videoCacheMaxBytes: null == videoCacheMaxBytes ? _self.videoCacheMaxBytes : videoCacheMaxBytes // ignore: cast_nullable_to_non_nullable
as int,videoCacheMaxHeight: null == videoCacheMaxHeight ? _self.videoCacheMaxHeight : videoCacheMaxHeight // ignore: cast_nullable_to_non_nullable
as int,videoCacheCodec: null == videoCacheCodec ? _self.videoCacheCodec : videoCacheCodec // ignore: cast_nullable_to_non_nullable
as String,videoCachePreRenderNextCount: null == videoCachePreRenderNextCount ? _self.videoCachePreRenderNextCount : videoCachePreRenderNextCount // ignore: cast_nullable_to_non_nullable
as int,videoCachePreRenderPrefixSeconds: null == videoCachePreRenderPrefixSeconds ? _self.videoCachePreRenderPrefixSeconds : videoCachePreRenderPrefixSeconds // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
