// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'search_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SearchState implements DiagnosticableTreeMixin {

 String get queryText; rust_evaluator.QueryExpression? get currentQuery; List<rust_parser.DartQueryChip> get chips; String? get parseError; List<DartSuggestion> get suggestions; List<String> get recentSearches; List<String> get matchingIds; List<SongUnit> get songUnitResults; bool get isSearching; String? get error; int get totalSongUnitCount; List<OnlineSourceResult> get sourceResults; int get totalSourceCount; int get currentPage;
/// Create a copy of SearchState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SearchStateCopyWith<SearchState> get copyWith => _$SearchStateCopyWithImpl<SearchState>(this as SearchState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as SearchState;
  properties
    ..add(DiagnosticsProperty('type', 'SearchState'))
    ..add(DiagnosticsProperty('queryText', _this.queryText))..add(DiagnosticsProperty('currentQuery', _this.currentQuery))..add(DiagnosticsProperty('chips', _this.chips))..add(DiagnosticsProperty('parseError', _this.parseError))..add(DiagnosticsProperty('suggestions', _this.suggestions))..add(DiagnosticsProperty('recentSearches', _this.recentSearches))..add(DiagnosticsProperty('matchingIds', _this.matchingIds))..add(DiagnosticsProperty('songUnitResults', _this.songUnitResults))..add(DiagnosticsProperty('isSearching', _this.isSearching))..add(DiagnosticsProperty('error', _this.error))..add(DiagnosticsProperty('totalSongUnitCount', _this.totalSongUnitCount))..add(DiagnosticsProperty('sourceResults', _this.sourceResults))..add(DiagnosticsProperty('totalSourceCount', _this.totalSourceCount))..add(DiagnosticsProperty('currentPage', _this.currentPage));
}

@override
bool operator ==(Object other) {
  final _this = this as SearchState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SearchState&&(identical(other.queryText, _this.queryText) || other.queryText == _this.queryText)&&(identical(other.currentQuery, _this.currentQuery) || other.currentQuery == _this.currentQuery)&&const DeepCollectionEquality().equals(other.chips, _this.chips)&&(identical(other.parseError, _this.parseError) || other.parseError == _this.parseError)&&const DeepCollectionEquality().equals(other.suggestions, _this.suggestions)&&const DeepCollectionEquality().equals(other.recentSearches, _this.recentSearches)&&const DeepCollectionEquality().equals(other.matchingIds, _this.matchingIds)&&const DeepCollectionEquality().equals(other.songUnitResults, _this.songUnitResults)&&(identical(other.isSearching, _this.isSearching) || other.isSearching == _this.isSearching)&&(identical(other.error, _this.error) || other.error == _this.error)&&(identical(other.totalSongUnitCount, _this.totalSongUnitCount) || other.totalSongUnitCount == _this.totalSongUnitCount)&&const DeepCollectionEquality().equals(other.sourceResults, _this.sourceResults)&&(identical(other.totalSourceCount, _this.totalSourceCount) || other.totalSourceCount == _this.totalSourceCount)&&(identical(other.currentPage, _this.currentPage) || other.currentPage == _this.currentPage));
}


@override
int get hashCode {
  final _this = this as SearchState;
  return Object.hash(runtimeType,_this.queryText,_this.currentQuery,const DeepCollectionEquality().hash(_this.chips),_this.parseError,const DeepCollectionEquality().hash(_this.suggestions),const DeepCollectionEquality().hash(_this.recentSearches),const DeepCollectionEquality().hash(_this.matchingIds),const DeepCollectionEquality().hash(_this.songUnitResults),_this.isSearching,_this.error,_this.totalSongUnitCount,const DeepCollectionEquality().hash(_this.sourceResults),_this.totalSourceCount,_this.currentPage);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as SearchState;
  return 'SearchState(queryText: ${_this.queryText}, currentQuery: ${_this.currentQuery}, chips: ${_this.chips}, parseError: ${_this.parseError}, suggestions: ${_this.suggestions}, recentSearches: ${_this.recentSearches}, matchingIds: ${_this.matchingIds}, songUnitResults: ${_this.songUnitResults}, isSearching: ${_this.isSearching}, error: ${_this.error}, totalSongUnitCount: ${_this.totalSongUnitCount}, sourceResults: ${_this.sourceResults}, totalSourceCount: ${_this.totalSourceCount}, currentPage: ${_this.currentPage})';
}


}

