// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'terminal_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TerminalArgs {

/// The id of the tab, unique for the whole app run.
///
/// Two tabs never share it, not even when they are opened from different
/// terminal pages with an otherwise equal configuration.
 int get tabId;/// Where the session runs and what it starts.
 TerminalTarget get target;/// The initial font size of the terminal view.
 double get initialFontSize;/// The Flutter font family of the terminal text.
 String get initialFontFamily;/// Whether the virtual extra keys bar is shown initially.
 bool get initialShowExtraKeys;/// Whether the cursor blinks initially.
 bool get initialCursorBlink;/// The id of the initial terminal color scheme.
 String get initialThemeId;
/// Create a copy of TerminalArgs
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TerminalArgsCopyWith<TerminalArgs> get copyWith => _$TerminalArgsCopyWithImpl<TerminalArgs>(this as TerminalArgs, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TerminalArgs;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TerminalArgs&&(identical(other.tabId, _this.tabId) || other.tabId == _this.tabId)&&(identical(other.target, _this.target) || other.target == _this.target)&&(identical(other.initialFontSize, _this.initialFontSize) || other.initialFontSize == _this.initialFontSize)&&(identical(other.initialFontFamily, _this.initialFontFamily) || other.initialFontFamily == _this.initialFontFamily)&&(identical(other.initialShowExtraKeys, _this.initialShowExtraKeys) || other.initialShowExtraKeys == _this.initialShowExtraKeys)&&(identical(other.initialCursorBlink, _this.initialCursorBlink) || other.initialCursorBlink == _this.initialCursorBlink)&&(identical(other.initialThemeId, _this.initialThemeId) || other.initialThemeId == _this.initialThemeId));
}


@override
int get hashCode {
  final _this = this as TerminalArgs;
  return Object.hash(runtimeType,_this.tabId,_this.target,_this.initialFontSize,_this.initialFontFamily,_this.initialShowExtraKeys,_this.initialCursorBlink,_this.initialThemeId);
}



}

