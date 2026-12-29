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
