// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'terminal.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TerminalEvent {

 Object get field0;



@override
bool operator ==(Object other) {
  final _this = this as TerminalEvent;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TerminalEvent&&const DeepCollectionEquality().equals(other.field0, _this.field0));
}


@override
int get hashCode {
  final _this = this as TerminalEvent;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.field0));
}

@override
String toString() {
  final _this = this as TerminalEvent;
  return 'TerminalEvent(field0: ${_this.field0})';
}


}

/// @nodoc
class $TerminalEventCopyWith<$Res>  {
$TerminalEventCopyWith(TerminalEvent _, $Res Function(TerminalEvent) __);
}


/// Adds pattern-matching-related methods to [TerminalEvent].
extension TerminalEventPatterns on TerminalEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( TerminalEvent_Output value)?  output,TResult Function( TerminalEvent_Exited value)?  exited,TResult Function( TerminalEvent_Error value)?  error,required TResult orElse(),}){
final _that = this;
switch (_that) {
case TerminalEvent_Output() when output != null:
return output(_that);case TerminalEvent_Exited() when exited != null:
return exited(_that);case TerminalEvent_Error() when error != null:
return error(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( TerminalEvent_Output value)  output,required TResult Function( TerminalEvent_Exited value)  exited,required TResult Function( TerminalEvent_Error value)  error,}){
final _that = this;
switch (_that) {
case TerminalEvent_Output():
return output(_that);case TerminalEvent_Exited():
return exited(_that);case TerminalEvent_Error():
return error(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( TerminalEvent_Output value)?  output,TResult? Function( TerminalEvent_Exited value)?  exited,TResult? Function( TerminalEvent_Error value)?  error,}){
final _that = this;
switch (_that) {
case TerminalEvent_Output() when output != null:
return output(_that);case TerminalEvent_Exited() when exited != null:
return exited(_that);case TerminalEvent_Error() when error != null:
return error(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( Uint8List field0)?  output,TResult Function( int field0)?  exited,TResult Function( String field0)?  error,required TResult orElse(),}) {final _that = this;
switch (_that) {
case TerminalEvent_Output() when output != null:
return output(_that.field0);case TerminalEvent_Exited() when exited != null:
return exited(_that.field0);case TerminalEvent_Error() when error != null:
return error(_that.field0);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( Uint8List field0)  output,required TResult Function( int field0)  exited,required TResult Function( String field0)  error,}) {final _that = this;
switch (_that) {
case TerminalEvent_Output():
return output(_that.field0);case TerminalEvent_Exited():
return exited(_that.field0);case TerminalEvent_Error():
return error(_that.field0);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( Uint8List field0)?  output,TResult? Function( int field0)?  exited,TResult? Function( String field0)?  error,}) {final _that = this;
switch (_that) {
case TerminalEvent_Output() when output != null:
return output(_that.field0);case TerminalEvent_Exited() when exited != null:
return exited(_that.field0);case TerminalEvent_Error() when error != null:
return error(_that.field0);case _:
  return null;

}
}

}

/// @nodoc


class TerminalEvent_Output extends TerminalEvent {
  const TerminalEvent_Output(this.field0): super._();
  

@override final  Uint8List field0;

/// Create a copy of TerminalEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TerminalEvent_OutputCopyWith<TerminalEvent_Output> get copyWith => _$TerminalEvent_OutputCopyWithImpl<TerminalEvent_Output>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TerminalEvent_Output&&const DeepCollectionEquality().equals(other.field0, field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(field0));
}

@override
String toString() {
    return 'TerminalEvent.output(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $TerminalEvent_OutputCopyWith<$Res> implements $TerminalEventCopyWith<$Res> {
  factory $TerminalEvent_OutputCopyWith(TerminalEvent_Output value, $Res Function(TerminalEvent_Output) _then) = _$TerminalEvent_OutputCopyWithImpl;
@useResult
$Res call({
 Uint8List field0
});




}
/// @nodoc
class _$TerminalEvent_OutputCopyWithImpl<$Res>
    implements $TerminalEvent_OutputCopyWith<$Res> {
  _$TerminalEvent_OutputCopyWithImpl(this._self, this._then);

  final TerminalEvent_Output _self;
  final $Res Function(TerminalEvent_Output) _then;

/// Create a copy of TerminalEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(TerminalEvent_Output(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class TerminalEvent_Exited extends TerminalEvent {
  const TerminalEvent_Exited(this.field0): super._();
  

@override final  int field0;

/// Create a copy of TerminalEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TerminalEvent_ExitedCopyWith<TerminalEvent_Exited> get copyWith => _$TerminalEvent_ExitedCopyWithImpl<TerminalEvent_Exited>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TerminalEvent_Exited&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0);
}

@override
String toString() {
    return 'TerminalEvent.exited(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $TerminalEvent_ExitedCopyWith<$Res> implements $TerminalEventCopyWith<$Res> {
  factory $TerminalEvent_ExitedCopyWith(TerminalEvent_Exited value, $Res Function(TerminalEvent_Exited) _then) = _$TerminalEvent_ExitedCopyWithImpl;
@useResult
$Res call({
 int field0
});




}
/// @nodoc
class _$TerminalEvent_ExitedCopyWithImpl<$Res>
    implements $TerminalEvent_ExitedCopyWith<$Res> {
  _$TerminalEvent_ExitedCopyWithImpl(this._self, this._then);

  final TerminalEvent_Exited _self;
  final $Res Function(TerminalEvent_Exited) _then;

/// Create a copy of TerminalEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(TerminalEvent_Exited(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class TerminalEvent_Error extends TerminalEvent {
  const TerminalEvent_Error(this.field0): super._();
  

@override final  String field0;

/// Create a copy of TerminalEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TerminalEvent_ErrorCopyWith<TerminalEvent_Error> get copyWith => _$TerminalEvent_ErrorCopyWithImpl<TerminalEvent_Error>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TerminalEvent_Error&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0);
}

@override
String toString() {
    return 'TerminalEvent.error(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $TerminalEvent_ErrorCopyWith<$Res> implements $TerminalEventCopyWith<$Res> {
  factory $TerminalEvent_ErrorCopyWith(TerminalEvent_Error value, $Res Function(TerminalEvent_Error) _then) = _$TerminalEvent_ErrorCopyWithImpl;
@useResult
$Res call({
 String field0
});




}
/// @nodoc
class _$TerminalEvent_ErrorCopyWithImpl<$Res>
    implements $TerminalEvent_ErrorCopyWith<$Res> {
  _$TerminalEvent_ErrorCopyWithImpl(this._self, this._then);

  final TerminalEvent_Error _self;
  final $Res Function(TerminalEvent_Error) _then;

/// Create a copy of TerminalEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(TerminalEvent_Error(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