/// @nodoc
abstract mixin class $SearchStateCopyWith<$Res>  {
  factory $SearchStateCopyWith(SearchState value, $Res Function(SearchState) _then) = _$SearchStateCopyWithImpl;
@useResult
$Res call({
 String queryText, rust_evaluator.QueryExpression? currentQuery, List<rust_parser.DartQueryChip> chips, String? parseError, List<DartSuggestion> suggestions, List<String> recentSearches, List<String> matchingIds, List<SongUnit> songUnitResults, bool isSearching, String? error, int totalSongUnitCount, List<OnlineSourceResult> sourceResults, int totalSourceCount, int currentPage
});




}
/// @nodoc
class _$SearchStateCopyWithImpl<$Res>
    implements $SearchStateCopyWith<$Res> {
  _$SearchStateCopyWithImpl(this._self, this._then);

  final SearchState _self;
  final $Res Function(SearchState) _then;

/// Create a copy of SearchState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? queryText = null,Object? currentQuery = freezed,Object? chips = null,Object? parseError = freezed,Object? suggestions = null,Object? recentSearches = null,Object? matchingIds = null,Object? songUnitResults = null,Object? isSearching = null,Object? error = freezed,Object? totalSongUnitCount = null,Object? sourceResults = null,Object? totalSourceCount = null,Object? currentPage = null,}) {
  return _then(SearchState(
queryText: null == queryText ? _self.queryText : queryText // ignore: cast_nullable_to_non_nullable
as String,currentQuery: freezed == currentQuery ? _self.currentQuery : currentQuery // ignore: cast_nullable_to_non_nullable
as rust_evaluator.QueryExpression?,chips: null == chips ? _self.chips : chips // ignore: cast_nullable_to_non_nullable
as List<rust_parser.DartQueryChip>,parseError: freezed == parseError ? _self.parseError : parseError // ignore: cast_nullable_to_non_nullable
as String?,suggestions: null == suggestions ? _self.suggestions : suggestions // ignore: cast_nullable_to_non_nullable
as List<DartSuggestion>,recentSearches: null == recentSearches ? _self.recentSearches : recentSearches // ignore: cast_nullable_to_non_nullable
as List<String>,matchingIds: null == matchingIds ? _self.matchingIds : matchingIds // ignore: cast_nullable_to_non_nullable
as List<String>,songUnitResults: null == songUnitResults ? _self.songUnitResults : songUnitResults // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,isSearching: null == isSearching ? _self.isSearching : isSearching // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,totalSongUnitCount: null == totalSongUnitCount ? _self.totalSongUnitCount : totalSongUnitCount // ignore: cast_nullable_to_non_nullable
as int,sourceResults: null == sourceResults ? _self.sourceResults : sourceResults // ignore: cast_nullable_to_non_nullable
as List<OnlineSourceResult>,totalSourceCount: null == totalSourceCount ? _self.totalSourceCount : totalSourceCount // ignore: cast_nullable_to_non_nullable
as int,currentPage: null == currentPage ? _self.currentPage : currentPage // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [SearchState].
extension SearchStatePatterns on SearchState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SearchState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SearchState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SearchState value)  $default,){
final _that = this;
switch (_that) {
case _SearchState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SearchState value)?  $default,){
final _that = this;
switch (_that) {
case _SearchState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String queryText,  rust_evaluator.QueryExpression? currentQuery,  List<rust_parser.DartQueryChip> chips,  String? parseError,  List<DartSuggestion> suggestions,  List<String> recentSearches,  List<String> matchingIds,  List<SongUnit> songUnitResults,  bool isSearching,  String? error,  int totalSongUnitCount,  List<OnlineSourceResult> sourceResults,  int totalSourceCount,  int currentPage)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SearchState() when $default != null:
return $default(_that.queryText,_that.currentQuery,_that.chips,_that.parseError,_that.suggestions,_that.recentSearches,_that.matchingIds,_that.songUnitResults,_that.isSearching,_that.error,_that.totalSongUnitCount,_that.sourceResults,_that.totalSourceCount,_that.currentPage);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String queryText,  rust_evaluator.QueryExpression? currentQuery,  List<rust_parser.DartQueryChip> chips,  String? parseError,  List<DartSuggestion> suggestions,  List<String> recentSearches,  List<String> matchingIds,  List<SongUnit> songUnitResults,  bool isSearching,  String? error,  int totalSongUnitCount,  List<OnlineSourceResult> sourceResults,  int totalSourceCount,  int currentPage)  $default,) {final _that = this;
switch (_that) {
case _SearchState():
return $default(_that.queryText,_that.currentQuery,_that.chips,_that.parseError,_that.suggestions,_that.recentSearches,_that.matchingIds,_that.songUnitResults,_that.isSearching,_that.error,_that.totalSongUnitCount,_that.sourceResults,_that.totalSourceCount,_that.currentPage);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String queryText,  rust_evaluator.QueryExpression? currentQuery,  List<rust_parser.DartQueryChip> chips,  String? parseError,  List<DartSuggestion> suggestions,  List<String> recentSearches,  List<String> matchingIds,  List<SongUnit> songUnitResults,  bool isSearching,  String? error,  int totalSongUnitCount,  List<OnlineSourceResult> sourceResults,  int totalSourceCount,  int currentPage)?  $default,) {final _that = this;
switch (_that) {
case _SearchState() when $default != null:
return $default(_that.queryText,_that.currentQuery,_that.chips,_that.parseError,_that.suggestions,_that.recentSearches,_that.matchingIds,_that.songUnitResults,_that.isSearching,_that.error,_that.totalSongUnitCount,_that.sourceResults,_that.totalSourceCount,_that.currentPage);case _:
  return null;

}
}

}

