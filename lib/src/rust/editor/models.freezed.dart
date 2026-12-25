// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$FileEntryKind {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is FileEntryKind);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'FileEntryKind()';
}


}

/// @nodoc
class $FileEntryKindCopyWith<$Res>  {
$FileEntryKindCopyWith(FileEntryKind _, $Res Function(FileEntryKind) __);
}


/// Adds pattern-matching-related methods to [FileEntryKind].
extension FileEntryKindPatterns on FileEntryKind {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( FileEntryKind_Dir value)?  dir,TResult Function( FileEntryKind_File value)?  file,required TResult orElse(),}){
final _that = this;
switch (_that) {
case FileEntryKind_Dir() when dir != null:
return dir(_that);case FileEntryKind_File() when file != null:
return file(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( FileEntryKind_Dir value)  dir,required TResult Function( FileEntryKind_File value)  file,}){
final _that = this;
switch (_that) {
case FileEntryKind_Dir():
return dir(_that);case FileEntryKind_File():
return file(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( FileEntryKind_Dir value)?  dir,TResult? Function( FileEntryKind_File value)?  file,}){
final _that = this;
switch (_that) {
case FileEntryKind_Dir() when dir != null:
return dir(_that);case FileEntryKind_File() when file != null:
return file(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( List<FileEntry> children)?  dir,TResult Function( BigInt sizeBytes,  String? extension_)?  file,required TResult orElse(),}) {final _that = this;
switch (_that) {
case FileEntryKind_Dir() when dir != null:
return dir(_that.children);case FileEntryKind_File() when file != null:
return file(_that.sizeBytes,_that.extension_);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( List<FileEntry> children)  dir,required TResult Function( BigInt sizeBytes,  String? extension_)  file,}) {final _that = this;
switch (_that) {
case FileEntryKind_Dir():
return dir(_that.children);case FileEntryKind_File():
return file(_that.sizeBytes,_that.extension_);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( List<FileEntry> children)?  dir,TResult? Function( BigInt sizeBytes,  String? extension_)?  file,}) {final _that = this;
switch (_that) {
case FileEntryKind_Dir() when dir != null:
return dir(_that.children);case FileEntryKind_File() when file != null:
return file(_that.sizeBytes,_that.extension_);case _:
  return null;

}
}

}

/// @nodoc


class FileEntryKind_Dir extends FileEntryKind {
  const FileEntryKind_Dir({required  List<FileEntry> children}): _children = children,super._();
  

 final  List<FileEntry> _children;
 List<FileEntry> get children {
  if (_children is EqualUnmodifiableListView) return _children;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_children);
}


/// Create a copy of FileEntryKind
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$FileEntryKind_DirCopyWith<FileEntryKind_Dir> get copyWith => _$FileEntryKind_DirCopyWithImpl<FileEntryKind_Dir>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is FileEntryKind_Dir&&const DeepCollectionEquality().equals(other.children, _children));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_children));
}

@override
String toString() {
    return 'FileEntryKind.dir(children: $children)';
}


}

/// @nodoc
abstract mixin class $FileEntryKind_DirCopyWith<$Res> implements $FileEntryKindCopyWith<$Res> {
  factory $FileEntryKind_DirCopyWith(FileEntryKind_Dir value, $Res Function(FileEntryKind_Dir) _then) = _$FileEntryKind_DirCopyWithImpl;
@useResult
$Res call({
 List<FileEntry> children
});




}
/// @nodoc
class _$FileEntryKind_DirCopyWithImpl<$Res>
    implements $FileEntryKind_DirCopyWith<$Res> {
  _$FileEntryKind_DirCopyWithImpl(this._self, this._then);

  final FileEntryKind_Dir _self;
  final $Res Function(FileEntryKind_Dir) _then;

/// Create a copy of FileEntryKind
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? children = null,}) {
  return _then(FileEntryKind_Dir(
children: null == children ? _self._children : children // ignore: cast_nullable_to_non_nullable
as List<FileEntry>,
  ));
}


}

/// @nodoc


class FileEntryKind_File extends FileEntryKind {
  const FileEntryKind_File({required this.sizeBytes, this.extension_}): super._();
  

 final  BigInt sizeBytes;
 final  String? extension_;

/// Create a copy of FileEntryKind
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$FileEntryKind_FileCopyWith<FileEntryKind_File> get copyWith => _$FileEntryKind_FileCopyWithImpl<FileEntryKind_File>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is FileEntryKind_File&&(identical(other.sizeBytes, sizeBytes) || other.sizeBytes == sizeBytes)&&(identical(other.extension_, extension_) || other.extension_ == extension_));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sizeBytes,extension_);
}

@override
String toString() {
    return 'FileEntryKind.file(sizeBytes: $sizeBytes, extension_: $extension_)';
}


}

/// @nodoc
abstract mixin class $FileEntryKind_FileCopyWith<$Res> implements $FileEntryKindCopyWith<$Res> {
  factory $FileEntryKind_FileCopyWith(FileEntryKind_File value, $Res Function(FileEntryKind_File) _then) = _$FileEntryKind_FileCopyWithImpl;
@useResult
$Res call({
 BigInt sizeBytes, String? extension_
});




}
/// @nodoc
class _$FileEntryKind_FileCopyWithImpl<$Res>
    implements $FileEntryKind_FileCopyWith<$Res> {
  _$FileEntryKind_FileCopyWithImpl(this._self, this._then);

  final FileEntryKind_File _self;
  final $Res Function(FileEntryKind_File) _then;

/// Create a copy of FileEntryKind
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sizeBytes = null,Object? extension_ = freezed,}) {
  return _then(FileEntryKind_File(
sizeBytes: null == sizeBytes ? _self.sizeBytes : sizeBytes // ignore: cast_nullable_to_non_nullable
as BigInt,extension_: freezed == extension_ ? _self.extension_ : extension_ // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
