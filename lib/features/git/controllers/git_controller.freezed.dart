// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'git_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$GitState {

/// The status of the open repository.
 GitStatus? get status;/// Loaded commits matching the active history query.
 List<GitCommitInfo> get history;/// Whether additional commits can be fetched via pagination.
 bool get hasMoreHistory;/// Search query applied to commit history.
 String get historyQuery;/// Whether history walks all refs instead of only HEAD / a single ref.
 bool get historyAllRefs;/// Specific branch or ref filter for history, when not using HEAD or all refs.
 String? get historyRefName;/// Full commit details for the currently inspected commit.
 GitCommitDetail? get selectedCommitDetail;/// All local and remote branches of the repository.
 List<GitBranch> get branches;/// All lightweight and annotated tags.
 List<GitTag> get tags;/// All configured remotes.
 List<GitRemote> get remotes;/// All saved stashes.
 List<GitStashEntry> get stashes;/// Last loaded raw unified diff.
 String? get currentDiff;/// Last loaded structured working tree, index, commit, or stash diff.
 GitDiff? get worktreeDiff;/// Preferred pull mode (`fastForwardOnly`, `merge`, or `rebase`).
 GitPullMode get pullMode;/// Scoped loading flags so background refreshes never blank the UI.
 bool get isLoadingStatus; bool get isLoadingHistory; bool get isLoadingBranches; bool get isLoadingManage; bool get isLoadingCommitDetail; bool get isOperating; bool get isSyncing;/// Scoped error messages so unrelated refreshes never clobber each other.
 String? get errorMessage; String? get statusError; String? get branchesError; String? get historyError; String? get manageError;
/// Create a copy of GitState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GitStateCopyWith<GitState> get copyWith => _$GitStateCopyWithImpl<GitState>(this as GitState, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as GitState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GitState&&(identical(other.status, _this.status) || other.status == _this.status)&&const DeepCollectionEquality().equals(other.history, _this.history)&&(identical(other.hasMoreHistory, _this.hasMoreHistory) || other.hasMoreHistory == _this.hasMoreHistory)&&(identical(other.historyQuery, _this.historyQuery) || other.historyQuery == _this.historyQuery)&&(identical(other.historyAllRefs, _this.historyAllRefs) || other.historyAllRefs == _this.historyAllRefs)&&(identical(other.historyRefName, _this.historyRefName) || other.historyRefName == _this.historyRefName)&&(identical(other.selectedCommitDetail, _this.selectedCommitDetail) || other.selectedCommitDetail == _this.selectedCommitDetail)&&const DeepCollectionEquality().equals(other.branches, _this.branches)&&const DeepCollectionEquality().equals(other.tags, _this.tags)&&const DeepCollectionEquality().equals(other.remotes, _this.remotes)&&const DeepCollectionEquality().equals(other.stashes, _this.stashes)&&(identical(other.currentDiff, _this.currentDiff) || other.currentDiff == _this.currentDiff)&&(identical(other.worktreeDiff, _this.worktreeDiff) || other.worktreeDiff == _this.worktreeDiff)&&(identical(other.pullMode, _this.pullMode) || other.pullMode == _this.pullMode)&&(identical(other.isLoadingStatus, _this.isLoadingStatus) || other.isLoadingStatus == _this.isLoadingStatus)&&(identical(other.isLoadingHistory, _this.isLoadingHistory) || other.isLoadingHistory == _this.isLoadingHistory)&&(identical(other.isLoadingBranches, _this.isLoadingBranches) || other.isLoadingBranches == _this.isLoadingBranches)&&(identical(other.isLoadingManage, _this.isLoadingManage) || other.isLoadingManage == _this.isLoadingManage)&&(identical(other.isLoadingCommitDetail, _this.isLoadingCommitDetail) || other.isLoadingCommitDetail == _this.isLoadingCommitDetail)&&(identical(other.isOperating, _this.isOperating) || other.isOperating == _this.isOperating)&&(identical(other.isSyncing, _this.isSyncing) || other.isSyncing == _this.isSyncing)&&(identical(other.errorMessage, _this.errorMessage) || other.errorMessage == _this.errorMessage)&&(identical(other.statusError, _this.statusError) || other.statusError == _this.statusError)&&(identical(other.branchesError, _this.branchesError) || other.branchesError == _this.branchesError)&&(identical(other.historyError, _this.historyError) || other.historyError == _this.historyError)&&(identical(other.manageError, _this.manageError) || other.manageError == _this.manageError));
}


