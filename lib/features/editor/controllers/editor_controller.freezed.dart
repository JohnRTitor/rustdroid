// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'editor_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$EditorState implements DiagnosticableTreeMixin {

/// The workspace file tree as it was read from the disk.
 List<FileEntry> get fileTree;/// Whether the file tree is being (re)loaded.
 bool get isLoadingTree;/// The opened editor tabs, in display order.
 List<EditorTab> get openTabs;/// The index of the active tab, `-1` when no file is open.
 int get activeTabIndex;/// Whether the active tab can undo its last edit.
 bool get canUndo;/// Whether the active tab can redo its last undone edit.
 bool get canRedo;/// The cursor line of the active tab (1-based).
 int get cursorLine;/// The cursor column of the active tab (1-based).
 int get cursorCol;/// The problems the language server or the compiler reported.
 List<DiagnosticItem> get diagnostics;/// Whether the Markdown live preview replaces the code editor.
 bool get isMarkdownPreviewActive;/// The id of the active editor color theme.
 String get currentTheme;/// The font size of the editor in points.
 double get fontSize;/// The Flutter font family of the editor text.
 String get fontFamily;/// The toggles of the editor features (line numbers, folding, ...).
 Map<String, bool> get features;/// The status of the language server.
 LspStatus get lspStatus;/// Whether a language server restart is currently in flight.
 bool get isRestartingLsp;/// The message of the last failed language server operation.
 String? get lspErrorMessage;/// Whether dotfiles are hidden in the file tree and the quick open list.
 bool get hideDotfiles;/// The directories that are expanded in the file tree.
///
/// It is part of the persisted workspace session, so a project reopens with
/// the same folders expanded.
 Set<String> get expandedFolders;/// Directories whose children are currently being fetched lazily.
 Set<String> get loadingDirectories;/// A counter that changes whenever the controller notifies its listeners
/// without changing a value.
///
/// The tab entries of [openTabs] are mutable, so marking a tab dirty does
/// not change the fields of the state. Riverpod drops an equal state, so
/// the revision is bumped to make the notification observable.
 int get revision;
/// Create a copy of EditorState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EditorStateCopyWith<EditorState> get copyWith => _$EditorStateCopyWithImpl<EditorState>(this as EditorState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as EditorState;
  properties
    ..add(DiagnosticsProperty('type', 'EditorState'))
    ..add(DiagnosticsProperty('fileTree', _this.fileTree))..add(DiagnosticsProperty('isLoadingTree', _this.isLoadingTree))..add(DiagnosticsProperty('openTabs', _this.openTabs))..add(DiagnosticsProperty('activeTabIndex', _this.activeTabIndex))..add(DiagnosticsProperty('canUndo', _this.canUndo))..add(DiagnosticsProperty('canRedo', _this.canRedo))..add(DiagnosticsProperty('cursorLine', _this.cursorLine))..add(DiagnosticsProperty('cursorCol', _this.cursorCol))..add(DiagnosticsProperty('diagnostics', _this.diagnostics))..add(DiagnosticsProperty('isMarkdownPreviewActive', _this.isMarkdownPreviewActive))..add(DiagnosticsProperty('currentTheme', _this.currentTheme))..add(DiagnosticsProperty('fontSize', _this.fontSize))..add(DiagnosticsProperty('fontFamily', _this.fontFamily))..add(DiagnosticsProperty('features', _this.features))..add(DiagnosticsProperty('lspStatus', _this.lspStatus))..add(DiagnosticsProperty('isRestartingLsp', _this.isRestartingLsp))..add(DiagnosticsProperty('lspErrorMessage', _this.lspErrorMessage))..add(DiagnosticsProperty('hideDotfiles', _this.hideDotfiles))..add(DiagnosticsProperty('expandedFolders', _this.expandedFolders))..add(DiagnosticsProperty('loadingDirectories', _this.loadingDirectories))..add(DiagnosticsProperty('revision', _this.revision));
}