/// @nodoc


class _SearchState with DiagnosticableTreeMixin implements SearchState {
  const _SearchState({this.queryText = '', this.currentQuery,  List<rust_parser.DartQueryChip> chips = const [], this.parseError,  List<DartSuggestion> suggestions = const [],  List<String> recentSearches = const [],  List<String> matchingIds = const [],  List<SongUnit> songUnitResults = const [], this.isSearching = false, this.error, this.totalSongUnitCount = 0,  List<OnlineSourceResult> sourceResults = const [], this.totalSourceCount = 0, this.currentPage = 0}): _chips = chips,_suggestions = suggestions,_recentSearches = recentSearches,_matchingIds = matchingIds,_songUnitResults = songUnitResults,_sourceResults = sourceResults;
  

@override@JsonKey() final  String queryText;
@override final  rust_evaluator.QueryExpression? currentQuery;
 final  List<rust_parser.DartQueryChip> _chips;
@override@JsonKey() List<rust_parser.DartQueryChip> get chips {
  if (_chips is EqualUnmodifiableListView) return _chips;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_chips);
}

@override final  String? parseError;
 final  List<DartSuggestion> _suggestions;
@override@JsonKey() List<DartSuggestion> get suggestions {
  if (_suggestions is EqualUnmodifiableListView) return _suggestions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_suggestions);
}

 final  List<String> _recentSearches;
@override@JsonKey() List<String> get recentSearches {
  if (_recentSearches is EqualUnmodifiableListView) return _recentSearches;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_recentSearches);
}

 final  List<String> _matchingIds;
@override@JsonKey() List<String> get matchingIds {
  if (_matchingIds is EqualUnmodifiableListView) return _matchingIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_matchingIds);
}

 final  List<SongUnit> _songUnitResults;
@override@JsonKey() List<SongUnit> get songUnitResults {
  if (_songUnitResults is EqualUnmodifiableListView) return _songUnitResults;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_songUnitResults);
}

@override@JsonKey() final  bool isSearching;
@override final  String? error;
@override@JsonKey() final  int totalSongUnitCount;
 final  List<OnlineSourceResult> _sourceResults;
@override@JsonKey() List<OnlineSourceResult> get sourceResults {
  if (_sourceResults is EqualUnmodifiableListView) return _sourceResults;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_sourceResults);
}

@override@JsonKey() final  int totalSourceCount;
@override@JsonKey() final  int currentPage;

/// Create a copy of SearchState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SearchStateCopyWith<_SearchState> get copyWith => __$SearchStateCopyWithImpl<_SearchState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'SearchState'))
    ..add(DiagnosticsProperty('queryText', queryText))..add(DiagnosticsProperty('currentQuery', currentQuery))..add(DiagnosticsProperty('chips', chips))..add(DiagnosticsProperty('parseError', parseError))..add(DiagnosticsProperty('suggestions', suggestions))..add(DiagnosticsProperty('recentSearches', recentSearches))..add(DiagnosticsProperty('matchingIds', matchingIds))..add(DiagnosticsProperty('songUnitResults', songUnitResults))..add(DiagnosticsProperty('isSearching', isSearching))..add(DiagnosticsProperty('error', error))..add(DiagnosticsProperty('totalSongUnitCount', totalSongUnitCount))..add(DiagnosticsProperty('sourceResults', sourceResults))..add(DiagnosticsProperty('totalSourceCount', totalSourceCount))..add(DiagnosticsProperty('currentPage', currentPage));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SearchState&&(identical(other.queryText, queryText) || other.queryText == queryText)&&(identical(other.currentQuery, currentQuery) || other.currentQuery == currentQuery)&&const DeepCollectionEquality().equals(other.chips, _chips)&&(identical(other.parseError, parseError) || other.parseError == parseError)&&const DeepCollectionEquality().equals(other.suggestions, _suggestions)&&const DeepCollectionEquality().equals(other.recentSearches, _recentSearches)&&const DeepCollectionEquality().equals(other.matchingIds, _matchingIds)&&const DeepCollectionEquality().equals(other.songUnitResults, _songUnitResults)&&(identical(other.isSearching, isSearching) || other.isSearching == isSearching)&&(identical(other.error, error) || other.error == error)&&(identical(other.totalSongUnitCount, totalSongUnitCount) || other.totalSongUnitCount == totalSongUnitCount)&&const DeepCollectionEquality().equals(other.sourceResults, _sourceResults)&&(identical(other.totalSourceCount, totalSourceCount) || other.totalSourceCount == totalSourceCount)&&(identical(other.currentPage, currentPage) || other.currentPage == currentPage));
}