@override
int get hashCode {
  final _this = this as GitState;
  return Object.hashAll([runtimeType,_this.status,const DeepCollectionEquality().hash(_this.history),_this.hasMoreHistory,_this.historyQuery,_this.historyAllRefs,_this.historyRefName,_this.selectedCommitDetail,const DeepCollectionEquality().hash(_this.branches),const DeepCollectionEquality().hash(_this.tags),const DeepCollectionEquality().hash(_this.remotes),const DeepCollectionEquality().hash(_this.stashes),_this.currentDiff,_this.worktreeDiff,_this.pullMode,_this.isLoadingStatus,_this.isLoadingHistory,_this.isLoadingBranches,_this.isLoadingManage,_this.isLoadingCommitDetail,_this.isOperating,_this.isSyncing,_this.errorMessage,_this.statusError,_this.branchesError,_this.historyError,_this.manageError]);
}

@override
String toString() {
  final _this = this as GitState;
  return 'GitState(status: ${_this.status}, history: ${_this.history}, hasMoreHistory: ${_this.hasMoreHistory}, historyQuery: ${_this.historyQuery}, historyAllRefs: ${_this.historyAllRefs}, historyRefName: ${_this.historyRefName}, selectedCommitDetail: ${_this.selectedCommitDetail}, branches: ${_this.branches}, tags: ${_this.tags}, remotes: ${_this.remotes}, stashes: ${_this.stashes}, currentDiff: ${_this.currentDiff}, worktreeDiff: ${_this.worktreeDiff}, pullMode: ${_this.pullMode}, isLoadingStatus: ${_this.isLoadingStatus}, isLoadingHistory: ${_this.isLoadingHistory}, isLoadingBranches: ${_this.isLoadingBranches}, isLoadingManage: ${_this.isLoadingManage}, isLoadingCommitDetail: ${_this.isLoadingCommitDetail}, isOperating: ${_this.isOperating}, isSyncing: ${_this.isSyncing}, errorMessage: ${_this.errorMessage}, statusError: ${_this.statusError}, branchesError: ${_this.branchesError}, historyError: ${_this.historyError}, manageError: ${_this.manageError})';
}


}