@override
bool operator ==(Object other) {
  final _this = this as EditorState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EditorState&&const DeepCollectionEquality().equals(other.fileTree, _this.fileTree)&&(identical(other.isLoadingTree, _this.isLoadingTree) || other.isLoadingTree == _this.isLoadingTree)&&const DeepCollectionEquality().equals(other.openTabs, _this.openTabs)&&(identical(other.activeTabIndex, _this.activeTabIndex) || other.activeTabIndex == _this.activeTabIndex)&&(identical(other.canUndo, _this.canUndo) || other.canUndo == _this.canUndo)&&(identical(other.canRedo, _this.canRedo) || other.canRedo == _this.canRedo)&&(identical(other.cursorLine, _this.cursorLine) || other.cursorLine == _this.cursorLine)&&(identical(other.cursorCol, _this.cursorCol) || other.cursorCol == _this.cursorCol)&&const DeepCollectionEquality().equals(other.diagnostics, _this.diagnostics)&&(identical(other.isMarkdownPreviewActive, _this.isMarkdownPreviewActive) || other.isMarkdownPreviewActive == _this.isMarkdownPreviewActive)&&(identical(other.currentTheme, _this.currentTheme) || other.currentTheme == _this.currentTheme)&&(identical(other.fontSize, _this.fontSize) || other.fontSize == _this.fontSize)&&(identical(other.fontFamily, _this.fontFamily) || other.fontFamily == _this.fontFamily)&&const DeepCollectionEquality().equals(other.features, _this.features)&&(identical(other.lspStatus, _this.lspStatus) || other.lspStatus == _this.lspStatus)&&(identical(other.isRestartingLsp, _this.isRestartingLsp) || other.isRestartingLsp == _this.isRestartingLsp)&&(identical(other.lspErrorMessage, _this.lspErrorMessage) || other.lspErrorMessage == _this.lspErrorMessage)&&(identical(other.hideDotfiles, _this.hideDotfiles) || other.hideDotfiles == _this.hideDotfiles)&&const DeepCollectionEquality().equals(other.expandedFolders, _this.expandedFolders)&&const DeepCollectionEquality().equals(other.loadingDirectories, _this.loadingDirectories)&&(identical(other.revision, _this.revision) || other.revision == _this.revision));
}


@override
int get hashCode {
  final _this = this as EditorState;
  return Object.hashAll([runtimeType,const DeepCollectionEquality().hash(_this.fileTree),_this.isLoadingTree,const DeepCollectionEquality().hash(_this.openTabs),_this.activeTabIndex,_this.canUndo,_this.canRedo,_this.cursorLine,_this.cursorCol,const DeepCollectionEquality().hash(_this.diagnostics),_this.isMarkdownPreviewActive,_this.currentTheme,_this.fontSize,_this.fontFamily,const DeepCollectionEquality().hash(_this.features),_this.lspStatus,_this.isRestartingLsp,_this.lspErrorMessage,_this.hideDotfiles,const DeepCollectionEquality().hash(_this.expandedFolders),const DeepCollectionEquality().hash(_this.loadingDirectories),_this.revision]);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as EditorState;
  return 'EditorState(fileTree: ${_this.fileTree}, isLoadingTree: ${_this.isLoadingTree}, openTabs: ${_this.openTabs}, activeTabIndex: ${_this.activeTabIndex}, canUndo: ${_this.canUndo}, canRedo: ${_this.canRedo}, cursorLine: ${_this.cursorLine}, cursorCol: ${_this.cursorCol}, diagnostics: ${_this.diagnostics}, isMarkdownPreviewActive: ${_this.isMarkdownPreviewActive}, currentTheme: ${_this.currentTheme}, fontSize: ${_this.fontSize}, fontFamily: ${_this.fontFamily}, features: ${_this.features}, lspStatus: ${_this.lspStatus}, isRestartingLsp: ${_this.isRestartingLsp}, lspErrorMessage: ${_this.lspErrorMessage}, hideDotfiles: ${_this.hideDotfiles}, expandedFolders: ${_this.expandedFolders}, loadingDirectories: ${_this.loadingDirectories}, revision: ${_this.revision})';
}


}

