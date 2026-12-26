//! Compile-time guards for the `flutter_rust_bridge` mirror declarations.
//!
//! The types of the workspace crates are exposed to `flutter_rust_bridge` with
//! `#[frb(mirror(...))]` declarations in `rust/src/api`, which repeat their
//! fields. The generated code only checks the mirror against itself: a field
//! added to a source type would compile and would be silently dropped from the
//! Dart class. The macros below destructure both sides exhaustively (never
//! with `..`), so any drift between a source type and its mirror fails the
//! build instead.

use crate::api::{
    build::{
        _BuildCommand, _BuildEvent, _BuildOutcome, _BuildPhase, _BuildProfile, _BuildResult,
        _CargoProject, _CargoTarget, _CargoTargetKind, _CompilerLevel, _CompilerMessage,
        BuildCommand, BuildEvent, BuildOutcome, BuildPhase, BuildProfile, BuildResult,
        CargoProject, CargoTarget, CargoTargetKind, CompilerLevel, CompilerMessage,
    },
    git::{
        _GitBranch, _GitChangeKind, _GitCommitDetail, _GitCommitFileStat, _GitCommitInfo,
        _GitCommitOptions, _GitConflictStrategy, _GitDiff, _GitDiffFile, _GitDiffHunk,
        _GitDiffLine, _GitDiffLineKind, _GitDiscardScope, _GitFileEntry, _GitHistoryQuery,
        _GitHunkAction, _GitPullMode, _GitPullOutcome, _GitPushOptions, _GitRemote, _GitRepoState,
        _GitResetMode, _GitStashEntry, _GitStatus, _GitTag, _HunkRange, _InlineSpan, GitBranch,
        GitChangeKind, GitCommitDetail, GitCommitFileStat, GitCommitInfo, GitCommitOptions,
        GitConflictStrategy, GitDiff, GitDiffFile, GitDiffHunk, GitDiffLine, GitDiffLineKind,
        GitDiscardScope, GitFileEntry, GitHistoryQuery, GitHunkAction, GitPullMode, GitPullOutcome,
        GitPushOptions, GitRemote, GitRepoState, GitResetMode, GitStashEntry, GitStatus, GitTag,
        HunkRange, InlineSpan,
    },
    lsp::{
        _LspCodeAction, _LspCompletionItem, _LspCompletionKind, _LspDiagnostic,
        _LspDiagnosticSeverity, _LspDiagnosticsUpdate, _LspDocumentHighlight, _LspDocumentSymbol,
        _LspFileEdit, _LspHoverInfo, _LspInlayHint, _LspLocation, _LspSemanticTokenData,
        _LspSemanticTokensResult, _LspSignatureHelp, _LspTextEdit, LspCodeAction,
        LspCompletionItem, LspCompletionKind, LspDiagnostic, LspDiagnosticSeverity,
        LspDiagnosticsUpdate, LspDocumentHighlight, LspDocumentSymbol, LspFileEdit, LspHoverInfo,
        LspInlayHint, LspLocation, LspSemanticTokenData, LspSemanticTokensResult,
        LspSignatureHelp, LspTextEdit,
    },
    project::{
        _ProjectDescriptor, _ProjectInfo, _ProjectMetadata, _ProjectTemplateInfo, _ProjectType,
        _RustEdition, ProjectDescriptor, ProjectInfo, ProjectMetadata, ProjectTemplateInfo,
        ProjectType, RustEdition,
    },
    runtime::{_AppRuntimePaths, _TextPosition, _TextRange, AppRuntimePaths, TextPosition, TextRange},
    search::{
        _FsEvent, _FsEventKind, _FuzzyMatch, _MatchLocation, _SearchMatch, FsEvent, FsEventKind,
        FuzzyMatch, MatchLocation, SearchMatch,
    },
    settings::{
        _AdvancedSettings, _AppearanceSettings, _CustomTheme, _EditorSettings, _GitSettings,
        _IdeSettings, _LayoutSettings, _RustAnalyzerSettings, _RustCargoSettings, _SettingsPatch,
        _SshProfile, _SshSettings, _StorageSettings, _TerminalCwdPreset, _TerminalSettings,
        AdvancedSettings, AppearanceSettings, CustomTheme, EditorSettings, GitSettings,
        IdeSettings, LayoutSettings, RustAnalyzerSettings, RustCargoSettings, SettingsPatch,
        SshProfile, SshSettings, StorageSettings, TerminalCwdPreset, TerminalSettings,
    },
    terminal::{_TerminalEvent, _TerminalSessionInfo, TerminalEvent, TerminalSessionInfo},
    toolchain::{
        _ToolInfo, _ToolchainInfo, _ToolchainProgress, _ToolchainStage, ToolInfo, ToolchainInfo,
        ToolchainProgress, ToolchainStage,
    },
};