/// @nodoc
abstract mixin class $GitStateCopyWith<$Res>  {
  factory $GitStateCopyWith(GitState value, $Res Function(GitState) _then) = _$GitStateCopyWithImpl;
@useResult
$Res call({
 GitStatus? status, List<GitCommitInfo> history, bool hasMoreHistory, String historyQuery, bool historyAllRefs, String? historyRefName, GitCommitDetail? selectedCommitDetail, List<GitBranch> branches, List<GitTag> tags, List<GitRemote> remotes, List<GitStashEntry> stashes, String? currentDiff, GitDiff? worktreeDiff, GitPullMode pullMode, bool isLoadingStatus, bool isLoadingHistory, bool isLoadingBranches, bool isLoadingManage, bool isLoadingCommitDetail, bool isOperating, bool isSyncing, String? errorMessage, String? statusError, String? branchesError, String? historyError, String? manageError
});




}
/// @nodoc
class _$GitStateCopyWithImpl<$Res>
    implements $GitStateCopyWith<$Res> {
  _$GitStateCopyWithImpl(this._self, this._then);

  final GitState _self;
  final $Res Function(GitState) _then;

/// Create a copy of GitState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? status = freezed,Object? history = null,Object? hasMoreHistory = null,Object? historyQuery = null,Object? historyAllRefs = null,Object? historyRefName = freezed,Object? selectedCommitDetail = freezed,Object? branches = null,Object? tags = null,Object? remotes = null,Object? stashes = null,Object? currentDiff = freezed,Object? worktreeDiff = freezed,Object? pullMode = null,Object? isLoadingStatus = null,Object? isLoadingHistory = null,Object? isLoadingBranches = null,Object? isLoadingManage = null,Object? isLoadingCommitDetail = null,Object? isOperating = null,Object? isSyncing = null,Object? errorMessage = freezed,Object? statusError = freezed,Object? branchesError = freezed,Object? historyError = freezed,Object? manageError = freezed,}) {
  return _then(GitState(
status: freezed == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as GitStatus?,history: null == history ? _self.history : history // ignore: cast_nullable_to_non_nullable
as List<GitCommitInfo>,hasMoreHistory: null == hasMoreHistory ? _self.hasMoreHistory : hasMoreHistory // ignore: cast_nullable_to_non_nullable
as bool,historyQuery: null == historyQuery ? _self.historyQuery : historyQuery // ignore: cast_nullable_to_non_nullable
as String,historyAllRefs: null == historyAllRefs ? _self.historyAllRefs : historyAllRefs // ignore: cast_nullable_to_non_nullable
as bool,historyRefName: freezed == historyRefName ? _self.historyRefName : historyRefName // ignore: cast_nullable_to_non_nullable
as String?,selectedCommitDetail: freezed == selectedCommitDetail ? _self.selectedCommitDetail : selectedCommitDetail // ignore: cast_nullable_to_non_nullable
as GitCommitDetail?,branches: null == branches ? _self.branches : branches // ignore: cast_nullable_to_non_nullable
as List<GitBranch>,tags: null == tags ? _self.tags : tags // ignore: cast_nullable_to_non_nullable
as List<GitTag>,remotes: null == remotes ? _self.remotes : remotes // ignore: cast_nullable_to_non_nullable
as List<GitRemote>,stashes: null == stashes ? _self.stashes : stashes // ignore: cast_nullable_to_non_nullable
as List<GitStashEntry>,currentDiff: freezed == currentDiff ? _self.currentDiff : currentDiff // ignore: cast_nullable_to_non_nullable
as String?,worktreeDiff: freezed == worktreeDiff ? _self.worktreeDiff : worktreeDiff // ignore: cast_nullable_to_non_nullable
as GitDiff?,pullMode: null == pullMode ? _self.pullMode : pullMode // ignore: cast_nullable_to_non_nullable
as GitPullMode,isLoadingStatus: null == isLoadingStatus ? _self.isLoadingStatus : isLoadingStatus // ignore: cast_nullable_to_non_nullable
as bool,isLoadingHistory: null == isLoadingHistory ? _self.isLoadingHistory : isLoadingHistory // ignore: cast_nullable_to_non_nullable
as bool,isLoadingBranches: null == isLoadingBranches ? _self.isLoadingBranches : isLoadingBranches // ignore: cast_nullable_to_non_nullable
as bool,isLoadingManage: null == isLoadingManage ? _self.isLoadingManage : isLoadingManage // ignore: cast_nullable_to_non_nullable
as bool,isLoadingCommitDetail: null == isLoadingCommitDetail ? _self.isLoadingCommitDetail : isLoadingCommitDetail // ignore: cast_nullable_to_non_nullable
as bool,isOperating: null == isOperating ? _self.isOperating : isOperating // ignore: cast_nullable_to_non_nullable
as bool,isSyncing: null == isSyncing ? _self.isSyncing : isSyncing // ignore: cast_nullable_to_non_nullable
as bool,errorMessage: freezed == errorMessage ? _self.errorMessage : errorMessage // ignore: cast_nullable_to_non_nullable
as String?,statusError: freezed == statusError ? _self.statusError : statusError // ignore: cast_nullable_to_non_nullable
as String?,branchesError: freezed == branchesError ? _self.branchesError : branchesError // ignore: cast_nullable_to_non_nullable
as String?,historyError: freezed == historyError ? _self.historyError : historyError // ignore: cast_nullable_to_non_nullable
as String?,manageError: freezed == manageError ? _self.manageError : manageError // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [GitState].
extension GitStatePatterns on GitState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _GitState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _GitState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _GitState value)  $default,){
final _that = this;
switch (_that) {
case _GitState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _GitState value)?  $default,){
final _that = this;
switch (_that) {
case _GitState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( GitStatus? status,  List<GitCommitInfo> history,  bool hasMoreHistory,  String historyQuery,  bool historyAllRefs,  String? historyRefName,  GitCommitDetail? selectedCommitDetail,  List<GitBranch> branches,  List<GitTag> tags,  List<GitRemote> remotes,  List<GitStashEntry> stashes,  String? currentDiff,  GitDiff? worktreeDiff,  GitPullMode pullMode,  bool isLoadingStatus,  bool isLoadingHistory,  bool isLoadingBranches,  bool isLoadingManage,  bool isLoadingCommitDetail,  bool isOperating,  bool isSyncing,  String? errorMessage,  String? statusError,  String? branchesError,  String? historyError,  String? manageError)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _GitState() when $default != null:
return $default(_that.status,_that.history,_that.hasMoreHistory,_that.historyQuery,_that.historyAllRefs,_that.historyRefName,_that.selectedCommitDetail,_that.branches,_that.tags,_that.remotes,_that.stashes,_that.currentDiff,_that.worktreeDiff,_that.pullMode,_that.isLoadingStatus,_that.isLoadingHistory,_that.isLoadingBranches,_that.isLoadingManage,_that.isLoadingCommitDetail,_that.isOperating,_that.isSyncing,_that.errorMessage,_that.statusError,_that.branchesError,_that.historyError,_that.manageError);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( GitStatus? status,  List<GitCommitInfo> history,  bool hasMoreHistory,  String historyQuery,  bool historyAllRefs,  String? historyRefName,  GitCommitDetail? selectedCommitDetail,  List<GitBranch> branches,  List<GitTag> tags,  List<GitRemote> remotes,  List<GitStashEntry> stashes,  String? currentDiff,  GitDiff? worktreeDiff,  GitPullMode pullMode,  bool isLoadingStatus,  bool isLoadingHistory,  bool isLoadingBranches,  bool isLoadingManage,  bool isLoadingCommitDetail,  bool isOperating,  bool isSyncing,  String? errorMessage,  String? statusError,  String? branchesError,  String? historyError,  String? manageError)  $default,) {final _that = this;
switch (_that) {
case _GitState():
return $default(_that.status,_that.history,_that.hasMoreHistory,_that.historyQuery,_that.historyAllRefs,_that.historyRefName,_that.selectedCommitDetail,_that.branches,_that.tags,_that.remotes,_that.stashes,_that.currentDiff,_that.worktreeDiff,_that.pullMode,_that.isLoadingStatus,_that.isLoadingHistory,_that.isLoadingBranches,_that.isLoadingManage,_that.isLoadingCommitDetail,_that.isOperating,_that.isSyncing,_that.errorMessage,_that.statusError,_that.branchesError,_that.historyError,_that.manageError);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( GitStatus? status,  List<GitCommitInfo> history,  bool hasMoreHistory,  String historyQuery,  bool historyAllRefs,  String? historyRefName,  GitCommitDetail? selectedCommitDetail,  List<GitBranch> branches,  List<GitTag> tags,  List<GitRemote> remotes,  List<GitStashEntry> stashes,  String? currentDiff,  GitDiff? worktreeDiff,  GitPullMode pullMode,  bool isLoadingStatus,  bool isLoadingHistory,  bool isLoadingBranches,  bool isLoadingManage,  bool isLoadingCommitDetail,  bool isOperating,  bool isSyncing,  String? errorMessage,  String? statusError,  String? branchesError,  String? historyError,  String? manageError)?  $default,) {final _that = this;
switch (_that) {
case _GitState() when $default != null:
return $default(_that.status,_that.history,_that.hasMoreHistory,_that.historyQuery,_that.historyAllRefs,_that.historyRefName,_that.selectedCommitDetail,_that.branches,_that.tags,_that.remotes,_that.stashes,_that.currentDiff,_that.worktreeDiff,_that.pullMode,_that.isLoadingStatus,_that.isLoadingHistory,_that.isLoadingBranches,_that.isLoadingManage,_that.isLoadingCommitDetail,_that.isOperating,_that.isSyncing,_that.errorMessage,_that.statusError,_that.branchesError,_that.historyError,_that.manageError);case _:
  return null;

}
}

}

/// @nodoc


class _GitState extends GitState {
  const _GitState({this.status,  List<GitCommitInfo> history = const <GitCommitInfo>[], this.hasMoreHistory = false, this.historyQuery = '', this.historyAllRefs = false, this.historyRefName, this.selectedCommitDetail,  List<GitBranch> branches = const <GitBranch>[],  List<GitTag> tags = const <GitTag>[],  List<GitRemote> remotes = const <GitRemote>[],  List<GitStashEntry> stashes = const <GitStashEntry>[], this.currentDiff, this.worktreeDiff, this.pullMode = GitPullMode.merge, this.isLoadingStatus = false, this.isLoadingHistory = false, this.isLoadingBranches = false, this.isLoadingManage = false, this.isLoadingCommitDetail = false, this.isOperating = false, this.isSyncing = false, this.errorMessage, this.statusError, this.branchesError, this.historyError, this.manageError}): _history = history,_branches = branches,_tags = tags,_remotes = remotes,_stashes = stashes,super._();
  

/// The status of the open repository.
@override final  GitStatus? status;
/// Loaded commits matching the active history query.
 final  List<GitCommitInfo> _history;
/// Loaded commits matching the active history query.
@override@JsonKey() List<GitCommitInfo> get history {
  if (_history is EqualUnmodifiableListView) return _history;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_history);
}

/// Whether additional commits can be fetched via pagination.
@override@JsonKey() final  bool hasMoreHistory;
/// Search query applied to commit history.
@override@JsonKey() final  String historyQuery;
/// Whether history walks all refs instead of only HEAD / a single ref.
@override@JsonKey() final  bool historyAllRefs;
/// Specific branch or ref filter for history, when not using HEAD or all refs.
@override final  String? historyRefName;
/// Full commit details for the currently inspected commit.
@override final  GitCommitDetail? selectedCommitDetail;
/// All local and remote branches of the repository.
 final  List<GitBranch> _branches;
/// All local and remote branches of the repository.
@override@JsonKey() List<GitBranch> get branches {
  if (_branches is EqualUnmodifiableListView) return _branches;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_branches);
}

/// All lightweight and annotated tags.
 final  List<GitTag> _tags;
/// All lightweight and annotated tags.
@override@JsonKey() List<GitTag> get tags {
  if (_tags is EqualUnmodifiableListView) return _tags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_tags);
}

