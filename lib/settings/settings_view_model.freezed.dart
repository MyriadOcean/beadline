// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'settings_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SettingsState implements DiagnosticableTreeMixin {

 AppSettings? get settings; bool get isLoading; bool get isMigrating; String? get error; String get migrationProgress; int get migrationCurrent; int get migrationTotal; int get version;
/// Create a copy of SettingsState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SettingsStateCopyWith<SettingsState> get copyWith => _$SettingsStateCopyWithImpl<SettingsState>(this as SettingsState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as SettingsState;
  properties
    ..add(DiagnosticsProperty('type', 'SettingsState'))
    ..add(DiagnosticsProperty('settings', _this.settings))..add(DiagnosticsProperty('isLoading', _this.isLoading))..add(DiagnosticsProperty('isMigrating', _this.isMigrating))..add(DiagnosticsProperty('error', _this.error))..add(DiagnosticsProperty('migrationProgress', _this.migrationProgress))..add(DiagnosticsProperty('migrationCurrent', _this.migrationCurrent))..add(DiagnosticsProperty('migrationTotal', _this.migrationTotal))..add(DiagnosticsProperty('version', _this.version));
}

@override
bool operator ==(Object other) {
  final _this = this as SettingsState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SettingsState&&(identical(other.settings, _this.settings) || other.settings == _this.settings)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.isMigrating, _this.isMigrating) || other.isMigrating == _this.isMigrating)&&(identical(other.error, _this.error) || other.error == _this.error)&&(identical(other.migrationProgress, _this.migrationProgress) || other.migrationProgress == _this.migrationProgress)&&(identical(other.migrationCurrent, _this.migrationCurrent) || other.migrationCurrent == _this.migrationCurrent)&&(identical(other.migrationTotal, _this.migrationTotal) || other.migrationTotal == _this.migrationTotal)&&(identical(other.version, _this.version) || other.version == _this.version));
}


@override
int get hashCode {
  final _this = this as SettingsState;
  return Object.hash(runtimeType,_this.settings,_this.isLoading,_this.isMigrating,_this.error,_this.migrationProgress,_this.migrationCurrent,_this.migrationTotal,_this.version);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as SettingsState;
  return 'SettingsState(settings: ${_this.settings}, isLoading: ${_this.isLoading}, isMigrating: ${_this.isMigrating}, error: ${_this.error}, migrationProgress: ${_this.migrationProgress}, migrationCurrent: ${_this.migrationCurrent}, migrationTotal: ${_this.migrationTotal}, version: ${_this.version})';
}


}

/// @nodoc
abstract mixin class $SettingsStateCopyWith<$Res>  {
  factory $SettingsStateCopyWith(SettingsState value, $Res Function(SettingsState) _then) = _$SettingsStateCopyWithImpl;
@useResult
$Res call({
 AppSettings? settings, bool isLoading, bool isMigrating, String? error, String migrationProgress, int migrationCurrent, int migrationTotal, int version
});


$AppSettingsCopyWith<$Res>? get settings;

}
/// @nodoc
class _$SettingsStateCopyWithImpl<$Res>
    implements $SettingsStateCopyWith<$Res> {
  _$SettingsStateCopyWithImpl(this._self, this._then);

  final SettingsState _self;
  final $Res Function(SettingsState) _then;

/// Create a copy of SettingsState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? settings = freezed,Object? isLoading = null,Object? isMigrating = null,Object? error = freezed,Object? migrationProgress = null,Object? migrationCurrent = null,Object? migrationTotal = null,Object? version = null,}) {
  return _then(SettingsState(
settings: freezed == settings ? _self.settings : settings // ignore: cast_nullable_to_non_nullable
as AppSettings?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,isMigrating: null == isMigrating ? _self.isMigrating : isMigrating // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,migrationProgress: null == migrationProgress ? _self.migrationProgress : migrationProgress // ignore: cast_nullable_to_non_nullable
as String,migrationCurrent: null == migrationCurrent ? _self.migrationCurrent : migrationCurrent // ignore: cast_nullable_to_non_nullable
as int,migrationTotal: null == migrationTotal ? _self.migrationTotal : migrationTotal // ignore: cast_nullable_to_non_nullable
as int,version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as int,
  ));
}
/// Create a copy of SettingsState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppSettingsCopyWith<$Res>? get settings {
    if (_self.settings == null) {
    return null;
  }

  return $AppSettingsCopyWith<$Res>(_self.settings!, (value) {
    return _then(_self.copyWith(settings: value));
  });
}
}


