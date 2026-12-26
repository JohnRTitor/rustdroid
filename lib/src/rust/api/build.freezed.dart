// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'build.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BuildEvent {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BuildEvent()';
}


}

/// @nodoc
class $BuildEventCopyWith<$Res>  {
$BuildEventCopyWith(BuildEvent _, $Res Function(BuildEvent) __);
}


/// Adds pattern-matching-related methods to [BuildEvent].
extension BuildEventPatterns on BuildEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( BuildEvent_Output value)?  output,TResult Function( BuildEvent_Diagnostic value)?  diagnostic,TResult Function( BuildEvent_Phase value)?  phase,TResult Function( BuildEvent_ToolMissing value)?  toolMissing,TResult Function( BuildEvent_Finished value)?  finished,required TResult orElse(),}){
final _that = this;
switch (_that) {
case BuildEvent_Output() when output != null:
return output(_that);case BuildEvent_Diagnostic() when diagnostic != null:
return diagnostic(_that);case BuildEvent_Phase() when phase != null:
return phase(_that);case BuildEvent_ToolMissing() when toolMissing != null:
return toolMissing(_that);case BuildEvent_Finished() when finished != null:
return finished(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( BuildEvent_Output value)  output,required TResult Function( BuildEvent_Diagnostic value)  diagnostic,required TResult Function( BuildEvent_Phase value)  phase,required TResult Function( BuildEvent_ToolMissing value)  toolMissing,required TResult Function( BuildEvent_Finished value)  finished,}){
final _that = this;
switch (_that) {
case BuildEvent_Output():
return output(_that);case BuildEvent_Diagnostic():
return diagnostic(_that);case BuildEvent_Phase():
return phase(_that);case BuildEvent_ToolMissing():
return toolMissing(_that);case BuildEvent_Finished():
return finished(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( BuildEvent_Output value)?  output,TResult? Function( BuildEvent_Diagnostic value)?  diagnostic,TResult? Function( BuildEvent_Phase value)?  phase,TResult? Function( BuildEvent_ToolMissing value)?  toolMissing,TResult? Function( BuildEvent_Finished value)?  finished,}){
final _that = this;
switch (_that) {
case BuildEvent_Output() when output != null:
return output(_that);case BuildEvent_Diagnostic() when diagnostic != null:
return diagnostic(_that);case BuildEvent_Phase() when phase != null:
return phase(_that);case BuildEvent_ToolMissing() when toolMissing != null:
return toolMissing(_that);case BuildEvent_Finished() when finished != null:
return finished(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String line)?  output,TResult Function( CompilerMessage message)?  diagnostic,TResult Function( BuildPhase phase,  String? detail,  int? passedCount)?  phase,TResult Function( String tool,  String message)?  toolMissing,TResult Function( BuildOutcome outcome)?  finished,required TResult orElse(),}) {final _that = this;
switch (_that) {
case BuildEvent_Output() when output != null:
return output(_that.line);case BuildEvent_Diagnostic() when diagnostic != null:
return diagnostic(_that.message);case BuildEvent_Phase() when phase != null:
return phase(_that.phase,_that.detail,_that.passedCount);case BuildEvent_ToolMissing() when toolMissing != null:
return toolMissing(_that.tool,_that.message);case BuildEvent_Finished() when finished != null:
return finished(_that.outcome);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String line)  output,required TResult Function( CompilerMessage message)  diagnostic,required TResult Function( BuildPhase phase,  String? detail,  int? passedCount)  phase,required TResult Function( String tool,  String message)  toolMissing,required TResult Function( BuildOutcome outcome)  finished,}) {final _that = this;
switch (_that) {
case BuildEvent_Output():
return output(_that.line);case BuildEvent_Diagnostic():
return diagnostic(_that.message);case BuildEvent_Phase():
return phase(_that.phase,_that.detail,_that.passedCount);case BuildEvent_ToolMissing():
return toolMissing(_that.tool,_that.message);case BuildEvent_Finished():
return finished(_that.outcome);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String line)?  output,TResult? Function( CompilerMessage message)?  diagnostic,TResult? Function( BuildPhase phase,  String? detail,  int? passedCount)?  phase,TResult? Function( String tool,  String message)?  toolMissing,TResult? Function( BuildOutcome outcome)?  finished,}) {final _that = this;
switch (_that) {
case BuildEvent_Output() when output != null:
return output(_that.line);case BuildEvent_Diagnostic() when diagnostic != null:
return diagnostic(_that.message);case BuildEvent_Phase() when phase != null:
return phase(_that.phase,_that.detail,_that.passedCount);case BuildEvent_ToolMissing() when toolMissing != null:
return toolMissing(_that.tool,_that.message);case BuildEvent_Finished() when finished != null:
return finished(_that.outcome);case _:
  return null;

}
}

}

