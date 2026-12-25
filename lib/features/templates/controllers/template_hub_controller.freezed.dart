// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'template_hub_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TemplateHubState implements DiagnosticableTreeMixin {

/// Every known template, the builtin ones and the synced remote ones.
 List<ProjectTemplate> get templates;/// The categories the hub filters by.
 List<String> get categories;/// The templates of the hub after the category filter and the search.
 List<ProjectTemplate> get visibleTemplates;/// The selected category, `null` when every category is shown.
 String? get selectedCategory;/// The free text search of the hub.
 String get searchQuery;/// The failure of the last catalog load, `null` when it succeeded.
 String? get errorMessage;/// The failure of the last remote sync, `null` when it succeeded.
 String? get syncErrorMessage;/// Whether the catalog is being loaded.
 bool get isLoading;/// Whether the remote template index is being downloaded.
 bool get isSyncing;
/// Create a copy of TemplateHubState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TemplateHubStateCopyWith<TemplateHubState> get copyWith => _$TemplateHubStateCopyWithImpl<TemplateHubState>(this as TemplateHubState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as TemplateHubState;
  properties
    ..add(DiagnosticsProperty('type', 'TemplateHubState'))
    ..add(DiagnosticsProperty('templates', _this.templates))..add(DiagnosticsProperty('categories', _this.categories))..add(DiagnosticsProperty('visibleTemplates', _this.visibleTemplates))..add(DiagnosticsProperty('selectedCategory', _this.selectedCategory))..add(DiagnosticsProperty('searchQuery', _this.searchQuery))..add(DiagnosticsProperty('errorMessage', _this.errorMessage))..add(DiagnosticsProperty('syncErrorMessage', _this.syncErrorMessage))..add(DiagnosticsProperty('isLoading', _this.isLoading))..add(DiagnosticsProperty('isSyncing', _this.isSyncing));
}

@override
bool operator ==(Object other) {
  final _this = this as TemplateHubState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TemplateHubState&&const DeepCollectionEquality().equals(other.templates, _this.templates)&&const DeepCollectionEquality().equals(other.categories, _this.categories)&&const DeepCollectionEquality().equals(other.visibleTemplates, _this.visibleTemplates)&&(identical(other.selectedCategory, _this.selectedCategory) || other.selectedCategory == _this.selectedCategory)&&(identical(other.searchQuery, _this.searchQuery) || other.searchQuery == _this.searchQuery)&&(identical(other.errorMessage, _this.errorMessage) || other.errorMessage == _this.errorMessage)&&(identical(other.syncErrorMessage, _this.syncErrorMessage) || other.syncErrorMessage == _this.syncErrorMessage)&&(identical(other.isLoading, _this.isLoading) || other.isLoading == _this.isLoading)&&(identical(other.isSyncing, _this.isSyncing) || other.isSyncing == _this.isSyncing));
}


@override
int get hashCode {
  final _this = this as TemplateHubState;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.templates),const DeepCollectionEquality().hash(_this.categories),const DeepCollectionEquality().hash(_this.visibleTemplates),_this.selectedCategory,_this.searchQuery,_this.errorMessage,_this.syncErrorMessage,_this.isLoading,_this.isSyncing);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as TemplateHubState;
  return 'TemplateHubState(templates: ${_this.templates}, categories: ${_this.categories}, visibleTemplates: ${_this.visibleTemplates}, selectedCategory: ${_this.selectedCategory}, searchQuery: ${_this.searchQuery}, errorMessage: ${_this.errorMessage}, syncErrorMessage: ${_this.syncErrorMessage}, isLoading: ${_this.isLoading}, isSyncing: ${_this.isSyncing})';
}


}