/// Adds pattern-matching-related methods to [SettingsState].
extension SettingsStatePatterns on SettingsState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SettingsState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SettingsState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SettingsState value)  $default,){
final _that = this;
switch (_that) {
case _SettingsState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SettingsState value)?  $default,){
final _that = this;
switch (_that) {
case _SettingsState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AppSettings? settings,  bool isLoading,  bool isMigrating,  String? error,  String migrationProgress,  int migrationCurrent,  int migrationTotal,  int version)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SettingsState() when $default != null:
return $default(_that.settings,_that.isLoading,_that.isMigrating,_that.error,_that.migrationProgress,_that.migrationCurrent,_that.migrationTotal,_that.version);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AppSettings? settings,  bool isLoading,  bool isMigrating,  String? error,  String migrationProgress,  int migrationCurrent,  int migrationTotal,  int version)  $default,) {final _that = this;
switch (_that) {
case _SettingsState():
return $default(_that.settings,_that.isLoading,_that.isMigrating,_that.error,_that.migrationProgress,_that.migrationCurrent,_that.migrationTotal,_that.version);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AppSettings? settings,  bool isLoading,  bool isMigrating,  String? error,  String migrationProgress,  int migrationCurrent,  int migrationTotal,  int version)?  $default,) {final _that = this;
switch (_that) {
case _SettingsState() when $default != null:
return $default(_that.settings,_that.isLoading,_that.isMigrating,_that.error,_that.migrationProgress,_that.migrationCurrent,_that.migrationTotal,_that.version);case _:
  return null;

}
}

}

/// @nodoc


class _SettingsState extends SettingsState with DiagnosticableTreeMixin {
  const _SettingsState({this.settings, this.isLoading = true, this.isMigrating = false, this.error, this.migrationProgress = '', this.migrationCurrent = 0, this.migrationTotal = 0, this.version = 0}): super._();
  

@override final  AppSettings? settings;
@override@JsonKey() final  bool isLoading;
@override@JsonKey() final  bool isMigrating;
@override final  String? error;
@override@JsonKey() final  String migrationProgress;
@override@JsonKey() final  int migrationCurrent;
@override@JsonKey() final  int migrationTotal;
@override@JsonKey() final  int version;

/// Create a copy of SettingsState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SettingsStateCopyWith<_SettingsState> get copyWith => __$SettingsStateCopyWithImpl<_SettingsState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'SettingsState'))
    ..add(DiagnosticsProperty('settings', settings))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('isMigrating', isMigrating))..add(DiagnosticsProperty('error', error))..add(DiagnosticsProperty('migrationProgress', migrationProgress))..add(DiagnosticsProperty('migrationCurrent', migrationCurrent))..add(DiagnosticsProperty('migrationTotal', migrationTotal))..add(DiagnosticsProperty('version', version));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SettingsState&&(identical(other.settings, settings) || other.settings == settings)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.isMigrating, isMigrating) || other.isMigrating == isMigrating)&&(identical(other.error, error) || other.error == error)&&(identical(other.migrationProgress, migrationProgress) || other.migrationProgress == migrationProgress)&&(identical(other.migrationCurrent, migrationCurrent) || other.migrationCurrent == migrationCurrent)&&(identical(other.migrationTotal, migrationTotal) || other.migrationTotal == migrationTotal)&&(identical(other.version, version) || other.version == version));
}


@override
int get hashCode {
    return Object.hash(runtimeType,settings,isLoading,isMigrating,error,migrationProgress,migrationCurrent,migrationTotal,version);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'SettingsState(settings: $settings, isLoading: $isLoading, isMigrating: $isMigrating, error: $error, migrationProgress: $migrationProgress, migrationCurrent: $migrationCurrent, migrationTotal: $migrationTotal, version: $version)';
}


}

/// @nodoc
abstract mixin class _$SettingsStateCopyWith<$Res> implements $SettingsStateCopyWith<$Res> {
  factory _$SettingsStateCopyWith(_SettingsState value, $Res Function(_SettingsState) _then) = __$SettingsStateCopyWithImpl;
@override @useResult
$Res call({
 AppSettings? settings, bool isLoading, bool isMigrating, String? error, String migrationProgress, int migrationCurrent, int migrationTotal, int version
});


@override $AppSettingsCopyWith<$Res>? get settings;

}
/// @nodoc
class __$SettingsStateCopyWithImpl<$Res>
    implements _$SettingsStateCopyWith<$Res> {
  __$SettingsStateCopyWithImpl(this._self, this._then);

  final _SettingsState _self;
  final $Res Function(_SettingsState) _then;

/// Create a copy of SettingsState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? settings = freezed,Object? isLoading = null,Object? isMigrating = null,Object? error = freezed,Object? migrationProgress = null,Object? migrationCurrent = null,Object? migrationTotal = null,Object? version = null,}) {
  return _then(_SettingsState(
settings: freezed == settings ? _self.settings : settings // ignore: cast_nullable_to_non_nullable
as AppSettings?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,isMigrating: null == isMigrating ? _self.isMigrating : isMigrating // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,migrationProgress: null == migrationProgress ? _self.migrationProgress : migrationProgress // ignore: cast_nullable_to_non_nullable
as String,migrationCurrent: null == migrationCurrent ? _self.migrationCurrent : migrationCurrent // ignore: cast_nullable_to_non_nullable
as int,migrationTotal: null == migrationTotal ? _self.migrationTotal : migrationTotal // ignore: cast_nullable_to_non_nullable
as int,version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

/// Create a copy of SettingsState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppSettingsCopyWith<$Res>? get settings {
    if (_self.settings == null) {
    return null;
  }

  return $AppSettingsCopyWith<$Res>(_self.settings!, (value) {
    return _then(_self.copyWith(settings: value));
  });
}
}

// dart format on