/// @nodoc
abstract mixin class $EditorStateCopyWith<$Res>  {
  factory $EditorStateCopyWith(EditorState value, $Res Function(EditorState) _then) = _$EditorStateCopyWithImpl;
@useResult
$Res call({
 List<FileEntry> fileTree, bool isLoadingTree, List<EditorTab> openTabs, int activeTabIndex, bool canUndo, bool canRedo, int cursorLine, int cursorCol, List<DiagnosticItem> diagnostics, bool isMarkdownPreviewActive, String currentTheme, double fontSize, String fontFamily, Map<String, bool> features, LspStatus lspStatus, bool isRestartingLsp, String? lspErrorMessage, bool hideDotfiles, Set<String> expandedFolders, Set<String> loadingDirectories, int revision
});




}
/// @nodoc
class _$EditorStateCopyWithImpl<$Res>
    implements $EditorStateCopyWith<$Res> {
  _$EditorStateCopyWithImpl(this._self, this._then);

  final EditorState _self;
  final $Res Function(EditorState) _then;

/// Create a copy of EditorState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? fileTree = null,Object? isLoadingTree = null,Object? openTabs = null,Object? activeTabIndex = null,Object? canUndo = null,Object? canRedo = null,Object? cursorLine = null,Object? cursorCol = null,Object? diagnostics = null,Object? isMarkdownPreviewActive = null,Object? currentTheme = null,Object? fontSize = null,Object? fontFamily = null,Object? features = null,Object? lspStatus = null,Object? isRestartingLsp = null,Object? lspErrorMessage = freezed,Object? hideDotfiles = null,Object? expandedFolders = null,Object? loadingDirectories = null,Object? revision = null,}) {
  return _then(EditorState(
fileTree: null == fileTree ? _self.fileTree : fileTree // ignore: cast_nullable_to_non_nullable
as List<FileEntry>,isLoadingTree: null == isLoadingTree ? _self.isLoadingTree : isLoadingTree // ignore: cast_nullable_to_non_nullable
as bool,openTabs: null == openTabs ? _self.openTabs : openTabs // ignore: cast_nullable_to_non_nullable
as List<EditorTab>,activeTabIndex: null == activeTabIndex ? _self.activeTabIndex : activeTabIndex // ignore: cast_nullable_to_non_nullable
as int,canUndo: null == canUndo ? _self.canUndo : canUndo // ignore: cast_nullable_to_non_nullable
as bool,canRedo: null == canRedo ? _self.canRedo : canRedo // ignore: cast_nullable_to_non_nullable
as bool,cursorLine: null == cursorLine ? _self.cursorLine : cursorLine // ignore: cast_nullable_to_non_nullable
as int,cursorCol: null == cursorCol ? _self.cursorCol : cursorCol // ignore: cast_nullable_to_non_nullable
as int,diagnostics: null == diagnostics ? _self.diagnostics : diagnostics // ignore: cast_nullable_to_non_nullable
as List<DiagnosticItem>,isMarkdownPreviewActive: null == isMarkdownPreviewActive ? _self.isMarkdownPreviewActive : isMarkdownPreviewActive // ignore: cast_nullable_to_non_nullable
as bool,currentTheme: null == currentTheme ? _self.currentTheme : currentTheme // ignore: cast_nullable_to_non_nullable
as String,fontSize: null == fontSize ? _self.fontSize : fontSize // ignore: cast_nullable_to_non_nullable
as double,fontFamily: null == fontFamily ? _self.fontFamily : fontFamily // ignore: cast_nullable_to_non_nullable
as String,features: null == features ? _self.features : features // ignore: cast_nullable_to_non_nullable
as Map<String, bool>,lspStatus: null == lspStatus ? _self.lspStatus : lspStatus // ignore: cast_nullable_to_non_nullable
as LspStatus,isRestartingLsp: null == isRestartingLsp ? _self.isRestartingLsp : isRestartingLsp // ignore: cast_nullable_to_non_nullable
as bool,lspErrorMessage: freezed == lspErrorMessage ? _self.lspErrorMessage : lspErrorMessage // ignore: cast_nullable_to_non_nullable
as String?,hideDotfiles: null == hideDotfiles ? _self.hideDotfiles : hideDotfiles // ignore: cast_nullable_to_non_nullable
as bool,expandedFolders: null == expandedFolders ? _self.expandedFolders : expandedFolders // ignore: cast_nullable_to_non_nullable
as Set<String>,loadingDirectories: null == loadingDirectories ? _self.loadingDirectories : loadingDirectories // ignore: cast_nullable_to_non_nullable
as Set<String>,revision: null == revision ? _self.revision : revision // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [EditorState].
extension EditorStatePatterns on EditorState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EditorState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EditorState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EditorState value)  $default,){
final _that = this;
switch (_that) {
case _EditorState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EditorState value)?  $default,){
final _that = this;
switch (_that) {
case _EditorState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<FileEntry> fileTree,  bool isLoadingTree,  List<EditorTab> openTabs,  int activeTabIndex,  bool canUndo,  bool canRedo,  int cursorLine,  int cursorCol,  List<DiagnosticItem> diagnostics,  bool isMarkdownPreviewActive,  String currentTheme,  double fontSize,  String fontFamily,  Map<String, bool> features,  LspStatus lspStatus,  bool isRestartingLsp,  String? lspErrorMessage,  bool hideDotfiles,  Set<String> expandedFolders,  Set<String> loadingDirectories,  int revision)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EditorState() when $default != null:
return $default(_that.fileTree,_that.isLoadingTree,_that.openTabs,_that.activeTabIndex,_that.canUndo,_that.canRedo,_that.cursorLine,_that.cursorCol,_that.diagnostics,_that.isMarkdownPreviewActive,_that.currentTheme,_that.fontSize,_that.fontFamily,_that.features,_that.lspStatus,_that.isRestartingLsp,_that.lspErrorMessage,_that.hideDotfiles,_that.expandedFolders,_that.loadingDirectories,_that.revision);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<FileEntry> fileTree,  bool isLoadingTree,  List<EditorTab> openTabs,  int activeTabIndex,  bool canUndo,  bool canRedo,  int cursorLine,  int cursorCol,  List<DiagnosticItem> diagnostics,  bool isMarkdownPreviewActive,  String currentTheme,  double fontSize,  String fontFamily,  Map<String, bool> features,  LspStatus lspStatus,  bool isRestartingLsp,  String? lspErrorMessage,  bool hideDotfiles,  Set<String> expandedFolders,  Set<String> loadingDirectories,  int revision)  $default,) {final _that = this;
switch (_that) {
case _EditorState():
return $default(_that.fileTree,_that.isLoadingTree,_that.openTabs,_that.activeTabIndex,_that.canUndo,_that.canRedo,_that.cursorLine,_that.cursorCol,_that.diagnostics,_that.isMarkdownPreviewActive,_that.currentTheme,_that.fontSize,_that.fontFamily,_that.features,_that.lspStatus,_that.isRestartingLsp,_that.lspErrorMessage,_that.hideDotfiles,_that.expandedFolders,_that.loadingDirectories,_that.revision);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<FileEntry> fileTree,  bool isLoadingTree,  List<EditorTab> openTabs,  int activeTabIndex,  bool canUndo,  bool canRedo,  int cursorLine,  int cursorCol,  List<DiagnosticItem> diagnostics,  bool isMarkdownPreviewActive,  String currentTheme,  double fontSize,  String fontFamily,  Map<String, bool> features,  LspStatus lspStatus,  bool isRestartingLsp,  String? lspErrorMessage,  bool hideDotfiles,  Set<String> expandedFolders,  Set<String> loadingDirectories,  int revision)?  $default,) {final _that = this;
switch (_that) {
case _EditorState() when $default != null:
return $default(_that.fileTree,_that.isLoadingTree,_that.openTabs,_that.activeTabIndex,_that.canUndo,_that.canRedo,_that.cursorLine,_that.cursorCol,_that.diagnostics,_that.isMarkdownPreviewActive,_that.currentTheme,_that.fontSize,_that.fontFamily,_that.features,_that.lspStatus,_that.isRestartingLsp,_that.lspErrorMessage,_that.hideDotfiles,_that.expandedFolders,_that.loadingDirectories,_that.revision);case _:
  return null;

}
}

}

