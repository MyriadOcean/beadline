// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'online_provider_config.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$OnlineProviderConfig {

 String get providerId; String get displayName; String get baseUrl; bool get enabled; String? get apiKey; Map<String, String> get customHeaders; int get timeout;
/// Create a copy of OnlineProviderConfig
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OnlineProviderConfigCopyWith<OnlineProviderConfig> get copyWith => _$OnlineProviderConfigCopyWithImpl<OnlineProviderConfig>(this as OnlineProviderConfig, _$identity);

  /// Serializes this OnlineProviderConfig to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as OnlineProviderConfig;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OnlineProviderConfig&&(identical(other.providerId, _this.providerId) || other.providerId == _this.providerId)&&(identical(other.displayName, _this.displayName) || other.displayName == _this.displayName)&&(identical(other.baseUrl, _this.baseUrl) || other.baseUrl == _this.baseUrl)&&(identical(other.enabled, _this.enabled) || other.enabled == _this.enabled)&&(identical(other.apiKey, _this.apiKey) || other.apiKey == _this.apiKey)&&const DeepCollectionEquality().equals(other.customHeaders, _this.customHeaders)&&(identical(other.timeout, _this.timeout) || other.timeout == _this.timeout));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as OnlineProviderConfig;
  return Object.hash(runtimeType,_this.providerId,_this.displayName,_this.baseUrl,_this.enabled,_this.apiKey,const DeepCollectionEquality().hash(_this.customHeaders),_this.timeout);
}

@override
String toString() {
  final _this = this as OnlineProviderConfig;
  return 'OnlineProviderConfig(providerId: ${_this.providerId}, displayName: ${_this.displayName}, baseUrl: ${_this.baseUrl}, enabled: ${_this.enabled}, apiKey: ${_this.apiKey}, customHeaders: ${_this.customHeaders}, timeout: ${_this.timeout})';
}


}

