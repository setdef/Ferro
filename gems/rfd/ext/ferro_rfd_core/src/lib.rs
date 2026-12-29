// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The Rust of ferro-rfd's native layer that calls nothing in Ruby, which the
//! extension links, and its unit tests build a test binary of their own, which
//! links rfd and no Ruby (`gems/rfd/docs/contributors/design.md`, "Ruby above,
//! Rust below").

pub mod dialogs;
pub mod future;
pub mod gvl;
pub mod handles;
pub mod memory;
pub mod platform;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// A panic inside rfd, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// A frozen `FileDialog`, `AsyncFileDialog`, or `FileHandle` is shared
/// between Ractors, so each has to be `Sync` as well as `Send`
/// (`docs/contributors/design/translation.md`, "Sending to another Ractor").
/// rfd implements both for `FileDialog` by hand (`src/file_dialog.rs:34-35`),
/// `AsyncFileDialog` holds one, and `FileHandle` holds a `PathBuf`
/// (`src/file_handle/native.rs:9-10`). Compiling fails if a release of rfd
/// takes either away from one of them.
const _: () = {
    const fn shared<T: Send + Sync>() {}
    shared::<rfd::FileDialog>();
    shared::<rfd::AsyncFileDialog>();
    shared::<rfd::FileHandle>();
};

/// The panic a caught payload carries.
#[must_use]
pub fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
    Panic(panic_message(payload.as_ref()))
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

/// The message `Ferro::Rfd::Error` carries for a panic.
#[must_use]
pub fn panic_text(panic: &Panic) -> String {
    format!("rfd panicked: {}", panic.0)
}

#[cfg(test)]
mod tests {
    use super::{capture, panic_text, Panic};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_turns_panics_into_their_messages() {
        assert_eq!(
            capture::<()>(|| panic!("boom")),
            Err(Panic("boom".to_owned()))
        );

        // A message built at run time is a String payload; literal
        // arguments would be folded into a &'static str.
        let built = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        });
        assert_eq!(built, Err(Panic("bad 7".to_owned())));

        let other = capture::<()>(|| std::panic::panic_any(7_u8));
        assert_eq!(other, Err(Panic("Box<dyn Any>".to_owned())));
    }

    #[test]
    fn a_panic_reads_as_rfds() {
        assert_eq!(panic_text(&Panic("boom".to_owned())), "rfd panicked: boom");
    }
}