/// @nodoc
abstract mixin class $TemplateHubStateCopyWith<$Res>  {
  factory $TemplateHubStateCopyWith(TemplateHubState value, $Res Function(TemplateHubState) _then) = _$TemplateHubStateCopyWithImpl;
@useResult
$Res call({
 List<ProjectTemplate> templates, List<String> categories, List<ProjectTemplate> visibleTemplates, String? selectedCategory, String searchQuery, String? errorMessage, String? syncErrorMessage, bool isLoading, bool isSyncing
});




}
/// @nodoc
class _$TemplateHubStateCopyWithImpl<$Res>
    implements $TemplateHubStateCopyWith<$Res> {
  _$TemplateHubStateCopyWithImpl(this._self, this._then);

  final TemplateHubState _self;
  final $Res Function(TemplateHubState) _then;

/// Create a copy of TemplateHubState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? templates = null,Object? categories = null,Object? visibleTemplates = null,Object? selectedCategory = freezed,Object? searchQuery = null,Object? errorMessage = freezed,Object? syncErrorMessage = freezed,Object? isLoading = null,Object? isSyncing = null,}) {
  return _then(TemplateHubState(
templates: null == templates ? _self.templates : templates // ignore: cast_nullable_to_non_nullable
as List<ProjectTemplate>,categories: null == categories ? _self.categories : categories // ignore: cast_nullable_to_non_nullable
as List<String>,visibleTemplates: null == visibleTemplates ? _self.visibleTemplates : visibleTemplates // ignore: cast_nullable_to_non_nullable
as List<ProjectTemplate>,selectedCategory: freezed == selectedCategory ? _self.selectedCategory : selectedCategory // ignore: cast_nullable_to_non_nullable
as String?,searchQuery: null == searchQuery ? _self.searchQuery : searchQuery // ignore: cast_nullable_to_non_nullable
as String,errorMessage: freezed == errorMessage ? _self.errorMessage : errorMessage // ignore: cast_nullable_to_non_nullable
as String?,syncErrorMessage: freezed == syncErrorMessage ? _self.syncErrorMessage : syncErrorMessage // ignore: cast_nullable_to_non_nullable
as String?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,isSyncing: null == isSyncing ? _self.isSyncing : isSyncing // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [TemplateHubState].
extension TemplateHubStatePatterns on TemplateHubState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TemplateHubState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TemplateHubState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TemplateHubState value)  $default,){
final _that = this;
switch (_that) {
case _TemplateHubState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TemplateHubState value)?  $default,){
final _that = this;
switch (_that) {
case _TemplateHubState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<ProjectTemplate> templates,  List<String> categories,  List<ProjectTemplate> visibleTemplates,  String? selectedCategory,  String searchQuery,  String? errorMessage,  String? syncErrorMessage,  bool isLoading,  bool isSyncing)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TemplateHubState() when $default != null:
return $default(_that.templates,_that.categories,_that.visibleTemplates,_that.selectedCategory,_that.searchQuery,_that.errorMessage,_that.syncErrorMessage,_that.isLoading,_that.isSyncing);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<ProjectTemplate> templates,  List<String> categories,  List<ProjectTemplate> visibleTemplates,  String? selectedCategory,  String searchQuery,  String? errorMessage,  String? syncErrorMessage,  bool isLoading,  bool isSyncing)  $default,) {final _that = this;
switch (_that) {
case _TemplateHubState():
return $default(_that.templates,_that.categories,_that.visibleTemplates,_that.selectedCategory,_that.searchQuery,_that.errorMessage,_that.syncErrorMessage,_that.isLoading,_that.isSyncing);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<ProjectTemplate> templates,  List<String> categories,  List<ProjectTemplate> visibleTemplates,  String? selectedCategory,  String searchQuery,  String? errorMessage,  String? syncErrorMessage,  bool isLoading,  bool isSyncing)?  $default,) {final _that = this;
switch (_that) {
case _TemplateHubState() when $default != null:
return $default(_that.templates,_that.categories,_that.visibleTemplates,_that.selectedCategory,_that.searchQuery,_that.errorMessage,_that.syncErrorMessage,_that.isLoading,_that.isSyncing);case _:
  return null;

}
}

}

/// @nodoc