/// All configured remotes.
 final  List<GitRemote> _remotes;
/// All configured remotes.
@override@JsonKey() List<GitRemote> get remotes {
  if (_remotes is EqualUnmodifiableListView) return _remotes;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_remotes);
}

/// All saved stashes.
 final  List<GitStashEntry> _stashes;
/// All saved stashes.
@override@JsonKey() List<GitStashEntry> get stashes {
  if (_stashes is EqualUnmodifiableListView) return _stashes;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_stashes);
}

/// Last loaded raw unified diff.
@override final  String? currentDiff;
/// Last loaded structured working tree, index, commit, or stash diff.
@override final  GitDiff? worktreeDiff;
/// Preferred pull mode (`fastForwardOnly`, `merge`, or `rebase`).
@override@JsonKey() final  GitPullMode pullMode;
/// Scoped loading flags so background refreshes never blank the UI.
@override@JsonKey() final  bool isLoadingStatus;
@override@JsonKey() final  bool isLoadingHistory;
@override@JsonKey() final  bool isLoadingBranches;
@override@JsonKey() final  bool isLoadingManage;
@override@JsonKey() final  bool isLoadingCommitDetail;
@override@JsonKey() final  bool isOperating;
@override@JsonKey() final  bool isSyncing;
/// Scoped error messages so unrelated refreshes never clobber each other.
@override final  String? errorMessage;
@override final  String? statusError;
@override final  String? branchesError;
@override final  String? historyError;
@override final  String? manageError;

