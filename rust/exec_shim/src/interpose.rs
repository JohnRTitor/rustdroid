//! The interposed exec and readlink symbols.
//!
//! Every symbol calls the raw syscalls of [`crate::syscall`]: the libc
//! implementation would call the interposed symbol again and recurse.
//! The paths and shebangs are rewritten by [`crate::rewrite`].
//!
//! Like the libc functions they replace, the entry points read `environ`
//! without synchronisation: the process environment must not be modified
//! concurrently.

use core::{
    ffi::{c_char, c_int},
    ptr,
};

use crate::{
    rewrite::{self, MAX_PATH, MAX_SHEBANG},
    syscall::{self, Error},
};

// SAFETY: both symbols are provided by the libc of every Android process and
// the declarations match its C types (`char **environ`, `int *__errno(void)`);
// every use is an `unsafe` block with its own justification.
unsafe extern "C" {
    /// The environment of the process (provided by libc).
    static mut environ: *mut *mut c_char;
    /// The errno location of the current thread (provided by libc).
    fn __errno() -> *mut c_int;
}

/// The maximum number of arguments of an exec.
const MAX_ARGS: usize = 1024;

/// The maximum number of environment entries copied when rewriting `envp`.
const MAX_ENV: usize = 512;

/// The environment variable that disables the interposer.
const OPTOUT: &[u8] = b"RUSTDROID_EXEC_OPTOUT";
/// The environment variable with the `bin` directory of the toolchain.
const TOOLCHAIN_BIN: &[u8] = b"RUSTDROID_TOOLCHAIN_BIN";
/// The environment variable with the original `/proc/self/exe` path.
const PROC_SELF_EXE: &[u8] = b"RUSTDROID_EXEC__PROC_SELF_EXE";
/// The `KEY=` prefix of [`PROC_SELF_EXE`].
const PROC_SELF_EXE_PREFIX: &[u8] = b"RUSTDROID_EXEC__PROC_SELF_EXE=";

/// Writes a message to stderr when `RUSTDROID_EXEC_DEBUG` is set.
///
/// # Safety
///
/// The process environment must not be modified concurrently: the debug flag
/// is read from `environ`.
unsafe fn debug(message: &[u8]) {
    // SAFETY: `environ` is the libc environment array and the caller
    // guarantees it is not modified concurrently (see the function docs).
    if unsafe { env_value(environ as *const *const c_char, b"RUSTDROID_EXEC_DEBUG") }.is_none() {
        return;
    }
    // SAFETY: `message` is a valid slice and the static newline is a valid
    // buffer; the stderr descriptor is the kernel's to validate. A failed
    // debug write has nothing to report it to.
    unsafe {
        let _ = syscall::write(2, message.as_ptr(), message.len());
        let _ = syscall::write(2, b"\n".as_ptr(), 1);
    }
}

/// Sets the errno of the current thread.
///
/// # Safety
///
/// The process must link libc: `__errno` must return the calling thread's
/// errno pointer.
unsafe fn set_errno(error: Error) {
    // SAFETY: libc provides `__errno`: it returns the valid thread-local
    // `int *` of the current thread.
    let location = unsafe { __errno() };
    if !location.is_null() {
        // SAFETY: the pointer was checked for null and comes from `__errno`,
        // so it points at the writable errno of the current thread.
        unsafe { *location = error.into_raw() };
    }
}

/// Reads the errno of the current thread.
///
/// # Safety
///
/// The process must link libc: `__errno` must return the calling thread's
/// errno pointer.
unsafe fn current_errno() -> Error {
    // SAFETY: libc provides `__errno`: it returns the valid thread-local
    // `int *` of the current thread.
    let location = unsafe { __errno() };
    if location.is_null() {
        return Error::ENOENT;
    }
    // SAFETY: `location` was checked for null and points to the calling
    // thread's errno value.
    Error::new(unsafe { *location })
}

/// Reports a failed syscall result as `-1` with the errno set.
///
/// # Safety
///
/// The process must link libc (see [`set_errno`]). `result` should be a
/// failed syscall result whose errno has not been handled yet: the errno is
/// taken from it. A successful exec never returns.
unsafe fn report(result: Result<usize, Error>) -> c_int {
    if let Err(error) = result {
        // SAFETY: the process links libc (see `set_errno`).
        unsafe { set_errno(error) };
    }
    -1
}

/// A descriptor from a syscall result.
///
/// A valid descriptor is a small non-negative `int`: the fallback `-1` is
/// rejected by the kernel as `EBADF` instead of being mistaken for a real one.
fn descriptor(result: usize) -> c_int {
    i32::try_from(result).unwrap_or(-1)
}

/// Reads a NUL terminated C string.
///
/// # Safety
///
/// `pointer` must be null or point at a NUL terminated string. The returned
/// slice borrows from that memory and is valid only while it stays valid and
/// unmodified.
unsafe fn c_str<'a>(pointer: *const c_char) -> Option<&'a [u8]> {
    if pointer.is_null() {
        return None;
    }
    let mut length = 0usize;
    // The scan is bounded so that a broken pointer is not followed forever; a
    // value longer than the bound is treated as unusable.
    while length <= MAX_PATH * 4 {
        // SAFETY: the caller guarantees `pointer` points at a NUL terminated
        // string; the scan stops at the terminator and at the length bound.
        if unsafe { *pointer.add(length) } == 0 {
            // SAFETY: the bytes up to `length` were read just above, so they
            // belong to the string the caller guarantees; the slice is valid
            // only while the string stays valid (see the function docs).
            return Some(unsafe { core::slice::from_raw_parts(pointer.cast::<u8>(), length) });
        }
        length += 1;
    }
    None
}

