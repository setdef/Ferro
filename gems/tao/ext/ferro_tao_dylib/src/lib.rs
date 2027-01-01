// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that hold its event
//! loop, the run of the loop, and the conversions of its values
//! (`gems/tao/docs/contributors/design.md`, "The crates").
//!
//! rustc links tao, and the crates that only tao uses, into this library, and
//! exports their public symbols. A crate that depends on this one, and on tao,
//! finds tao already in a shared library, so rustc links its code against this
//! library rather than copying tao into the crate.
//!
//! A panic never reaches magnus, which would turn it into Ruby's uncatchable
//! `fatal` (magnus 0.10.0 `src/error.rs:259-276`): every call into tao runs
//! under `catch_unwind` (`error.rs`;
//! `docs/contributors/design/translation.md`, the error rule).

pub use ferro_tao_core;
pub use tao;

pub mod device;
pub mod error;
pub mod event_loop;
pub mod kept;
pub mod keyboard;
pub mod raw;
pub mod values;

pub use device::NativeDeviceId;
pub use event_loop::{NativeEventLoop, NativeWindowTarget, UserEvent};
pub use kept::Kept;
pub use values::RubyValue;

// rustc takes a crate from its shared library only where the code refers to
// the library's crate, and would otherwise build it into this one.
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
use magnus::{prelude::*, Error, RModule, Ruby};

/// `Ferro::Tao`, which `ferro/tao` defines before any extension that uses this
/// library loads.
pub(crate) fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Tao")
}