/// @nodoc
abstract mixin class $TerminalArgsCopyWith<$Res>  {
  factory $TerminalArgsCopyWith(TerminalArgs value, $Res Function(TerminalArgs) _then) = _$TerminalArgsCopyWithImpl;
@useResult
$Res call({
 int tabId, TerminalTarget target, double initialFontSize, String initialFontFamily, bool initialShowExtraKeys, bool initialCursorBlink, String initialThemeId
});




}
/// @nodoc
class _$TerminalArgsCopyWithImpl<$Res>
    implements $TerminalArgsCopyWith<$Res> {
  _$TerminalArgsCopyWithImpl(this._self, this._then);

  final TerminalArgs _self;
  final $Res Function(TerminalArgs) _then;

/// Create a copy of TerminalArgs
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? tabId = null,Object? target = null,Object? initialFontSize = null,Object? initialFontFamily = null,Object? initialShowExtraKeys = null,Object? initialCursorBlink = null,Object? initialThemeId = null,}) {
  return _then(TerminalArgs(
tabId: null == tabId ? _self.tabId : tabId // ignore: cast_nullable_to_non_nullable
as int,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as TerminalTarget,initialFontSize: null == initialFontSize ? _self.initialFontSize : initialFontSize // ignore: cast_nullable_to_non_nullable
as double,initialFontFamily: null == initialFontFamily ? _self.initialFontFamily : initialFontFamily // ignore: cast_nullable_to_non_nullable
as String,initialShowExtraKeys: null == initialShowExtraKeys ? _self.initialShowExtraKeys : initialShowExtraKeys // ignore: cast_nullable_to_non_nullable
as bool,initialCursorBlink: null == initialCursorBlink ? _self.initialCursorBlink : initialCursorBlink // ignore: cast_nullable_to_non_nullable
as bool,initialThemeId: null == initialThemeId ? _self.initialThemeId : initialThemeId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [TerminalArgs].
extension TerminalArgsPatterns on TerminalArgs {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TerminalArgs value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TerminalArgs() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TerminalArgs value)  $default,){
final _that = this;
switch (_that) {
case _TerminalArgs():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TerminalArgs value)?  $default,){
final _that = this;
switch (_that) {
case _TerminalArgs() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int tabId,  TerminalTarget target,  double initialFontSize,  String initialFontFamily,  bool initialShowExtraKeys,  bool initialCursorBlink,  String initialThemeId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TerminalArgs() when $default != null:
return $default(_that.tabId,_that.target,_that.initialFontSize,_that.initialFontFamily,_that.initialShowExtraKeys,_that.initialCursorBlink,_that.initialThemeId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int tabId,  TerminalTarget target,  double initialFontSize,  String initialFontFamily,  bool initialShowExtraKeys,  bool initialCursorBlink,  String initialThemeId)  $default,) {final _that = this;
switch (_that) {
case _TerminalArgs():
return $default(_that.tabId,_that.target,_that.initialFontSize,_that.initialFontFamily,_that.initialShowExtraKeys,_that.initialCursorBlink,_that.initialThemeId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int tabId,  TerminalTarget target,  double initialFontSize,  String initialFontFamily,  bool initialShowExtraKeys,  bool initialCursorBlink,  String initialThemeId)?  $default,) {final _that = this;
switch (_that) {
case _TerminalArgs() when $default != null:
return $default(_that.tabId,_that.target,_that.initialFontSize,_that.initialFontFamily,_that.initialShowExtraKeys,_that.initialCursorBlink,_that.initialThemeId);case _:
  return null;

}
}

}

/// @nodoc


class _TerminalArgs extends TerminalArgs {
  const _TerminalArgs({required this.tabId, required this.target, this.initialFontSize = 13.0, this.initialFontFamily = kAppMonoFontFamily, this.initialShowExtraKeys = true, this.initialCursorBlink = true, this.initialThemeId = 'rustdroid_dark'}): super._();
  

/// The id of the tab, unique for the whole app run.
///
/// Two tabs never share it, not even when they are opened from different
/// terminal pages with an otherwise equal configuration.
@override final  int tabId;
/// Where the session runs and what it starts.
@override final  TerminalTarget target;
/// The initial font size of the terminal view.
@override@JsonKey() final  double initialFontSize;
/// The Flutter font family of the terminal text.
@override@JsonKey() final  String initialFontFamily;
/// Whether the virtual extra keys bar is shown initially.
@override@JsonKey() final  bool initialShowExtraKeys;
/// Whether the cursor blinks initially.
@override@JsonKey() final  bool initialCursorBlink;
/// The id of the initial terminal color scheme.
@override@JsonKey() final  String initialThemeId;

/// Create a copy of TerminalArgs
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TerminalArgsCopyWith<_TerminalArgs> get copyWith => __$TerminalArgsCopyWithImpl<_TerminalArgs>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TerminalArgs&&(identical(other.tabId, tabId) || other.tabId == tabId)&&(identical(other.target, target) || other.target == target)&&(identical(other.initialFontSize, initialFontSize) || other.initialFontSize == initialFontSize)&&(identical(other.initialFontFamily, initialFontFamily) || other.initialFontFamily == initialFontFamily)&&(identical(other.initialShowExtraKeys, initialShowExtraKeys) || other.initialShowExtraKeys == initialShowExtraKeys)&&(identical(other.initialCursorBlink, initialCursorBlink) || other.initialCursorBlink == initialCursorBlink)&&(identical(other.initialThemeId, initialThemeId) || other.initialThemeId == initialThemeId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,tabId,target,initialFontSize,initialFontFamily,initialShowExtraKeys,initialCursorBlink,initialThemeId);
}



}

/// @nodoc
abstract mixin class _$TerminalArgsCopyWith<$Res> implements $TerminalArgsCopyWith<$Res> {
  factory _$TerminalArgsCopyWith(_TerminalArgs value, $Res Function(_TerminalArgs) _then) = __$TerminalArgsCopyWithImpl;
@override @useResult
$Res call({
 int tabId, TerminalTarget target, double initialFontSize, String initialFontFamily, bool initialShowExtraKeys, bool initialCursorBlink, String initialThemeId
});




}
/// @nodoc
class __$TerminalArgsCopyWithImpl<$Res>
    implements _$TerminalArgsCopyWith<$Res> {
  __$TerminalArgsCopyWithImpl(this._self, this._then);

  final _TerminalArgs _self;
  final $Res Function(_TerminalArgs) _then;

/// Create a copy of TerminalArgs
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? tabId = null,Object? target = null,Object? initialFontSize = null,Object? initialFontFamily = null,Object? initialShowExtraKeys = null,Object? initialCursorBlink = null,Object? initialThemeId = null,}) {
  return _then(_TerminalArgs(
tabId: null == tabId ? _self.tabId : tabId // ignore: cast_nullable_to_non_nullable
as int,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as TerminalTarget,initialFontSize: null == initialFontSize ? _self.initialFontSize : initialFontSize // ignore: cast_nullable_to_non_nullable
as double,initialFontFamily: null == initialFontFamily ? _self.initialFontFamily : initialFontFamily // ignore: cast_nullable_to_non_nullable
as String,initialShowExtraKeys: null == initialShowExtraKeys ? _self.initialShowExtraKeys : initialShowExtraKeys // ignore: cast_nullable_to_non_nullable
as bool,initialCursorBlink: null == initialCursorBlink ? _self.initialCursorBlink : initialCursorBlink // ignore: cast_nullable_to_non_nullable
as bool,initialThemeId: null == initialThemeId ? _self.initialThemeId : initialThemeId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$TerminalState implements DiagnosticableTreeMixin {

/// The native PTY session, `null` while no session is running.
 int? get sessionId;/// Whether the PTY session is running.
 bool get isRunning;/// The font size of the terminal view.
 double get fontSize;/// The Flutter font family of the terminal text.
 String get fontFamily;/// Whether the virtual extra keys bar is shown.
 bool get showExtraKeys;/// Whether the terminal cursor blinks.
 bool get cursorBlink;/// The id of the active terminal color scheme.
 String get themeId;/// Whether the virtual CTRL modifier is armed.
 bool get isCtrlActive;/// Whether the virtual ALT modifier is armed.
 bool get isAltActive;/// Whether the virtual SHIFT modifier is armed.
 bool get isShiftActive;/// Timestamp when the active session started, if known.
 DateTime? get startedAt;/// Exit code of the most recently finished session, if any.
 int? get lastExitCode;/// Error message from the most recently failed session, if any.
 String? get lastError;/// Last reported PTY column count.
 int get cols;/// Last reported PTY row count.
 int get rows;/// Resolved shell binary or command reported by the native session manager.
 String? get resolvedCommand;/// Last known working directory requested for this tab.
 String? get currentCwd;/// History of commands sent via the Termux-style command input bar.
 List<String> get commandHistory;
/// Create a copy of TerminalState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TerminalStateCopyWith<TerminalState> get copyWith => _$TerminalStateCopyWithImpl<TerminalState>(this as TerminalState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as TerminalState;
  properties
    ..add(DiagnosticsProperty('type', 'TerminalState'))
    ..add(DiagnosticsProperty('sessionId', _this.sessionId))..add(DiagnosticsProperty('isRunning', _this.isRunning))..add(DiagnosticsProperty('fontSize', _this.fontSize))..add(DiagnosticsProperty('fontFamily', _this.fontFamily))..add(DiagnosticsProperty('showExtraKeys', _this.showExtraKeys))..add(DiagnosticsProperty('cursorBlink', _this.cursorBlink))..add(DiagnosticsProperty('themeId', _this.themeId))..add(DiagnosticsProperty('isCtrlActive', _this.isCtrlActive))..add(DiagnosticsProperty('isAltActive', _this.isAltActive))..add(DiagnosticsProperty('isShiftActive', _this.isShiftActive))..add(DiagnosticsProperty('startedAt', _this.startedAt))..add(DiagnosticsProperty('lastExitCode', _this.lastExitCode))..add(DiagnosticsProperty('lastError', _this.lastError))..add(DiagnosticsProperty('cols', _this.cols))..add(DiagnosticsProperty('rows', _this.rows))..add(DiagnosticsProperty('resolvedCommand', _this.resolvedCommand))..add(DiagnosticsProperty('currentCwd', _this.currentCwd))..add(DiagnosticsProperty('commandHistory', _this.commandHistory));
}

@override
bool operator ==(Object other) {
  final _this = this as TerminalState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TerminalState&&(identical(other.sessionId, _this.sessionId) || other.sessionId == _this.sessionId)&&(identical(other.isRunning, _this.isRunning) || other.isRunning == _this.isRunning)&&(identical(other.fontSize, _this.fontSize) || other.fontSize == _this.fontSize)&&(identical(other.fontFamily, _this.fontFamily) || other.fontFamily == _this.fontFamily)&&(identical(other.showExtraKeys, _this.showExtraKeys) || other.showExtraKeys == _this.showExtraKeys)&&(identical(other.cursorBlink, _this.cursorBlink) || other.cursorBlink == _this.cursorBlink)&&(identical(other.themeId, _this.themeId) || other.themeId == _this.themeId)&&(identical(other.isCtrlActive, _this.isCtrlActive) || other.isCtrlActive == _this.isCtrlActive)&&(identical(other.isAltActive, _this.isAltActive) || other.isAltActive == _this.isAltActive)&&(identical(other.isShiftActive, _this.isShiftActive) || other.isShiftActive == _this.isShiftActive)&&(identical(other.startedAt, _this.startedAt) || other.startedAt == _this.startedAt)&&(identical(other.lastExitCode, _this.lastExitCode) || other.lastExitCode == _this.lastExitCode)&&(identical(other.lastError, _this.lastError) || other.lastError == _this.lastError)&&(identical(other.cols, _this.cols) || other.cols == _this.cols)&&(identical(other.rows, _this.rows) || other.rows == _this.rows)&&(identical(other.resolvedCommand, _this.resolvedCommand) || other.resolvedCommand == _this.resolvedCommand)&&(identical(other.currentCwd, _this.currentCwd) || other.currentCwd == _this.currentCwd)&&const DeepCollectionEquality().equals(other.commandHistory, _this.commandHistory));
}


@override
int get hashCode {
  final _this = this as TerminalState;
  return Object.hash(runtimeType,_this.sessionId,_this.isRunning,_this.fontSize,_this.fontFamily,_this.showExtraKeys,_this.cursorBlink,_this.themeId,_this.isCtrlActive,_this.isAltActive,_this.isShiftActive,_this.startedAt,_this.lastExitCode,_this.lastError,_this.cols,_this.rows,_this.resolvedCommand,_this.currentCwd,const DeepCollectionEquality().hash(_this.commandHistory));
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as TerminalState;
  return 'TerminalState(sessionId: ${_this.sessionId}, isRunning: ${_this.isRunning}, fontSize: ${_this.fontSize}, fontFamily: ${_this.fontFamily}, showExtraKeys: ${_this.showExtraKeys}, cursorBlink: ${_this.cursorBlink}, themeId: ${_this.themeId}, isCtrlActive: ${_this.isCtrlActive}, isAltActive: ${_this.isAltActive}, isShiftActive: ${_this.isShiftActive}, startedAt: ${_this.startedAt}, lastExitCode: ${_this.lastExitCode}, lastError: ${_this.lastError}, cols: ${_this.cols}, rows: ${_this.rows}, resolvedCommand: ${_this.resolvedCommand}, currentCwd: ${_this.currentCwd}, commandHistory: ${_this.commandHistory})';
}


}

/// @nodoc
abstract mixin class $TerminalStateCopyWith<$Res>  {
  factory $TerminalStateCopyWith(TerminalState value, $Res Function(TerminalState) _then) = _$TerminalStateCopyWithImpl;
@useResult
$Res call({
 int? sessionId, bool isRunning, double fontSize, String fontFamily, bool showExtraKeys, bool cursorBlink, String themeId, bool isCtrlActive, bool isAltActive, bool isShiftActive, DateTime? startedAt, int? lastExitCode, String? lastError, int cols, int rows, String? resolvedCommand, String? currentCwd, List<String> commandHistory
});




}
/// @nodoc
class _$TerminalStateCopyWithImpl<$Res>
    implements $TerminalStateCopyWith<$Res> {
  _$TerminalStateCopyWithImpl(this._self, this._then);

  final TerminalState _self;
  final $Res Function(TerminalState) _then;

/// Create a copy of TerminalState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? sessionId = freezed,Object? isRunning = null,Object? fontSize = null,Object? fontFamily = null,Object? showExtraKeys = null,Object? cursorBlink = null,Object? themeId = null,Object? isCtrlActive = null,Object? isAltActive = null,Object? isShiftActive = null,Object? startedAt = freezed,Object? lastExitCode = freezed,Object? lastError = freezed,Object? cols = null,Object? rows = null,Object? resolvedCommand = freezed,Object? currentCwd = freezed,Object? commandHistory = null,}) {
  return _then(TerminalState(
sessionId: freezed == sessionId ? _self.sessionId : sessionId // ignore: cast_nullable_to_non_nullable
as int?,isRunning: null == isRunning ? _self.isRunning : isRunning // ignore: cast_nullable_to_non_nullable
as bool,fontSize: null == fontSize ? _self.fontSize : fontSize // ignore: cast_nullable_to_non_nullable
as double,fontFamily: null == fontFamily ? _self.fontFamily : fontFamily // ignore: cast_nullable_to_non_nullable
as String,showExtraKeys: null == showExtraKeys ? _self.showExtraKeys : showExtraKeys // ignore: cast_nullable_to_non_nullable
as bool,cursorBlink: null == cursorBlink ? _self.cursorBlink : cursorBlink // ignore: cast_nullable_to_non_nullable
as bool,themeId: null == themeId ? _self.themeId : themeId // ignore: cast_nullable_to_non_nullable
as String,isCtrlActive: null == isCtrlActive ? _self.isCtrlActive : isCtrlActive // ignore: cast_nullable_to_non_nullable
as bool,isAltActive: null == isAltActive ? _self.isAltActive : isAltActive // ignore: cast_nullable_to_non_nullable
as bool,isShiftActive: null == isShiftActive ? _self.isShiftActive : isShiftActive // ignore: cast_nullable_to_non_nullable
as bool,startedAt: freezed == startedAt ? _self.startedAt : startedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,lastExitCode: freezed == lastExitCode ? _self.lastExitCode : lastExitCode // ignore: cast_nullable_to_non_nullable
as int?,lastError: freezed == lastError ? _self.lastError : lastError // ignore: cast_nullable_to_non_nullable
as String?,cols: null == cols ? _self.cols : cols // ignore: cast_nullable_to_non_nullable
as int,rows: null == rows ? _self.rows : rows // ignore: cast_nullable_to_non_nullable
as int,resolvedCommand: freezed == resolvedCommand ? _self.resolvedCommand : resolvedCommand // ignore: cast_nullable_to_non_nullable
as String?,currentCwd: freezed == currentCwd ? _self.currentCwd : currentCwd // ignore: cast_nullable_to_non_nullable
as String?,commandHistory: null == commandHistory ? _self.commandHistory : commandHistory // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [TerminalState].
extension TerminalStatePatterns on TerminalState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TerminalState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TerminalState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TerminalState value)  $default,){
final _that = this;
switch (_that) {
case _TerminalState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TerminalState value)?  $default,){
final _that = this;
switch (_that) {
case _TerminalState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int? sessionId,  bool isRunning,  double fontSize,  String fontFamily,  bool showExtraKeys,  bool cursorBlink,  String themeId,  bool isCtrlActive,  bool isAltActive,  bool isShiftActive,  DateTime? startedAt,  int? lastExitCode,  String? lastError,  int cols,  int rows,  String? resolvedCommand,  String? currentCwd,  List<String> commandHistory)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TerminalState() when $default != null:
return $default(_that.sessionId,_that.isRunning,_that.fontSize,_that.fontFamily,_that.showExtraKeys,_that.cursorBlink,_that.themeId,_that.isCtrlActive,_that.isAltActive,_that.isShiftActive,_that.startedAt,_that.lastExitCode,_that.lastError,_that.cols,_that.rows,_that.resolvedCommand,_that.currentCwd,_that.commandHistory);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int? sessionId,  bool isRunning,  double fontSize,  String fontFamily,  bool showExtraKeys,  bool cursorBlink,  String themeId,  bool isCtrlActive,  bool isAltActive,  bool isShiftActive,  DateTime? startedAt,  int? lastExitCode,  String? lastError,  int cols,  int rows,  String? resolvedCommand,  String? currentCwd,  List<String> commandHistory)  $default,) {final _that = this;
switch (_that) {
case _TerminalState():
return $default(_that.sessionId,_that.isRunning,_that.fontSize,_that.fontFamily,_that.showExtraKeys,_that.cursorBlink,_that.themeId,_that.isCtrlActive,_that.isAltActive,_that.isShiftActive,_that.startedAt,_that.lastExitCode,_that.lastError,_that.cols,_that.rows,_that.resolvedCommand,_that.currentCwd,_that.commandHistory);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int? sessionId,  bool isRunning,  double fontSize,  String fontFamily,  bool showExtraKeys,  bool cursorBlink,  String themeId,  bool isCtrlActive,  bool isAltActive,  bool isShiftActive,  DateTime? startedAt,  int? lastExitCode,  String? lastError,  int cols,  int rows,  String? resolvedCommand,  String? currentCwd,  List<String> commandHistory)?  $default,) {final _that = this;
switch (_that) {
case _TerminalState() when $default != null:
return $default(_that.sessionId,_that.isRunning,_that.fontSize,_that.fontFamily,_that.showExtraKeys,_that.cursorBlink,_that.themeId,_that.isCtrlActive,_that.isAltActive,_that.isShiftActive,_that.startedAt,_that.lastExitCode,_that.lastError,_that.cols,_that.rows,_that.resolvedCommand,_that.currentCwd,_that.commandHistory);case _:
  return null;

}
}

}

/// @nodoc


class _TerminalState extends TerminalState with DiagnosticableTreeMixin {
  const _TerminalState({this.sessionId, this.isRunning = false, this.fontSize = 13.0, this.fontFamily = kAppMonoFontFamily, this.showExtraKeys = true, this.cursorBlink = true, this.themeId = 'rustdroid_dark', this.isCtrlActive = false, this.isAltActive = false, this.isShiftActive = false, this.startedAt, this.lastExitCode, this.lastError, this.cols = 80, this.rows = 24, this.resolvedCommand, this.currentCwd,  List<String> commandHistory = const <String>[]}): _commandHistory = commandHistory,super._();
  

/// The native PTY session, `null` while no session is running.
@override final  int? sessionId;
/// Whether the PTY session is running.
@override@JsonKey() final  bool isRunning;
/// The font size of the terminal view.
@override@JsonKey() final  double fontSize;
/// The Flutter font family of the terminal text.
@override@JsonKey() final  String fontFamily;
/// Whether the virtual extra keys bar is shown.
@override@JsonKey() final  bool showExtraKeys;
/// Whether the terminal cursor blinks.
@override@JsonKey() final  bool cursorBlink;
/// The id of the active terminal color scheme.
@override@JsonKey() final  String themeId;
/// Whether the virtual CTRL modifier is armed.
@override@JsonKey() final  bool isCtrlActive;
/// Whether the virtual ALT modifier is armed.
@override@JsonKey() final  bool isAltActive;
/// Whether the virtual SHIFT modifier is armed.
@override@JsonKey() final  bool isShiftActive;
/// Timestamp when the active session started, if known.
@override final  DateTime? startedAt;
/// Exit code of the most recently finished session, if any.
@override final  int? lastExitCode;
/// Error message from the most recently failed session, if any.
@override final  String? lastError;
/// Last reported PTY column count.
@override@JsonKey() final  int cols;
/// Last reported PTY row count.
@override@JsonKey() final  int rows;
/// Resolved shell binary or command reported by the native session manager.
@override final  String? resolvedCommand;
/// Last known working directory requested for this tab.
@override final  String? currentCwd;
/// History of commands sent via the Termux-style command input bar.
 final  List<String> _commandHistory;
/// History of commands sent via the Termux-style command input bar.
@override@JsonKey() List<String> get commandHistory {
  if (_commandHistory is EqualUnmodifiableListView) return _commandHistory;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_commandHistory);
}


/// Create a copy of TerminalState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TerminalStateCopyWith<_TerminalState> get copyWith => __$TerminalStateCopyWithImpl<_TerminalState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'TerminalState'))
    ..add(DiagnosticsProperty('sessionId', sessionId))..add(DiagnosticsProperty('isRunning', isRunning))..add(DiagnosticsProperty('fontSize', fontSize))..add(DiagnosticsProperty('fontFamily', fontFamily))..add(DiagnosticsProperty('showExtraKeys', showExtraKeys))..add(DiagnosticsProperty('cursorBlink', cursorBlink))..add(DiagnosticsProperty('themeId', themeId))..add(DiagnosticsProperty('isCtrlActive', isCtrlActive))..add(DiagnosticsProperty('isAltActive', isAltActive))..add(DiagnosticsProperty('isShiftActive', isShiftActive))..add(DiagnosticsProperty('startedAt', startedAt))..add(DiagnosticsProperty('lastExitCode', lastExitCode))..add(DiagnosticsProperty('lastError', lastError))..add(DiagnosticsProperty('cols', cols))..add(DiagnosticsProperty('rows', rows))..add(DiagnosticsProperty('resolvedCommand', resolvedCommand))..add(DiagnosticsProperty('currentCwd', currentCwd))..add(DiagnosticsProperty('commandHistory', commandHistory));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TerminalState&&(identical(other.sessionId, sessionId) || other.sessionId == sessionId)&&(identical(other.isRunning, isRunning) || other.isRunning == isRunning)&&(identical(other.fontSize, fontSize) || other.fontSize == fontSize)&&(identical(other.fontFamily, fontFamily) || other.fontFamily == fontFamily)&&(identical(other.showExtraKeys, showExtraKeys) || other.showExtraKeys == showExtraKeys)&&(identical(other.cursorBlink, cursorBlink) || other.cursorBlink == cursorBlink)&&(identical(other.themeId, themeId) || other.themeId == themeId)&&(identical(other.isCtrlActive, isCtrlActive) || other.isCtrlActive == isCtrlActive)&&(identical(other.isAltActive, isAltActive) || other.isAltActive == isAltActive)&&(identical(other.isShiftActive, isShiftActive) || other.isShiftActive == isShiftActive)&&(identical(other.startedAt, startedAt) || other.startedAt == startedAt)&&(identical(other.lastExitCode, lastExitCode) || other.lastExitCode == lastExitCode)&&(identical(other.lastError, lastError) || other.lastError == lastError)&&(identical(other.cols, cols) || other.cols == cols)&&(identical(other.rows, rows) || other.rows == rows)&&(identical(other.resolvedCommand, resolvedCommand) || other.resolvedCommand == resolvedCommand)&&(identical(other.currentCwd, currentCwd) || other.currentCwd == currentCwd)&&const DeepCollectionEquality().equals(other.commandHistory, _commandHistory));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sessionId,isRunning,fontSize,fontFamily,showExtraKeys,cursorBlink,themeId,isCtrlActive,isAltActive,isShiftActive,startedAt,lastExitCode,lastError,cols,rows,resolvedCommand,currentCwd,const DeepCollectionEquality().hash(_commandHistory));
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'TerminalState(sessionId: $sessionId, isRunning: $isRunning, fontSize: $fontSize, fontFamily: $fontFamily, showExtraKeys: $showExtraKeys, cursorBlink: $cursorBlink, themeId: $themeId, isCtrlActive: $isCtrlActive, isAltActive: $isAltActive, isShiftActive: $isShiftActive, startedAt: $startedAt, lastExitCode: $lastExitCode, lastError: $lastError, cols: $cols, rows: $rows, resolvedCommand: $resolvedCommand, currentCwd: $currentCwd, commandHistory: $commandHistory)';
}


}