/// The value of the environment variable [name], `None` when it is unset.
///
/// # Safety
///
/// `envp` must be null or a valid array of NUL terminated strings that ends
/// with a null pointer. The returned slice borrows from that array and is
/// valid only while it stays valid and unmodified.
unsafe fn env_value<'a>(envp: *const *const c_char, name: &[u8]) -> Option<&'a [u8]> {
    if envp.is_null() {
        return None;
    }
    let mut index = 0usize;
    loop {
        // SAFETY: the caller guarantees `envp` is a valid array of C strings
        // that ends with a null pointer; `index` only advances over non-null
        // entries.
        let entry = unsafe { *envp.add(index) };
        if entry.is_null() {
            return None;
        }
        // SAFETY: every non-null entry of the array is a NUL terminated
        // string, as the caller guarantees.
        if let Some(value) = unsafe { c_str(entry) }
            && value.len() > name.len()
            && value[name.len()] == b'='
            && &value[..name.len()] == name
        {
            return Some(&value[name.len() + 1..]);
        }
        index += 1;
    }
}

/// Copies [path] into [buffer] and appends the NUL terminator.
fn terminated<'a>(path: &[u8], buffer: &'a mut [u8]) -> Option<&'a [u8]> {
    if path.len() >= buffer.len() {
        return None;
    }
    buffer[..path.len()].copy_from_slice(path);
    buffer[path.len()] = 0;
    Some(&buffer[..=path.len()])
}

/// Whether [path] exists (without opening it).
///
/// # Safety
///
/// No precondition: the path is a slice and the syscall arguments are built
/// from it. The function is `unsafe` because it issues a raw syscall.
unsafe fn exists(path: &[u8]) -> bool {
    let mut buffer = [0u8; MAX_PATH + 1];
    let Some(path) = terminated(path, &mut buffer) else {
        return false;
    };
    // SAFETY: `path` is the NUL terminated buffer built by `terminated` just
    // above; mode 0 checks existence only (`F_OK`).
    unsafe { syscall::faccessat(syscall::AT_FDCWD, path.as_ptr(), 0, 0) }.is_ok()
}

/// Reads up to `MAX_SHEBANG` bytes from the start of [target].
///
/// # Safety
///
/// `target` must be a NUL terminated path.
unsafe fn read_header<'a>(target: &[u8], out: &'a mut [u8; MAX_SHEBANG]) -> Option<&'a [u8]> {
    // SAFETY: `target` is NUL terminated (see the function docs); the flags
    // are constants and the mode is unused without a create flag.
    let result = unsafe {
        syscall::openat(
            syscall::AT_FDCWD,
            target.as_ptr(),
            syscall::O_RDONLY | syscall::O_NONBLOCK | syscall::O_CLOEXEC,
            0,
        )
    };
    let Ok(fd) = result else {
        return None;
    };
    // SAFETY: `out` is a live buffer of `MAX_SHEBANG` bytes and `fd` is the
    // descriptor of the successful open above.
    let read = unsafe { syscall::read(descriptor(fd), out.as_mut_ptr(), MAX_SHEBANG) };
    // SAFETY: `fd` comes from the successful open above and is closed once.
    let _ = unsafe { syscall::close(descriptor(fd)) };
    let Ok(read) = read else {
        return None;
    };
    (read > 0).then_some(&out[..read])
}

/// Formats `RUSTDROID_EXEC__PROC_SELF_EXE=<abs_target>\0` into [out].
///
/// Relative paths are resolved against `getcwd` when possible so that
/// `/proc/self/exe` reports an absolute path (as Linux/Android normally do).
///
/// # Safety
///
/// No memory precondition beyond valid slices.
unsafe fn format_proc_self_exe(target: &[u8], out: &mut [u8; MAX_PATH + 32]) -> Option<usize> {
    let prefix_len = PROC_SELF_EXE_PREFIX.len();
    let out_len = out.len();
    out[..prefix_len].copy_from_slice(PROC_SELF_EXE_PREFIX);

    let path_out = &mut out[prefix_len..out_len - 1];
    let path_len = if target.starts_with(b"/") {
        if target.len() > path_out.len() {
            return None;
        }
        path_out[..target.len()].copy_from_slice(target);
        target.len()
    } else {
        let mut cwd_buf = [0u8; MAX_PATH];
        // SAFETY: `cwd_buf` is writable for `cwd_buf.len()` bytes.
        let cwd_len = unsafe { syscall::getcwd(cwd_buf.as_mut_ptr(), cwd_buf.len()) }.ok()?;
        // Linux `getcwd` includes the trailing NUL byte in the returned length.
        let cwd = cwd_buf[..cwd_len]
            .strip_suffix(b"\0")
            .unwrap_or(&cwd_buf[..cwd_len]);
        rewrite::resolve_abs_path(path_out, cwd, target)?
    };

    let end = prefix_len + path_len;
    out[end] = 0;
    Some(end)
}

