// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The settings and paths that ferro-arboard's Ruby and its native layer hand
//! each other as plain Ruby values, as arboard's (`gems/arboard/docs/contributors/design.md`,
//! "Ruby above, Rust below").

use std::borrow::Cow;
use std::path::PathBuf;

use magnus::{Error, RArray, RString, Ruby, Symbol, TryConvert, Value};

use crate::memory;

pub use platform::{clear_settings, get_settings, set_settings};
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
pub use platform::{instant, kind};

/// The settings of a Ruby `Set`, as `Set#options` lists them: the Linux
/// selection, the Linux wait (`nil`, `:forever`, `:once`, or the seconds
/// left until a deadline), and the three history exclusions.
pub type SetArgs = (Option<Symbol>, Value, bool, bool, bool);

/// The `ArgumentError` for a setting this platform's arboard lacks. The
/// Ruby builders define such settings only where they exist, so this is
/// reachable only by calling the private methods directly.
fn unavailable(ruby: &Ruby, setting: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("{setting} is not available on this platform"),
    )
}

/// Selections, waiting, and the KDE history hint, where arboard speaks X11 or
/// Wayland.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod platform {
    use super::{unavailable, Error, Ruby, SetArgs, Symbol, TryConvert, Value};
    use arboard::LinuxClipboardKind;
    use ferro_arboard_core::deadline::deadline;
    use ferro_arboard_core::settings::{ClearSettings, GetSettings, SetSettings, Wait};
    use magnus::value::ReprValue;
    use std::time::Instant;

    /// The selection the variant's name `selection` names.
    ///
    /// # Errors
    ///
    /// `ArgumentError` for a name no variant has.
    pub fn kind(ruby: &Ruby, selection: Symbol) -> Result<LinuxClipboardKind, Error> {
        match selection.name()?.as_ref() {
            "Clipboard" => Ok(LinuxClipboardKind::Clipboard),
            "Primary" => Ok(LinuxClipboardKind::Primary),
            "Secondary" => Ok(LinuxClipboardKind::Secondary),
            other => Err(Error::new(
                ruby.exception_arg_error(),
                format!("unknown LinuxClipboardKind {other}"),
            )),
        }
    }

    /// The settings of a read of `selection`.
    ///
    /// # Errors
    ///
    /// As [`kind`].
    pub fn get_settings(ruby: &Ruby, selection: Option<Symbol>) -> Result<GetSettings, Error> {
        let selection = selection.map(|name| kind(ruby, name)).transpose()?;
        Ok(GetSettings { selection })
    }

    /// The settings of a clear of `selection`.
    ///
    /// # Errors
    ///
    /// As [`kind`].
    pub fn clear_settings(ruby: &Ruby, selection: Option<Symbol>) -> Result<ClearSettings, Error> {
        let selection = selection.map(|name| kind(ruby, name)).transpose()?;
        Ok(ClearSettings { selection })
    }

    fn wait(ruby: &Ruby, value: Value) -> Result<Wait, Error> {
        if value.is_nil() {
            return Ok(Wait::None);
        }
        if let Some(symbol) = Symbol::from_value(value) {
            return match symbol.name()?.as_ref() {
                "forever" => Ok(Wait::Forever),
                "once" => Ok(Wait::Once),
                other => Err(Error::new(
                    ruby.exception_arg_error(),
                    format!("unknown wait {other}"),
                )),
            };
        }
        instant(ruby, f64::try_convert(value)?).map(Wait::Until)
    }

    /// The `Instant` `remaining` seconds from now.
    ///
    /// # Errors
    ///
    /// `RangeError` for one that `deadline` refuses.
    pub fn instant(ruby: &Ruby, remaining: f64) -> Result<Instant, Error> {
        deadline(Instant::now(), remaining)
            .map_err(|message| Error::new(ruby.exception_range_error(), message))
    }

    /// The settings of a write.
    ///
    /// # Errors
    ///
    /// As [`kind`] and [`instant`], and `ArgumentError` for a setting only
    /// another system has.
    pub fn set_settings(ruby: &Ruby, args: SetArgs) -> Result<SetSettings, Error> {
        let (selection, wait_value, exclude_from_history, monitoring, cloud) = args;
        if monitoring {
            return Err(unavailable(ruby, "exclude_from_monitoring"));
        }
        if cloud {
            return Err(unavailable(ruby, "exclude_from_cloud"));
        }
        Ok(SetSettings {
            selection: selection.map(|name| kind(ruby, name)).transpose()?,
            wait: wait(ruby, wait_value)?,
            exclude_from_history,
        })
    }
}

