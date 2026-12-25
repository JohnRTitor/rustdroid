// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'search.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$MatchLocation {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is MatchLocation);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'MatchLocation()';
}


}

/// @nodoc
class $MatchLocationCopyWith<$Res>  {
$MatchLocationCopyWith(MatchLocation _, $Res Function(MatchLocation) __);
}


/// Adds pattern-matching-related methods to [MatchLocation].
extension MatchLocationPatterns on MatchLocation {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( MatchLocation_File value)?  file,TResult Function( MatchLocation_Line value)?  line,required TResult orElse(),}){
final _that = this;
switch (_that) {
case MatchLocation_File() when file != null:
return file(_that);case MatchLocation_Line() when line != null:
return line(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( MatchLocation_File value)  file,required TResult Function( MatchLocation_Line value)  line,}){
final _that = this;
switch (_that) {
case MatchLocation_File():
return file(_that);case MatchLocation_Line():
return line(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( MatchLocation_File value)?  file,TResult? Function( MatchLocation_Line value)?  line,}){
final _that = this;
switch (_that) {
case MatchLocation_File() when file != null:
return file(_that);case MatchLocation_Line() when line != null:
return line(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  file,TResult Function( int line,  int column)?  line,required TResult orElse(),}) {final _that = this;
switch (_that) {
case MatchLocation_File() when file != null:
return file();case MatchLocation_Line() when line != null:
return line(_that.line,_that.column);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  file,required TResult Function( int line,  int column)  line,}) {final _that = this;
switch (_that) {
case MatchLocation_File():
return file();case MatchLocation_Line():
return line(_that.line,_that.column);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  file,TResult? Function( int line,  int column)?  line,}) {final _that = this;
switch (_that) {
case MatchLocation_File() when file != null:
return file();case MatchLocation_Line() when line != null:
return line(_that.line,_that.column);case _:
  return null;

}
}

}

/// @nodoc


class MatchLocation_File extends MatchLocation {
  const MatchLocation_File(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is MatchLocation_File);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'MatchLocation.file()';
}


}




/// @nodoc


class MatchLocation_Line extends MatchLocation {
  const MatchLocation_Line({required this.line, required this.column}): super._();
  

/// The 1-based line.
 final  int line;
/// The 1-based column.
 final  int column;

/// Create a copy of MatchLocation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MatchLocation_LineCopyWith<MatchLocation_Line> get copyWith => _$MatchLocation_LineCopyWithImpl<MatchLocation_Line>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is MatchLocation_Line&&(identical(other.line, line) || other.line == line)&&(identical(other.column, column) || other.column == column));
}


@override
int get hashCode {
    return Object.hash(runtimeType,line,column);
}

@override
String toString() {
    return 'MatchLocation.line(line: $line, column: $column)';
}


}

/// @nodoc
abstract mixin class $MatchLocation_LineCopyWith<$Res> implements $MatchLocationCopyWith<$Res> {
  factory $MatchLocation_LineCopyWith(MatchLocation_Line value, $Res Function(MatchLocation_Line) _then) = _$MatchLocation_LineCopyWithImpl;
@useResult
$Res call({
 int line, int column
});




}
/// @nodoc
class _$MatchLocation_LineCopyWithImpl<$Res>
    implements $MatchLocation_LineCopyWith<$Res> {
  _$MatchLocation_LineCopyWithImpl(this._self, this._then);

  final MatchLocation_Line _self;
  final $Res Function(MatchLocation_Line) _then;

/// Create a copy of MatchLocation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? line = null,Object? column = null,}) {
  return _then(MatchLocation_Line(
line: null == line ? _self.line : line // ignore: cast_nullable_to_non_nullable
as int,column: null == column ? _self.column : column // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