/// Copies [envp] into [`new_envp`], setting `RUSTDROID_EXEC__PROC_SELF_EXE` to
/// [`proc_self_exe_entry`] (replacing any previous entry).
///
/// Returns [envp] unchanged if [envp] exceeds `MAX_ENV - 2`.
///
/// # Safety
///
/// `envp` must be null or a valid null-terminated array of C strings.
unsafe fn build_envp_with_entry(
    envp: *const *const c_char,
    proc_self_exe_entry: *const c_char,
    new_envp: &mut [*const c_char; MAX_ENV],
) -> *const *const c_char {
    let mut count = 0usize;
    let mut replaced = false;

    if !envp.is_null() {
        let mut index = 0usize;
        loop {
            // SAFETY: `envp` is a valid null-terminated array of C strings.
            let entry = unsafe { *envp.add(index) };
            if entry.is_null() {
                break;
            }
            if count >= MAX_ENV - 2 {
                return envp;
            }
            // SAFETY: every non-null entry in `envp` is a C string.
            let is_proc_self = unsafe { c_str(entry) }
                .is_some_and(|bytes| bytes.starts_with(PROC_SELF_EXE_PREFIX));
            if is_proc_self {
                if !replaced {
                    new_envp[count] = proc_self_exe_entry;
                    count += 1;
                    replaced = true;
                }
            } else {
                new_envp[count] = entry;
                count += 1;
            }
            index += 1;
        }
    }

    if !replaced {
        new_envp[count] = proc_self_exe_entry;
        count += 1;
    }
    new_envp[count] = ptr::null();
    new_envp.as_ptr()
}

/// Copies [envp] into [`new_envp`] without any `RUSTDROID_EXEC__PROC_SELF_EXE=`
/// entry.
///
/// Returns [envp] unchanged when the variable is absent or when [envp] exceeds
/// `MAX_ENV - 1`.
///
/// # Safety
///
/// `envp` must be null or a valid null-terminated array of C strings.
unsafe fn strip_proc_self_exe(
    envp: *const *const c_char,
    new_envp: &mut [*const c_char; MAX_ENV],
) -> *const *const c_char {
    // SAFETY: `envp` is null or a valid null-terminated array of C strings.
    if unsafe { env_value(envp, PROC_SELF_EXE) }.is_none() {
        return envp;
    }
    let mut count = 0usize;
    let mut index = 0usize;
    loop {
        // SAFETY: `envp` is non-null (verified by `env_value` returning `Some`)
        // and null-terminated.
        let entry = unsafe { *envp.add(index) };
        if entry.is_null() {
            break;
        }
        if count >= MAX_ENV - 1 {
            return envp;
        }
        // SAFETY: every non-null entry in `envp` is a C string.
        let is_proc_self =
            unsafe { c_str(entry) }.is_some_and(|bytes| bytes.starts_with(PROC_SELF_EXE_PREFIX));
        if !is_proc_self {
            new_envp[count] = entry;
            count += 1;
        }
        index += 1;
    }
    new_envp[count] = ptr::null();
    new_envp.as_ptr()
}

/// Executes an app-data ELF64 binary through `/system/bin/linker64`.
///
/// Android 10+ (API 29+) denies `execute_no_trans` on `app_data_file` when
/// `targetSdk >= 29`, while permitting `execute_no_trans` on
/// `/system/bin/linker64` (`system_linker_exec`) and `read`/`map`/`execute` on
/// `app_data_file`.
///
/// # Safety
///
/// `target_cstr` must be NUL terminated, `target_bytes` must be the same path
/// without the NUL byte, and `argv`/`envp` must satisfy the C array contract.
unsafe fn exec_via_linker(
    target_bytes: &[u8],
    target_cstr: &[u8],
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    let mut linker_buffer = [0u8; 32];
    let Some(linker) = terminated(rewrite::SYSTEM_LINKER, &mut linker_buffer) else {
        // SAFETY: the process links libc, so `__errno` is a valid pointer.
        unsafe { set_errno(Error::ENAMETOOLONG) };
        return -1;
    };

    // Build `[argv[0] (or target), target, argv[1..], NULL]`.
    let mut new_argv = [ptr::null::<c_char>(); MAX_ARGS];
    // SAFETY: when `argv` is not null it is a valid C array.
    let first_arg = if !argv.is_null() && !(unsafe { *argv }).is_null() {
        // SAFETY: checked non-null just above.
        unsafe { *argv }
    } else {
        target_cstr.as_ptr().cast::<c_char>()
    };
    new_argv[0] = first_arg;
    new_argv[1] = target_cstr.as_ptr().cast::<c_char>();
    let mut count = 2usize;

    // SAFETY: when `argv` is not null it is a valid C array.
    if !argv.is_null() && !(unsafe { *argv }).is_null() {
        let mut index = 1usize;
        loop {
            // SAFETY: the array is null-terminated and `index` advances over
            // non-null entries only.
            let argument = unsafe { *argv.add(index) };
            if argument.is_null() {
                break;
            }
            if count == MAX_ARGS - 1 {
                // SAFETY: the process links libc, so `__errno` is a valid pointer.
                unsafe { set_errno(Error::E2BIG) };
                return -1;
            }
            new_argv[count] = argument;
            count += 1;
            index += 1;
        }
    }
    new_argv[count] = ptr::null();

    let mut proc_self_buf = [0u8; MAX_PATH + 32];
    let mut new_envp = [ptr::null::<c_char>(); MAX_ENV];
    // SAFETY: `format_proc_self_exe` handles relative paths safely and
    // `build_envp_with_entry` validates the `envp` contract.
    let final_envp = if unsafe { format_proc_self_exe(target_bytes, &mut proc_self_buf) }.is_some()
    {
        // SAFETY: `proc_self_buf` is NUL terminated and `envp` satisfies the
        // C environment array contract.
        unsafe {
            build_envp_with_entry(envp, proc_self_buf.as_ptr().cast::<c_char>(), &mut new_envp)
        }
    } else {
        envp
    };

    // SAFETY: a static message; the environment is not modified concurrently.
    unsafe { debug(b"[exec] trampoline via /system/bin/linker64") };

    // SAFETY: `linker`, `new_argv`, and `final_envp` are valid NUL terminated
    // strings / pointer arrays.
    let result = unsafe {
        syscall::execve(
            linker.as_ptr(),
            new_argv.as_ptr().cast::<*const u8>(),
            final_envp.cast::<*const u8>(),
        )
    };
    // SAFETY: a successful exec never returns; report the kernel errno.
    unsafe { report(result) }
}