/// @nodoc


class _EditorState extends EditorState with DiagnosticableTreeMixin {
  const _EditorState({ List<FileEntry> fileTree = const <FileEntry>[], this.isLoadingTree = false,  List<EditorTab> openTabs = const <EditorTab>[], this.activeTabIndex = -1, this.canUndo = false, this.canRedo = false, this.cursorLine = 1, this.cursorCol = 1,  List<DiagnosticItem> diagnostics = const <DiagnosticItem>[], this.isMarkdownPreviewActive = false, this.currentTheme = 'github_dark', this.fontSize = 14.0, this.fontFamily = kAppMonoFontFamily,  Map<String, bool> features = kDefaultEditorFeatures, this.lspStatus = LspStatus.stopped, this.isRestartingLsp = false, this.lspErrorMessage, this.hideDotfiles = true,  Set<String> expandedFolders = const <String>{},  Set<String> loadingDirectories = const <String>{}, this.revision = 0}): _fileTree = fileTree,_openTabs = openTabs,_diagnostics = diagnostics,_features = features,_expandedFolders = expandedFolders,_loadingDirectories = loadingDirectories,super._();
  

/// The workspace file tree as it was read from the disk.
 final  List<FileEntry> _fileTree;
/// The workspace file tree as it was read from the disk.
@override@JsonKey() List<FileEntry> get fileTree {
  if (_fileTree is EqualUnmodifiableListView) return _fileTree;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_fileTree);
}

