// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'github_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$GithubState {

/// The GitHub token the controller works with.
///
/// The token is never logged.
 String get token;/// The repositories that were loaded last.
 List<GithubRepo> get repos;/// The profile of the connected user.
 Map<String, dynamic>? get userProfile;/// Whether a request is running.
 bool get isLoading;/// The error of the last request, if it failed.
 String? get errorMessage;/// The local filter of the repository list.
 String get searchQuery;/// The selected filter chip.
 String get filter;
/// Create a copy of GithubState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GithubStateCopyWith<GithubState> get copyWith => _$GithubStateCopyWithImpl<GithubState>(this as GithubState, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as GithubState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GithubState&&(identical(other.token, _this.token) || other.token == _this.token)&&const DeepCollectionEquality().equals(other.repos, _this.repos)&&const DeepCollectionEquality().equals(other.userProfile, _this.userProfile)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.errorMessage, _this.errorMessage) || other.errorMessage == _this.errorMessage)&&(identical(other.searchQuery, _this.searchQuery) || other.searchQuery == _this.searchQuery)&&(identical(other.filter, _this.filter) || other.filter == _this.filter));
}


@override
int get hashCode {
  final _this = this as GithubState;
  return Object.hash(runtimeType,_this.token,const DeepCollectionEquality().hash(_this.repos),const DeepCollectionEquality().hash(_this.userProfile),_this.isLoading,_this.errorMessage,_this.searchQuery,_this.filter);
}



}

/// @nodoc
abstract mixin class $GithubStateCopyWith<$Res>  {
  factory $GithubStateCopyWith(GithubState value, $Res Function(GithubState) _then) = _$GithubStateCopyWithImpl;
@useResult
$Res call({
 String token, List<GithubRepo> repos, Map<String, dynamic>? userProfile, bool isLoading, String? errorMessage, String searchQuery, String filter
});




}
/// @nodoc
class _$GithubStateCopyWithImpl<$Res>
    implements $GithubStateCopyWith<$Res> {
  _$GithubStateCopyWithImpl(this._self, this._then);

  final GithubState _self;
  final $Res Function(GithubState) _then;

/// Create a copy of GithubState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? token = null,Object? repos = null,Object? userProfile = freezed,Object? isLoading = null,Object? errorMessage = freezed,Object? searchQuery = null,Object? filter = null,}) {
  return _then(GithubState(
token: null == token ? _self.token : token // ignore: cast_nullable_to_non_nullable
as String,repos: null == repos ? _self.repos : repos // ignore: cast_nullable_to_non_nullable
as List<GithubRepo>,userProfile: freezed == userProfile ? _self.userProfile : userProfile // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,errorMessage: freezed == errorMessage ? _self.errorMessage : errorMessage // ignore: cast_nullable_to_non_nullable
as String?,searchQuery: null == searchQuery ? _self.searchQuery : searchQuery // ignore: cast_nullable_to_non_nullable
as String,filter: null == filter ? _self.filter : filter // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [GithubState].
extension GithubStatePatterns on GithubState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _GithubState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _GithubState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _GithubState value)  $default,){
final _that = this;
switch (_that) {
case _GithubState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _GithubState value)?  $default,){
final _that = this;
switch (_that) {
case _GithubState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String token,  List<GithubRepo> repos,  Map<String, dynamic>? userProfile,  bool isLoading,  String? errorMessage,  String searchQuery,  String filter)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _GithubState() when $default != null:
return $default(_that.token,_that.repos,_that.userProfile,_that.isLoading,_that.errorMessage,_that.searchQuery,_that.filter);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String token,  List<GithubRepo> repos,  Map<String, dynamic>? userProfile,  bool isLoading,  String? errorMessage,  String searchQuery,  String filter)  $default,) {final _that = this;
switch (_that) {
case _GithubState():
return $default(_that.token,_that.repos,_that.userProfile,_that.isLoading,_that.errorMessage,_that.searchQuery,_that.filter);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String token,  List<GithubRepo> repos,  Map<String, dynamic>? userProfile,  bool isLoading,  String? errorMessage,  String searchQuery,  String filter)?  $default,) {final _that = this;
switch (_that) {
case _GithubState() when $default != null:
return $default(_that.token,_that.repos,_that.userProfile,_that.isLoading,_that.errorMessage,_that.searchQuery,_that.filter);case _:
  return null;

}
}

}