/// Executes [`target_cstr`] directly when it is in a system partition, or via
/// `/system/bin/linker64` when it is an executable ELF64 in app-data storage.
///
/// # Safety
///
/// `target_cstr` must be NUL terminated, `target_bytes` must be the same path
/// without the NUL byte, and `argv`/`envp` must satisfy the C array contract.
unsafe fn exec_binary(
    target_bytes: &[u8],
    target_cstr: &[u8],
    header: Option<&[u8]>,
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> Result<usize, Error> {
    if !rewrite::is_direct_exec_path(target_bytes) {
        let mut fallback_header = [0u8; MAX_SHEBANG];
        let header = match header {
            Some(existing) => Some(existing),
            // SAFETY: `target_cstr` is NUL terminated.
            None => unsafe { read_header(target_cstr, &mut fallback_header) },
        };
        if header.is_some_and(rewrite::is_elf64)
            // Preserve Unix execute permission semantics before handing the
            // file to `/system/bin/linker64`, which only requires read+map.
            // SAFETY: `target_cstr` is NUL terminated.
            && unsafe {
                syscall::faccessat(syscall::AT_FDCWD, target_cstr.as_ptr(), syscall::X_OK, 0)
            }
            .is_ok()
        {
            // SAFETY: `target_bytes`, `target_cstr`, `argv`, and `envp` satisfy
            // the contract of `exec_via_linker`.
            let _ = unsafe { exec_via_linker(target_bytes, target_cstr, argv, envp) };
            // SAFETY: `exec_via_linker` failed and stored errno.
            return Err(unsafe { current_errno() });
        }
    }

    let mut clean_envp = [ptr::null::<c_char>(); MAX_ENV];
    // System binaries run directly (their real `/proc/self/exe` is correct),
    // so do not leak a stale `RUSTDROID_EXEC__PROC_SELF_EXE` from a parent.
    // SAFETY: `envp` is null or a valid null-terminated array of C strings.
    let final_envp = if rewrite::is_direct_exec_path(target_bytes) {
        // SAFETY: `envp` is null or a valid null-terminated array of C strings.
        unsafe { strip_proc_self_exe(envp, &mut clean_envp) }
    } else {
        envp
    };

    // SAFETY: `target_cstr` is NUL terminated and `argv`/`final_envp` are null
    // or valid C arrays.
    unsafe {
        syscall::execve(
            target_cstr.as_ptr(),
            argv.cast::<*const u8>(),
            final_envp.cast::<*const u8>(),
        )
    }
}

/// Executes [path] with the rewrites of the shim.
///
/// The shebang of a script is resolved here: the kernel would execute the
/// interpreter it names directly, without a chance to rewrite it.
///
/// # Safety
///
/// `argv` and `envp` must be null or valid C argument and environment arrays:
/// every entry is a NUL terminated string and the array ends with a null
/// pointer, exactly as `execve` receives them. The process environment must
/// not be modified concurrently: it is read through `environ`.
unsafe fn exec_rewritten(
    path: &[u8],
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    let mut path_buffer = [0u8; MAX_PATH + 1];
    let mut rewritten = [0u8; MAX_PATH];

    // 1. The shell and 2. the toolchain.
    let target: &[u8] = if let Some(shell) = rewrite::rewrite_shell(path) {
        shell
    } else {
        // SAFETY: `environ` is the libc environment array and the caller
        // guarantees it is not modified concurrently (see the function docs).
        let toolchain = unsafe { env_value(environ as *const *const c_char, TOOLCHAIN_BIN) };
        match rewrite::rewrite_toolchain(
            path,
            toolchain,
            // SAFETY: `exists` has no precondition besides a valid slice, and
            // `candidate` is a slice of the rewriter.
            |candidate| unsafe { exists(candidate) },
            &mut rewritten,
        ) {
            Some(length) => {
                // SAFETY: a static message; the environment is not modified
                // concurrently (see the function docs).
                unsafe { debug(b"[exec] toolchain path rewritten") };
                &rewritten[..length]
            }
            None => path,
        }
    };

    let Some(target_cstr) = terminated(target, &mut path_buffer) else {
        // SAFETY: the process links libc, so `__errno` is a valid pointer.
        unsafe { set_errno(Error::ENAMETOOLONG) };
        return -1;
    };

    let mut header_buf = [0u8; MAX_SHEBANG];
    // SAFETY: `target_cstr` is NUL terminated.
    let header = unsafe { read_header(target_cstr, &mut header_buf) };

    // 3. A script: run its interpreter with the script as the first argument.
    // SAFETY: `target_cstr` is NUL terminated and `argv`/`envp` satisfy the C
    // array contract (see the function docs).
    if let Some(content) = header
        // SAFETY: `target_cstr` is NUL terminated and `argv`/`envp` satisfy the
        // C array contract (see the function docs).
        && let Some(result) = unsafe { exec_if_script(target_cstr, content, argv, envp) }
    {
        return result;
    }

    // SAFETY: `target` and `target_cstr` match, and `argv`/`envp` satisfy the
    // C array contract.
    let result = unsafe { exec_binary(target, target_cstr, header, argv, envp) };
    if result == Err(Error::ENOEXEC) {
        // A script without a shebang runs through the shell, like execvp
        // does.
        // SAFETY: same contract as above: `target_cstr` is NUL terminated and
        // the arrays are valid.
        return unsafe { exec_shell_fallback(target_cstr, argv, envp) };
    }
    // SAFETY: the exec above failed (a successful exec never returns) and its
    // errno has not been handled yet.
    unsafe { report(result) }
}

/// Runs the interpreter of the script at [target] whose header is [content],
/// returning `None` when the file is not a script.
///
/// # Safety
///
/// `target` must be a NUL terminated path and `argv` and `envp` must be null
/// or valid C argument and environment arrays, as described for
/// [`exec_rewritten`].
unsafe fn exec_if_script(
    target: &[u8],
    content: &[u8],
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> Option<c_int> {
    let shebang = rewrite::parse_shebang(content)?;

    // A script is only interpreted when the kernel would execute it: without
    // the execute permission `execve` returns EACCES.
    // SAFETY: `target` is NUL terminated; the other arguments are integers.
    if unsafe { syscall::faccessat(syscall::AT_FDCWD, target.as_ptr(), syscall::X_OK, 0) }.is_err()
    {
        return None;
    }

    // The interpreter is rewritten like a directly executed path.
    let mut interpreter_buffer = [0u8; MAX_PATH + 1];
    // The buffer lives until the end of the function: the rewritten slice
    // borrows it.
    let mut rewritten_interpreter = [0u8; MAX_PATH];
    let interpreter_bytes: &[u8] = if let Some(shell) = rewrite::rewrite_shell(shebang.interpreter)
    {
        shell
    } else {
        // SAFETY: `environ` is the libc environment array and the caller
        // guarantees it is not modified concurrently (see the function docs).
        let toolchain = unsafe { env_value(environ as *const *const c_char, TOOLCHAIN_BIN) };
        match rewrite::rewrite_toolchain(
            shebang.interpreter,
            toolchain,
            // SAFETY: `exists` has no precondition besides a valid slice, and
            // `candidate` is a slice of the rewriter.
            |candidate| unsafe { exists(candidate) },
            &mut rewritten_interpreter,
        ) {
            Some(length) => &rewritten_interpreter[..length],
            None => shebang.interpreter,
        }
    };
    let interpreter = terminated(interpreter_bytes, &mut interpreter_buffer)?;

    let mut argument_buffer = [0u8; MAX_PATH + 1];
    let argument = match shebang.argument {
        Some(argument) => terminated(argument, &mut argument_buffer),
        None => None,
    };

    // [interpreter, argument?, script, argv[1..], NULL]
    let mut new_argv = [ptr::null::<c_char>(); MAX_ARGS];
    let mut count = 0usize;
    new_argv[count] = interpreter.as_ptr().cast::<c_char>();
    count += 1;
    if let Some(argument) = argument {
        new_argv[count] = argument.as_ptr().cast::<c_char>();
        count += 1;
    }
    new_argv[count] = target.as_ptr().cast::<c_char>();
    count += 1;
    // `execve` tolerates a NULL argv (it means an empty argument list).
    // An empty argument list is a single null entry: there is nothing after
    // the program name to copy.
    // SAFETY: when `argv` is not null it is a valid C array, so its first
    // entry is readable (see the function docs).
    if !argv.is_null() && !(unsafe { *argv }).is_null() {
        let mut index = 1usize;
        loop {
            // SAFETY: the array is null terminated and `index` only advances
            // over non-null entries.
            let argument = unsafe { *argv.add(index) };
            if argument.is_null() {
                break;
            }
            if count == MAX_ARGS - 1 {
                // SAFETY: the process links libc, so `__errno` is a valid
                // pointer.
                unsafe { set_errno(Error::E2BIG) };
                return Some(-1);
            }
            new_argv[count] = argument;
            count += 1;
            index += 1;
        }
    }
    new_argv[count] = ptr::null();

    // SAFETY: a static message; the environment is not modified concurrently
    // (see the function docs).
    unsafe { debug(b"[exec] shebang resolved") };

    // A relative interpreter name is searched in PATH.
    let result = if interpreter.contains(&b'/') {
        // SAFETY: `interpreter_bytes` and `interpreter` match, `new_argv` is
        // null terminated, and `envp` is valid.
        unsafe {
            report(exec_binary(
                interpreter_bytes,
                interpreter,
                None,
                new_argv.as_ptr(),
                envp,
            ))
        }
    } else {
        // SAFETY: `interpreter_bytes` is a valid slice, `new_argv` is a null
        // terminated array, and `envp` is valid (see the function docs).
        unsafe { search_and_exec(interpreter_bytes, new_argv.as_ptr(), envp) }
    };
    Some(result)
}

/// Runs [script] through the shell when the kernel reported `ENOEXEC`.
///
/// # Safety
///
/// `script` must be a NUL terminated path and `argv` and `envp` must be null
/// or valid C argument and environment arrays, as described for
/// [`exec_rewritten`].
unsafe fn exec_shell_fallback(
    script: &[u8],
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    let mut shell_buffer = [0u8; 32];
    let shell =
        terminated(rewrite::SYSTEM_SHELL, &mut shell_buffer).unwrap_or(rewrite::SYSTEM_SHELL);

    // `sh <script> <args...>`, like execvp does for a script without a
    // shebang.
    let mut new_argv = [ptr::null::<c_char>(); MAX_ARGS];
    new_argv[0] = shell.as_ptr().cast::<c_char>();
    new_argv[1] = script.as_ptr().cast::<c_char>();
    let mut count = 2usize;
    // An empty argument list is a single null entry: there is nothing after
    // the program name to copy.
    // SAFETY: when `argv` is not null it is a valid C array, so its first
    // entry is readable (see the function docs).
    if !argv.is_null() && !(unsafe { *argv }).is_null() {
        let mut index = 1usize;
        loop {
            // SAFETY: the array is null terminated and `index` only advances
            // over non-null entries.
            let argument = unsafe { *argv.add(index) };
            if argument.is_null() {
                break;
            }
            if count == MAX_ARGS - 1 {
                // SAFETY: the process links libc, so `__errno` is a valid
                // pointer.
                unsafe { set_errno(Error::E2BIG) };
                return -1;
            }
            new_argv[count] = argument;
            count += 1;
            index += 1;
        }
    }
    new_argv[count] = ptr::null();

    let mut clean_envp = [ptr::null::<c_char>(); MAX_ENV];
    // SAFETY: `envp` is null or a valid null-terminated array of C strings.
    let final_envp = unsafe { strip_proc_self_exe(envp, &mut clean_envp) };

    // SAFETY: `shell` is the NUL terminated copy of `SYSTEM_SHELL` (it always
    // fits `shell_buffer`), `script` is NUL terminated, `new_argv` ends with a
    // null pointer, and `final_envp` is valid (see the function docs).
    let result = unsafe {
        syscall::execve(
            shell.as_ptr(),
            new_argv.as_ptr().cast::<*const u8>(),
            final_envp.cast::<*const u8>(),
        )
    };
    // SAFETY: the `execve` above failed (a successful exec never returns) and
    // its errno has not been handled yet.
    unsafe { report(result) }
}

/// Searches [name] in `PATH` and executes it with [argv] and [envp].
///
/// # Safety
///
/// `argv` and `envp` must be null or valid C argument and environment arrays,
/// as described for [`exec_rewritten`].
unsafe fn search_and_exec(
    name: &[u8],
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    // SAFETY: `envp` is null or a valid environment array (see the function
    // docs); `env_value` accepts null.
    let path = unsafe { env_value(envp, b"PATH") }.unwrap_or(b"/system/bin:/bin:/usr/bin");
    let mut buffer = [0u8; MAX_PATH + 1];
    // POSIX: a not-executable entry is remembered while the search goes on,
    // it is reported when nothing else matched.
    let mut last_error = Error::ENOENT;
    for directory in path.split(|byte| *byte == b':') {
        let directory = if directory.is_empty() {
            b"." as &[u8]
        } else {
            directory
        };
        let mut candidate = [0u8; MAX_PATH];
        let Some(length) = rewrite::join_path(&mut candidate, directory, name) else {
            continue;
        };
        let Some(candidate_cstr) = terminated(&candidate[..length], &mut buffer) else {
            continue;
        };
        // Check existence first so we never invoke `exec_rewritten` on a
        // missing candidate (which would otherwise rewrite it to toolchain).
        // SAFETY: `candidate_cstr` is NUL terminated.
        if unsafe { syscall::faccessat(syscall::AT_FDCWD, candidate_cstr.as_ptr(), 0, 0) }.is_err()
        {
            continue;
        }
        // SAFETY: `candidate_cstr` is NUL terminated.
        if unsafe {
            syscall::faccessat(syscall::AT_FDCWD, candidate_cstr.as_ptr(), syscall::X_OK, 0)
        }
        .is_err()
        {
            last_error = Error::EACCES;
            continue;
        }
        // SAFETY: `candidate[..length]` exists and is executable; `argv`/`envp`
        // satisfy the C array contract.
        let result = unsafe { exec_rewritten(&candidate[..length], argv, envp) };
        // Unreachable on success; inspect errno for POSIX PATH fallback.
        // SAFETY: `exec_rewritten` failed and set errno.
        match unsafe { current_errno() } {
            Error::ENOENT | Error::ENOTDIR => {}
            Error::EACCES => last_error = Error::EACCES,
            _ => return result,
        }
    }
    // SAFETY: the process links libc, so `__errno` is a valid pointer.
    unsafe { set_errno(last_error) };
    -1
}

/// The common entry of `execve` and `execv`.
///
/// # Safety
///
/// `path` must be null or a NUL terminated string; `argv` and `envp` must be
/// null or valid C argument and environment arrays, as described for
/// [`exec_rewritten`]. The process environment must not be modified
/// concurrently: it is read through `environ`.
unsafe fn exec_entry(
    path: *const c_char,
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    // SAFETY: `environ` is the libc environment array and the caller
    // guarantees it is not modified concurrently (see the function docs).
    if unsafe { env_value(environ as *const *const c_char, OPTOUT) }.is_some() {
        // SAFETY: `path` is null or NUL terminated and the arrays are null or
        // valid (see the function docs).
        let result = unsafe {
            syscall::execve(
                path.cast::<u8>(),
                argv.cast::<*const u8>(),
                envp.cast::<*const u8>(),
            )
        };
        // SAFETY: the `execve` above failed (a successful exec never returns)
        // and its errno has not been handled yet.
        return unsafe { report(result) };
    }
    // SAFETY: `path` is null or NUL terminated (see the function docs); a null
    // pointer is handled by `c_str` itself.
    let Some(path) = (unsafe { c_str(path) }) else {
        // SAFETY: the process links libc, so `__errno` is a valid pointer.
        unsafe { set_errno(Error::EFAULT) };
        return -1;
    };
    // SAFETY: `path` is a NUL terminated string (just read) and the arrays are
    // null or valid (see the function docs).
    unsafe { exec_rewritten(path, argv, envp) }
}

/// The `execve` entry point.
///
/// # Safety
///
/// Standard C ABI: valid pointers.
// SAFETY: the only definition of `execve` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execve(
    path: *const c_char,
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    // SAFETY: the C ABI guarantees `path` is null or NUL terminated and the
    // arrays are null or valid (see the function docs).
    unsafe { exec_entry(path, argv, envp) }
}

/// The `execv` entry point.
///
/// # Safety
///
/// Standard C ABI: valid pointers.
// SAFETY: the only definition of `execv` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execv(path: *const c_char, argv: *const *const c_char) -> c_int {
    // SAFETY: as for `execve`; `environ` is the libc environment array.
    unsafe { exec_entry(path, argv, environ as *const *const c_char) }
}