/// @nodoc
abstract mixin class _$TerminalStateCopyWith<$Res> implements $TerminalStateCopyWith<$Res> {
  factory _$TerminalStateCopyWith(_TerminalState value, $Res Function(_TerminalState) _then) = __$TerminalStateCopyWithImpl;
@override @useResult
$Res call({
 int? sessionId, bool isRunning, double fontSize, String fontFamily, bool showExtraKeys, bool cursorBlink, String themeId, bool isCtrlActive, bool isAltActive, bool isShiftActive, DateTime? startedAt, int? lastExitCode, String? lastError, int cols, int rows, String? resolvedCommand, String? currentCwd, List<String> commandHistory
});




}
/// @nodoc
class __$TerminalStateCopyWithImpl<$Res>
    implements _$TerminalStateCopyWith<$Res> {
  __$TerminalStateCopyWithImpl(this._self, this._then);

  final _TerminalState _self;
  final $Res Function(_TerminalState) _then;

/// Create a copy of TerminalState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? sessionId = freezed,Object? isRunning = null,Object? fontSize = null,Object? fontFamily = null,Object? showExtraKeys = null,Object? cursorBlink = null,Object? themeId = null,Object? isCtrlActive = null,Object? isAltActive = null,Object? isShiftActive = null,Object? startedAt = freezed,Object? lastExitCode = freezed,Object? lastError = freezed,Object? cols = null,Object? rows = null,Object? resolvedCommand = freezed,Object? currentCwd = freezed,Object? commandHistory = null,}) {
  return _then(_TerminalState(
sessionId: freezed == sessionId ? _self.sessionId : sessionId // ignore: cast_nullable_to_non_nullable
as int?,isRunning: null == isRunning ? _self.isRunning : isRunning // ignore: cast_nullable_to_non_nullable
as bool,fontSize: null == fontSize ? _self.fontSize : fontSize // ignore: cast_nullable_to_non_nullable
as double,fontFamily: null == fontFamily ? _self.fontFamily : fontFamily // ignore: cast_nullable_to_non_nullable
as String,showExtraKeys: null == showExtraKeys ? _self.showExtraKeys : showExtraKeys // ignore: cast_nullable_to_non_nullable
as bool,cursorBlink: null == cursorBlink ? _self.cursorBlink : cursorBlink // ignore: cast_nullable_to_non_nullable
as bool,themeId: null == themeId ? _self.themeId : themeId // ignore: cast_nullable_to_non_nullable
as String,isCtrlActive: null == isCtrlActive ? _self.isCtrlActive : isCtrlActive // ignore: cast_nullable_to_non_nullable
as bool,isAltActive: null == isAltActive ? _self.isAltActive : isAltActive // ignore: cast_nullable_to_non_nullable
as bool,isShiftActive: null == isShiftActive ? _self.isShiftActive : isShiftActive // ignore: cast_nullable_to_non_nullable
as bool,startedAt: freezed == startedAt ? _self.startedAt : startedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,lastExitCode: freezed == lastExitCode ? _self.lastExitCode : lastExitCode // ignore: cast_nullable_to_non_nullable
as int?,lastError: freezed == lastError ? _self.lastError : lastError // ignore: cast_nullable_to_non_nullable
as String?,cols: null == cols ? _self.cols : cols // ignore: cast_nullable_to_non_nullable
as int,rows: null == rows ? _self.rows : rows // ignore: cast_nullable_to_non_nullable
as int,resolvedCommand: freezed == resolvedCommand ? _self.resolvedCommand : resolvedCommand // ignore: cast_nullable_to_non_nullable
as String?,currentCwd: freezed == currentCwd ? _self.currentCwd : currentCwd // ignore: cast_nullable_to_non_nullable
as String?,commandHistory: null == commandHistory ? _self._commandHistory : commandHistory // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}


}

// dart format on
