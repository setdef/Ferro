// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! global-hotkey as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses, with the Ruby object that holds its
//! manager and the conversions of its values to and from Ruby's (`gems/global_hotkey/docs/contributors/design.md`).
//!
//! rustc links global-hotkey into this library and exports its public
//! symbols. A crate that depends on this one, and on global-hotkey, finds
//! global-hotkey already in a shared library, so rustc links its code
//! against this library rather than copying global-hotkey into the crate.
//! So a process has one channel of hotkey events and one event handler, the
//! statics of that one copy (global-hotkey 0.11.0 `src/lib.rs:87-89`),
//! and one lock around Carbon, `ferro_global_hotkey_core`'s, which this
//! library links too.

// rustc links a library crate only where code refers to it, and it is each of
// these that keeps its crate's code out of this library.
use ferro_bitflags_dylib as _;
#[cfg(target_os = "macos")]
use ferro_block2_dylib as _;
use ferro_crossbeam_channel_dylib as _;
use ferro_crossbeam_utils_dylib as _;
#[cfg(target_os = "macos")]
use ferro_dispatch2_dylib as _;
#[cfg(target_os = "macos")]
use ferro_libc_dylib as _;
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
use ferro_once_cell_dylib as _;
#[cfg(target_os = "linux")]
use ferro_rustix_dylib as _;
use ferro_thiserror_dylib as _;
#[cfg(target_os = "linux")]
use ferro_x11rb_dylib as _;

pub use ferro_global_hotkey_core;
pub use global_hotkey;

#[cfg(target_os = "macos")]
pub mod carbon;
pub mod error;
pub mod gvl;
pub mod manager;
pub mod values;
#[cfg(not(any(windows, target_os = "macos")))]
mod wait_thread;

pub use manager::NativeManager;
pub use values::RubyValue;