/// The `execvp` entry point.
///
/// # Safety
///
/// Standard C ABI: valid pointers.
// SAFETY: the only definition of `execvp` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execvp(file: *const c_char, argv: *const *const c_char) -> c_int {
    // SAFETY: as for `execve`; `environ` is the libc environment array.
    unsafe { execvpe(file, argv, environ as *const *const c_char) }
}

/// The `execvpe` entry point.
///
/// # Safety
///
/// Standard C ABI: valid pointers.
// SAFETY: the only definition of `execvpe` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execvpe(
    file: *const c_char,
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    // SAFETY: `file` is null or NUL terminated (C ABI); a null pointer is
    // handled by `c_str` itself.
    let Some(file) = (unsafe { c_str(file) }) else {
        // SAFETY: the process links libc, so `__errno` is a valid pointer.
        unsafe { set_errno(Error::EFAULT) };
        return -1;
    };
    if file.contains(&b'/') {
        // SAFETY: `file` is NUL terminated and contains a slash, and the
        // arrays are null or valid (C ABI).
        return unsafe { exec_entry(file.as_ptr().cast::<c_char>(), argv, envp) };
    }
    // A bare name is never resolved against the working directory: only the
    // PATH entries are searched (an empty entry is `.`, as POSIX defines it).
    // SAFETY: `file` is a valid slice and the arrays are null or valid (C ABI).
    unsafe { search_and_exec(file, argv, envp) }
}

