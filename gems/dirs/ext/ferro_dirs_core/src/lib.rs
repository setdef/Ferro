// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Rust of ferro-dirs's native layer that calls nothing in Ruby: it
//! catches a panic in dirs, and decides which exception the panic becomes.
//!
//! A test binary of a gem that links magnus's shared library can't be built,
//! since that library leaves Ruby's C API for the process to supply, so
//! this code is a crate of its own, whose tests link dirs and no Ruby
//! (`gems/dirs/docs/contributors/design.md`, "The crates").

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// A panic inside dirs, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic's message, where `operation` panics.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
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

/// The panics of Rust's slice indexing that dirs-sys 0.5.0 reaches.
///
/// It slices a line of `user-dirs.dirs` without a check: a key of exactly
/// `XDG_DIR`, which `&key[4..key.len()-4]` cuts from 4 to 3, and a value
/// of one double quote, which `&value[1..value.len()-1]` cuts from 1 to 0
/// (dirs-sys 0.5.0 `src/xdg_user_dirs.rs:34-35`, `:52-54`). The file is
/// the user's, read inside the call, so no check before it could see the
/// line dirs-sys reads.
pub const SLICE_PANICS: [&str; 2] = [
    "slice index starts at 4 but ends at 3",
    "slice index starts at 1 but ends at 0",
];

/// The exception a caught panic becomes
/// (`docs/contributors/design/translation.md`, the error rule).
#[derive(Debug, PartialEq, Eq)]
pub enum Raised {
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
