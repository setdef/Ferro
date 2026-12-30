// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! raw-window-handle as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses, with the conversions of its handles to
//! and from Ruby's (`gems/raw_window_handle/docs/contributors/design.md`).
//!
//! rustc links raw-window-handle into this library and exports its public
//! symbols. A crate that depends on this one, and on raw-window-handle, finds
//! raw-window-handle already in a shared library, so rustc links its code
//! against this library rather than copying raw-window-handle into the crate.

// rustc links a crate only where the code names it, so naming the library
// crates of ferro-objc2, ferro-dispatch2, and the gems below them is what
// makes rustc take their crates from those shared libraries.
#[cfg(target_os = "macos")]
use {
    ferro_bitflags_dylib as _, ferro_block2_dylib as _, ferro_dispatch2_dylib as _,
    ferro_libc_dylib as _, ferro_objc2_dylib as _,
};

pub use ferro_raw_window_handle_core;
pub use raw_window_handle;

mod error;
mod gvl;
mod values;

pub use error::{caught, raised, refused};
pub use values::{display_into_ruby, window_into_ruby, with_held, RubyValue};