/// Checks that a mirrored struct declares exactly the fields of its source.
macro_rules! check_struct_mirror {
    ($source:path, $mirror:path, { $($field:ident),+ $(,)? }) => {{
        // A source field that is added (non-exhaustive pattern), a mirror
        // field that is missing or extra, and a field whose type drifts all
        // fail to compile here.
        let _: fn($source) -> $mirror = |value| {
            let $source { $($field),+ } = value;
            $mirror { $($field),+ }
        };
    }};
}

/// Checks that a mirrored enum declares exactly the variants of its source.
macro_rules! check_enum_mirror {
    ($source:ident, $mirror:ident, { $($variant:ident),+ $(,)? }) => {{
        // A variant added to the source makes this match non-exhaustive.
        let _: fn(&$source) = |value| {
            let _ = match value {
                $($source::$variant => stringify!($variant),)+
            };
        };
        // A variant missing from (or extra in) the mirror breaks this match.
        let _: fn($mirror) = |mirror| {
            let _ = match mirror {
                $($mirror::$variant => stringify!($variant),)+
            };
        };
    }};
}

#[test]
fn every_mirror_declaration_is_checked() {
    // The guard is a hand-maintained list: a new mirror declaration that is
    // not registered here would be silently unprotected again.
    let declarations = [
        include_str!("api/runtime.rs"),
        include_str!("api/settings.rs"),
        include_str!("api/git.rs"),
        include_str!("api/toolchain.rs"),
        include_str!("api/lsp.rs"),
        include_str!("api/terminal.rs"),
        include_str!("api/project.rs"),
        include_str!("api/search.rs"),
        include_str!("api/build.rs"),
    ];
    let guard = include_str!("mirror_tests.rs");
    // Only the test bodies are scanned: the import at the top lists every
    // type even when its check was removed.
    let invocations: String = guard.split("#[test]").skip(1).collect();
    let tokens: Vec<&str> = invocations
        .split(|character: char| !(character.is_alphanumeric() || character == '_'))
        .filter(|token| !token.is_empty())
        .collect();

    let declared: Vec<&str> = declarations
        .iter()
        .flat_map(|source| source.split("frb(mirror(").skip(1))
        .map(|rest| {
            let length = rest
                .find(|character: char| !(character.is_alphanumeric() || character == '_'))
                .unwrap_or(rest.len());
            &rest[..length]
        })
        .collect();

    assert!(!declared.is_empty(), "the mirror declarations are found");
    for name in declared {
        assert!(
            tokens.contains(&name),
            "the mirror of `{name}` is declared but not checked"
        );
    }
}

#[test]
fn runtime_mirrors_cover_every_field() {
    check_struct_mirror!(AppRuntimePaths, _AppRuntimePaths, {
        files_dir,
        support_dir,
        cache_dir,
        tmp_dir,
        native_lib_dir,
        projects_root,
        external_projects_root,
        config_dir,
        ca_bundle_path,
    });
    check_struct_mirror!(TextPosition, _TextPosition, { line, column });
    check_struct_mirror!(TextRange, _TextRange, { start, end });
}