/// Whether the file tree is being (re)loaded.
@override@JsonKey() final  bool isLoadingTree;
/// The opened editor tabs, in display order.
 final  List<EditorTab> _openTabs;
/// The opened editor tabs, in display order.
@override@JsonKey() List<EditorTab> get openTabs {
  if (_openTabs is EqualUnmodifiableListView) return _openTabs;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_openTabs);
}

/// The index of the active tab, `-1` when no file is open.
@override@JsonKey() final  int activeTabIndex;
/// Whether the active tab can undo its last edit.
@override@JsonKey() final  bool canUndo;
/// Whether the active tab can redo its last undone edit.
@override@JsonKey() final  bool canRedo;
/// The cursor line of the active tab (1-based).
@override@JsonKey() final  int cursorLine;
/// The cursor column of the active tab (1-based).
@override@JsonKey() final  int cursorCol;
/// The problems the language server or the compiler reported.
 final  List<DiagnosticItem> _diagnostics;
/// The problems the language server or the compiler reported.
@override@JsonKey() List<DiagnosticItem> get diagnostics {
  if (_diagnostics is EqualUnmodifiableListView) return _diagnostics;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_diagnostics);
}

/// Whether the Markdown live preview replaces the code editor.
@override@JsonKey() final  bool isMarkdownPreviewActive;
/// The id of the active editor color theme.
@override@JsonKey() final  String currentTheme;
/// The font size of the editor in points.
@override@JsonKey() final  double fontSize;
/// The Flutter font family of the editor text.
@override@JsonKey() final  String fontFamily;
/// The toggles of the editor features (line numbers, folding, ...).
 final  Map<String, bool> _features;
/// The toggles of the editor features (line numbers, folding, ...).
@override@JsonKey() Map<String, bool> get features {
  if (_features is EqualUnmodifiableMapView) return _features;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_features);
}

/// The status of the language server.
@override@JsonKey() final  LspStatus lspStatus;
/// Whether a language server restart is currently in flight.
@override@JsonKey() final  bool isRestartingLsp;
/// The message of the last failed language server operation.
@override final  String? lspErrorMessage;
/// Whether dotfiles are hidden in the file tree and the quick open list.
@override@JsonKey() final  bool hideDotfiles;
/// The directories that are expanded in the file tree.
///
/// It is part of the persisted workspace session, so a project reopens with
/// the same folders expanded.
 final  Set<String> _expandedFolders;
/// The directories that are expanded in the file tree.
///
/// It is part of the persisted workspace session, so a project reopens with
/// the same folders expanded.
@override@JsonKey() Set<String> get expandedFolders {
  if (_expandedFolders is EqualUnmodifiableSetView) return _expandedFolders;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_expandedFolders);
}

/// Directories whose children are currently being fetched lazily.
 final  Set<String> _loadingDirectories;
/// Directories whose children are currently being fetched lazily.
@override@JsonKey() Set<String> get loadingDirectories {
  if (_loadingDirectories is EqualUnmodifiableSetView) return _loadingDirectories;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_loadingDirectories);
}

/// A counter that changes whenever the controller notifies its listeners
/// without changing a value.
///
/// The tab entries of [openTabs] are mutable, so marking a tab dirty does
/// not change the fields of the state. Riverpod drops an equal state, so
/// the revision is bumped to make the notification observable.
@override@JsonKey() final  int revision;

