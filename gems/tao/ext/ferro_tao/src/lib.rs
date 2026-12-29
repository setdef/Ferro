// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The native half of ferro-tao: Ruby bindings for tao 0.38.0.
//!
//! Ruby owns the public API (`lib/ferro/tao.rb`). The functions and
//! classes here live on `Ferro::Tao::Native`, a private module.
//!
//! No panic reaches magnus, which would turn it into Ruby's uncatchable
//! `fatal` (magnus 0.9.4 `src/error.rs:295-307`): every call into tao runs
//! under `catch_unwind` (`docs/contributors/design/translation.md`, the
//! error rule).
//!
//! The extension is not marked Ractor-safe: tao's `EventLoop` belongs to
//! one thread (tao 0.38.0 `src/event_loop.rs:35-43`), so Ruby refuses its
//! methods to every Ractor but the main one.

mod device;
mod event_loop;
mod keyboard;
mod panic;
mod raw;

// rustc takes a crate from its shared library only where the code refers to
// the library's crate, and would otherwise build it into the extension.
use ferro_bitflags_dylib as _;
#[cfg(target_os = "macos")]
use ferro_block2_dylib as _;
#[cfg(any(target_os = "linux", windows))]
use ferro_cfg_if_dylib as _;
#[cfg(target_os = "macos")]
use ferro_core_foundation_sys_dylib as _;
use ferro_crossbeam_channel_dylib as _;
#[cfg(target_os = "macos")]
use ferro_dispatch2_dylib as _;
use ferro_dpi_dylib as _;
#[cfg(target_os = "linux")]
use ferro_futures_core_dylib as _;
#[cfg(target_os = "linux")]
use ferro_futures_io_dylib as _;
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_libc_dylib as _;
use ferro_log_dylib as _;
use ferro_magnus_dylib as _;
#[cfg(target_os = "linux")]
use ferro_memchr_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_app_kit_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_core_foundation_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_dylib as _;
#[cfg(target_os = "macos")]
use ferro_objc2_foundation_dylib as _;
#[cfg(target_os = "linux")]
use ferro_once_cell_dylib as _;
#[cfg(target_os = "linux")]
use ferro_parking_dylib as _;
#[cfg(any(target_os = "linux", windows))]
use ferro_parking_lot_dylib as _;
#[cfg(target_os = "linux")]
use ferro_pin_project_lite_dylib as _;
use ferro_raw_window_handle_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_smallvec_dylib as _;
use ferro_url_dylib as _;
#[cfg(windows)]
use ferro_windows_core_dylib as _;
#[cfg(windows)]
use ferro_windows_dylib as _;
#[cfg(windows)]
use ferro_windows_link_dylib as _;
#[cfg(windows)]
use ferro_windows_version_dylib as _;
use magnus::{prelude::*, Error, Ruby};

/// The platform this extension was built for, as tao's `cfg` decides it.
const PLATFORM: &str = if cfg!(target_os = "macos") {
    "macos"
} else if cfg!(windows) {
    "windows"
} else {
    "linux"
};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let native = ruby
        .define_module("Ferro")?
        .define_module("Tao")?
        .define_module("Native")?;
    native.const_set("PLATFORM", ruby.to_symbol(PLATFORM))?;
    device::define(ruby, native)?;
    event_loop::define(ruby, native)?;
    keyboard::define(native)?;
    raw::define(native)
}