/// @nodoc


class _GithubState extends GithubState {
  const _GithubState({this.token = '',  List<GithubRepo> repos = const <GithubRepo>[],  Map<String, dynamic>? userProfile, this.isLoading = false, this.errorMessage, this.searchQuery = '', this.filter = 'all'}): _repos = repos,_userProfile = userProfile,super._();
  

/// The GitHub token the controller works with.
///
/// The token is never logged.
@override@JsonKey() final  String token;
/// The repositories that were loaded last.
 final  List<GithubRepo> _repos;
/// The repositories that were loaded last.
@override@JsonKey() List<GithubRepo> get repos {
  if (_repos is EqualUnmodifiableListView) return _repos;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_repos);
}

/// The profile of the connected user.
 final  Map<String, dynamic>? _userProfile;
/// The profile of the connected user.
@override Map<String, dynamic>? get userProfile {
  final value = _userProfile;
  if (value == null) return null;
  if (_userProfile is EqualUnmodifiableMapView) return _userProfile;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// Whether a request is running.
@override@JsonKey() final  bool isLoading;
/// The error of the last request, if it failed.
@override final  String? errorMessage;
/// The local filter of the repository list.
@override@JsonKey() final  String searchQuery;
/// The selected filter chip.
@override@JsonKey() final  String filter;

/// Create a copy of GithubState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$GithubStateCopyWith<_GithubState> get copyWith => __$GithubStateCopyWithImpl<_GithubState>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _GithubState&&(identical(other.token, token) || other.token == token)&&const DeepCollectionEquality().equals(other.repos, _repos)&&const DeepCollectionEquality().equals(other.userProfile, _userProfile)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.errorMessage, errorMessage) || other.errorMessage == errorMessage)&&(identical(other.searchQuery, searchQuery) || other.searchQuery == searchQuery)&&(identical(other.filter, filter) || other.filter == filter));
}


@override
int get hashCode {
    return Object.hash(runtimeType,token,const DeepCollectionEquality().hash(_repos),const DeepCollectionEquality().hash(_userProfile),isLoading,errorMessage,searchQuery,filter);
}



}

/// @nodoc
abstract mixin class _$GithubStateCopyWith<$Res> implements $GithubStateCopyWith<$Res> {
  factory _$GithubStateCopyWith(_GithubState value, $Res Function(_GithubState) _then) = __$GithubStateCopyWithImpl;
@override @useResult
$Res call({
 String token, List<GithubRepo> repos, Map<String, dynamic>? userProfile, bool isLoading, String? errorMessage, String searchQuery, String filter
});




}
/// @nodoc
class __$GithubStateCopyWithImpl<$Res>
    implements _$GithubStateCopyWith<$Res> {
  __$GithubStateCopyWithImpl(this._self, this._then);

  final _GithubState _self;
  final $Res Function(_GithubState) _then;

/// Create a copy of GithubState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? token = null,Object? repos = null,Object? userProfile = freezed,Object? isLoading = null,Object? errorMessage = freezed,Object? searchQuery = null,Object? filter = null,}) {
  return _then(_GithubState(
token: null == token ? _self.token : token // ignore: cast_nullable_to_non_nullable
as String,repos: null == repos ? _self._repos : repos // ignore: cast_nullable_to_non_nullable
as List<GithubRepo>,userProfile: freezed == userProfile ? _self._userProfile : userProfile // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,errorMessage: freezed == errorMessage ? _self.errorMessage : errorMessage // ignore: cast_nullable_to_non_nullable
as String?,searchQuery: null == searchQuery ? _self.searchQuery : searchQuery // ignore: cast_nullable_to_non_nullable
as String,filter: null == filter ? _self.filter : filter // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
