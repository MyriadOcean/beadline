// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'app_settings.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AppSettings {

 String get libraryPath; bool get metadataWriteBack; String get themeMode; String? get languageCode; String get username; int? get primaryColorSeed; ConfigurationMode get configMode; List<LibraryLocation> get libraryLocations; bool get isConfigured; bool get useThumbnailBackgroundInQueue; bool get useThumbnailBackgroundInLibrary; List<OnlineProviderConfig> get onlineProviders; bool get autoDiscoverAudioFiles; bool get nameAutoSearch; List<Room> get rooms; String? get activeRoomId;
/// Create a copy of AppSettings
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppSettingsCopyWith<AppSettings> get copyWith => _$AppSettingsCopyWithImpl<AppSettings>(this as AppSettings, _$identity);

  /// Serializes this AppSettings to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppSettings&&(identical(other.libraryPath, libraryPath) || other.libraryPath == libraryPath)&&(identical(other.metadataWriteBack, metadataWriteBack) || other.metadataWriteBack == metadataWriteBack)&&(identical(other.themeMode, themeMode) || other.themeMode == themeMode)&&(identical(other.languageCode, languageCode) || other.languageCode == languageCode)&&(identical(other.username, username) || other.username == username)&&(identical(other.primaryColorSeed, primaryColorSeed) || other.primaryColorSeed == primaryColorSeed)&&(identical(other.configMode, configMode) || other.configMode == configMode)&&const DeepCollectionEquality().equals(other.libraryLocations, libraryLocations)&&(identical(other.isConfigured, isConfigured) || other.isConfigured == isConfigured)&&(identical(other.useThumbnailBackgroundInQueue, useThumbnailBackgroundInQueue) || other.useThumbnailBackgroundInQueue == useThumbnailBackgroundInQueue)&&(identical(other.useThumbnailBackgroundInLibrary, useThumbnailBackgroundInLibrary) || other.useThumbnailBackgroundInLibrary == useThumbnailBackgroundInLibrary)&&const DeepCollectionEquality().equals(other.onlineProviders, onlineProviders)&&(identical(other.autoDiscoverAudioFiles, autoDiscoverAudioFiles) || other.autoDiscoverAudioFiles == autoDiscoverAudioFiles)&&(identical(other.nameAutoSearch, nameAutoSearch) || other.nameAutoSearch == nameAutoSearch)&&const DeepCollectionEquality().equals(other.rooms, rooms)&&(identical(other.activeRoomId, activeRoomId) || other.activeRoomId == activeRoomId));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,libraryPath,metadataWriteBack,themeMode,languageCode,username,primaryColorSeed,configMode,const DeepCollectionEquality().hash(libraryLocations),isConfigured,useThumbnailBackgroundInQueue,useThumbnailBackgroundInLibrary,const DeepCollectionEquality().hash(onlineProviders),autoDiscoverAudioFiles,nameAutoSearch,const DeepCollectionEquality().hash(rooms),activeRoomId);

@override
String toString() {
  return 'AppSettings(libraryPath: $libraryPath, metadataWriteBack: $metadataWriteBack, themeMode: $themeMode, languageCode: $languageCode, username: $username, primaryColorSeed: $primaryColorSeed, configMode: $configMode, libraryLocations: $libraryLocations, isConfigured: $isConfigured, useThumbnailBackgroundInQueue: $useThumbnailBackgroundInQueue, useThumbnailBackgroundInLibrary: $useThumbnailBackgroundInLibrary, onlineProviders: $onlineProviders, autoDiscoverAudioFiles: $autoDiscoverAudioFiles, nameAutoSearch: $nameAutoSearch, rooms: $rooms, activeRoomId: $activeRoomId)';
}


}

