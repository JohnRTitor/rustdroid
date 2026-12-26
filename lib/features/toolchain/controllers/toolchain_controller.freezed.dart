// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'toolchain_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ToolchainState implements DiagnosticableTreeMixin {

/// The status and versions of the local Rust toolchain.
 ToolchainInfo? get toolchainInfo;/// Whether the toolchain status is being refreshed.
 bool get isLoading;/// The newest published toolchain release, `null` when none was discovered.
 ToolchainRelease? get latestRelease;/// Whether a release lookup is in flight.
 bool get isCheckingRelease;/// The last release lookup or installation failure, ready to be shown.
 String? get releaseError;/// The download progress of the release assets, between 0.0 and 1.0.
 Map<String, double> get releaseProgress;/// The human readable status of the release assets.
 Map<String, String> get releaseStatus;/// The ids of the release assets that are being downloaded or installed.
 Set<String> get activeReleaseDownloads;/// The ids of the release assets that are currently installed (and match
/// the active release digest when known).
 Set<String> get installedReleaseAssets;/// Persisted metadata for installed components keyed by asset id.
 Map<String, InstalledComponentRecord> get installedComponents;/// The ids of installed components for which the fetched release publishes
/// a newer SHA-256 digest.
 Set<String> get updateAvailableAssets;/// Downloaded archive files and `.part` transfers currently in the
/// download cache directory.
 List<CachedToolchainArchive> get cachedArchives;
/// Create a copy of ToolchainState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ToolchainStateCopyWith<ToolchainState> get copyWith => _$ToolchainStateCopyWithImpl<ToolchainState>(this as ToolchainState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as ToolchainState;
  properties
    ..add(DiagnosticsProperty('type', 'ToolchainState'))
    ..add(DiagnosticsProperty('toolchainInfo', _this.toolchainInfo))..add(DiagnosticsProperty('isLoading', _this.isLoading))..add(DiagnosticsProperty('latestRelease', _this.latestRelease))..add(DiagnosticsProperty('isCheckingRelease', _this.isCheckingRelease))..add(DiagnosticsProperty('releaseError', _this.releaseError))..add(DiagnosticsProperty('releaseProgress', _this.releaseProgress))..add(DiagnosticsProperty('releaseStatus', _this.releaseStatus))..add(DiagnosticsProperty('activeReleaseDownloads', _this.activeReleaseDownloads))..add(DiagnosticsProperty('installedReleaseAssets', _this.installedReleaseAssets))..add(DiagnosticsProperty('installedComponents', _this.installedComponents))..add(DiagnosticsProperty('updateAvailableAssets', _this.updateAvailableAssets))..add(DiagnosticsProperty('cachedArchives', _this.cachedArchives));
}

@override
bool operator ==(Object other) {
  final _this = this as ToolchainState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ToolchainState&&(identical(other.toolchainInfo, _this.toolchainInfo) || other.toolchainInfo == _this.toolchainInfo)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.latestRelease, _this.latestRelease) || other.latestRelease == _this.latestRelease)&&(identical(other.isCheckingRelease, _this.isCheckingRelease) || other.isCheckingRelease == _this.isCheckingRelease)&&(identical(other.releaseError, _this.releaseError) || other.releaseError == _this.releaseError)&&const DeepCollectionEquality().equals(other.releaseProgress, _this.releaseProgress)&&const DeepCollectionEquality().equals(other.releaseStatus, _this.releaseStatus)&&const DeepCollectionEquality().equals(other.activeReleaseDownloads, _this.activeReleaseDownloads)&&const DeepCollectionEquality().equals(other.installedReleaseAssets, _this.installedReleaseAssets)&&const DeepCollectionEquality().equals(other.installedComponents, _this.installedComponents)&&const DeepCollectionEquality().equals(other.updateAvailableAssets, _this.updateAvailableAssets)&&const DeepCollectionEquality().equals(other.cachedArchives, _this.cachedArchives));
}