/// @nodoc
abstract mixin class $OnlineProviderConfigCopyWith<$Res>  {
  factory $OnlineProviderConfigCopyWith(OnlineProviderConfig value, $Res Function(OnlineProviderConfig) _then) = _$OnlineProviderConfigCopyWithImpl;
@useResult
$Res call({
 String providerId, String displayName, String baseUrl, bool enabled, String? apiKey, Map<String, String> customHeaders, int timeout
});




}
/// @nodoc
class _$OnlineProviderConfigCopyWithImpl<$Res>
    implements $OnlineProviderConfigCopyWith<$Res> {
  _$OnlineProviderConfigCopyWithImpl(this._self, this._then);

  final OnlineProviderConfig _self;
  final $Res Function(OnlineProviderConfig) _then;

/// Create a copy of OnlineProviderConfig
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? providerId = null,Object? displayName = null,Object? baseUrl = null,Object? enabled = null,Object? apiKey = freezed,Object? customHeaders = null,Object? timeout = null,}) {
  return _then(OnlineProviderConfig(
providerId: null == providerId ? _self.providerId : providerId // ignore: cast_nullable_to_non_nullable
as String,displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,baseUrl: null == baseUrl ? _self.baseUrl : baseUrl // ignore: cast_nullable_to_non_nullable
as String,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,apiKey: freezed == apiKey ? _self.apiKey : apiKey // ignore: cast_nullable_to_non_nullable
as String?,customHeaders: null == customHeaders ? _self.customHeaders : customHeaders // ignore: cast_nullable_to_non_nullable
as Map<String, String>,timeout: null == timeout ? _self.timeout : timeout // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [OnlineProviderConfig].
extension OnlineProviderConfigPatterns on OnlineProviderConfig {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _OnlineProviderConfig value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _OnlineProviderConfig() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _OnlineProviderConfig value)  $default,){
final _that = this;
switch (_that) {
case _OnlineProviderConfig():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _OnlineProviderConfig value)?  $default,){
final _that = this;
switch (_that) {
case _OnlineProviderConfig() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String providerId,  String displayName,  String baseUrl,  bool enabled,  String? apiKey,  Map<String, String> customHeaders,  int timeout)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _OnlineProviderConfig() when $default != null:
return $default(_that.providerId,_that.displayName,_that.baseUrl,_that.enabled,_that.apiKey,_that.customHeaders,_that.timeout);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String providerId,  String displayName,  String baseUrl,  bool enabled,  String? apiKey,  Map<String, String> customHeaders,  int timeout)  $default,) {final _that = this;
switch (_that) {
case _OnlineProviderConfig():
return $default(_that.providerId,_that.displayName,_that.baseUrl,_that.enabled,_that.apiKey,_that.customHeaders,_that.timeout);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String providerId,  String displayName,  String baseUrl,  bool enabled,  String? apiKey,  Map<String, String> customHeaders,  int timeout)?  $default,) {final _that = this;
switch (_that) {
case _OnlineProviderConfig() when $default != null:
return $default(_that.providerId,_that.displayName,_that.baseUrl,_that.enabled,_that.apiKey,_that.customHeaders,_that.timeout);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _OnlineProviderConfig implements OnlineProviderConfig {
  const _OnlineProviderConfig({required this.providerId, required this.displayName, required this.baseUrl, this.enabled = true, this.apiKey,  Map<String, String> customHeaders = const {}, this.timeout = 10}): _customHeaders = customHeaders;
  factory _OnlineProviderConfig.fromJson(Map<String, dynamic> json) => _$OnlineProviderConfigFromJson(json);

@override final  String providerId;
@override final  String displayName;
@override final  String baseUrl;
@override@JsonKey() final  bool enabled;
@override final  String? apiKey;
 final  Map<String, String> _customHeaders;
@override@JsonKey() Map<String, String> get customHeaders {
  if (_customHeaders is EqualUnmodifiableMapView) return _customHeaders;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_customHeaders);
}

@override@JsonKey() final  int timeout;

/// Create a copy of OnlineProviderConfig
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$OnlineProviderConfigCopyWith<_OnlineProviderConfig> get copyWith => __$OnlineProviderConfigCopyWithImpl<_OnlineProviderConfig>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$OnlineProviderConfigToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _OnlineProviderConfig&&(identical(other.providerId, providerId) || other.providerId == providerId)&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.baseUrl, baseUrl) || other.baseUrl == baseUrl)&&(identical(other.enabled, enabled) || other.enabled == enabled)&&(identical(other.apiKey, apiKey) || other.apiKey == apiKey)&&const DeepCollectionEquality().equals(other.customHeaders, _customHeaders)&&(identical(other.timeout, timeout) || other.timeout == timeout));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,providerId,displayName,baseUrl,enabled,apiKey,const DeepCollectionEquality().hash(_customHeaders),timeout);
}

@override
String toString() {
    return 'OnlineProviderConfig(providerId: $providerId, displayName: $displayName, baseUrl: $baseUrl, enabled: $enabled, apiKey: $apiKey, customHeaders: $customHeaders, timeout: $timeout)';
}


}