#[test]
#[expect(
    clippy::too_many_lines,
    reason = "the mirror checks are one table of the settings shape"
)]
fn settings_mirrors_cover_every_field() {
    check_struct_mirror!(AppearanceSettings, _AppearanceSettings, {
        theme_id,
        font_family,
        locale,
        show_welcome_banner,
    });
    check_struct_mirror!(LayoutSettings, _LayoutSettings, {
        ui_size,
        editor_bar_layout,
        editor_bar_height,
        terminal_keys_layout,
        terminal_bar_height,
        handedness,
        status_footer_mode,
        footer_show_diagnostics,
        footer_show_cursor,
        footer_show_encoding,
        footer_show_lsp,
        footer_show_language,
    });
    check_struct_mirror!(EditorSettings, _EditorSettings, {
        font_size,
        line_numbers,
        code_folding,
        indent_guides,
        active_line,
        bracket_matching,
        auto_close_brackets,
        highlight_whitespace,
        autocomplete,
        word_wrap,
        hide_dotfiles,
        auto_save_before_run,
    });
    check_struct_mirror!(TerminalCwdPreset, _TerminalCwdPreset, {
        id,
        label,
        path,
    });
    check_struct_mirror!(TerminalSettings, _TerminalSettings, {
        theme_id,
        font_size,
        show_extra_keys,
        cursor_blink,
        show_path_strip,
        default_cwd,
        cwd_presets,
    });
    check_struct_mirror!(GitSettings, _GitSettings, {
        author_name,
        author_email,
    });
    check_struct_mirror!(StorageSettings, _StorageSettings, {
        use_external_projects_root,
    });
    check_struct_mirror!(SshProfile, _SshProfile, {
        id,
        label,
        host,
        port,
        username,
        auth_method,
        private_key_path,
    });
    check_struct_mirror!(SshSettings, _SshSettings, {
        profiles,
    });
    check_struct_mirror!(AdvancedSettings, _AdvancedSettings, {
        toolchain_repo,
        toolchain_release_tag,
        toolchain_install_dir,
        use_github_token_for_releases,
        max_concurrent_downloads,
        keep_downloaded_archives,
    });
    check_struct_mirror!(CustomTheme, _CustomTheme, {
        id,
        name,
        is_dark,
        background,
        surface,
        card,
        primary,
        accent,
        text,
        text_dark,
        border,
        error,
        warning,
        success,
    });
    check_struct_mirror!(RustCargoSettings, _RustCargoSettings, {
        rustflags,
        cargo_jobs,
        offline,
        locked,
        incremental,
        check_command,
        term_color,
        term_verbose,
        http_timeout_secs,
        rustc_wrapper,
        rust_backtrace,
        extra_cargo_args,
        extra_env,
    });
    check_struct_mirror!(RustAnalyzerSettings, _RustAnalyzerSettings, {
        memory_preset,
        lru_capacity,
        num_threads,
        cache_priming,
        diagnostics_enable,
        diagnostics_experimental,
        diagnostics_disabled,
        live_diagnostics_pull,
        check_on_save,
        check_command,
        check_all_targets,
        check_extra_args,
        build_scripts_enable,
        proc_macro_enable,
        cargo_all_features,
        cargo_no_default_features,
        cargo_features,
        cargo_target_override,
        completion_autoimport,
        completion_postfix,
        completion_callable_snippets,
        inlay_hints_enable,
        inlay_type_hints,
        inlay_parameter_hints,
        inlay_chaining_hints,
        inlay_binding_mode_hints,
        semantic_tokens_enable,
        rustfmt_extra_args,
        lens_enable,
        log_level,
    });
    check_struct_mirror!(IdeSettings, _IdeSettings, {
        appearance,
        layout,
        editor,
        terminal,
        git,
        storage,
        ssh,
        advanced,
        rust_cargo,
        rust_analyzer,
        custom_themes,
    });
    check_struct_mirror!(SettingsPatch, _SettingsPatch, {
        theme_id,
        font_family,
        locale,
        show_welcome_banner,
        ui_size,
        editor_bar_layout,
        editor_bar_height,
        terminal_keys_layout,
        terminal_bar_height,
        handedness,
        status_footer_mode,
        footer_show_diagnostics,
        footer_show_cursor,
        footer_show_encoding,
        footer_show_lsp,
        footer_show_language,
        editor_font_size,
        line_numbers,
        code_folding,
        indent_guides,
        active_line,
        bracket_matching,
        auto_close_brackets,
        highlight_whitespace,
        autocomplete,
        word_wrap,
        hide_dotfiles,
        auto_save_before_run,
        terminal_theme_id,
        terminal_font_size,
        show_extra_keys,
        cursor_blink,
        show_path_strip,
        terminal_default_cwd,
        terminal_cwd_presets,
        git_author_name,
        git_author_email,
        use_external_projects_root,
        ssh_profiles,
        toolchain_repo,
        toolchain_release_tag,
        toolchain_install_dir,
        use_github_token_for_releases,
        max_concurrent_downloads,
        keep_downloaded_archives,
        rustflags,
        cargo_jobs,
        cargo_offline,
        cargo_locked,
        cargo_incremental,
        cargo_check_command,
        cargo_term_color,
        cargo_term_verbose,
        cargo_http_timeout_secs,
        rustc_wrapper,
        rust_backtrace,
        extra_cargo_args,
        extra_env,
        ra_memory_preset,
        ra_lru_capacity,
        ra_num_threads,
        ra_cache_priming,
        ra_diagnostics_enable,
        ra_diagnostics_experimental,
        ra_diagnostics_disabled,
        ra_live_diagnostics_pull,
        ra_check_on_save,
        ra_check_command,
        ra_check_all_targets,
        ra_check_extra_args,
        ra_build_scripts_enable,
        ra_proc_macro_enable,
        ra_cargo_all_features,
        ra_cargo_no_default_features,
        ra_cargo_features,
        ra_cargo_target_override,
        ra_completion_autoimport,
        ra_completion_postfix,
        ra_completion_callable_snippets,
        ra_inlay_hints_enable,
        ra_inlay_type_hints,
        ra_inlay_parameter_hints,
        ra_inlay_chaining_hints,
        ra_inlay_binding_mode_hints,
        ra_semantic_tokens_enable,
        ra_rustfmt_extra_args,
        ra_lens_enable,
        ra_log_level,
        custom_themes,
    });
}

