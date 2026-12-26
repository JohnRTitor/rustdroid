// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'build_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BuildState implements DiagnosticableTreeMixin {

/// Whether a cargo command is running.
 bool get isBuilding;/// The result of the last finished command.
 build_api.BuildResult? get lastResult;/// The command that is running, if any.
 build_api.BuildCommand? get activeCommand;/// The profile the next command runs with.
 build_api.BuildProfile get profile;
/// Create a copy of BuildState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BuildStateCopyWith<BuildState> get copyWith => _$BuildStateCopyWithImpl<BuildState>(this as BuildState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as BuildState;
  properties
    ..add(DiagnosticsProperty('type', 'BuildState'))
    ..add(DiagnosticsProperty('isBuilding', _this.isBuilding))..add(DiagnosticsProperty('lastResult', _this.lastResult))..add(DiagnosticsProperty('activeCommand', _this.activeCommand))..add(DiagnosticsProperty('profile', _this.profile));
}

@override
bool operator ==(Object other) {
  final _this = this as BuildState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildState&&(identical(other.isBuilding, _this.isBuilding) || other.isBuilding == _this.isBuilding)&&(identical(other.lastResult, _this.lastResult) || other.lastResult == _this.lastResult)&&(identical(other.activeCommand, _this.activeCommand) || other.activeCommand == _this.activeCommand)&&(identical(other.profile, _this.profile) || other.profile == _this.profile));
}


@override
int get hashCode {
  final _this = this as BuildState;
  return Object.hash(runtimeType,_this.isBuilding,_this.lastResult,_this.activeCommand,_this.profile);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as BuildState;
  return 'BuildState(isBuilding: ${_this.isBuilding}, lastResult: ${_this.lastResult}, activeCommand: ${_this.activeCommand}, profile: ${_this.profile})';
}


}

/// @nodoc
abstract mixin class $BuildStateCopyWith<$Res>  {
  factory $BuildStateCopyWith(BuildState value, $Res Function(BuildState) _then) = _$BuildStateCopyWithImpl;
@useResult
$Res call({
 bool isBuilding, build_api.BuildResult? lastResult, build_api.BuildCommand? activeCommand, build_api.BuildProfile profile
});




}
/// @nodoc
class _$BuildStateCopyWithImpl<$Res>
    implements $BuildStateCopyWith<$Res> {
  _$BuildStateCopyWithImpl(this._self, this._then);

  final BuildState _self;
  final $Res Function(BuildState) _then;

/// Create a copy of BuildState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? isBuilding = null,Object? lastResult = freezed,Object? activeCommand = freezed,Object? profile = null,}) {
  return _then(BuildState(
isBuilding: null == isBuilding ? _self.isBuilding : isBuilding // ignore: cast_nullable_to_non_nullable
as bool,lastResult: freezed == lastResult ? _self.lastResult : lastResult // ignore: cast_nullable_to_non_nullable
as build_api.BuildResult?,activeCommand: freezed == activeCommand ? _self.activeCommand : activeCommand // ignore: cast_nullable_to_non_nullable
as build_api.BuildCommand?,profile: null == profile ? _self.profile : profile // ignore: cast_nullable_to_non_nullable
as build_api.BuildProfile,
  ));
}

}


/// Adds pattern-matching-related methods to [BuildState].
extension BuildStatePatterns on BuildState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _BuildState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _BuildState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BuildState value)  $default,){
final _that = this;
switch (_that) {
case _BuildState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BuildState value)?  $default,){
final _that = this;
switch (_that) {
case _BuildState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool isBuilding,  build_api.BuildResult? lastResult,  build_api.BuildCommand? activeCommand,  build_api.BuildProfile profile)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _BuildState() when $default != null:
return $default(_that.isBuilding,_that.lastResult,_that.activeCommand,_that.profile);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool isBuilding,  build_api.BuildResult? lastResult,  build_api.BuildCommand? activeCommand,  build_api.BuildProfile profile)  $default,) {final _that = this;
switch (_that) {
case _BuildState():
return $default(_that.isBuilding,_that.lastResult,_that.activeCommand,_that.profile);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool isBuilding,  build_api.BuildResult? lastResult,  build_api.BuildCommand? activeCommand,  build_api.BuildProfile profile)?  $default,) {final _that = this;
switch (_that) {
case _BuildState() when $default != null:
return $default(_that.isBuilding,_that.lastResult,_that.activeCommand,_that.profile);case _:
  return null;

}
}

}

/// @nodoc


class _BuildState with DiagnosticableTreeMixin implements BuildState {
  const _BuildState({this.isBuilding = false, this.lastResult, this.activeCommand, this.profile = BuildProfile.debug});
  

/// Whether a cargo command is running.
@override@JsonKey() final  bool isBuilding;
/// The result of the last finished command.
@override final  build_api.BuildResult? lastResult;
/// The command that is running, if any.
@override final  build_api.BuildCommand? activeCommand;
/// The profile the next command runs with.
@override@JsonKey() final  build_api.BuildProfile profile;

/// Create a copy of BuildState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$BuildStateCopyWith<_BuildState> get copyWith => __$BuildStateCopyWithImpl<_BuildState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'BuildState'))
    ..add(DiagnosticsProperty('isBuilding', isBuilding))..add(DiagnosticsProperty('lastResult', lastResult))..add(DiagnosticsProperty('activeCommand', activeCommand))..add(DiagnosticsProperty('profile', profile));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _BuildState&&(identical(other.isBuilding, isBuilding) || other.isBuilding == isBuilding)&&(identical(other.lastResult, lastResult) || other.lastResult == lastResult)&&(identical(other.activeCommand, activeCommand) || other.activeCommand == activeCommand)&&(identical(other.profile, profile) || other.profile == profile));
}


@override
int get hashCode {
    return Object.hash(runtimeType,isBuilding,lastResult,activeCommand,profile);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'BuildState(isBuilding: $isBuilding, lastResult: $lastResult, activeCommand: $activeCommand, profile: $profile)';
}


}

/// @nodoc
abstract mixin class _$BuildStateCopyWith<$Res> implements $BuildStateCopyWith<$Res> {
  factory _$BuildStateCopyWith(_BuildState value, $Res Function(_BuildState) _then) = __$BuildStateCopyWithImpl;
@override @useResult
$Res call({
 bool isBuilding, build_api.BuildResult? lastResult, build_api.BuildCommand? activeCommand, build_api.BuildProfile profile
});




}
/// @nodoc
class __$BuildStateCopyWithImpl<$Res>
    implements _$BuildStateCopyWith<$Res> {
  __$BuildStateCopyWithImpl(this._self, this._then);

  final _BuildState _self;
  final $Res Function(_BuildState) _then;

/// Create a copy of BuildState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? isBuilding = null,Object? lastResult = freezed,Object? activeCommand = freezed,Object? profile = null,}) {
  return _then(_BuildState(
isBuilding: null == isBuilding ? _self.isBuilding : isBuilding // ignore: cast_nullable_to_non_nullable
as bool,lastResult: freezed == lastResult ? _self.lastResult : lastResult // ignore: cast_nullable_to_non_nullable
as build_api.BuildResult?,activeCommand: freezed == activeCommand ? _self.activeCommand : activeCommand // ignore: cast_nullable_to_non_nullable
as build_api.BuildCommand?,profile: null == profile ? _self.profile : profile // ignore: cast_nullable_to_non_nullable
as build_api.BuildProfile,
  ));
}


}

// dart format on