/// Create a copy of GitState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$GitStateCopyWith<_GitState> get copyWith => __$GitStateCopyWithImpl<_GitState>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _GitState&&(identical(other.status, status) || other.status == status)&&const DeepCollectionEquality().equals(other.history, _history)&&(identical(other.hasMoreHistory, hasMoreHistory) || other.hasMoreHistory == hasMoreHistory)&&(identical(other.historyQuery, historyQuery) || other.historyQuery == historyQuery)&&(identical(other.historyAllRefs, historyAllRefs) || other.historyAllRefs == historyAllRefs)&&(identical(other.historyRefName, historyRefName) || other.historyRefName == historyRefName)&&(identical(other.selectedCommitDetail, selectedCommitDetail) || other.selectedCommitDetail == selectedCommitDetail)&&const DeepCollectionEquality().equals(other.branches, _branches)&&const DeepCollectionEquality().equals(other.tags, _tags)&&const DeepCollectionEquality().equals(other.remotes, _remotes)&&const DeepCollectionEquality().equals(other.stashes, _stashes)&&(identical(other.currentDiff, currentDiff) || other.currentDiff == currentDiff)&&(identical(other.worktreeDiff, worktreeDiff) || other.worktreeDiff == worktreeDiff)&&(identical(other.pullMode, pullMode) || other.pullMode == pullMode)&&(identical(other.isLoadingStatus, isLoadingStatus) || other.isLoadingStatus == isLoadingStatus)&&(identical(other.isLoadingHistory, isLoadingHistory) || other.isLoadingHistory == isLoadingHistory)&&(identical(other.isLoadingBranches, isLoadingBranches) || other.isLoadingBranches == isLoadingBranches)&&(identical(other.isLoadingManage, isLoadingManage) || other.isLoadingManage == isLoadingManage)&&(identical(other.isLoadingCommitDetail, isLoadingCommitDetail) || other.isLoadingCommitDetail == isLoadingCommitDetail)&&(identical(other.isOperating, isOperating) || other.isOperating == isOperating)&&(identical(other.isSyncing, isSyncing) || other.isSyncing == isSyncing)&&(identical(other.errorMessage, errorMessage) || other.errorMessage == errorMessage)&&(identical(other.statusError, statusError) || other.statusError == statusError)&&(identical(other.branchesError, branchesError) || other.branchesError == branchesError)&&(identical(other.historyError, historyError) || other.historyError == historyError)&&(identical(other.manageError, manageError) || other.manageError == manageError));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,status,const DeepCollectionEquality().hash(_history),hasMoreHistory,historyQuery,historyAllRefs,historyRefName,selectedCommitDetail,const DeepCollectionEquality().hash(_branches),const DeepCollectionEquality().hash(_tags),const DeepCollectionEquality().hash(_remotes),const DeepCollectionEquality().hash(_stashes),currentDiff,worktreeDiff,pullMode,isLoadingStatus,isLoadingHistory,isLoadingBranches,isLoadingManage,isLoadingCommitDetail,isOperating,isSyncing,errorMessage,statusError,branchesError,historyError,manageError]);
}