#[test]
fn git_mirrors_cover_every_field() {
    check_enum_mirror!(GitChangeKind, _GitChangeKind, {
        Added,
        Modified,
        Deleted,
        Renamed,
        Copied,
        Typechange,
        Untracked,
        Conflicted,
    });
    check_struct_mirror!(GitFileEntry, _GitFileEntry, {
        path,
        old_path,
        kind,
        is_dir,
    });
    check_enum_mirror!(GitRepoState, _GitRepoState, {
        Clean,
        Merge,
        Revert,
        CherryPick,
        Bisect,
        Rebase,
        RebaseInteractive,
        RebaseMerge,
        ApplyMailbox,
        Other,
    });
    check_struct_mirror!(GitStatus, _GitStatus, {
        branch,
        is_detached,
        is_unborn,
        head_oid,
        upstream,
        repo_state,
        is_clean,
        staged,
        unstaged,
        untracked,
        conflicted,
        ahead,
        behind,
        stash_count,
    });
    check_struct_mirror!(GitBranch, _GitBranch, {
        name,
        is_current,
        is_remote,
        remote_name,
        upstream,
        ahead,
        behind,
        target_short_id,
        last_commit_summary,
        last_commit_time_secs,
    });
    check_struct_mirror!(GitTag, _GitTag, {
        name,
        target_id,
        target_full_hash,
        is_annotated,
        tagger,
        message,
        timestamp_secs,
    });
    check_struct_mirror!(GitRemote, _GitRemote, {
        name,
        fetch_url,
        push_url,
    });
    check_struct_mirror!(GitStashEntry, _GitStashEntry, {
        index,
        message,
        oid,
        timestamp_secs,
    });
    check_struct_mirror!(GitCommitInfo, _GitCommitInfo, {
        id,
        full_hash,
        author,
        email,
        message,
        body,
        timestamp_secs,
        parents,
        refs,
    });
    check_struct_mirror!(GitCommitFileStat, _GitCommitFileStat, {
        path,
        old_path,
        kind,
        added,
        removed,
        is_binary,
    });
    check_struct_mirror!(GitCommitDetail, _GitCommitDetail, {
        info,
        files_changed,
        insertions,
        deletions,
        files,
    });
    check_struct_mirror!(GitCommitOptions, _GitCommitOptions, {
        message,
        stage_all,
        amend,
        author_name,
        author_email,
    });
    check_enum_mirror!(GitPullMode, _GitPullMode, {
        FastForwardOnly,
        Merge,
        Rebase,
    });
    check_struct_mirror!(GitPullOutcome, _GitPullOutcome, {
        succeeded,
        summary,
        updated_oid,
        conflicts,
    });
    check_struct_mirror!(GitPushOptions, _GitPushOptions, {
        remote,
        branch,
        set_upstream,
        force_with_lease,
        push_tags,
        username,
        pat,
    });
    check_enum_mirror!(GitResetMode, _GitResetMode, {
        Soft,
        Mixed,
        Hard,
    });
    check_enum_mirror!(GitDiscardScope, _GitDiscardScope, {
        Unstaged,
        All,
    });
    check_enum_mirror!(GitHunkAction, _GitHunkAction, {
        Stage,
        Unstage,
        Discard,
    });
    check_enum_mirror!(GitConflictStrategy, _GitConflictStrategy, {
        Ours,
        Theirs,
        MarkResolved,
    });
    check_struct_mirror!(GitHistoryQuery, _GitHistoryQuery, {
        limit,
        skip,
        all_refs,
        ref_name,
        search,
    });
    check_enum_mirror!(GitDiffLineKind, _GitDiffLineKind, {
        Context,
        Added,
        Removed,
    });
    check_struct_mirror!(InlineSpan, _InlineSpan, { start, end });
    check_struct_mirror!(GitDiffLine, _GitDiffLine, {
        kind,
        old_lineno,
        new_lineno,
        content,
        inline_spans,
    });
    check_struct_mirror!(GitDiffHunk, _GitDiffHunk, {
        header,
        old,
        new,
        lines,
    });
    check_struct_mirror!(HunkRange, _HunkRange, {
        start,
        lines,
    });
    check_struct_mirror!(GitDiffFile, _GitDiffFile, {
        path,
        old_path,
        status,
        added,
        removed,
        is_binary,
        hunks,
    });
    check_struct_mirror!(GitDiff, _GitDiff, {
        files,
        added,
        removed,
    });
}

