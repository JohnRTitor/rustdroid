//! Raw aarch64 syscalls of the interposer.
//!
//! The shim is preloaded into every process the IDE starts: it must never
//! call into libc (a call into an interposed symbol would recurse into
//! itself), so the syscalls are issued directly through the `syscalls` crate,
//! which only emits inline `asm!`.

use syscalls::{Errno, Sysno, syscall};

/// The errno of a failed syscall.
pub use syscalls::Errno as Error;

/// The current working directory for the `*at` syscalls.
pub const AT_FDCWD: i32 = -100;

/// Executes the file behind the descriptor instead of a path.
pub const AT_EMPTY_PATH: i32 = 0x1000;

/// Open for reading only.
pub const O_RDONLY: i32 = 0;

/// Do not block on a FIFO or a device while opening.
pub const O_NONBLOCK: i32 = 0o4000;

/// Close the descriptor on exec.
pub const O_CLOEXEC: i32 = 0o2_000_000;

/// Test for the execute permission.
pub const X_OK: i32 = 1;

/// The `faccessat` syscall.
///
/// # Safety
///
/// [path] must be a valid NUL terminated string.
pub unsafe fn faccessat(
    dirfd: i32,
    path: *const u8,
    mode: i32,
    flags: i32,
) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees a NUL terminated `path`; the other
    // arguments are plain integers forwarded to the kernel.
    unsafe { syscall!(Sysno::faccessat, dirfd, path, mode, flags) }
}

/// The `execve` syscall.
///
/// # Safety
///
/// [path] must be null or a NUL terminated string; [argv] and [envp] must be
/// null or null-terminated arrays of NUL terminated strings. The kernel
/// validates the pointers and reports `EFAULT` for an invalid one.
pub unsafe fn execve(
    path: *const u8,
    argv: *const *const u8,
    envp: *const *const u8,
) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees valid NUL terminated strings and pointer
    // arrays; they are forwarded unchanged to the kernel.
    unsafe { syscall!(Sysno::execve, path, argv, envp) }
}

/// The `execveat` syscall.
///
/// # Safety
///
/// [path] must be null or a NUL terminated string; [argv] and [envp] must be
/// null or null-terminated arrays of NUL terminated strings. The kernel
/// validates the pointers and reports `EFAULT` for an invalid one.
pub unsafe fn execveat(
    dirfd: i32,
    path: *const u8,
    argv: *const *const u8,
    envp: *const *const u8,
    flags: i32,
) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees valid NUL terminated strings and pointer
    // arrays; they are forwarded unchanged to the kernel.
    unsafe { syscall!(Sysno::execveat, dirfd, path, argv, envp, flags) }
}

/// The `readlinkat` syscall.
///
/// # Safety
///
/// [path] must be null or a NUL terminated string and [buffer] must be null
/// or writable for [size] bytes. The kernel validates the pointers and
/// reports `EFAULT` for an invalid one.
pub unsafe fn readlinkat(
    dirfd: i32,
    path: *const u8,
    buffer: *mut u8,
    size: usize,
) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees a NUL terminated `path` and a `buffer`
    // writable for `size` bytes; they are forwarded unchanged to the kernel.
    unsafe { syscall!(Sysno::readlinkat, dirfd, path, buffer, size) }
}

/// The `openat` syscall.
///
/// # Safety
///
/// [path] must be a valid NUL terminated string.
pub unsafe fn openat(dirfd: i32, path: *const u8, flags: i32, mode: u32) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees a NUL terminated `path`; the flags and
    // the mode are plain integers forwarded to the kernel.
    unsafe { syscall!(Sysno::openat, dirfd, path, flags, mode) }
}

/// The `read` syscall.
///
/// # Safety
///
/// [buffer] must be writable for [count] bytes.
pub unsafe fn read(fd: i32, buffer: *mut u8, count: usize) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees that `buffer` is writable for `count`
    // bytes; the descriptor is the kernel's to validate.
    unsafe { syscall!(Sysno::read, fd, buffer, count) }
}

/// The `close` syscall.
///
/// # Safety
///
/// No memory precondition: [fd] is an `int` the kernel validates, and an
/// invalid descriptor is reported as `EBADF`. The caller is expected to own
/// the descriptor: closing one owned elsewhere is a logic error.
pub unsafe fn close(fd: i32) -> Result<usize, Errno> {
    // SAFETY: `fd` is an `int` the kernel validates and no memory is touched;
    // the caller owns the descriptor.
    unsafe { syscall!(Sysno::close, fd) }
}

/// The `write` syscall.
///
/// # Safety
///
/// [buffer] must be readable for [count] bytes.
pub unsafe fn write(fd: i32, buffer: *const u8, count: usize) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees that `buffer` is readable for `count`
    // bytes; the descriptor is the kernel's to validate.
    unsafe { syscall!(Sysno::write, fd, buffer, count) }
}

/// The `getcwd` syscall.
///
/// # Safety
///
/// [buffer] must be writable for [size] bytes.
pub unsafe fn getcwd(buffer: *mut u8, size: usize) -> Result<usize, Errno> {
    // SAFETY: the caller guarantees that `buffer` is writable for `size` bytes.
    unsafe { syscall!(Sysno::getcwd, buffer, size) }
}

/// Ends the process.
///
/// # Safety
///
/// No precondition: the status code is the only argument and the call never
/// returns.
pub unsafe fn exit(code: i32) -> ! {
    // SAFETY: `exit` takes only the status code, which may be any `int`, and
    // never returns. The result is consumed because there is nothing left to
    // report it to.
    match unsafe { syscall!(Sysno::exit, code) } {
        Ok(_) | Err(_) => {}
    }
    loop {
        core::hint::spin_loop();
    }
}
