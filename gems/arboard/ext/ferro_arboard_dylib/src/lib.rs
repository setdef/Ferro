// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! arboard as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby object that holds its clipboard,
//! the clipboard's calls, and the conversions of its values to and from Ruby's
//! (`gems/arboard/docs/contributors/design.md`, "The crates").
//!
//! rustc links arboard, and the crates that only arboard uses, into this
//! library, and exports their public symbols. A crate that depends on this
//! one, and on arboard, finds arboard already in a shared library, so rustc
//! links its code against this library rather than copying arboard into the
//! crate.
//!
//! Three rules hold for every function:
//!
//! - An `arboard::Error` raises the matching `Ferro::Arboard::Error`
//!   subclass with the crate's `Display` text.
//! - A panic never reaches magnus, which would turn it into Ruby's uncatchable
//!   `fatal` (magnus 0.10.0 `src/error.rs:259-263`). Every call into arboard
//!   runs under `catch_unwind` and raises `Ferro::Arboard::Error` instead.
//! - Running out of memory raises `NoMemoryError`, as Ruby's own copies do:
//!   every copy between a Ruby String and Rust goes through `memory.rs`.

// rustc links a library crate only where code refers to it, and it is each of
// these that keeps its crate's code out of this library
// (`gems/arboard/docs/contributors/design.md`, "The crates").
use ferro_bitflags_dylib as _;
#[cfg(target_os = "macos")]
use ferro_block2_dylib as _;
use ferro_bytes_dylib as _;
use ferro_cfg_if_dylib as _;
use ferro_crossbeam_utils_dylib as _;
#[cfg(target_os = "macos")]
use ferro_dispatch2_dylib as _;
use ferro_either_dylib as _;
use ferro_image_dylib as _;
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_libc_dylib as _;
#[cfg(any(target_os = "linux", windows))]
use ferro_log_dylib as _;
use ferro_magnus_dylib as _;
#[cfg(feature = "wayland-data-control")]
use ferro_memchr_dylib as _;
use ferro_num_traits_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_app_kit_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_core_foundation_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_core_graphics_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_foundation_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_uniform_type_identifiers_dylib as _;
#[cfg(target_os = "linux")]
use ferro_parking_lot_dylib as _;
#[cfg(target_os = "linux")]
use ferro_percent_encoding_dylib as _;
use ferro_rb_sys_dylib as _;
#[cfg(target_os = "linux")]
use ferro_rustix_dylib as _;
use ferro_smallvec_dylib as _;
#[cfg(feature = "wayland-data-control")]
use ferro_thiserror_dylib as _;
#[cfg(windows)]
use ferro_windows_link_dylib as _;
#[cfg(windows)]
use ferro_windows_sys_dylib as _;
#[cfg(target_os = "linux")]
use ferro_x11rb_dylib as _;

pub use arboard;
pub use ferro_arboard_core;

pub mod clipboard;
pub mod error;
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod exit;
mod gvl;
pub mod memory;
pub mod parts;
pub mod values;
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod wait_thread;

pub use clipboard::Clipboard;
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
pub use exit::finish_drops_at_exit;
pub use values::{Builder, RubyValue};