#[test]
fn toolchain_mirrors_cover_every_field() {
    check_struct_mirror!(ToolchainInfo, _ToolchainInfo, {
        install_path,
        disk_usage_mb,
        rustc,
        cargo,
        rust_analyzer,
    });
    check_struct_mirror!(ToolInfo, _ToolInfo, {
        available,
        version,
    });
    check_enum_mirror!(ToolchainStage, _ToolchainStage, {
        Downloading,
        Verifying,
        Done,
    });
    check_struct_mirror!(ToolchainProgress, _ToolchainProgress, {
        stage,
        received,
        total,
        message,
        path,
        sha256,
    });
}

#[test]
fn lsp_mirrors_cover_every_field() {
    check_enum_mirror!(LspCompletionKind, _LspCompletionKind, {
        Text,
        Method,
        Function,
        Constructor,
        Field,
        Variable,
        Class,
        Interface,
        Module,
        Property,
        Unit,
        Value,
        Enum,
        Keyword,
        Snippet,
        Color,
        File,
        Reference,
        Folder,
        EnumMember,
        Constant,
        Struct,
        Event,
        Operator,
        TypeParameter,
    });
    check_struct_mirror!(LspCompletionItem, _LspCompletionItem, {
        label,
        kind,
        detail,
        documentation,
        insert_text,
    });
    check_enum_mirror!(LspDiagnosticSeverity, _LspDiagnosticSeverity, {
        Error,
        Warning,
        Information,
        Hint,
    });
    check_struct_mirror!(LspDiagnostic, _LspDiagnostic, {
        file_path,
        range,
        severity,
        message,
        source,
        code,
    });
    check_struct_mirror!(LspDiagnosticsUpdate, _LspDiagnosticsUpdate, {
        file_path,
        diagnostics,
    });
    check_struct_mirror!(LspHoverInfo, _LspHoverInfo, { markdown, range });
    check_struct_mirror!(LspLocation, _LspLocation, { file_path, range });
    check_struct_mirror!(LspTextEdit, _LspTextEdit, { range, new_text });
    check_struct_mirror!(LspFileEdit, _LspFileEdit, { file_path, edits });
    check_struct_mirror!(LspCodeAction, _LspCodeAction, {
        title,
        kind,
        is_preferred,
        edits,
    });
    check_struct_mirror!(LspSignatureHelp, _LspSignatureHelp, {
        label,
        documentation,
        parameters,
        active_parameter,
    });
    check_struct_mirror!(LspDocumentSymbol, _LspDocumentSymbol, {
        name,
        detail,
        kind,
        range,
        selection_range,
        children,
    });
    check_struct_mirror!(LspDocumentHighlight, _LspDocumentHighlight, { range, kind });
    check_struct_mirror!(LspInlayHint, _LspInlayHint, {
        position,
        label,
        kind,
    });
    check_struct_mirror!(LspSemanticTokenData, _LspSemanticTokenData, {
        line,
        start_char,
        length,
        token_type,
        token_modifiers,
    });
    check_struct_mirror!(LspSemanticTokensResult, _LspSemanticTokensResult, {
        legend_types,
        legend_modifiers,
        tokens,
    });
}