/// The `execl` entry point.
///
/// # Safety
///
/// Standard C ABI: a NUL terminated argument list.
// SAFETY: the only definition of `execl` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execl(path: *const c_char, first: *const c_char, mut rest: ...) -> c_int {
    let mut argv = [ptr::null::<c_char>(); MAX_ARGS];
    let mut count = 0usize;
    let mut argument = first;
    loop {
        if argument.is_null() {
            break;
        }
        if count == MAX_ARGS - 1 {
            // SAFETY: the process links libc, so `__errno` is a valid pointer.
            unsafe { set_errno(Error::E2BIG) };
            return -1;
        }
        argv[count] = argument;
        count += 1;
        // SAFETY: the C ABI list `[first, rest...]` is NUL terminated and
        // `argument` was not null: `rest` still holds at least the terminator.
        argument = unsafe { rest.next_arg() };
    }
    // SAFETY: `argv` is the NUL terminated array just built, and `environ` is
    // the libc environment array.
    unsafe { exec_entry(path, argv.as_ptr(), environ as *const *const c_char) }
}

/// The `execlp` entry point.
///
/// # Safety
///
/// Standard C ABI: a NUL terminated argument list.
// SAFETY: the only definition of `execlp` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execlp(file: *const c_char, first: *const c_char, mut rest: ...) -> c_int {
    let mut argv = [ptr::null::<c_char>(); MAX_ARGS];
    let mut count = 0usize;
    let mut argument = first;
    loop {
        if argument.is_null() {
            break;
        }
        if count == MAX_ARGS - 1 {
            // SAFETY: the process links libc, so `__errno` is a valid pointer.
            unsafe { set_errno(Error::E2BIG) };
            return -1;
        }
        argv[count] = argument;
        count += 1;
        // SAFETY: the C ABI list `[first, rest...]` is NUL terminated and
        // `argument` was not null: `rest` still holds at least the terminator.
        argument = unsafe { rest.next_arg() };
    }
    // SAFETY: `file` is null or NUL terminated, `argv` is the NUL terminated
    // array just built, and `environ` is the libc environment array.
    unsafe { execvpe(file, argv.as_ptr(), environ as *const *const c_char) }
}