class _TemplateHubState with DiagnosticableTreeMixin implements TemplateHubState {
  const _TemplateHubState({this.templates = const <ProjectTemplate>[], this.categories = const <String>[], this.visibleTemplates = const <ProjectTemplate>[], this.selectedCategory, this.searchQuery = '', this.errorMessage, this.syncErrorMessage, this.isLoading = false, this.isSyncing = false});
  

/// Every known template, the builtin ones and the synced remote ones.
@override@JsonKey() final  List<ProjectTemplate> templates;
/// The categories the hub filters by.
@override@JsonKey() final  List<String> categories;
/// The templates of the hub after the category filter and the search.
@override@JsonKey() final  List<ProjectTemplate> visibleTemplates;
/// The selected category, `null` when every category is shown.
@override final  String? selectedCategory;
/// The free text search of the hub.
@override@JsonKey() final  String searchQuery;
/// The failure of the last catalog load, `null` when it succeeded.
@override final  String? errorMessage;
/// The failure of the last remote sync, `null` when it succeeded.
@override final  String? syncErrorMessage;
/// Whether the catalog is being loaded.
@override@JsonKey() final  bool isLoading;
/// Whether the remote template index is being downloaded.
@override@JsonKey() final  bool isSyncing;

/// Create a copy of TemplateHubState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TemplateHubStateCopyWith<_TemplateHubState> get copyWith => __$TemplateHubStateCopyWithImpl<_TemplateHubState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'TemplateHubState'))
    ..add(DiagnosticsProperty('templates', templates))..add(DiagnosticsProperty('categories', categories))..add(DiagnosticsProperty('visibleTemplates', visibleTemplates))..add(DiagnosticsProperty('selectedCategory', selectedCategory))..add(DiagnosticsProperty('searchQuery', searchQuery))..add(DiagnosticsProperty('errorMessage', errorMessage))..add(DiagnosticsProperty('syncErrorMessage', syncErrorMessage))..add(DiagnosticsProperty('isLoading', isLoading))..add(DiagnosticsProperty('isSyncing', isSyncing));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TemplateHubState&&const DeepCollectionEquality().equals(other.templates, templates)&&const DeepCollectionEquality().equals(other.categories, categories)&&const DeepCollectionEquality().equals(other.visibleTemplates, visibleTemplates)&&(identical(other.selectedCategory, selectedCategory) || other.selectedCategory == selectedCategory)&&(identical(other.searchQuery, searchQuery) || other.searchQuery == searchQuery)&&(identical(other.errorMessage, errorMessage) || other.errorMessage == errorMessage)&&(identical(other.syncErrorMessage, syncErrorMessage) || other.syncErrorMessage == syncErrorMessage)&&(identical(other.isLoading, isLoading) || other.isLoading == isLoading)&&(identical(other.isSyncing, isSyncing) || other.isSyncing == isSyncing));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(templates),const DeepCollectionEquality().hash(categories),const DeepCollectionEquality().hash(visibleTemplates),selectedCategory,searchQuery,errorMessage,syncErrorMessage,isLoading,isSyncing);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'TemplateHubState(templates: $templates, categories: $categories, visibleTemplates: $visibleTemplates, selectedCategory: $selectedCategory, searchQuery: $searchQuery, errorMessage: $errorMessage, syncErrorMessage: $syncErrorMessage, isLoading: $isLoading, isSyncing: $isSyncing)';
}


}

/// @nodoc
abstract mixin class _$TemplateHubStateCopyWith<$Res> implements $TemplateHubStateCopyWith<$Res> {
  factory _$TemplateHubStateCopyWith(_TemplateHubState value, $Res Function(_TemplateHubState) _then) = __$TemplateHubStateCopyWithImpl;
@override @useResult
$Res call({
 List<ProjectTemplate> templates, List<String> categories, List<ProjectTemplate> visibleTemplates, String? selectedCategory, String searchQuery, String? errorMessage, String? syncErrorMessage, bool isLoading, bool isSyncing
});




}
/// @nodoc
class __$TemplateHubStateCopyWithImpl<$Res>
    implements _$TemplateHubStateCopyWith<$Res> {
  __$TemplateHubStateCopyWithImpl(this._self, this._then);

  final _TemplateHubState _self;
  final $Res Function(_TemplateHubState) _then;

/// Create a copy of TemplateHubState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? templates = null,Object? categories = null,Object? visibleTemplates = null,Object? selectedCategory = freezed,Object? searchQuery = null,Object? errorMessage = freezed,Object? syncErrorMessage = freezed,Object? isLoading = null,Object? isSyncing = null,}) {
  return _then(_TemplateHubState(
templates: null == templates ? _self.templates : templates // ignore: cast_nullable_to_non_nullable
as List<ProjectTemplate>,categories: null == categories ? _self.categories : categories // ignore: cast_nullable_to_non_nullable
as List<String>,visibleTemplates: null == visibleTemplates ? _self.visibleTemplates : visibleTemplates // ignore: cast_nullable_to_non_nullable
as List<ProjectTemplate>,selectedCategory: freezed == selectedCategory ? _self.selectedCategory : selectedCategory // ignore: cast_nullable_to_non_nullable
as String?,searchQuery: null == searchQuery ? _self.searchQuery : searchQuery // ignore: cast_nullable_to_non_nullable
as String,errorMessage: freezed == errorMessage ? _self.errorMessage : errorMessage // ignore: cast_nullable_to_non_nullable
as String?,syncErrorMessage: freezed == syncErrorMessage ? _self.syncErrorMessage : syncErrorMessage // ignore: cast_nullable_to_non_nullable
as String?,isLoading: null == isLoading ? _self.isLoading : isLoading // ignore: cast_nullable_to_non_nullable
as bool,isSyncing: null == isSyncing ? _self.isSyncing : isSyncing // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