#[test]
fn terminal_mirrors_cover_every_field() {
    check_struct_mirror!(TerminalSessionInfo, _TerminalSessionInfo, {
        id,
        label,
        cwd,
        command,
        is_alive,
    });
    let _: fn(TerminalEvent) -> _TerminalEvent = |value| match value {
        TerminalEvent::Output(bytes) => _TerminalEvent::Output(bytes),
        TerminalEvent::Exited(code) => _TerminalEvent::Exited(code),
        TerminalEvent::Error(message) => _TerminalEvent::Error(message),
    };
    let _: fn(_TerminalEvent) -> TerminalEvent = |mirror| match mirror {
        _TerminalEvent::Output(bytes) => TerminalEvent::Output(bytes),
        _TerminalEvent::Exited(code) => TerminalEvent::Exited(code),
        _TerminalEvent::Error(message) => TerminalEvent::Error(message),
    };
}

#[test]
fn project_mirrors_cover_every_field() {
    check_enum_mirror!(ProjectType, _ProjectType, {
        Binary,
        Library,
        Workspace,
    });
    check_enum_mirror!(RustEdition, _RustEdition, {
        E2015,
        E2018,
        E2021,
        E2024,
    });
    check_struct_mirror!(ProjectMetadata, _ProjectMetadata, {
        name,
        language,
        project_type,
        edition,
        created_at,
        last_edited_at,
        pin,
        archived_at,
    });
    check_struct_mirror!(ProjectInfo, _ProjectInfo, {
        id,
        path,
        metadata,
        target_binary,
    });
    check_struct_mirror!(ProjectDescriptor, _ProjectDescriptor, {
        name,
        parent_dir,
        project_type,
        edition,
        author,
        initialize_git,
        custom_template_id,
    });
    check_struct_mirror!(ProjectTemplateInfo, _ProjectTemplateInfo, {
        id,
        name,
        category,
        description,
        author,
        tags,
        project_type,
        files,
    });
}