/// The `execle` entry point.
///
/// # Safety
///
/// Standard C ABI: a NUL terminated argument list followed by the
/// environment.
// SAFETY: the only definition of `execle` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn execle(path: *const c_char, first: *const c_char, mut rest: ...) -> c_int {
    let mut argv = [ptr::null::<c_char>(); MAX_ARGS];
    let mut count = 0usize;
    let mut argument = first;
    loop {
        if argument.is_null() {
            break;
        }
        if count == MAX_ARGS - 1 {
            // SAFETY: the process links libc, so `__errno` is a valid pointer.
            unsafe { set_errno(Error::E2BIG) };
            return -1;
        }
        argv[count] = argument;
        count += 1;
        // SAFETY: the C ABI list `[first, rest...]` is NUL terminated and
        // `argument` was not null: `rest` still holds at least the terminator.
        argument = unsafe { rest.next_arg() };
    }
    // SAFETY: after the NUL terminator of the argument list, the C ABI of
    // `execle` passes the environment pointer.
    let envp: *const *const c_char = unsafe { rest.next_arg() };
    // SAFETY: `argv` is the NUL terminated array just built and `envp` is the
    // environment array the caller passed (C ABI).
    unsafe { exec_entry(path, argv.as_ptr(), envp) }
}

/// The `fexecve` entry point.
///
/// # Safety
///
/// Standard C ABI: valid pointers.
// SAFETY: the only definition of `fexecve` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fexecve(
    fd: c_int,
    argv: *const *const c_char,
    envp: *const *const c_char,
) -> c_int {
    // SAFETY: `fd` is the descriptor the caller passed (the kernel validates
    // it), `c""` is a static NUL terminated string, and `argv`/`envp` are null
    // or valid arrays.
    let result = unsafe {
        syscall::execveat(
            fd,
            c"".as_ptr(),
            argv.cast::<*const u8>(),
            envp.cast::<*const u8>(),
            syscall::AT_EMPTY_PATH,
        )
    };
    // SAFETY: the `execveat` above failed (a successful exec never returns)
    // and its errno has not been handled yet.
    unsafe { report(result) }
}

