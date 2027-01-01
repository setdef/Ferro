// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! notify-rust as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that hold its
//! notifications, handles, and images, its calls, and the conversions of its
//! values to and from Ruby's
//! (`gems/notify_rust/docs/contributors/design.md`, "The crates").
//!
//! rustc links notify-rust, and the crates that only notify-rust uses, into
//! this library, and exports their public symbols. A crate that depends on
//! this one, and on notify-rust, finds notify-rust already in a shared
//! library, so rustc links its code against this library rather than copying
//! notify-rust into the crate.
//!
//! Three rules hold for every function:
//!
//! - One of notify-rust's errors raises the Ruby exception that stands for it,
//!   with the crate's `Display` text (`error.rs`).
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.10.0 `src/error.rs:259-263`). Every call into
//!   notify-rust runs under `catch_unwind` and raises
//!   `Ferro::NotifyRust::Error` instead
//!   (`docs/contributors/design/translation.md`, "The error rule").
//! - A call that talks to the notification server or waits for the person
//!   runs with the GVL released, and never with it held (`gvl.rs`).

// rustc links a library crate only where code refers to it, and it is each of
// these that keeps its crate's code out of this library
// (`gems/notify_rust/docs/contributors/design.md`, "The crates it shares").
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_bitflags_dylib as _;
#[cfg(target_os = "macos")]
use ferro_block2_dylib as _;
use ferro_bytes_dylib as _;
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_cfg_if_dylib as _;
#[cfg(target_os = "macos")]
use ferro_core_foundation_sys_dylib as _;
#[cfg(target_os = "linux")]
use ferro_crossbeam_utils_dylib as _;
#[cfg(target_os = "macos")]
use ferro_dispatch2_dylib as _;
#[cfg(target_os = "linux")]
use ferro_either_dylib as _;
#[cfg(any(
    target_os = "linux",
    all(target_os = "macos", feature = "preview-macos-un")
))]
use ferro_futures_core_dylib as _;
#[cfg(any(
    target_os = "linux",
    all(target_os = "macos", feature = "preview-macos-un")
))]
use ferro_futures_io_dylib as _;
#[cfg(target_os = "linux")]
use ferro_image_dylib as _;
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_libc_dylib as _;
use ferro_log_dylib as _;
use ferro_magnus_dylib as _;
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_num_traits_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_core_foundation_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_foundation_dylib as _;
#[cfg(any(
    target_os = "linux",
    all(target_os = "macos", feature = "preview-macos-un")
))]
use ferro_parking_dylib as _;
#[cfg(any(
    target_os = "linux",
    all(target_os = "macos", feature = "preview-macos-un")
))]
use ferro_pin_project_lite_dylib as _;
#[cfg(all(target_os = "linux", feature = "z"))]
use ferro_proc_macro2_dylib as _;
use ferro_rb_sys_dylib as _;
#[cfg(all(target_os = "linux", feature = "z"))]
use ferro_rustix_dylib as _;
#[cfg(all(target_os = "linux", feature = "z"))]
use ferro_serde_core_dylib as _;
#[cfg(all(target_os = "linux", feature = "z"))]
use ferro_serde_dylib as _;
#[cfg(target_os = "linux")]
use ferro_smallvec_dylib as _;
#[cfg(any(all(target_os = "macos", feature = "preview-macos-un"), windows))]
use ferro_thiserror_dylib as _;
#[cfg(target_os = "macos")]
use ferro_time_dylib as _;
#[cfg(all(target_os = "linux", feature = "z"))]
use ferro_unicode_ident_dylib as _;
#[cfg(windows)]
use ferro_windows_core_dylib as _;
#[cfg(windows)]
use ferro_windows_dylib as _;
#[cfg(windows)]
use ferro_windows_link_dylib as _;
#[cfg(windows)]
use ferro_windows_version_dylib as _;
#[cfg(all(target_os = "linux", feature = "z"))]
use ferro_winnow_dylib as _;

#[cfg(target_os = "macos")]
pub use chrono;
pub use ferro_notify_rust_core;
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub use mac_usernotifications;
pub use notify_rust;

#[cfg(all(unix, not(target_os = "macos")))]
mod descriptors;
pub mod error;
mod gvl;
pub mod kept;
pub mod notification;
pub mod parts;
#[cfg(target_os = "macos")]
pub mod schedule;
#[cfg(not(all(target_os = "macos", feature = "preview-macos-un")))]
pub mod wait_thread;

#[cfg(all(unix, not(target_os = "macos")))]
#[path = "linux.rs"]
pub mod platform;

#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
#[path = "macos.rs"]
pub mod platform;

#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
#[path = "macos_un.rs"]
pub mod platform;

#[cfg(windows)]
#[path = "windows.rs"]
pub mod platform;
pub mod values;

pub use notification::{Holds, Notification};
pub use platform::Handle;
pub use values::RubyValue;

use ferro_notify_rust_core::{panic_of, Panic};
use magnus::{Error, Ruby};

/// The value of `outcome`, or `Ferro::NotifyRust::Error` for the panic it
/// caught.
///
/// # Errors
///
/// That error.
pub fn settle<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| error::panicked(ruby, &panic))
}

/// The value of work that ran without the GVL, or `Ferro::NotifyRust::Error`
/// for its panic.
fn finish<T>(ruby: &Ruby, outcome: std::thread::Result<T>) -> Result<T, Error> {
    outcome.map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}