#[test]
fn search_mirrors_cover_every_field() {
    let _: fn(MatchLocation) -> _MatchLocation = |value| match value {
        MatchLocation::File => _MatchLocation::File,
        MatchLocation::Line { line, column } => _MatchLocation::Line { line, column },
    };
    let _: fn(_MatchLocation) -> MatchLocation = |mirror| match mirror {
        _MatchLocation::File => MatchLocation::File,
        _MatchLocation::Line { line, column } => MatchLocation::Line { line, column },
    };
    check_struct_mirror!(SearchMatch, _SearchMatch, {
        path,
        location,
        line_text,
        score,
    });
    check_enum_mirror!(FsEventKind, _FsEventKind, {
        Created,
        Modified,
        Removed,
        Renamed,
    });
    check_struct_mirror!(FsEvent, _FsEvent, { kind, paths });
    check_struct_mirror!(FuzzyMatch, _FuzzyMatch, {
        path,
        score,
        indices,
    });
}

#[test]
#[allow(clippy::too_many_lines)]
fn build_mirrors_cover_every_field() {
    check_enum_mirror!(BuildCommand, _BuildCommand, {
        Check,
        Build,
        Run,
        Test,
        Clean,
    });
    check_enum_mirror!(BuildProfile, _BuildProfile, {
        Debug,
        Release,
    });
    check_enum_mirror!(CompilerLevel, _CompilerLevel, {
        Error,
        Warning,
        Note,
        Help,
        FailureNote,
        Ice,
    });
    check_struct_mirror!(CompilerMessage, _CompilerMessage, {
        level,
        message,
        file_path,
        range,
        rendered,
    });
    check_struct_mirror!(BuildOutcome, _BuildOutcome, {
        success,
        exit_code,
        duration_ms,
    });
    check_struct_mirror!(BuildResult, _BuildResult, {
        outcome,
        messages,
        raw_output,
    });
    check_enum_mirror!(BuildPhase, _BuildPhase, {
        Checking,
        ResolvingDependencies,
        Downloading,
        Compiling,
        Linking,
        Running,
        TestsPassed,
        Succeeded,
        Failed,
        Cancelled,
    });
    let _: fn(BuildEvent) -> _BuildEvent = |value| match value {
        BuildEvent::Output { line } => _BuildEvent::Output { line },
        BuildEvent::Diagnostic { message } => _BuildEvent::Diagnostic { message },
        BuildEvent::Phase {
            phase,
            detail,
            passed_count,
        } => _BuildEvent::Phase {
            phase,
            detail,
            passed_count,
        },
        BuildEvent::ToolMissing { tool, message } => _BuildEvent::ToolMissing { tool, message },
        BuildEvent::Finished { outcome } => _BuildEvent::Finished { outcome },
    };
    let _: fn(_BuildEvent) -> BuildEvent = |mirror| match mirror {
        _BuildEvent::Output { line } => BuildEvent::Output { line },
        _BuildEvent::Diagnostic { message } => BuildEvent::Diagnostic { message },
        _BuildEvent::Phase {
            phase,
            detail,
            passed_count,
        } => BuildEvent::Phase {
            phase,
            detail,
            passed_count,
        },
        _BuildEvent::ToolMissing { tool, message } => BuildEvent::ToolMissing { tool, message },
        _BuildEvent::Finished { outcome } => BuildEvent::Finished { outcome },
    };
    check_enum_mirror!(CargoTargetKind, _CargoTargetKind, {
        Bin,
        Example,
        Lib,
        Test,
        Bench,
    });
    check_struct_mirror!(CargoTarget, _CargoTarget, {
        name,
        kind,
        src_path,
        required_features,
        is_cdylib,
    });
    check_struct_mirror!(CargoProject, _CargoProject, {
        package_name,
        version,
        edition,
        manifest_dir,
        is_workspace,
        targets,
        is_native_game,
    });
}
