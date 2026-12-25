//! The exec interposer of RustDroid (`librustdroid_exec.so`).
//!
//! Android does not provide the Unix file system layout a Rust toolchain
//! expects: `/bin/sh` is `/system/bin/sh`, a downloaded toolchain lives in the
//! private storage of the app, and a script's shebang may name an interpreter
//! that does not exist. The shim is preloaded into the processes the IDE
//! starts (terminal, Cargo, rust-analyzer) and rewrites the exec arguments
//! before the kernel sees them.
//!
//! It is pure Rust: no C source, no CMake. The syscalls are issued directly
//! on aarch64. The only libc symbols it references explicitly are `__errno`
//! and `environ`; the compiler may also emit `memcpy`/`memset`/`memcmp`. None
//! of them is interposed: a call into an interposed symbol would recurse into
//! itself.
//!
//! This crate is a standalone workspace: it is built for
//! `aarch64-linux-android` with
//! `cargo build --release --target aarch64-linux-android`, and its pure
//! rewriting logic is unit-tested on the host with `cargo test`.

#![cfg_attr(not(test), no_std)]
#![deny(unsafe_op_in_unsafe_fn)]

pub mod rewrite;

#[cfg(target_arch = "aarch64")]
mod interpose;
#[cfg(target_arch = "aarch64")]
mod syscall;

/// The panic handler of the `no_std` library: a panic aborts the process.
///
/// The shim never panics by design (every pointer is checked), this handler
/// only exists because a `no_std` library must provide one.
#[cfg(all(target_arch = "aarch64", not(test)))]
#[panic_handler]
fn panic(_info: &core::panic::PanicInfo) -> ! {
    // SAFETY: `exit` has no precondition and never returns (see its docs); the
    // panic handler must not unwind.
    unsafe { syscall::exit(127) }
}