/// The history exclusions, on macOS and Windows.
#[cfg(any(target_os = "macos", windows))]
mod platform {
    use super::{unavailable, Error, Ruby, SetArgs, Symbol};
    use ferro_arboard_core::settings::{ClearSettings, GetSettings, SetSettings};
    use magnus::value::ReprValue;

    /// Refuses a selection, which only Linux has.
    fn refuse_selection(ruby: &Ruby, selection: Option<Symbol>) -> Result<(), Error> {
        selection.map_or(Ok(()), |_| Err(unavailable(ruby, "clipboard")))
    }

    /// The settings of a read.
    ///
    /// # Errors
    ///
    /// `ArgumentError` for a selection, which only Linux has.
    pub fn get_settings(ruby: &Ruby, selection: Option<Symbol>) -> Result<GetSettings, Error> {
        refuse_selection(ruby, selection).map(|()| GetSettings {})
    }

    /// The settings of a clear.
    ///
    /// # Errors
    ///
    /// `ArgumentError` for a selection, which only Linux has.
    pub fn clear_settings(ruby: &Ruby, selection: Option<Symbol>) -> Result<ClearSettings, Error> {
        refuse_selection(ruby, selection).map(|()| ClearSettings {})
    }

    /// The settings of a write.
    ///
    /// # Errors
    ///
    /// `ArgumentError` for a setting only another system has.
    pub fn set_settings(ruby: &Ruby, args: SetArgs) -> Result<SetSettings, Error> {
        let (selection, wait, exclude_from_history, exclude_from_monitoring, exclude_from_cloud) =
            args;
        refuse_selection(ruby, selection)?;
        if !wait.is_nil() {
            return Err(unavailable(ruby, "wait"));
        }
        #[cfg(target_os = "macos")]
        {
            if exclude_from_monitoring {
                return Err(unavailable(ruby, "exclude_from_monitoring"));
            }
            if exclude_from_cloud {
                return Err(unavailable(ruby, "exclude_from_cloud"));
            }
        }
        Ok(SetSettings {
            exclude_from_history,
            #[cfg(windows)]
            exclude_from_monitoring,
            #[cfg(windows)]
            exclude_from_cloud,
        })
    }
}

/// A path from Ruby, byte for byte, as Unix allows.
#[cfg(unix)]
fn path(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    use std::os::unix::ffi::OsStringExt;
    let bytes = memory::owned_bytes(ruby, RString::try_convert(path)?)?;
    Ok(PathBuf::from(std::ffi::OsString::from_vec(bytes)))
}

/// A path from Ruby, which Windows takes as UTF-8.
#[cfg(not(unix))]
fn path(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    memory::owned_text(ruby, RString::try_convert(path)?).map(PathBuf::from)
}

/// The paths a Ruby Array of Strings holds.
///
/// # Errors
///
/// `TypeError` for an element that is no String, `EncodingError` on Windows
/// for one that is no text, and `NoMemoryError` where memory runs out.
pub fn paths(ruby: &Ruby, list: RArray) -> Result<Vec<PathBuf>, Error> {
    list.into_iter().map(|each| path(ruby, each)).collect()
}

/// A Ruby Array of the paths arboard returned.
///
/// They come from UTF-8 on macOS and Linux, so the conversion is exact there.
/// On Windows they come from UTF-16 (clipboard-win 5.4.3
/// `src/raw.rs:603-638`), and a lone surrogate becomes U+FFFD, as Ruby's `Dir`
/// converts such a name (Ruby v4.0.9 `win32/win32.c:2193-2235`;
/// `gems/arboard/docs/contributors/design.md`, "Text and paths").
///
/// # Errors
///
/// `NoMemoryError` where memory runs out.
pub fn paths_to_ruby(ruby: &Ruby, paths: &[PathBuf]) -> Result<RArray, Error> {
    let texts: Vec<Cow<'_, str>> = paths.iter().map(|path| path.to_string_lossy()).collect();
    memory::utf8_array(ruby, &texts)
}