@override
int get hashCode {
  final _this = this as ToolchainState;
  return Object.hash(runtimeType,_this.toolchainInfo,_this.isLoading,_this.latestRelease,_this.isCheckingRelease,_this.releaseError,const DeepCollectionEquality().hash(_this.releaseProgress),const DeepCollectionEquality().hash(_this.releaseStatus),const DeepCollectionEquality().hash(_this.activeReleaseDownloads),const DeepCollectionEquality().hash(_this.installedReleaseAssets),const DeepCollectionEquality().hash(_this.installedComponents),const DeepCollectionEquality().hash(_this.updateAvailableAssets),const DeepCollectionEquality().hash(_this.cachedArchives));
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as ToolchainState;
  return 'ToolchainState(toolchainInfo: ${_this.toolchainInfo}, isLoading: ${_this.isLoading}, latestRelease: ${_this.latestRelease}, isCheckingRelease: ${_this.isCheckingRelease}, releaseError: ${_this.releaseError}, releaseProgress: ${_this.releaseProgress}, releaseStatus: ${_this.releaseStatus}, activeReleaseDownloads: ${_this.activeReleaseDownloads}, installedReleaseAssets: ${_this.installedReleaseAssets}, installedComponents: ${_this.installedComponents}, updateAvailableAssets: ${_this.updateAvailableAssets}, cachedArchives: ${_this.cachedArchives})';
}


}

/// @nodoc
abstract mixin class $ToolchainStateCopyWith<$Res>  {
  factory $ToolchainStateCopyWith(ToolchainState value, $Res Function(ToolchainState) _then) = _$ToolchainStateCopyWithImpl;
@useResult
$Res call({
 ToolchainInfo? toolchainInfo, bool isLoading, ToolchainRelease? latestRelease, bool isCheckingRelease, String? releaseError, Map<String, double> releaseProgress, Map<String, String> releaseStatus, Set<String> activeReleaseDownloads, Set<String> installedReleaseAssets, Map<String, InstalledComponentRecord> installedComponents, Set<String> updateAvailableAssets, List<CachedToolchainArchive> cachedArchives
});




}
/// @nodoc
class _$ToolchainStateCopyWithImpl<$Res>
    implements $ToolchainStateCopyWith<$Res> {
  _$ToolchainStateCopyWithImpl(this._self, this._then);

  final ToolchainState _self;
  final $Res Function(ToolchainState) _then;

/// Create a copy of ToolchainState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? toolchainInfo = freezed,Object? isLoading = null,Object? latestRelease = freezed,Object? isCheckingRelease = null,Object? releaseError = freezed,Object? releaseProgress = null,Object? releaseStatus = null,Object? activeReleaseDownloads = null,Object? installedReleaseAssets = null,Object? installedComponents = null,Object? updateAvailableAssets = null,Object? cachedArchives = null,}) {
  return _then(ToolchainState(
toolchainInfo: freezed == toolchainInfo ? _self.toolchainInfo : toolchainInfo // ignore: cast_nullable_to_non_nullable
as ToolchainInfo?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,latestRelease: freezed == latestRelease ? _self.latestRelease : latestRelease // ignore: cast_nullable_to_non_nullable
as ToolchainRelease?,isCheckingRelease: null == isCheckingRelease ? _self.isCheckingRelease : isCheckingRelease // ignore: cast_nullable_to_non_nullable
as bool,releaseError: freezed == releaseError ? _self.releaseError : releaseError // ignore: cast_nullable_to_non_nullable
as String?,releaseProgress: null == releaseProgress ? _self.releaseProgress : releaseProgress // ignore: cast_nullable_to_non_nullable
as Map<String, double>,releaseStatus: null == releaseStatus ? _self.releaseStatus : releaseStatus // ignore: cast_nullable_to_non_nullable
as Map<String, String>,activeReleaseDownloads: null == activeReleaseDownloads ? _self.activeReleaseDownloads : activeReleaseDownloads // ignore: cast_nullable_to_non_nullable
as Set<String>,installedReleaseAssets: null == installedReleaseAssets ? _self.installedReleaseAssets : installedReleaseAssets // ignore: cast_nullable_to_non_nullable
as Set<String>,installedComponents: null == installedComponents ? _self.installedComponents : installedComponents // ignore: cast_nullable_to_non_nullable
as Map<String, InstalledComponentRecord>,updateAvailableAssets: null == updateAvailableAssets ? _self.updateAvailableAssets : updateAvailableAssets // ignore: cast_nullable_to_non_nullable
as Set<String>,cachedArchives: null == cachedArchives ? _self.cachedArchives : cachedArchives // ignore: cast_nullable_to_non_nullable
as List<CachedToolchainArchive>,
  ));
}

}