/// @nodoc
abstract mixin class _$OnlineProviderConfigCopyWith<$Res> implements $OnlineProviderConfigCopyWith<$Res> {
  factory _$OnlineProviderConfigCopyWith(_OnlineProviderConfig value, $Res Function(_OnlineProviderConfig) _then) = __$OnlineProviderConfigCopyWithImpl;
@override @useResult
$Res call({
 String providerId, String displayName, String baseUrl, bool enabled, String? apiKey, Map<String, String> customHeaders, int timeout
});




}
/// @nodoc
class __$OnlineProviderConfigCopyWithImpl<$Res>
    implements _$OnlineProviderConfigCopyWith<$Res> {
  __$OnlineProviderConfigCopyWithImpl(this._self, this._then);

  final _OnlineProviderConfig _self;
  final $Res Function(_OnlineProviderConfig) _then;

/// Create a copy of OnlineProviderConfig
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? providerId = null,Object? displayName = null,Object? baseUrl = null,Object? enabled = null,Object? apiKey = freezed,Object? customHeaders = null,Object? timeout = null,}) {
  return _then(_OnlineProviderConfig(
providerId: null == providerId ? _self.providerId : providerId // ignore: cast_nullable_to_non_nullable
as String,displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,baseUrl: null == baseUrl ? _self.baseUrl : baseUrl // ignore: cast_nullable_to_non_nullable
as String,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,apiKey: freezed == apiKey ? _self.apiKey : apiKey // ignore: cast_nullable_to_non_nullable
as String?,customHeaders: null == customHeaders ? _self._customHeaders : customHeaders // ignore: cast_nullable_to_non_nullable
as Map<String, String>,timeout: null == timeout ? _self.timeout : timeout // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}


/// @nodoc
mixin _$OnlineSourceResult {

 String get id; String get title; String get platform; String get url; String? get artist; String? get album; int? get duration; String? get thumbnailUrl; String? get description;
/// Create a copy of OnlineSourceResult
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OnlineSourceResultCopyWith<OnlineSourceResult> get copyWith => _$OnlineSourceResultCopyWithImpl<OnlineSourceResult>(this as OnlineSourceResult, _$identity);

  /// Serializes this OnlineSourceResult to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as OnlineSourceResult;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OnlineSourceResult&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.platform, _this.platform) || other.platform == _this.platform)&&(identical(other.url, _this.url) || other.url == _this.url)&&(identical(other.artist, _this.artist) || other.artist == _this.artist)&&(identical(other.album, _this.album) || other.album == _this.album)&&(identical(other.duration, _this.duration) || other.duration == _this.duration)&&(identical(other.thumbnailUrl, _this.thumbnailUrl) || other.thumbnailUrl == _this.thumbnailUrl)&&(identical(other.description, _this.description) || other.description == _this.description));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as OnlineSourceResult;
  return Object.hash(runtimeType,_this.id,_this.title,_this.platform,_this.url,_this.artist,_this.album,_this.duration,_this.thumbnailUrl,_this.description);
}

@override
String toString() {
  final _this = this as OnlineSourceResult;
  return 'OnlineSourceResult(id: ${_this.id}, title: ${_this.title}, platform: ${_this.platform}, url: ${_this.url}, artist: ${_this.artist}, album: ${_this.album}, duration: ${_this.duration}, thumbnailUrl: ${_this.thumbnailUrl}, description: ${_this.description})';
}


}

/// @nodoc
abstract mixin class $OnlineSourceResultCopyWith<$Res>  {
  factory $OnlineSourceResultCopyWith(OnlineSourceResult value, $Res Function(OnlineSourceResult) _then) = _$OnlineSourceResultCopyWithImpl;
@useResult
$Res call({
 String id, String title, String platform, String url, String? artist, String? album, int? duration, String? thumbnailUrl, String? description
});




}
/// @nodoc
class _$OnlineSourceResultCopyWithImpl<$Res>
    implements $OnlineSourceResultCopyWith<$Res> {
  _$OnlineSourceResultCopyWithImpl(this._self, this._then);

  final OnlineSourceResult _self;
  final $Res Function(OnlineSourceResult) _then;

/// Create a copy of OnlineSourceResult
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? platform = null,Object? url = null,Object? artist = freezed,Object? album = freezed,Object? duration = freezed,Object? thumbnailUrl = freezed,Object? description = freezed,}) {
  return _then(OnlineSourceResult(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,platform: null == platform ? _self.platform : platform // ignore: cast_nullable_to_non_nullable
as String,url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,artist: freezed == artist ? _self.artist : artist // ignore: cast_nullable_to_non_nullable
as String?,album: freezed == album ? _self.album : album // ignore: cast_nullable_to_non_nullable
as String?,duration: freezed == duration ? _self.duration : duration // ignore: cast_nullable_to_non_nullable
as int?,thumbnailUrl: freezed == thumbnailUrl ? _self.thumbnailUrl : thumbnailUrl // ignore: cast_nullable_to_non_nullable
as String?,description: freezed == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [OnlineSourceResult].
extension OnlineSourceResultPatterns on OnlineSourceResult {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _OnlineSourceResult value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _OnlineSourceResult() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _OnlineSourceResult value)  $default,){
final _that = this;
switch (_that) {
case _OnlineSourceResult():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _OnlineSourceResult value)?  $default,){
final _that = this;
switch (_that) {
case _OnlineSourceResult() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title,  String platform,  String url,  String? artist,  String? album,  int? duration,  String? thumbnailUrl,  String? description)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _OnlineSourceResult() when $default != null:
return $default(_that.id,_that.title,_that.platform,_that.url,_that.artist,_that.album,_that.duration,_that.thumbnailUrl,_that.description);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title,  String platform,  String url,  String? artist,  String? album,  int? duration,  String? thumbnailUrl,  String? description)  $default,) {final _that = this;
switch (_that) {
case _OnlineSourceResult():
return $default(_that.id,_that.title,_that.platform,_that.url,_that.artist,_that.album,_that.duration,_that.thumbnailUrl,_that.description);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title,  String platform,  String url,  String? artist,  String? album,  int? duration,  String? thumbnailUrl,  String? description)?  $default,) {final _that = this;
switch (_that) {
case _OnlineSourceResult() when $default != null:
return $default(_that.id,_that.title,_that.platform,_that.url,_that.artist,_that.album,_that.duration,_that.thumbnailUrl,_that.description);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _OnlineSourceResult implements OnlineSourceResult {
  const _OnlineSourceResult({required this.id, required this.title, required this.platform, required this.url, this.artist, this.album, this.duration, this.thumbnailUrl, this.description});
  factory _OnlineSourceResult.fromJson(Map<String, dynamic> json) => _$OnlineSourceResultFromJson(json);

@override final  String id;
@override final  String title;
@override final  String platform;
@override final  String url;
@override final  String? artist;
@override final  String? album;
@override final  int? duration;
@override final  String? thumbnailUrl;
@override final  String? description;

/// Create a copy of OnlineSourceResult
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$OnlineSourceResultCopyWith<_OnlineSourceResult> get copyWith => __$OnlineSourceResultCopyWithImpl<_OnlineSourceResult>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$OnlineSourceResultToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _OnlineSourceResult&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.platform, platform) || other.platform == platform)&&(identical(other.url, url) || other.url == url)&&(identical(other.artist, artist) || other.artist == artist)&&(identical(other.album, album) || other.album == album)&&(identical(other.duration, duration) || other.duration == duration)&&(identical(other.thumbnailUrl, thumbnailUrl) || other.thumbnailUrl == thumbnailUrl)&&(identical(other.description, description) || other.description == description));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,title,platform,url,artist,album,duration,thumbnailUrl,description);
}