@override
int get hashCode {
    return Object.hash(runtimeType,queryText,currentQuery,const DeepCollectionEquality().hash(_chips),parseError,const DeepCollectionEquality().hash(_suggestions),const DeepCollectionEquality().hash(_recentSearches),const DeepCollectionEquality().hash(_matchingIds),const DeepCollectionEquality().hash(_songUnitResults),isSearching,error,totalSongUnitCount,const DeepCollectionEquality().hash(_sourceResults),totalSourceCount,currentPage);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'SearchState(queryText: $queryText, currentQuery: $currentQuery, chips: $chips, parseError: $parseError, suggestions: $suggestions, recentSearches: $recentSearches, matchingIds: $matchingIds, songUnitResults: $songUnitResults, isSearching: $isSearching, error: $error, totalSongUnitCount: $totalSongUnitCount, sourceResults: $sourceResults, totalSourceCount: $totalSourceCount, currentPage: $currentPage)';
}


}

/// @nodoc
abstract mixin class _$SearchStateCopyWith<$Res> implements $SearchStateCopyWith<$Res> {
  factory _$SearchStateCopyWith(_SearchState value, $Res Function(_SearchState) _then) = __$SearchStateCopyWithImpl;
@override @useResult
$Res call({
 String queryText, rust_evaluator.QueryExpression? currentQuery, List<rust_parser.DartQueryChip> chips, String? parseError, List<DartSuggestion> suggestions, List<String> recentSearches, List<String> matchingIds, List<SongUnit> songUnitResults, bool isSearching, String? error, int totalSongUnitCount, List<OnlineSourceResult> sourceResults, int totalSourceCount, int currentPage
});




}
/// @nodoc
class __$SearchStateCopyWithImpl<$Res>
    implements _$SearchStateCopyWith<$Res> {
  __$SearchStateCopyWithImpl(this._self, this._then);

  final _SearchState _self;
  final $Res Function(_SearchState) _then;

/// Create a copy of SearchState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? queryText = null,Object? currentQuery = freezed,Object? chips = null,Object? parseError = freezed,Object? suggestions = null,Object? recentSearches = null,Object? matchingIds = null,Object? songUnitResults = null,Object? isSearching = null,Object? error = freezed,Object? totalSongUnitCount = null,Object? sourceResults = null,Object? totalSourceCount = null,Object? currentPage = null,}) {
  return _then(_SearchState(
queryText: null == queryText ? _self.queryText : queryText // ignore: cast_nullable_to_non_nullable
as String,currentQuery: freezed == currentQuery ? _self.currentQuery : currentQuery // ignore: cast_nullable_to_non_nullable
as rust_evaluator.QueryExpression?,chips: null == chips ? _self._chips : chips // ignore: cast_nullable_to_non_nullable
as List<rust_parser.DartQueryChip>,parseError: freezed == parseError ? _self.parseError : parseError // ignore: cast_nullable_to_non_nullable
as String?,suggestions: null == suggestions ? _self._suggestions : suggestions // ignore: cast_nullable_to_non_nullable
as List<DartSuggestion>,recentSearches: null == recentSearches ? _self._recentSearches : recentSearches // ignore: cast_nullable_to_non_nullable
as List<String>,matchingIds: null == matchingIds ? _self._matchingIds : matchingIds // ignore: cast_nullable_to_non_nullable
as List<String>,songUnitResults: null == songUnitResults ? _self._songUnitResults : songUnitResults // ignore: cast_nullable_to_non_nullable
as List<SongUnit>,isSearching: null == isSearching ? _self.isSearching : isSearching // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,totalSongUnitCount: null == totalSongUnitCount ? _self.totalSongUnitCount : totalSongUnitCount // ignore: cast_nullable_to_non_nullable
as int,sourceResults: null == sourceResults ? _self._sourceResults : sourceResults // ignore: cast_nullable_to_non_nullable
as List<OnlineSourceResult>,totalSourceCount: null == totalSourceCount ? _self.totalSourceCount : totalSourceCount // ignore: cast_nullable_to_non_nullable
as int,currentPage: null == currentPage ? _self.currentPage : currentPage // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