/// @nodoc


class BuildEvent_Output extends BuildEvent {
  const BuildEvent_Output({required this.line}): super._();
  

 final  String line;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BuildEvent_OutputCopyWith<BuildEvent_Output> get copyWith => _$BuildEvent_OutputCopyWithImpl<BuildEvent_Output>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildEvent_Output&&(identical(other.line, line) || other.line == line));
}


@override
int get hashCode {
    return Object.hash(runtimeType,line);
}

@override
String toString() {
    return 'BuildEvent.output(line: $line)';
}


}

/// @nodoc
abstract mixin class $BuildEvent_OutputCopyWith<$Res> implements $BuildEventCopyWith<$Res> {
  factory $BuildEvent_OutputCopyWith(BuildEvent_Output value, $Res Function(BuildEvent_Output) _then) = _$BuildEvent_OutputCopyWithImpl;
@useResult
$Res call({
 String line
});




}
/// @nodoc
class _$BuildEvent_OutputCopyWithImpl<$Res>
    implements $BuildEvent_OutputCopyWith<$Res> {
  _$BuildEvent_OutputCopyWithImpl(this._self, this._then);

  final BuildEvent_Output _self;
  final $Res Function(BuildEvent_Output) _then;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? line = null,}) {
  return _then(BuildEvent_Output(
line: null == line ? _self.line : line // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BuildEvent_Diagnostic extends BuildEvent {
  const BuildEvent_Diagnostic({required this.message}): super._();
  

 final  CompilerMessage message;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BuildEvent_DiagnosticCopyWith<BuildEvent_Diagnostic> get copyWith => _$BuildEvent_DiagnosticCopyWithImpl<BuildEvent_Diagnostic>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildEvent_Diagnostic&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode {
    return Object.hash(runtimeType,message);
}

@override
String toString() {
    return 'BuildEvent.diagnostic(message: $message)';
}


}

/// @nodoc
abstract mixin class $BuildEvent_DiagnosticCopyWith<$Res> implements $BuildEventCopyWith<$Res> {
  factory $BuildEvent_DiagnosticCopyWith(BuildEvent_Diagnostic value, $Res Function(BuildEvent_Diagnostic) _then) = _$BuildEvent_DiagnosticCopyWithImpl;
@useResult
$Res call({
 CompilerMessage message
});




}
/// @nodoc
class _$BuildEvent_DiagnosticCopyWithImpl<$Res>
    implements $BuildEvent_DiagnosticCopyWith<$Res> {
  _$BuildEvent_DiagnosticCopyWithImpl(this._self, this._then);

  final BuildEvent_Diagnostic _self;
  final $Res Function(BuildEvent_Diagnostic) _then;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(BuildEvent_Diagnostic(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as CompilerMessage,
  ));
}


}

/// @nodoc


class BuildEvent_Phase extends BuildEvent {
  const BuildEvent_Phase({required this.phase, this.detail, this.passedCount}): super._();
  

 final  BuildPhase phase;
 final  String? detail;
 final  int? passedCount;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BuildEvent_PhaseCopyWith<BuildEvent_Phase> get copyWith => _$BuildEvent_PhaseCopyWithImpl<BuildEvent_Phase>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildEvent_Phase&&(identical(other.phase, phase) || other.phase == phase)&&(identical(other.detail, detail) || other.detail == detail)&&(identical(other.passedCount, passedCount) || other.passedCount == passedCount));
}


@override
int get hashCode {
    return Object.hash(runtimeType,phase,detail,passedCount);
}

@override
String toString() {
    return 'BuildEvent.phase(phase: $phase, detail: $detail, passedCount: $passedCount)';
}


}