@override
String toString() {
    return 'GitState(status: $status, history: $history, hasMoreHistory: $hasMoreHistory, historyQuery: $historyQuery, historyAllRefs: $historyAllRefs, historyRefName: $historyRefName, selectedCommitDetail: $selectedCommitDetail, branches: $branches, tags: $tags, remotes: $remotes, stashes: $stashes, currentDiff: $currentDiff, worktreeDiff: $worktreeDiff, pullMode: $pullMode, isLoadingStatus: $isLoadingStatus, isLoadingHistory: $isLoadingHistory, isLoadingBranches: $isLoadingBranches, isLoadingManage: $isLoadingManage, isLoadingCommitDetail: $isLoadingCommitDetail, isOperating: $isOperating, isSyncing: $isSyncing, errorMessage: $errorMessage, statusError: $statusError, branchesError: $branchesError, historyError: $historyError, manageError: $manageError)';
}


}

/// @nodoc
abstract mixin class _$GitStateCopyWith<$Res> implements $GitStateCopyWith<$Res> {
  factory _$GitStateCopyWith(_GitState value, $Res Function(_GitState) _then) = __$GitStateCopyWithImpl;
@override @useResult
$Res call({
 GitStatus? status, List<GitCommitInfo> history, bool hasMoreHistory, String historyQuery, bool historyAllRefs, String? historyRefName, GitCommitDetail? selectedCommitDetail, List<GitBranch> branches, List<GitTag> tags, List<GitRemote> remotes, List<GitStashEntry> stashes, String? currentDiff, GitDiff? worktreeDiff, GitPullMode pullMode, bool isLoadingStatus, bool isLoadingHistory, bool isLoadingBranches, bool isLoadingManage, bool isLoadingCommitDetail, bool isOperating, bool isSyncing, String? errorMessage, String? statusError, String? branchesError, String? historyError, String? manageError
});




}
/// @nodoc
class __$GitStateCopyWithImpl<$Res>
    implements _$GitStateCopyWith<$Res> {
  __$GitStateCopyWithImpl(this._self, this._then);

  final _GitState _self;
  final $Res Function(_GitState) _then;

/// Create a copy of GitState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? status = freezed,Object? history = null,Object? hasMoreHistory = null,Object? historyQuery = null,Object? historyAllRefs = null,Object? historyRefName = freezed,Object? selectedCommitDetail = freezed,Object? branches = null,Object? tags = null,Object? remotes = null,Object? stashes = null,Object? currentDiff = freezed,Object? worktreeDiff = freezed,Object? pullMode = null,Object? isLoadingStatus = null,Object? isLoadingHistory = null,Object? isLoadingBranches = null,Object? isLoadingManage = null,Object? isLoadingCommitDetail = null,Object? isOperating = null,Object? isSyncing = null,Object? errorMessage = freezed,Object? statusError = freezed,Object? branchesError = freezed,Object? historyError = freezed,Object? manageError = freezed,}) {
  return _then(_GitState(
status: freezed == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as GitStatus?,history: null == history ? _self._history : history // ignore: cast_nullable_to_non_nullable
as List<GitCommitInfo>,hasMoreHistory: null == hasMoreHistory ? _self.hasMoreHistory : hasMoreHistory // ignore: cast_nullable_to_non_nullable
as bool,historyQuery: null == historyQuery ? _self.historyQuery : historyQuery // ignore: cast_nullable_to_non_nullable
as String,historyAllRefs: null == historyAllRefs ? _self.historyAllRefs : historyAllRefs // ignore: cast_nullable_to_non_nullable
as bool,historyRefName: freezed == historyRefName ? _self.historyRefName : historyRefName // ignore: cast_nullable_to_non_nullable
as String?,selectedCommitDetail: freezed == selectedCommitDetail ? _self.selectedCommitDetail : selectedCommitDetail // ignore: cast_nullable_to_non_nullable
as GitCommitDetail?,branches: null == branches ? _self._branches : branches // ignore: cast_nullable_to_non_nullable
as List<GitBranch>,tags: null == tags ? _self._tags : tags // ignore: cast_nullable_to_non_nullable
as List<GitTag>,remotes: null == remotes ? _self._remotes : remotes // ignore: cast_nullable_to_non_nullable
as List<GitRemote>,stashes: null == stashes ? _self._stashes : stashes // ignore: cast_nullable_to_non_nullable
as List<GitStashEntry>,currentDiff: freezed == currentDiff ? _self.currentDiff : currentDiff // ignore: cast_nullable_to_non_nullable
as String?,worktreeDiff: freezed == worktreeDiff ? _self.worktreeDiff : worktreeDiff // ignore: cast_nullable_to_non_nullable
as GitDiff?,pullMode: null == pullMode ? _self.pullMode : pullMode // ignore: cast_nullable_to_non_nullable
as GitPullMode,isLoadingStatus: null == isLoadingStatus ? _self.isLoadingStatus : isLoadingStatus // ignore: cast_nullable_to_non_nullable
as bool,isLoadingHistory: null == isLoadingHistory ? _self.isLoadingHistory : isLoadingHistory // ignore: cast_nullable_to_non_nullable
as bool,isLoadingBranches: null == isLoadingBranches ? _self.isLoadingBranches : isLoadingBranches // ignore: cast_nullable_to_non_nullable
as bool,isLoadingManage: null == isLoadingManage ? _self.isLoadingManage : isLoadingManage // ignore: cast_nullable_to_non_nullable
as bool,isLoadingCommitDetail: null == isLoadingCommitDetail ? _self.isLoadingCommitDetail : isLoadingCommitDetail // ignore: cast_nullable_to_non_nullable
as bool,isOperating: null == isOperating ? _self.isOperating : isOperating // ignore: cast_nullable_to_non_nullable
as bool,isSyncing: null == isSyncing ? _self.isSyncing : isSyncing // ignore: cast_nullable_to_non_nullable
as bool,errorMessage: freezed == errorMessage ? _self.errorMessage : errorMessage // ignore: cast_nullable_to_non_nullable
as String?,statusError: freezed == statusError ? _self.statusError : statusError // ignore: cast_nullable_to_non_nullable
as String?,branchesError: freezed == branchesError ? _self.branchesError : branchesError // ignore: cast_nullable_to_non_nullable
as String?,historyError: freezed == historyError ? _self.historyError : historyError // ignore: cast_nullable_to_non_nullable
as String?,manageError: freezed == manageError ? _self.manageError : manageError // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