/// The `readlink` entry point.
///
/// # Safety
///
/// Standard C ABI: valid pointers.
// SAFETY: the only definition of `readlink` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn readlink(path: *const c_char, buffer: *mut c_char, size: usize) -> isize {
    // SAFETY: `path` and `buffer` are the caller's C pointers, forwarded
    // unchanged; `readlinkat` handles a null `path` and requires `buffer`
    // valid for `size` bytes (C ABI).
    unsafe { readlinkat(syscall::AT_FDCWD, path, buffer, size) }
}

/// The `readlinkat` entry point.
///
/// `/proc/self/exe` reports the path the process was started with: when the
/// shim rewrote it, the original path is reported from the environment.
///
/// # Safety
///
/// Standard C ABI: valid pointers. The process environment must not be
/// modified concurrently: it is read through `environ`.
// SAFETY: the only definition of `readlinkat` in the shim, replacing the libc
// symbol with the same C signature.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn readlinkat(
    dirfd: c_int,
    path: *const c_char,
    buffer: *mut c_char,
    size: usize,
) -> isize {
    // SAFETY: `path` is null or NUL terminated (C ABI); a null pointer is
    // handled by `c_str` itself.
    if let Some(path_bytes) = unsafe { c_str(path) }
        && path_bytes == b"/proc/self/exe"
        // SAFETY: `environ` is the libc environment array and the caller
        // guarantees it is not modified concurrently (see the function docs).
        && let Some(original) = unsafe { env_value(environ as *const *const c_char, PROC_SELF_EXE) }
    {
        if size == 0 {
            // The kernel reports EINVAL for an empty buffer.
            // SAFETY: the process links libc, so `__errno` is a valid pointer.
            unsafe { set_errno(Error::EINVAL) };
            return -1;
        }
        if buffer.is_null() {
            // The kernel reports EFAULT for a null buffer.
            // SAFETY: the process links libc, so `__errno` is a valid pointer.
            unsafe { set_errno(Error::EFAULT) };
            return -1;
        }
        let length = original.len().min(size).min(MAX_PATH);
        // The entry is copied to the stack first: the caller's buffer is an
        // arbitrary C pointer and may alias the environment.
        let mut entry = [0u8; MAX_PATH];
        entry[..length].copy_from_slice(&original[..length]);
        // SAFETY: `entry` is a live local buffer of `length` bytes, `buffer`
        // is non-null and valid for `size >= length` bytes (C ABI), and the
        // two cannot overlap because the address of `entry` is not exposed to
        // the caller.
        unsafe { ptr::copy_nonoverlapping(entry.as_ptr(), buffer.cast::<u8>(), length) };
        return isize::try_from(length).unwrap_or(isize::MAX);
    }
    // SAFETY: `path` is forwarded unchanged; when `c_str` above returned
    // `None` (a null or unterminated pointer) the kernel reports `EFAULT`
    // instead of this code dereferencing it. `buffer` is valid for `size`
    // bytes (C ABI).
    match unsafe { syscall::readlinkat(dirfd, path.cast::<u8>(), buffer.cast::<u8>(), size) } {
        Ok(length) => isize::try_from(length).unwrap_or(isize::MAX),
        Err(error) => {
            // SAFETY: the process links libc, so `__errno` is a valid pointer.
            unsafe { set_errno(error) };
            -1
        }
    }
}