/// @nodoc
abstract mixin class $BuildEvent_PhaseCopyWith<$Res> implements $BuildEventCopyWith<$Res> {
  factory $BuildEvent_PhaseCopyWith(BuildEvent_Phase value, $Res Function(BuildEvent_Phase) _then) = _$BuildEvent_PhaseCopyWithImpl;
@useResult
$Res call({
 BuildPhase phase, String? detail, int? passedCount
});




}
/// @nodoc
class _$BuildEvent_PhaseCopyWithImpl<$Res>
    implements $BuildEvent_PhaseCopyWith<$Res> {
  _$BuildEvent_PhaseCopyWithImpl(this._self, this._then);

  final BuildEvent_Phase _self;
  final $Res Function(BuildEvent_Phase) _then;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? phase = null,Object? detail = freezed,Object? passedCount = freezed,}) {
  return _then(BuildEvent_Phase(
phase: null == phase ? _self.phase : phase // ignore: cast_nullable_to_non_nullable
as BuildPhase,detail: freezed == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String?,passedCount: freezed == passedCount ? _self.passedCount : passedCount // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class BuildEvent_ToolMissing extends BuildEvent {
  const BuildEvent_ToolMissing({required this.tool, required this.message}): super._();
  

 final  String tool;
 final  String message;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BuildEvent_ToolMissingCopyWith<BuildEvent_ToolMissing> get copyWith => _$BuildEvent_ToolMissingCopyWithImpl<BuildEvent_ToolMissing>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildEvent_ToolMissing&&(identical(other.tool, tool) || other.tool == tool)&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode {
    return Object.hash(runtimeType,tool,message);
}

@override
String toString() {
    return 'BuildEvent.toolMissing(tool: $tool, message: $message)';
}


}

/// @nodoc
abstract mixin class $BuildEvent_ToolMissingCopyWith<$Res> implements $BuildEventCopyWith<$Res> {
  factory $BuildEvent_ToolMissingCopyWith(BuildEvent_ToolMissing value, $Res Function(BuildEvent_ToolMissing) _then) = _$BuildEvent_ToolMissingCopyWithImpl;
@useResult
$Res call({
 String tool, String message
});




}
/// @nodoc
class _$BuildEvent_ToolMissingCopyWithImpl<$Res>
    implements $BuildEvent_ToolMissingCopyWith<$Res> {
  _$BuildEvent_ToolMissingCopyWithImpl(this._self, this._then);

  final BuildEvent_ToolMissing _self;
  final $Res Function(BuildEvent_ToolMissing) _then;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? tool = null,Object? message = null,}) {
  return _then(BuildEvent_ToolMissing(
tool: null == tool ? _self.tool : tool // ignore: cast_nullable_to_non_nullable
as String,message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BuildEvent_Finished extends BuildEvent {
  const BuildEvent_Finished({required this.outcome}): super._();
  

 final  BuildOutcome outcome;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BuildEvent_FinishedCopyWith<BuildEvent_Finished> get copyWith => _$BuildEvent_FinishedCopyWithImpl<BuildEvent_Finished>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BuildEvent_Finished&&(identical(other.outcome, outcome) || other.outcome == outcome));
}


@override
int get hashCode {
    return Object.hash(runtimeType,outcome);
}

@override
String toString() {
    return 'BuildEvent.finished(outcome: $outcome)';
}


}

/// @nodoc
abstract mixin class $BuildEvent_FinishedCopyWith<$Res> implements $BuildEventCopyWith<$Res> {
  factory $BuildEvent_FinishedCopyWith(BuildEvent_Finished value, $Res Function(BuildEvent_Finished) _then) = _$BuildEvent_FinishedCopyWithImpl;
@useResult
$Res call({
 BuildOutcome outcome
});




}
/// @nodoc
class _$BuildEvent_FinishedCopyWithImpl<$Res>
    implements $BuildEvent_FinishedCopyWith<$Res> {
  _$BuildEvent_FinishedCopyWithImpl(this._self, this._then);

  final BuildEvent_Finished _self;
  final $Res Function(BuildEvent_Finished) _then;

/// Create a copy of BuildEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? outcome = null,}) {
  return _then(BuildEvent_Finished(
outcome: null == outcome ? _self.outcome : outcome // ignore: cast_nullable_to_non_nullable
as BuildOutcome,
  ));
}


}

// dart format on
