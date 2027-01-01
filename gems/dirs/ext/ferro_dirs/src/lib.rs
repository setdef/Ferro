// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-dirs: Ruby bindings for dirs 7.0.0.
//!
//! dirs's whole public API is nineteen functions that take nothing and
//! return `Option<PathBuf>` (dirs 7.0.0 `src/lib.rs:74-301`). Ruby owns
//! the public API (`lib/ferro/dirs.rb`). The functions here live on
//! `Ferro::Dirs::Native`, a private module, one for each of dirs's under
//! its name, and each answers the path as a String, or `nil` for `None`.
//!
//! No panic reaches magnus, which would turn it into Ruby's uncatchable
//! `fatal` (magnus 0.10.0 `src/error.rs:259-263`): every call into dirs runs
//! under `catch_unwind` (`docs/contributors/design/translation.md`, the
//! error rule).

use std::path::{Path, PathBuf};

use ferro_dirs_core::{capture, Raised};
// dirs-sys calls the C library through libc, which comes from
// ferro-libc's library. rustc takes a crate from its shared library only
// where the code refers to the library's crate, and would otherwise build
// it into the extension.
use ferro_libc_dylib as _;
use ferro_magnus_dylib::magnus;
use ferro_rb_sys_dylib::rb_sys;
#[cfg(all(windows, feature = "test-hooks"))]
use magnus::RArray;
use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

/// What a caught panic raises in Ruby.
trait Raise {
    /// The Ruby exception.
    fn into_error(self, ruby: &Ruby) -> Error;
}

impl Raise for Raised {
    fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Range(message) => Error::new(ruby.exception_range_error(), message),
            Self::Runtime(message) => Error::new(ruby.exception_runtime_error(), message),
        }
    }
}

/// A path for Ruby: its bytes in the filesystem encoding on Unix, as
/// Ruby's `Dir.home` answers them.
#[cfg(unix)]
fn path_to_ruby(ruby: &Ruby, path: &Path) -> RString {
    use std::os::unix::ffi::OsStrExt;
    ruby.enc_str_new(path.as_os_str().as_bytes(), ruby.filesystem_encoding())
}

/// A path for Ruby: UTF-8 on Windows, which stores paths as UTF-16, so an
/// unpaired surrogate, which UTF-8 cannot hold, becomes U+FFFD, as Ruby's
/// own `Dir.home` converts with `WideCharToMultiByte` (Ruby v4.0.10
/// `win32/file.c:264-275`).
#[cfg(not(unix))]
fn path_to_ruby(ruby: &Ruby, path: &Path) -> RString {
    ruby.str_new(&path.to_string_lossy())
}

/// Calls `function`, one of dirs's, and answers its path for Ruby.
///
/// The call keeps the GVL. dirs reads the environment with Rust's
/// `std::env::var_os`, which takes Rust's lock and not the one Ruby's
/// `ENV[]=` takes around `setenv` (Ruby v4.0.10 `hash.c:5158`,
/// `:5436-5550`), so only the GVL keeps another thread of this Ractor from
/// changing the environment while dirs reads it, as Ruby's own `Dir.home`
/// reads `HOME` (`file.c:3862-3865`)
/// (`gems/dirs/docs/contributors/design.md`, "The GVL").
fn located(ruby: &Ruby, function: fn() -> Option<PathBuf>) -> Result<Option<RString>, Error> {
    capture(function)
        .map(|path| path.map(|path| path_to_ruby(ruby, &path)))
        .map_err(|panic| Raised::from(panic).into_error(ruby))
}

/// Defines, for each of dirs's functions, a Rust function of its name that
/// calls it through `located`, and `define`, which makes each a function
/// of `Native`.
macro_rules! bind {
    ($($name:ident),* $(,)?) => {
        $(
            #[doc = concat!("`Native.", stringify!($name), "`: dirs's `", stringify!($name), "`.")]
            fn $name(ruby: &Ruby) -> Result<Option<RString>, Error> {
                located(ruby, dirs::$name)
            }
        )*

        /// Defines each function on `module`.
        fn define(module: RModule) -> Result<(), Error> {
            $(module.define_singleton_method(stringify!($name), function!($name, 0))?;)*
            Ok(())
        }
    };
}

// In the order of dirs 7.0.0 src/lib.rs.
bind!(
    home_dir,
    cache_dir,
    config_dir,
    config_local_dir,
    data_dir,
    data_local_dir,
    executable_dir,
    preference_dir,
    runtime_dir,
    state_dir,
    audio_dir,
    desktop_dir,
    document_dir,
    download_dir,
    font_dir,
    picture_dir,
    public_dir,
    template_dir,
    video_dir,
);

/// What the hook `panic_in_dirs` panics with: a text `SLICE_PANICS` doesn't
/// hold, so the call raises as any panic nobody foresaw does.
#[cfg(feature = "test-hooks")]
const HOOKED_PANIC: &str = "a panic the test hooks make";

/// Stands where one of dirs's functions does, and panics.
#[cfg(feature = "test-hooks")]
fn panicking_function() -> Option<PathBuf> {
    panic!("{HOOKED_PANIC}")
}

/// `Native.panic_in_dirs`: a call that panics where dirs's functions run,
/// so a Ruby test reaches the exception a panic nobody foresaw raises.
#[cfg(feature = "test-hooks")]
fn panic_in_dirs(ruby: &Ruby) -> Result<Option<RString>, Error> {
    located(ruby, panicking_function)
}

/// `Native.path_from_utf16`: the String that a Windows path of these UTF-16
/// code units becomes. A Windows path can hold an unpaired surrogate, but
/// no Known Folder of a test machine does, so a test makes one here.
#[cfg(all(windows, feature = "test-hooks"))]
fn path_from_utf16(ruby: &Ruby, units: RArray) -> Result<RString, Error> {
    use std::os::windows::ffi::OsStringExt;
    let path = std::ffi::OsString::from_wide(&units.to_vec::<u16>()?);
    Ok(path_to_ruby(ruby, Path::new(&path)))
}

/// The test hooks, private singleton methods of `Native` that only a build
/// with the `test-hooks` feature has (`Cargo.toml`), so a gem built without
/// the option has none, and `rbs:parity` needs no signature for them.
/// `Native::TEST_HOOKS` marks such a build, so the packaging check refuses
/// any package that has it.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(native: RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    let hooks = native.singleton_class()?;
    hooks.define_private_method("panic_in_dirs", function!(panic_in_dirs, 0))?;
    #[cfg(windows)]
    hooks.define_private_method("path_from_utf16", function!(path_from_utf16, 1))?;
    Ok(())
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2266 at Ruby v4.0.10). This crate
    // keeps no Ruby value in a static, and each method answers a new String
    // it makes. dirs keeps no state: each function reads the environment
    // through std's `env::var_os`, which takes std's lock, the passwd
    // database through `getpwuid_r`, the reentrant form, `user-dirs.dirs`
    // through `std::fs`, or a known folder through `SHGetKnownFolderPath`
    // (dirs 7.0.0 `src/lin.rs`, `src/mac.rs`, `src/win.rs`; dirs-sys 0.5.0
    // `src/lib.rs:33-70`, `:150-170`, `src/xdg_user_dirs.rs:94-99`).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let native = ruby
        .define_module("Ferro")?
        .define_module("Dirs")?
        .define_module("Native")?;
    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;
    define(native)
}