/// Adds pattern-matching-related methods to [ToolchainState].
extension ToolchainStatePatterns on ToolchainState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ToolchainState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ToolchainState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ToolchainState value)  $default,){
final _that = this;
switch (_that) {
case _ToolchainState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ToolchainState value)?  $default,){
final _that = this;
switch (_that) {
case _ToolchainState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( ToolchainInfo? toolchainInfo,  bool isLoading,  ToolchainRelease? latestRelease,  bool isCheckingRelease,  String? releaseError,  Map<String, double> releaseProgress,  Map<String, String> releaseStatus,  Set<String> activeReleaseDownloads,  Set<String> installedReleaseAssets,  Map<String, InstalledComponentRecord> installedComponents,  Set<String> updateAvailableAssets,  List<CachedToolchainArchive> cachedArchives)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ToolchainState() when $default != null:
return $default(_that.toolchainInfo,_that.isLoading,_that.latestRelease,_that.isCheckingRelease,_that.releaseError,_that.releaseProgress,_that.releaseStatus,_that.activeReleaseDownloads,_that.installedReleaseAssets,_that.installedComponents,_that.updateAvailableAssets,_that.cachedArchives);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( ToolchainInfo? toolchainInfo,  bool isLoading,  ToolchainRelease? latestRelease,  bool isCheckingRelease,  String? releaseError,  Map<String, double> releaseProgress,  Map<String, String> releaseStatus,  Set<String> activeReleaseDownloads,  Set<String> installedReleaseAssets,  Map<String, InstalledComponentRecord> installedComponents,  Set<String> updateAvailableAssets,  List<CachedToolchainArchive> cachedArchives)  $default,) {final _that = this;
switch (_that) {
case _ToolchainState():
return $default(_that.toolchainInfo,_that.isLoading,_that.latestRelease,_that.isCheckingRelease,_that.releaseError,_that.releaseProgress,_that.releaseStatus,_that.activeReleaseDownloads,_that.installedReleaseAssets,_that.installedComponents,_that.updateAvailableAssets,_that.cachedArchives);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( ToolchainInfo? toolchainInfo,  bool isLoading,  ToolchainRelease? latestRelease,  bool isCheckingRelease,  String? releaseError,  Map<String, double> releaseProgress,  Map<String, String> releaseStatus,  Set<String> activeReleaseDownloads,  Set<String> installedReleaseAssets,  Map<String, InstalledComponentRecord> installedComponents,  Set<String> updateAvailableAssets,  List<CachedToolchainArchive> cachedArchives)?  $default,) {final _that = this;
switch (_that) {
case _ToolchainState() when $default != null:
return $default(_that.toolchainInfo,_that.isLoading,_that.latestRelease,_that.isCheckingRelease,_that.releaseError,_that.releaseProgress,_that.releaseStatus,_that.activeReleaseDownloads,_that.installedReleaseAssets,_that.installedComponents,_that.updateAvailableAssets,_that.cachedArchives);case _:
  return null;

}
}

}

/// @nodoc


class _ToolchainState extends ToolchainState with DiagnosticableTreeMixin {
  const _ToolchainState({this.toolchainInfo, this.isLoading = false, this.latestRelease, this.isCheckingRelease = false, this.releaseError,  Map<String, double> releaseProgress = const <String, double>{},  Map<String, String> releaseStatus = const <String, String>{},  Set<String> activeReleaseDownloads = const <String>{},  Set<String> installedReleaseAssets = const <String>{},  Map<String, InstalledComponentRecord> installedComponents = const <String, InstalledComponentRecord>{},  Set<String> updateAvailableAssets = const <String>{},  List<CachedToolchainArchive> cachedArchives = const <CachedToolchainArchive>[]}): _releaseProgress = releaseProgress,_releaseStatus = releaseStatus,_activeReleaseDownloads = activeReleaseDownloads,_installedReleaseAssets = installedReleaseAssets,_installedComponents = installedComponents,_updateAvailableAssets = updateAvailableAssets,_cachedArchives = cachedArchives,super._();
  

/// The status and versions of the local Rust toolchain.
@override final  ToolchainInfo? toolchainInfo;
/// Whether the toolchain status is being refreshed.
@override@JsonKey() final  bool isLoading;
/// The newest published toolchain release, `null` when none was discovered.
@override final  ToolchainRelease? latestRelease;
/// Whether a release lookup is in flight.
@override@JsonKey() final  bool isCheckingRelease;
/// The last release lookup or installation failure, ready to be shown.
@override final  String? releaseError;
/// The download progress of the release assets, between 0.0 and 1.0.
 final  Map<String, double> _releaseProgress;
/// The download progress of the release assets, between 0.0 and 1.0.
@override@JsonKey() Map<String, double> get releaseProgress {
  if (_releaseProgress is EqualUnmodifiableMapView) return _releaseProgress;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_releaseProgress);
}

/// The human readable status of the release assets.
 final  Map<String, String> _releaseStatus;
/// The human readable status of the release assets.
@override@JsonKey() Map<String, String> get releaseStatus {
  if (_releaseStatus is EqualUnmodifiableMapView) return _releaseStatus;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_releaseStatus);
}