/// Create a copy of EditorState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EditorStateCopyWith<_EditorState> get copyWith => __$EditorStateCopyWithImpl<_EditorState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'EditorState'))
    ..add(DiagnosticsProperty('fileTree', fileTree))..add(DiagnosticsProperty('isLoadingTree', isLoadingTree))..add(DiagnosticsProperty('openTabs', openTabs))..add(DiagnosticsProperty('activeTabIndex', activeTabIndex))..add(DiagnosticsProperty('canUndo', canUndo))..add(DiagnosticsProperty('canRedo', canRedo))..add(DiagnosticsProperty('cursorLine', cursorLine))..add(DiagnosticsProperty('cursorCol', cursorCol))..add(DiagnosticsProperty('diagnostics', diagnostics))..add(DiagnosticsProperty('isMarkdownPreviewActive', isMarkdownPreviewActive))..add(DiagnosticsProperty('currentTheme', currentTheme))..add(DiagnosticsProperty('fontSize', fontSize))..add(DiagnosticsProperty('fontFamily', fontFamily))..add(DiagnosticsProperty('features', features))..add(DiagnosticsProperty('lspStatus', lspStatus))..add(DiagnosticsProperty('isRestartingLsp', isRestartingLsp))..add(DiagnosticsProperty('lspErrorMessage', lspErrorMessage))..add(DiagnosticsProperty('hideDotfiles', hideDotfiles))..add(DiagnosticsProperty('expandedFolders', expandedFolders))..add(DiagnosticsProperty('loadingDirectories', loadingDirectories))..add(DiagnosticsProperty('revision', revision));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EditorState&&const DeepCollectionEquality().equals(other.fileTree, _fileTree)&&(identical(other.isLoadingTree, isLoadingTree) || other.isLoadingTree == isLoadingTree)&&const DeepCollectionEquality().equals(other.openTabs, _openTabs)&&(identical(other.activeTabIndex, activeTabIndex) || other.activeTabIndex == activeTabIndex)&&(identical(other.canUndo, canUndo) || other.canUndo == canUndo)&&(identical(other.canRedo, canRedo) || other.canRedo == canRedo)&&(identical(other.cursorLine, cursorLine) || other.cursorLine == cursorLine)&&(identical(other.cursorCol, cursorCol) || other.cursorCol == cursorCol)&&const DeepCollectionEquality().equals(other.diagnostics, _diagnostics)&&(identical(other.isMarkdownPreviewActive, isMarkdownPreviewActive) || other.isMarkdownPreviewActive == isMarkdownPreviewActive)&&(identical(other.currentTheme, currentTheme) || other.currentTheme == currentTheme)&&(identical(other.fontSize, fontSize) || other.fontSize == fontSize)&&(identical(other.fontFamily, fontFamily) || other.fontFamily == fontFamily)&&const DeepCollectionEquality().equals(other.features, _features)&&(identical(other.lspStatus, lspStatus) || other.lspStatus == lspStatus)&&(identical(other.isRestartingLsp, isRestartingLsp) || other.isRestartingLsp == isRestartingLsp)&&(identical(other.lspErrorMessage, lspErrorMessage) || other.lspErrorMessage == lspErrorMessage)&&(identical(other.hideDotfiles, hideDotfiles) || other.hideDotfiles == hideDotfiles)&&const DeepCollectionEquality().equals(other.expandedFolders, _expandedFolders)&&const DeepCollectionEquality().equals(other.loadingDirectories, _loadingDirectories)&&(identical(other.revision, revision) || other.revision == revision));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,const DeepCollectionEquality().hash(_fileTree),isLoadingTree,const DeepCollectionEquality().hash(_openTabs),activeTabIndex,canUndo,canRedo,cursorLine,cursorCol,const DeepCollectionEquality().hash(_diagnostics),isMarkdownPreviewActive,currentTheme,fontSize,fontFamily,const DeepCollectionEquality().hash(_features),lspStatus,isRestartingLsp,lspErrorMessage,hideDotfiles,const DeepCollectionEquality().hash(_expandedFolders),const DeepCollectionEquality().hash(_loadingDirectories),revision]);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'EditorState(fileTree: $fileTree, isLoadingTree: $isLoadingTree, openTabs: $openTabs, activeTabIndex: $activeTabIndex, canUndo: $canUndo, canRedo: $canRedo, cursorLine: $cursorLine, cursorCol: $cursorCol, diagnostics: $diagnostics, isMarkdownPreviewActive: $isMarkdownPreviewActive, currentTheme: $currentTheme, fontSize: $fontSize, fontFamily: $fontFamily, features: $features, lspStatus: $lspStatus, isRestartingLsp: $isRestartingLsp, lspErrorMessage: $lspErrorMessage, hideDotfiles: $hideDotfiles, expandedFolders: $expandedFolders, loadingDirectories: $loadingDirectories, revision: $revision)';
}


}