/// @nodoc
abstract mixin class $AppSettingsCopyWith<$Res>  {
  factory $AppSettingsCopyWith(AppSettings value, $Res Function(AppSettings) _then) = _$AppSettingsCopyWithImpl;
@useResult
$Res call({
 String libraryPath, bool metadataWriteBack, String themeMode, String? languageCode, String username, int? primaryColorSeed, ConfigurationMode configMode, List<LibraryLocation> libraryLocations, bool isConfigured, bool useThumbnailBackgroundInQueue, bool useThumbnailBackgroundInLibrary, List<OnlineProviderConfig> onlineProviders, bool autoDiscoverAudioFiles, bool nameAutoSearch, List<Room> rooms, String? activeRoomId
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
@pragma('vm:prefer-inline') @override $Res call({Object? libraryPath = null,Object? metadataWriteBack = null,Object? themeMode = null,Object? languageCode = freezed,Object? username = null,Object? primaryColorSeed = freezed,Object? configMode = null,Object? libraryLocations = null,Object? isConfigured = null,Object? useThumbnailBackgroundInQueue = null,Object? useThumbnailBackgroundInLibrary = null,Object? onlineProviders = null,Object? autoDiscoverAudioFiles = null,Object? nameAutoSearch = null,Object? rooms = null,Object? activeRoomId = freezed,}) {
  return _then(_self.copyWith(
libraryPath: null == libraryPath ? _self.libraryPath : libraryPath // ignore: cast_nullable_to_non_nullable
as String,metadataWriteBack: null == metadataWriteBack ? _self.metadataWriteBack : metadataWriteBack // ignore: cast_nullable_to_non_nullable
as bool,themeMode: null == themeMode ? _self.themeMode : themeMode // ignore: cast_nullable_to_non_nullable
as String,languageCode: freezed == languageCode ? _self.languageCode : languageCode // ignore: cast_nullable_to_non_nullable
as String?,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,primaryColorSeed: freezed == primaryColorSeed ? _self.primaryColorSeed : primaryColorSeed // ignore: cast_nullable_to_non_nullable
as int?,configMode: null == configMode ? _self.configMode : configMode // ignore: cast_nullable_to_non_nullable
as ConfigurationMode,libraryLocations: null == libraryLocations ? _self.libraryLocations : libraryLocations // ignore: cast_nullable_to_non_nullable
as List<LibraryLocation>,isConfigured: null == isConfigured ? _self.isConfigured : isConfigured // ignore: cast_nullable_to_non_nullable
as bool,useThumbnailBackgroundInQueue: null == useThumbnailBackgroundInQueue ? _self.useThumbnailBackgroundInQueue : useThumbnailBackgroundInQueue // ignore: cast_nullable_to_non_nullable
as bool,useThumbnailBackgroundInLibrary: null == useThumbnailBackgroundInLibrary ? _self.useThumbnailBackgroundInLibrary : useThumbnailBackgroundInLibrary // ignore: cast_nullable_to_non_nullable
as bool,onlineProviders: null == onlineProviders ? _self.onlineProviders : onlineProviders // ignore: cast_nullable_to_non_nullable
as List<OnlineProviderConfig>,autoDiscoverAudioFiles: null == autoDiscoverAudioFiles ? _self.autoDiscoverAudioFiles : autoDiscoverAudioFiles // ignore: cast_nullable_to_non_nullable
as bool,nameAutoSearch: null == nameAutoSearch ? _self.nameAutoSearch : nameAutoSearch // ignore: cast_nullable_to_non_nullable
as bool,rooms: null == rooms ? _self.rooms : rooms // ignore: cast_nullable_to_non_nullable
as List<Room>,activeRoomId: freezed == activeRoomId ? _self.activeRoomId : activeRoomId // ignore: cast_nullable_to_non_nullable
as String?,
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String libraryPath,  bool metadataWriteBack,  String themeMode,  String? languageCode,  String username,  int? primaryColorSeed,  ConfigurationMode configMode,  List<LibraryLocation> libraryLocations,  bool isConfigured,  bool useThumbnailBackgroundInQueue,  bool useThumbnailBackgroundInLibrary,  List<OnlineProviderConfig> onlineProviders,  bool autoDiscoverAudioFiles,  bool nameAutoSearch,  List<Room> rooms,  String? activeRoomId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppSettings() when $default != null:
return $default(_that.libraryPath,_that.metadataWriteBack,_that.themeMode,_that.languageCode,_that.username,_that.primaryColorSeed,_that.configMode,_that.libraryLocations,_that.isConfigured,_that.useThumbnailBackgroundInQueue,_that.useThumbnailBackgroundInLibrary,_that.onlineProviders,_that.autoDiscoverAudioFiles,_that.nameAutoSearch,_that.rooms,_that.activeRoomId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String libraryPath,  bool metadataWriteBack,  String themeMode,  String? languageCode,  String username,  int? primaryColorSeed,  ConfigurationMode configMode,  List<LibraryLocation> libraryLocations,  bool isConfigured,  bool useThumbnailBackgroundInQueue,  bool useThumbnailBackgroundInLibrary,  List<OnlineProviderConfig> onlineProviders,  bool autoDiscoverAudioFiles,  bool nameAutoSearch,  List<Room> rooms,  String? activeRoomId)  $default,) {final _that = this;
switch (_that) {
case _AppSettings():
return $default(_that.libraryPath,_that.metadataWriteBack,_that.themeMode,_that.languageCode,_that.username,_that.primaryColorSeed,_that.configMode,_that.libraryLocations,_that.isConfigured,_that.useThumbnailBackgroundInQueue,_that.useThumbnailBackgroundInLibrary,_that.onlineProviders,_that.autoDiscoverAudioFiles,_that.nameAutoSearch,_that.rooms,_that.activeRoomId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String libraryPath,  bool metadataWriteBack,  String themeMode,  String? languageCode,  String username,  int? primaryColorSeed,  ConfigurationMode configMode,  List<LibraryLocation> libraryLocations,  bool isConfigured,  bool useThumbnailBackgroundInQueue,  bool useThumbnailBackgroundInLibrary,  List<OnlineProviderConfig> onlineProviders,  bool autoDiscoverAudioFiles,  bool nameAutoSearch,  List<Room> rooms,  String? activeRoomId)?  $default,) {final _that = this;
switch (_that) {
case _AppSettings() when $default != null:
return $default(_that.libraryPath,_that.metadataWriteBack,_that.themeMode,_that.languageCode,_that.username,_that.primaryColorSeed,_that.configMode,_that.libraryLocations,_that.isConfigured,_that.useThumbnailBackgroundInQueue,_that.useThumbnailBackgroundInLibrary,_that.onlineProviders,_that.autoDiscoverAudioFiles,_that.nameAutoSearch,_that.rooms,_that.activeRoomId);case _:
  return null;

}
}

}

/// @nodoc

@JsonSerializable(explicitToJson: true)
class _AppSettings extends AppSettings {
  const _AppSettings({required this.libraryPath, this.metadataWriteBack = false, this.themeMode = 'system', this.languageCode, this.username = 'User', this.primaryColorSeed, this.configMode = ConfigurationMode.centralized, final  List<LibraryLocation> libraryLocations = const [], this.isConfigured = false, this.useThumbnailBackgroundInQueue = false, this.useThumbnailBackgroundInLibrary = false, final  List<OnlineProviderConfig> onlineProviders = const [], this.autoDiscoverAudioFiles = false, this.nameAutoSearch = true, final  List<Room> rooms = const [], this.activeRoomId}): _libraryLocations = libraryLocations,_onlineProviders = onlineProviders,_rooms = rooms,super._();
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
@override@JsonKey() final  bool useThumbnailBackgroundInQueue;
@override@JsonKey() final  bool useThumbnailBackgroundInLibrary;
 final  List<OnlineProviderConfig> _onlineProviders;
@override@JsonKey() List<OnlineProviderConfig> get onlineProviders {
  if (_onlineProviders is EqualUnmodifiableListView) return _onlineProviders;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_onlineProviders);
}

@override@JsonKey() final  bool autoDiscoverAudioFiles;
@override@JsonKey() final  bool nameAutoSearch;
 final  List<Room> _rooms;
@override@JsonKey() List<Room> get rooms {
  if (_rooms is EqualUnmodifiableListView) return _rooms;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_rooms);
}

@override final  String? activeRoomId;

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
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppSettings&&(identical(other.libraryPath, libraryPath) || other.libraryPath == libraryPath)&&(identical(other.metadataWriteBack, metadataWriteBack) || other.metadataWriteBack == metadataWriteBack)&&(identical(other.themeMode, themeMode) || other.themeMode == themeMode)&&(identical(other.languageCode, languageCode) || other.languageCode == languageCode)&&(identical(other.username, username) || other.username == username)&&(identical(other.primaryColorSeed, primaryColorSeed) || other.primaryColorSeed == primaryColorSeed)&&(identical(other.configMode, configMode) || other.configMode == configMode)&&const DeepCollectionEquality().equals(other._libraryLocations, _libraryLocations)&&(identical(other.isConfigured, isConfigured) || other.isConfigured == isConfigured)&&(identical(other.useThumbnailBackgroundInQueue, useThumbnailBackgroundInQueue) || other.useThumbnailBackgroundInQueue == useThumbnailBackgroundInQueue)&&(identical(other.useThumbnailBackgroundInLibrary, useThumbnailBackgroundInLibrary) || other.useThumbnailBackgroundInLibrary == useThumbnailBackgroundInLibrary)&&const DeepCollectionEquality().equals(other._onlineProviders, _onlineProviders)&&(identical(other.autoDiscoverAudioFiles, autoDiscoverAudioFiles) || other.autoDiscoverAudioFiles == autoDiscoverAudioFiles)&&(identical(other.nameAutoSearch, nameAutoSearch) || other.nameAutoSearch == nameAutoSearch)&&const DeepCollectionEquality().equals(other._rooms, _rooms)&&(identical(other.activeRoomId, activeRoomId) || other.activeRoomId == activeRoomId));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode => Object.hash(runtimeType,libraryPath,metadataWriteBack,themeMode,languageCode,username,primaryColorSeed,configMode,const DeepCollectionEquality().hash(_libraryLocations),isConfigured,useThumbnailBackgroundInQueue,useThumbnailBackgroundInLibrary,const DeepCollectionEquality().hash(_onlineProviders),autoDiscoverAudioFiles,nameAutoSearch,const DeepCollectionEquality().hash(_rooms),activeRoomId);

@override
String toString() {
  return 'AppSettings(libraryPath: $libraryPath, metadataWriteBack: $metadataWriteBack, themeMode: $themeMode, languageCode: $languageCode, username: $username, primaryColorSeed: $primaryColorSeed, configMode: $configMode, libraryLocations: $libraryLocations, isConfigured: $isConfigured, useThumbnailBackgroundInQueue: $useThumbnailBackgroundInQueue, useThumbnailBackgroundInLibrary: $useThumbnailBackgroundInLibrary, onlineProviders: $onlineProviders, autoDiscoverAudioFiles: $autoDiscoverAudioFiles, nameAutoSearch: $nameAutoSearch, rooms: $rooms, activeRoomId: $activeRoomId)';
}


}

/// @nodoc
abstract mixin class _$AppSettingsCopyWith<$Res> implements $AppSettingsCopyWith<$Res> {
  factory _$AppSettingsCopyWith(_AppSettings value, $Res Function(_AppSettings) _then) = __$AppSettingsCopyWithImpl;
@override @useResult
$Res call({
 String libraryPath, bool metadataWriteBack, String themeMode, String? languageCode, String username, int? primaryColorSeed, ConfigurationMode configMode, List<LibraryLocation> libraryLocations, bool isConfigured, bool useThumbnailBackgroundInQueue, bool useThumbnailBackgroundInLibrary, List<OnlineProviderConfig> onlineProviders, bool autoDiscoverAudioFiles, bool nameAutoSearch, List<Room> rooms, String? activeRoomId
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
@override @pragma('vm:prefer-inline') $Res call({Object? libraryPath = null,Object? metadataWriteBack = null,Object? themeMode = null,Object? languageCode = freezed,Object? username = null,Object? primaryColorSeed = freezed,Object? configMode = null,Object? libraryLocations = null,Object? isConfigured = null,Object? useThumbnailBackgroundInQueue = null,Object? useThumbnailBackgroundInLibrary = null,Object? onlineProviders = null,Object? autoDiscoverAudioFiles = null,Object? nameAutoSearch = null,Object? rooms = null,Object? activeRoomId = freezed,}) {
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
as bool,useThumbnailBackgroundInQueue: null == useThumbnailBackgroundInQueue ? _self.useThumbnailBackgroundInQueue : useThumbnailBackgroundInQueue // ignore: cast_nullable_to_non_nullable
as bool,useThumbnailBackgroundInLibrary: null == useThumbnailBackgroundInLibrary ? _self.useThumbnailBackgroundInLibrary : useThumbnailBackgroundInLibrary // ignore: cast_nullable_to_non_nullable
as bool,onlineProviders: null == onlineProviders ? _self._onlineProviders : onlineProviders // ignore: cast_nullable_to_non_nullable
as List<OnlineProviderConfig>,autoDiscoverAudioFiles: null == autoDiscoverAudioFiles ? _self.autoDiscoverAudioFiles : autoDiscoverAudioFiles // ignore: cast_nullable_to_non_nullable
as bool,nameAutoSearch: null == nameAutoSearch ? _self.nameAutoSearch : nameAutoSearch // ignore: cast_nullable_to_non_nullable
as bool,rooms: null == rooms ? _self._rooms : rooms // ignore: cast_nullable_to_non_nullable
as List<Room>,activeRoomId: freezed == activeRoomId ? _self.activeRoomId : activeRoomId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