/// The ids of the release assets that are being downloaded or installed.
 final  Set<String> _activeReleaseDownloads;
/// The ids of the release assets that are being downloaded or installed.
@override@JsonKey() Set<String> get activeReleaseDownloads {
  if (_activeReleaseDownloads is EqualUnmodifiableSetView) return _activeReleaseDownloads;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_activeReleaseDownloads);
}

/// The ids of the release assets that are currently installed (and match
/// the active release digest when known).
 final  Set<String> _installedReleaseAssets;
/// The ids of the release assets that are currently installed (and match
/// the active release digest when known).
@override@JsonKey() Set<String> get installedReleaseAssets {
  if (_installedReleaseAssets is EqualUnmodifiableSetView) return _installedReleaseAssets;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_installedReleaseAssets);
}

/// Persisted metadata for installed components keyed by asset id.
 final  Map<String, InstalledComponentRecord> _installedComponents;
/// Persisted metadata for installed components keyed by asset id.
@override@JsonKey() Map<String, InstalledComponentRecord> get installedComponents {
  if (_installedComponents is EqualUnmodifiableMapView) return _installedComponents;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_installedComponents);
}

/// The ids of installed components for which the fetched release publishes
/// a newer SHA-256 digest.
 final  Set<String> _updateAvailableAssets;
/// The ids of installed components for which the fetched release publishes
/// a newer SHA-256 digest.
@override@JsonKey() Set<String> get updateAvailableAssets {
  if (_updateAvailableAssets is EqualUnmodifiableSetView) return _updateAvailableAssets;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_updateAvailableAssets);
}

/// Downloaded archive files and `.part` transfers currently in the
/// download cache directory.
 final  List<CachedToolchainArchive> _cachedArchives;
/// Downloaded archive files and `.part` transfers currently in the
/// download cache directory.
@override@JsonKey() List<CachedToolchainArchive> get cachedArchives {
  if (_cachedArchives is EqualUnmodifiableListView) return _cachedArchives;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_cachedArchives);
}


/// Create a copy of ToolchainState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ToolchainStateCopyWith<_ToolchainState> get copyWith => __$ToolchainStateCopyWithImpl<_ToolchainState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'ToolchainState'))
    ..add(DiagnosticsProperty('toolchainInfo', toolchainInfo))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('latestRelease', latestRelease))..add(DiagnosticsProperty('isCheckingRelease', isCheckingRelease))..add(DiagnosticsProperty('releaseError', releaseError))..add(DiagnosticsProperty('releaseProgress', releaseProgress))..add(DiagnosticsProperty('releaseStatus', releaseStatus))..add(DiagnosticsProperty('activeReleaseDownloads', activeReleaseDownloads))..add(DiagnosticsProperty('installedReleaseAssets', installedReleaseAssets))..add(DiagnosticsProperty('installedComponents', installedComponents))..add(DiagnosticsProperty('updateAvailableAssets', updateAvailableAssets))..add(DiagnosticsProperty('cachedArchives', cachedArchives));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ToolchainState&&(identical(other.toolchainInfo, toolchainInfo) || other.toolchainInfo == toolchainInfo)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.latestRelease, latestRelease) || other.latestRelease == latestRelease)&&(identical(other.isCheckingRelease, isCheckingRelease) || other.isCheckingRelease == isCheckingRelease)&&(identical(other.releaseError, releaseError) || other.releaseError == releaseError)&&const DeepCollectionEquality().equals(other.releaseProgress, _releaseProgress)&&const DeepCollectionEquality().equals(other.releaseStatus, _releaseStatus)&&const DeepCollectionEquality().equals(other.activeReleaseDownloads, _activeReleaseDownloads)&&const DeepCollectionEquality().equals(other.installedReleaseAssets, _installedReleaseAssets)&&const DeepCollectionEquality().equals(other.installedComponents, _installedComponents)&&const DeepCollectionEquality().equals(other.updateAvailableAssets, _updateAvailableAssets)&&const DeepCollectionEquality().equals(other.cachedArchives, _cachedArchives));
}