@override
String toString() {
    return 'OnlineSourceResult(id: $id, title: $title, platform: $platform, url: $url, artist: $artist, album: $album, duration: $duration, thumbnailUrl: $thumbnailUrl, description: $description)';
}


}

/// @nodoc
abstract mixin class _$OnlineSourceResultCopyWith<$Res> implements $OnlineSourceResultCopyWith<$Res> {
  factory _$OnlineSourceResultCopyWith(_OnlineSourceResult value, $Res Function(_OnlineSourceResult) _then) = __$OnlineSourceResultCopyWithImpl;
@override @useResult
$Res call({
 String id, String title, String platform, String url, String? artist, String? album, int? duration, String? thumbnailUrl, String? description
});




}
/// @nodoc
class __$OnlineSourceResultCopyWithImpl<$Res>
    implements _$OnlineSourceResultCopyWith<$Res> {
  __$OnlineSourceResultCopyWithImpl(this._self, this._then);

  final _OnlineSourceResult _self;
  final $Res Function(_OnlineSourceResult) _then;

/// Create a copy of OnlineSourceResult
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? platform = null,Object? url = null,Object? artist = freezed,Object? album = freezed,Object? duration = freezed,Object? thumbnailUrl = freezed,Object? description = freezed,}) {
  return _then(_OnlineSourceResult(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,platform: null == platform ? _self.platform : platform // ignore: cast_nullable_to_non_nullable
as String,url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,artist: freezed == artist ? _self.artist : artist // ignore: cast_nullable_to_non_nullable
as String?,album: freezed == album ? _self.album : album // ignore: cast_nullable_to_non_nullable
as String?,duration: freezed == duration ? _self.duration : duration // ignore: cast_nullable_to_non_nullable
as int?,thumbnailUrl: freezed == thumbnailUrl ? _self.thumbnailUrl : thumbnailUrl // ignore: cast_nullable_to_non_nullable
as String?,description: freezed == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