/// @nodoc
abstract mixin class _$EditorStateCopyWith<$Res> implements $EditorStateCopyWith<$Res> {
  factory _$EditorStateCopyWith(_EditorState value, $Res Function(_EditorState) _then) = __$EditorStateCopyWithImpl;
@override @useResult
$Res call({
 List<FileEntry> fileTree, bool isLoadingTree, List<EditorTab> openTabs, int activeTabIndex, bool canUndo, bool canRedo, int cursorLine, int cursorCol, List<DiagnosticItem> diagnostics, bool isMarkdownPreviewActive, String currentTheme, double fontSize, String fontFamily, Map<String, bool> features, LspStatus lspStatus, bool isRestartingLsp, String? lspErrorMessage, bool hideDotfiles, Set<String> expandedFolders, Set<String> loadingDirectories, int revision
});




}
/// @nodoc
class __$EditorStateCopyWithImpl<$Res>
    implements _$EditorStateCopyWith<$Res> {
  __$EditorStateCopyWithImpl(this._self, this._then);

  final _EditorState _self;
  final $Res Function(_EditorState) _then;

/// Create a copy of EditorState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? fileTree = null,Object? isLoadingTree = null,Object? openTabs = null,Object? activeTabIndex = null,Object? canUndo = null,Object? canRedo = null,Object? cursorLine = null,Object? cursorCol = null,Object? diagnostics = null,Object? isMarkdownPreviewActive = null,Object? currentTheme = null,Object? fontSize = null,Object? fontFamily = null,Object? features = null,Object? lspStatus = null,Object? isRestartingLsp = null,Object? lspErrorMessage = freezed,Object? hideDotfiles = null,Object? expandedFolders = null,Object? loadingDirectories = null,Object? revision = null,}) {
  return _then(_EditorState(
fileTree: null == fileTree ? _self._fileTree : fileTree // ignore: cast_nullable_to_non_nullable
as List<FileEntry>,isLoadingTree: null == isLoadingTree ? _self.isLoadingTree : isLoadingTree // ignore: cast_nullable_to_non_nullable
as bool,openTabs: null == openTabs ? _self._openTabs : openTabs // ignore: cast_nullable_to_non_nullable
as List<EditorTab>,activeTabIndex: null == activeTabIndex ? _self.activeTabIndex : activeTabIndex // ignore: cast_nullable_to_non_nullable
as int,canUndo: null == canUndo ? _self.canUndo : canUndo // ignore: cast_nullable_to_non_nullable
as bool,canRedo: null == canRedo ? _self.canRedo : canRedo // ignore: cast_nullable_to_non_nullable
as bool,cursorLine: null == cursorLine ? _self.cursorLine : cursorLine // ignore: cast_nullable_to_non_nullable
as int,cursorCol: null == cursorCol ? _self.cursorCol : cursorCol // ignore: cast_nullable_to_non_nullable
as int,diagnostics: null == diagnostics ? _self._diagnostics : diagnostics // ignore: cast_nullable_to_non_nullable
as List<DiagnosticItem>,isMarkdownPreviewActive: null == isMarkdownPreviewActive ? _self.isMarkdownPreviewActive : isMarkdownPreviewActive // ignore: cast_nullable_to_non_nullable
as bool,currentTheme: null == currentTheme ? _self.currentTheme : currentTheme // ignore: cast_nullable_to_non_nullable
as String,fontSize: null == fontSize ? _self.fontSize : fontSize // ignore: cast_nullable_to_non_nullable
as double,fontFamily: null == fontFamily ? _self.fontFamily : fontFamily // ignore: cast_nullable_to_non_nullable
as String,features: null == features ? _self._features : features // ignore: cast_nullable_to_non_nullable
as Map<String, bool>,lspStatus: null == lspStatus ? _self.lspStatus : lspStatus // ignore: cast_nullable_to_non_nullable
as LspStatus,isRestartingLsp: null == isRestartingLsp ? _self.isRestartingLsp : isRestartingLsp // ignore: cast_nullable_to_non_nullable
as bool,lspErrorMessage: freezed == lspErrorMessage ? _self.lspErrorMessage : lspErrorMessage // ignore: cast_nullable_to_non_nullable
as String?,hideDotfiles: null == hideDotfiles ? _self.hideDotfiles : hideDotfiles // ignore: cast_nullable_to_non_nullable
as bool,expandedFolders: null == expandedFolders ? _self._expandedFolders : expandedFolders // ignore: cast_nullable_to_non_nullable
as Set<String>,loadingDirectories: null == loadingDirectories ? _self._loadingDirectories : loadingDirectories // ignore: cast_nullable_to_non_nullable
as Set<String>,revision: null == revision ? _self.revision : revision // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
