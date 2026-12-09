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
//! `fatal` (magnus 0.9.4 `src/error.rs:295-299`): every call into dirs runs
//! under `catch_unwind` (`docs/contributors/design/translation.md`, the
//! error rule).

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};
use std::path::{Path, PathBuf};

#[cfg(all(windows, feature = "test-hooks"))]
use magnus::RArray;
use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

/// A panic inside dirs, with its message.
#[derive(Debug, PartialEq, Eq)]
struct Panic(String);

/// Runs `operation`, catching a panic.
fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation))
        .map_err(|payload| Panic(panic_message(payload.as_ref())))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// The panics of Rust's slice indexing that dirs-sys 0.5.0 reaches on a
/// line of `user-dirs.dirs` it slices without a check: a key of exactly
/// `XDG_DIR`, which `&key[4..key.len()-4]` cuts from 4 to 3, and a value
/// of one double quote, which `&value[1..value.len()-1]` cuts from 1 to 0
/// (dirs-sys 0.5.0 `src/xdg_user_dirs.rs:34-35`, `:52-54`). The file is
/// the user's, read inside the call, so no check before it could see the
/// line dirs-sys reads.
const SLICE_PANICS: [&str; 2] = [
    "slice index starts at 4 but ends at 3",
    "slice index starts at 1 but ends at 0",
];

/// The exception a caught panic becomes
/// (`docs/contributors/design/translation.md`, the error rule).
#[derive(Debug, PartialEq, Eq)]
enum Raised {
    /// `RangeError` with the panic's text, for a panic in `SLICE_PANICS`,
    /// as Ruby's `String#[]=` raises `RangeError` for a range it cannot
    /// cut.
    Range(String),
    /// `RuntimeError`, as "dirs panicked: ...", for any other panic: dirs has
    /// no error type, so the gem defines no class for one, and raises what
    /// Ruby's `raise "text"` does.
    Runtime(String),
}

impl From<Panic> for Raised {
    fn from(panic: Panic) -> Self {
        if SLICE_PANICS.contains(&panic.0.as_str()) {
            Self::Range(panic.0)
        } else {
            Self::Runtime(format!("dirs panicked: {}", panic.0))
        }
    }
}

impl Raised {
    /// The Ruby exception.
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

#[cfg(test)]
mod tests {
    use super::{capture, Panic, Raised, SLICE_PANICS};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_catches_a_panic_with_its_message() {
        let caught = capture(|| panic!("the {} panicked", "crate"));
        assert_eq!(caught, Err::<(), _>(Panic("the crate panicked".to_owned())));
    }

    #[test]
    fn capture_words_a_payload_that_is_not_text_as_rusts_hook_does() {
        let caught = capture(|| std::panic::panic_any(7_u8));
        assert_eq!(caught, Err::<(), _>(Panic("Box<dyn Any>".to_owned())));
    }

    // The texts SLICE_PANICS matches are Rust's own, from the slicing
    // dirs-sys does: a change of wording in a Rust release fails here.
    #[test]
    fn the_slice_panics_are_rusts_words_for_the_cuts_dirs_sys_makes() {
        let key = b"XDG_DIR".to_vec();
        let value = b"\"".to_vec();
        let key_panic = capture(|| key[4..key.len() - 4].len());
        let value_panic = capture(|| value[1..value.len() - 1].len());
        assert_eq!(key_panic, Err(Panic(SLICE_PANICS[0].to_owned())));
        assert_eq!(value_panic, Err(Panic(SLICE_PANICS[1].to_owned())));
    }

    #[test]
    fn a_slice_panic_raises_range_error_with_its_text() {
        for text in SLICE_PANICS {
            assert_eq!(
                Raised::from(Panic(text.to_owned())),
                Raised::Range(text.to_owned())
            );
        }
    }

    #[test]
    fn any_other_panic_raises_runtime_error() {
        assert_eq!(
            Raised::from(Panic("slice index starts at 9 but ends at 8".to_owned())),
            Raised::Runtime("dirs panicked: slice index starts at 9 but ends at 8".to_owned())
        );
    }

    // dirs reads user-dirs.dirs on every Unix but macOS (dirs-sys 0.5.0
    // src/lib.rs:101-134). One test sets the environment, so no other test
    // of this binary reads it meanwhile, and puts it back.
    #[cfg(all(unix, not(target_os = "macos")))]
    #[test]
    fn dirs_panics_on_the_lines_slice_panics_names() {
        let config = std::env::temp_dir().join(format!("ferro-dirs-{}", std::process::id()));
        std::fs::create_dir_all(&config).unwrap();
        let saved = std::env::var_os("XDG_CONFIG_HOME");
        std::env::set_var("XDG_CONFIG_HOME", &config);
        let outcomes: Vec<_> = ["XDG_DIR=\"$HOME/x\"\n", "XDG_MUSIC_DIR=\"\n"]
            .iter()
            .map(|line| {
                std::fs::write(config.join("user-dirs.dirs"), line).unwrap();
                capture(dirs::audio_dir).map_err(Raised::from)
            })
            .collect();
        match saved {
            Some(value) => std::env::set_var("XDG_CONFIG_HOME", value),
            None => std::env::remove_var("XDG_CONFIG_HOME"),
        }
        std::fs::remove_dir_all(&config).unwrap();
        assert_eq!(
            outcomes,
            SLICE_PANICS.map(|text| Err(Raised::Range(text.to_owned())))
        );
    }
}