@override
int get hashCode {
    return Object.hash(runtimeType,toolchainInfo,isLoading,latestRelease,isCheckingRelease,releaseError,const DeepCollectionEquality().hash(_releaseProgress),const DeepCollectionEquality().hash(_releaseStatus),const DeepCollectionEquality().hash(_activeReleaseDownloads),const DeepCollectionEquality().hash(_installedReleaseAssets),const DeepCollectionEquality().hash(_installedComponents),const DeepCollectionEquality().hash(_updateAvailableAssets),const DeepCollectionEquality().hash(_cachedArchives));
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'ToolchainState(toolchainInfo: $toolchainInfo, isLoading: $isLoading, latestRelease: $latestRelease, isCheckingRelease: $isCheckingRelease, releaseError: $releaseError, releaseProgress: $releaseProgress, releaseStatus: $releaseStatus, activeReleaseDownloads: $activeReleaseDownloads, installedReleaseAssets: $installedReleaseAssets, installedComponents: $installedComponents, updateAvailableAssets: $updateAvailableAssets, cachedArchives: $cachedArchives)';
}


}

/// @nodoc
abstract mixin class _$ToolchainStateCopyWith<$Res> implements $ToolchainStateCopyWith<$Res> {
  factory _$ToolchainStateCopyWith(_ToolchainState value, $Res Function(_ToolchainState) _then) = __$ToolchainStateCopyWithImpl;
@override @useResult
$Res call({
 ToolchainInfo? toolchainInfo, bool isLoading, ToolchainRelease? latestRelease, bool isCheckingRelease, String? releaseError, Map<String, double> releaseProgress, Map<String, String> releaseStatus, Set<String> activeReleaseDownloads, Set<String> installedReleaseAssets, Map<String, InstalledComponentRecord> installedComponents, Set<String> updateAvailableAssets, List<CachedToolchainArchive> cachedArchives
});




}
/// @nodoc
class __$ToolchainStateCopyWithImpl<$Res>
    implements _$ToolchainStateCopyWith<$Res> {
  __$ToolchainStateCopyWithImpl(this._self, this._then);

  final _ToolchainState _self;
  final $Res Function(_ToolchainState) _then;

/// Create a copy of ToolchainState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? toolchainInfo = freezed,Object? isLoading = null,Object? latestRelease = freezed,Object? isCheckingRelease = null,Object? releaseError = freezed,Object? releaseProgress = null,Object? releaseStatus = null,Object? activeReleaseDownloads = null,Object? installedReleaseAssets = null,Object? installedComponents = null,Object? updateAvailableAssets = null,Object? cachedArchives = null,}) {
  return _then(_ToolchainState(
toolchainInfo: freezed == toolchainInfo ? _self.toolchainInfo : toolchainInfo // ignore: cast_nullable_to_non_nullable
as ToolchainInfo?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,latestRelease: freezed == latestRelease ? _self.latestRelease : latestRelease // ignore: cast_nullable_to_non_nullable
as ToolchainRelease?,isCheckingRelease: null == isCheckingRelease ? _self.isCheckingRelease : isCheckingRelease // ignore: cast_nullable_to_non_nullable
as bool,releaseError: freezed == releaseError ? _self.releaseError : releaseError // ignore: cast_nullable_to_non_nullable
as String?,releaseProgress: null == releaseProgress ? _self._releaseProgress : releaseProgress // ignore: cast_nullable_to_non_nullable
as Map<String, double>,releaseStatus: null == releaseStatus ? _self._releaseStatus : releaseStatus // ignore: cast_nullable_to_non_nullable
as Map<String, String>,activeReleaseDownloads: null == activeReleaseDownloads ? _self._activeReleaseDownloads : activeReleaseDownloads // ignore: cast_nullable_to_non_nullable
as Set<String>,installedReleaseAssets: null == installedReleaseAssets ? _self._installedReleaseAssets : installedReleaseAssets // ignore: cast_nullable_to_non_nullable
as Set<String>,installedComponents: null == installedComponents ? _self._installedComponents : installedComponents // ignore: cast_nullable_to_non_nullable
as Map<String, InstalledComponentRecord>,updateAvailableAssets: null == updateAvailableAssets ? _self._updateAvailableAssets : updateAvailableAssets // ignore: cast_nullable_to_non_nullable
as Set<String>,cachedArchives: null == cachedArchives ? _self._cachedArchives : cachedArchives // ignore: cast_nullable_to_non_nullable
as List<CachedToolchainArchive>,
  ));
}


}

// dart format on
