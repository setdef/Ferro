// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-arboard: Ruby bindings for arboard 3.7.0.
//!
//! Ruby owns the public API (`lib/ferro/arboard`). This crate defines
//! `Ferro::Arboard::Clipboard`, its constructor, and one private method per
//! terminal operation of arboard's `Get`, `Set`, and `Clear` builders. Each
//! private method takes the settings the Ruby builder collected, rebuilds
//! arboard's builder, and completes it
//! (`gems/arboard/docs/contributors/design.md`, "Ruby above, Rust below").
//! Beside it, the private module `Ferro::Arboard::Native` formats arboard's
//! `Debug` texts, so Ruby's `debug` methods cannot drift from the crate.
//!
//! Three rules hold for every method:
//!
//! - An `arboard::Error` raises the matching `Ferro::Arboard::Error`
//!   subclass with the crate's `Display` text.
//! - A panic never reaches magnus, which would turn it into Ruby's uncatchable
//!   `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call into arboard
//!   runs under `catch_unwind` and raises `Ferro::Arboard::Error` instead.
//! - Running out of memory raises `NoMemoryError`, as Ruby's own copies do:
//!   every copy between a Ruby String and Rust goes through `memory.rs`.

#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod background_drop;
mod gvl;
mod lock;
mod memory;
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod wait_thread;

use std::any::Any;
use std::borrow::Cow;
use std::panic::{self, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::Arc;

use magnus::rb_sys::AsRawValue;
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, ExceptionClass, RArray, RClass, RModule,
    RString, Ruby, Symbol, Value,
};

/// The Ruby `Ferro::Arboard::Clipboard`: one arboard clipboard.
///
/// arboard's methods take `&mut self`, and a Ruby object may be reached from
/// several threads, so the clipboard sits behind a lock, one whose wait Ruby
/// can interrupt (`lock.rs`), in an `Arc`, so that a write that waits can
/// hold a turn on a thread of its own after the Ruby call ends
/// (`wait_thread.rs`). `arboard::Clipboard` is `Send` and `Sync`
/// (arboard `src/lib.rs:510-516`), so a frozen instance may be shared between
/// Ractors. On macOS and Windows every clipboard's lock takes its turns from
/// one gate (`SYSTEM_GATE`), since arboard's calls crash the process when two reach
/// the system's clipboard at once.
///
/// Ruby frees it during a GC sweep, holding the GVL. On X11, dropping the
/// last one hands the contents to the clipboard manager, waiting up to
/// 100 ms (arboard `src/platform/linux/x11.rs:790`), and joins the server
/// thread (`x11.rs:1105-1135`), so on Linux arboard's clipboard drops on a
/// thread of its own (`platform::Owned`, `background_drop.rs`).
#[magnus::wrap(
    class = "Ferro::Arboard::Clipboard",
    free_immediately,
    size,
    frozen_shareable
)]
struct Clipboard(Arc<lock::Lock<platform::Owned>>);

/// arboard's `Clipboard` is `Send` and `Sync`, which arboard asserts only in
/// a test of its own (`src/lib.rs:510-516`). A frozen `Clipboard` crosses to
/// other Ractors on it, and on Linux a write that waits moves the
/// clipboard's turn to a thread of its own (`wait_thread.rs`). Compiling fails if a release of
/// arboard takes either away.
const _: () = {
    const fn shared<T: Send + Sync>() {}
    shared::<arboard::Clipboard>();
};

/// The Ruby `Ferro::Arboard::Native::NoClone`, which a Ruby `Get`, `Set`,
/// and `Clear` hold because arboard's builders have no `Clone`. It holds
/// nothing and has no Marshal hook, so Ruby 4.1, which copies a plain object
/// for another Ractor field by field, refuses the builder that holds it, as
/// the translation table's Ractor row has it, and Marshal refuses it too
/// (`docs/contributors/design/translation.md`, "Sending to another Ractor").
#[magnus::wrap(class = "Ferro::Arboard::Native::NoClone", free_immediately, size)]
struct NoClone;

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

/// Why a call into arboard failed.
#[derive(Debug)]
enum Failure {
    /// arboard returned an error.
    Arboard(arboard::Error),
    /// arboard panicked, with this message.
    Panic(String),
}

/// Runs `operation`, catching a panic as `Failure::Panic`.
fn capture<T>(operation: impl FnOnce() -> Result<T, arboard::Error>) -> Result<T, Failure> {
    match panic::catch_unwind(AssertUnwindSafe(operation)) {
        Ok(result) => result.map_err(Failure::Arboard),
        Err(payload) => Err(Failure::Panic(panic_message(payload.as_ref()))),
    }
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

/// The Ruby exception for `failure`.
fn raise(ruby: &Ruby, failure: &Failure) -> Error {
    exception(ruby, failure).unwrap_or_else(|lookup| lookup)
}

/// The Ruby class a failure raises, as a name under `Ferro::Arboard::Error`
/// (`None` for the base class), and the argument its constructor takes.
///
/// Unit variants get the crate's `Display` text as their message.
/// `Unknown` gets its description, and its Ruby class formats the message
/// as arboard does (`src/common.rs:62`). `Error` is `#[non_exhaustive]`
/// (`src/common.rs:19`), so a variant a later arboard adds raises the base
/// class with its `Display` text; arboard 3.7.0 has no such variant, so the
/// fallback arm cannot be reached or tested until one exists. A panic
/// raises the base class too, since arboard never returned it.
fn class_and_message(failure: &Failure) -> (Option<&'static str>, String) {
    let error = match failure {
        Failure::Panic(message) => return (None, format!("arboard panicked: {message}")),
        Failure::Arboard(error) => error,
    };
    let variant = match error {
        arboard::Error::ContentNotAvailable => "ContentNotAvailable",
        arboard::Error::ClipboardNotSupported => "ClipboardNotSupported",
        arboard::Error::ClipboardOccupied => "ClipboardOccupied",
        arboard::Error::ConversionFailure => "ConversionFailure",
        arboard::Error::Unknown { description } => return (Some("Unknown"), description.clone()),
        _ => return (None, error.to_string()),
    };
    (Some(variant), error.to_string())
}

/// `Ferro::Arboard::Error`, the base class.
fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get::<_, RModule>("Arboard")?
        .const_get("Error")
}

/// Builds the exception for `failure`, or returns the error that looking
/// up its class raised.
fn exception(ruby: &Ruby, failure: &Failure) -> Result<Error, Error> {
    let base = base_error(ruby)?;
    let (variant, message) = class_and_message(failure);
    let class = match variant {
        Some(name) => base.const_get(name)?,
        None => base,
    };
    Ok(Error::new(class, message))
}

/// The value of work that ran without the GVL, or the Ruby exception for
/// its failure. A panic outside `capture` (none is expected) still raises
/// `Ferro::Arboard::Error` rather than reaching magnus.
fn settle<T>(ruby: &Ruby, outcome: std::thread::Result<Result<T, Failure>>) -> Result<T, Error> {
    outcome
        .unwrap_or_else(|payload| Err(Failure::Panic(panic_message(payload.as_ref()))))
        .map_err(|failure| raise(ruby, &failure))
}

/// Whether the PNG encoder arboard calls on Linux and Windows takes an RGBA
/// buffer of `len` bytes as a `width` by `height` image without panicking.
/// arboard hands the encoder each dimension as `as u32`
/// (`src/platform/linux/mod.rs:38-46`, `src/platform/windows.rs:132-144`),
/// and the encoder asserts the byte count against four bytes per pixel of
/// those truncated sizes (image 0.25.10 `src/codecs/png.rs:740-746`,
/// `src/color.rs:284-288`), a panic when they differ. It returns an error
/// for a zero dimension, which arboard raises as `ConversionFailure`, and on
/// Linux arboard refuses an empty buffer or a zero dimension itself
/// (`src/platform/linux/mod.rs:33-35`), so those reach arboard.
///
/// This function and its three tests come from Tokra's `tokra_clipboard`
/// binding.
#[cfg(any(test, not(target_os = "macos")))]
const fn png_encoder_takes(len: usize, width: usize, height: usize) -> bool {
    // `as u32` keeps the low 32 bits, which the mask does in `u64`.
    let row = (width as u64 & 0xFFFF_FFFF) * 4;
    len as u64 == row.saturating_mul(height as u64 & 0xFFFF_FFFF)
}

/// Whether arboard's Windows clipboard code takes an RGBA buffer of `len`
/// bytes as a `width` by `height` image as it is given, which holds for
/// sizes below 2**32 with exactly four bytes per pixel. `add_cf_dibv5`
/// counts in `usize`, where the PNG step counts the low 32 bits
/// (`png_encoder_takes`): `flip_v` allocates a `width * 4` row
/// (`src/platform/windows.rs:273-274`) and slices `height` rows of it from
/// the buffer (`windows.rs:276-287`). At or above 2**32, a run of arboard
/// 3.7.0 alone wrote the narrower image its PNG step sees (one row), or
/// panicked (two rows or more, `windows.rs:284` and the slices), or
/// allocated a row that may abort the process, where Ruby cannot rescue it,
/// depending on the machine's memory, so those sizes are refused.
#[cfg(any(test, windows))]
const fn dibv5_takes(len: usize, width: usize, height: usize) -> bool {
    const LIMIT: usize = 1 << 32;
    if width as u64 >= LIMIT as u64 || height as u64 >= LIMIT as u64 {
        return false;
    }
    len == width.saturating_mul(height).saturating_mul(4)
}

/// Whether arboard can take an RGBA buffer of `len` bytes as a `width` by
/// `height` image on macOS without panicking: the buffer is not empty, since
/// arboard unwraps `CGDataProviderCreateWithData`, which fails for one
/// (arboard `src/platform/osx.rs:58-69`), and `width * 4 * height` fits in a
/// `usize`, since arboard computes `4 * width` unchecked (`osx.rs:86`).
/// arboard refuses a short buffer or a zero dimension itself, with
/// `ConversionFailure` when `CGImageCreate` fails (`osx.rs:80-95`), and draws
/// a longer buffer from its first bytes.
#[cfg(any(test, target_os = "macos"))]
const fn is_drawable_by_core_graphics(len: usize, width: usize, height: usize) -> bool {
    len != 0
        && match width.checked_mul(4) {
            Some(row) => row.checked_mul(height).is_some(),
            None => false,
        }
}

/// Whether this platform's arboard can take an RGBA buffer of `len` bytes
/// as a `width` by `height` image without panicking.
#[cfg(all(not(target_os = "macos"), not(windows)))]
const fn arboard_can_draw(len: usize, width: usize, height: usize) -> bool {
    png_encoder_takes(len, width, height)
}

/// Whether this platform's arboard can take an RGBA buffer of `len` bytes
/// as a `width` by `height` image without panicking.
#[cfg(windows)]
const fn arboard_can_draw(len: usize, width: usize, height: usize) -> bool {
    png_encoder_takes(len, width, height) && dibv5_takes(len, width, height)
}

/// Whether this platform's arboard can take an RGBA buffer of `len` bytes
/// as a `width` by `height` image without panicking.
#[cfg(target_os = "macos")]
const fn arboard_can_draw(len: usize, width: usize, height: usize) -> bool {
    is_drawable_by_core_graphics(len, width, height)
}

/// The settings of a Ruby `Set`, as `Set#options` lists them: the Linux
/// selection, the Linux wait (`nil`, `:forever`, `:once`, or the seconds
/// left until a deadline), and the three history exclusions.
type SetArgs = (Option<Symbol>, Value, bool, bool, bool);

/// The `ArgumentError` for a setting this platform's arboard lacks. The
/// Ruby builders define such settings only where they exist, so this is
/// reachable only by calling the private methods directly.
fn unavailable(ruby: &Ruby, setting: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("{setting} is not available on this platform"),
    )
}

/// The point `remaining` seconds after `now`, as `SetExtLinux::wait_until`
/// takes it. A negative count is that far before `now`, as Rust code
/// reaches a past deadline with `Instant::now() - Duration`; taking every
/// past deadline as `now` would accept `-Infinity` and a deadline before
/// the clock's range, which no Rust caller can pass. A NaN or infinite
/// count, or one past the clock's range either way, fails with the message
/// Rust panics with for it, since Rust code builds such an `Instant` with
/// `Instant::now() + Duration` or `- Duration` (core
/// `Duration::try_from_secs_f64`, std `Instant`'s `Add` and `Sub`).
#[cfg(any(
    test,
    all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    )
))]
fn deadline(now: std::time::Instant, remaining: f64) -> Result<std::time::Instant, String> {
    let seconds = |count: f64| {
        std::time::Duration::try_from_secs_f64(count).map_err(|error| error.to_string())
    };
    if remaining < 0.0 {
        return now
            .checked_sub(seconds(-remaining)?)
            .ok_or_else(|| "overflow when subtracting duration from instant".to_owned());
    }
    now.checked_add(seconds(remaining)?)
        .ok_or_else(|| "overflow when adding duration to instant".to_owned())
}

/// Linux and the other Unixes arboard serves with X11 or Wayland
/// (arboard `src/lib.rs:24-28`): selections, waiting, and the KDE history
/// hint.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod platform {
    use super::{deadline, unavailable, Error, RString, Ruby, SetArgs, Symbol, Value};
    use arboard::{ClearExtLinux, GetExtLinux, LinuxClipboardKind, SetExtLinux};
    use magnus::value::ReprValue;
    use magnus::TryConvert;

    pub const NAME: &str = "linux";

    /// arboard's clipboard, which drops on a thread of its own, since
    /// dropping the last one on X11 waits for a clipboard manager
    /// (`background_drop.rs`).
    pub type Owned = crate::background_drop::BackgroundDrop<arboard::Clipboard>;

    pub const fn own(clipboard: arboard::Clipboard) -> Owned {
        Owned::new(clipboard)
    }

    /// Opening connects to the X server and waits for its answers (arboard
    /// `src/platform/linux/x11.rs:139-172`), over TCP for a remote display,
    /// which x11rb connects with no timeout (x11rb 0.13.2
    /// `src/rust_connection/stream.rs:165`).
    pub const BLOCKS_ON_NEW: bool = true;

    pub struct GetOptions(Option<LinuxClipboardKind>);

    pub struct SetOptions {
        selection: Option<LinuxClipboardKind>,
        wait: Wait,
        exclude_from_history: bool,
    }

    enum Wait {
        None,
        Forever,
        Once,
        Until(std::time::Instant),
    }

    fn kind(ruby: &Ruby, selection: Symbol) -> Result<LinuxClipboardKind, Error> {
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

    pub fn get_options(ruby: &Ruby, selection: Option<Symbol>) -> Result<GetOptions, Error> {
        Ok(GetOptions(
            selection.map(|name| kind(ruby, name)).transpose()?,
        ))
    }

    /// `LinuxClipboardKind#debug`: the `Debug` arboard derives for it
    /// (`src/platform/linux/mod.rs:104`), formatted by Rust.
    pub fn linux_clipboard_kind_debug(ruby: &Ruby, name: Symbol) -> Result<RString, Error> {
        crate::memory::debug_str(ruby, &kind(ruby, name)?)
    }

    /// `LinuxClipboardKind#to_i`: the variant's integer value, the number
    /// Rust's `as u8` gives for the fieldless enum
    /// (`src/platform/linux/mod.rs:104-122`).
    pub fn linux_clipboard_kind_to_i(ruby: &Ruby, name: Symbol) -> Result<u8, Error> {
        kind(ruby, name).map(|selection| selection as u8)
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

    /// The `Instant` `remaining` seconds from now, or `RangeError` for one
    /// `deadline` refuses.
    fn instant(ruby: &Ruby, remaining: f64) -> Result<std::time::Instant, Error> {
        deadline(std::time::Instant::now(), remaining)
            .map_err(|message| Error::new(ruby.exception_range_error(), message))
    }

    /// `SetExtLinux#wait_until`'s check: raises `RangeError` where the
    /// deadline is given, as Rust panics where it builds the `Instant`.
    pub fn check_deadline(ruby: &Ruby, remaining: f64) -> Result<(), Error> {
        instant(ruby, remaining).map(drop)
    }

    pub fn set_options(ruby: &Ruby, args: SetArgs) -> Result<SetOptions, Error> {
        let (selection, wait_value, exclude_from_history, monitoring, cloud) = args;
        if monitoring {
            return Err(unavailable(ruby, "exclude_from_monitoring"));
        }
        if cloud {
            return Err(unavailable(ruby, "exclude_from_cloud"));
        }
        Ok(SetOptions {
            selection: selection.map(|name| kind(ruby, name)).transpose()?,
            wait: wait(ruby, wait_value)?,
            exclude_from_history,
        })
    }

    impl GetOptions {
        pub fn get(self, clipboard: &mut arboard::Clipboard) -> arboard::Get<'_> {
            let get = clipboard.get();
            match self.0 {
                Some(selection) => get.clipboard(selection),
                None => get,
            }
        }

        pub fn clear(self, clipboard: &mut arboard::Clipboard) -> Result<(), arboard::Error> {
            match self.0 {
                Some(selection) => clipboard.clear_with().clipboard(selection),
                None => clipboard.clear_with().default(),
            }
        }
    }

    impl SetOptions {
        /// Whether the write waits after it sets the contents.
        pub const fn waits(&self) -> bool {
            !matches!(self.wait, Wait::None)
        }

        pub fn set(self, clipboard: &mut arboard::Clipboard) -> arboard::Set<'_> {
            let mut set = clipboard.set();
            if let Some(selection) = self.selection {
                set = set.clipboard(selection);
            }
            set = match self.wait {
                Wait::None => set,
                Wait::Forever => set.wait(),
                Wait::Once => set.wait_once(),
                Wait::Until(deadline) => set.wait_until(deadline),
            };
            if self.exclude_from_history {
                set = set.exclude_from_history();
            }
            set
        }
    }
}

/// macOS (arboard `src/lib.rs:33-34`): the history exclusion only.
#[cfg(target_os = "macos")]
mod platform {
    use super::{unavailable, Error, Ruby, SetArgs, Symbol};
    use arboard::SetExtApple;
    use magnus::value::ReprValue;

    pub const NAME: &str = "macos";

    /// arboard's clipboard, which drops where Ruby frees it: releasing the
    /// general pasteboard waits for nothing.
    pub type Owned = arboard::Clipboard;

    pub const fn own(clipboard: arboard::Clipboard) -> Owned {
        clipboard
    }

    /// Opening takes the general pasteboard (arboard
    /// `src/platform/osx.rs:111-129`), which waits for no other program.
    pub const BLOCKS_ON_NEW: bool = false;

    pub struct GetOptions;

    pub struct SetOptions {
        exclude_from_history: bool,
    }

    pub fn get_options(ruby: &Ruby, selection: Option<Symbol>) -> Result<GetOptions, Error> {
        if selection.is_some() {
            return Err(unavailable(ruby, "clipboard"));
        }
        Ok(GetOptions)
    }

    pub fn set_options(ruby: &Ruby, args: SetArgs) -> Result<SetOptions, Error> {
        let (selection, wait, exclude_from_history, monitoring, cloud) = args;
        if selection.is_some() {
            return Err(unavailable(ruby, "clipboard"));
        }
        if !wait.is_nil() {
            return Err(unavailable(ruby, "wait"));
        }
        if monitoring {
            return Err(unavailable(ruby, "exclude_from_monitoring"));
        }
        if cloud {
            return Err(unavailable(ruby, "exclude_from_cloud"));
        }
        Ok(SetOptions {
            exclude_from_history,
        })
    }

    impl GetOptions {
        // A Get here carries no settings, so it builds arboard's default.
        pub fn get(self, clipboard: &mut arboard::Clipboard) -> arboard::Get<'_> {
            let Self = self;
            clipboard.get()
        }

        pub fn clear(self, clipboard: &mut arboard::Clipboard) -> Result<(), arboard::Error> {
            let Self = self;
            clipboard.clear_with().default()
        }
    }

    impl SetOptions {
        pub fn set(self, clipboard: &mut arboard::Clipboard) -> arboard::Set<'_> {
            let set = clipboard.set();
            if self.exclude_from_history {
                set.exclude_from_history()
            } else {
                set
            }
        }
    }
}

/// Windows (arboard `src/lib.rs:30-31`): the three history exclusions.
#[cfg(windows)]
mod platform {
    use super::{unavailable, Error, Ruby, SetArgs, Symbol};
    use arboard::SetExtWindows;
    use magnus::value::ReprValue;

    pub const NAME: &str = "windows";

    /// arboard's clipboard, which drops where Ruby frees it: it holds
    /// nothing (`src/platform/windows.rs:535-537`).
    pub type Owned = arboard::Clipboard;

    pub const fn own(clipboard: arboard::Clipboard) -> Owned {
        clipboard
    }

    /// Opening does nothing until a builder opens the clipboard (arboard
    /// `src/platform/windows.rs:535-537`).
    pub const BLOCKS_ON_NEW: bool = false;

    pub struct GetOptions;

    pub struct SetOptions {
        exclude_from_history: bool,
        exclude_from_monitoring: bool,
        exclude_from_cloud: bool,
    }

    pub fn get_options(ruby: &Ruby, selection: Option<Symbol>) -> Result<GetOptions, Error> {
        if selection.is_some() {
            return Err(unavailable(ruby, "clipboard"));
        }
        Ok(GetOptions)
    }

    pub fn set_options(ruby: &Ruby, args: SetArgs) -> Result<SetOptions, Error> {
        let (selection, wait, exclude_from_history, exclude_from_monitoring, exclude_from_cloud) =
            args;
        if selection.is_some() {
            return Err(unavailable(ruby, "clipboard"));
        }
        if !wait.is_nil() {
            return Err(unavailable(ruby, "wait"));
        }
        Ok(SetOptions {
            exclude_from_history,
            exclude_from_monitoring,
            exclude_from_cloud,
        })
    }

    impl GetOptions {
        // A Get here carries no settings, so it builds arboard's default.
        pub fn get(self, clipboard: &mut arboard::Clipboard) -> arboard::Get<'_> {
            let Self = self;
            clipboard.get()
        }

        pub fn clear(self, clipboard: &mut arboard::Clipboard) -> Result<(), arboard::Error> {
            let Self = self;
            clipboard.clear_with().default()
        }
    }

    impl SetOptions {
        pub fn set(self, clipboard: &mut arboard::Clipboard) -> arboard::Set<'_> {
            let mut set = clipboard.set();
            if self.exclude_from_monitoring {
                set = set.exclude_from_monitoring();
            }
            if self.exclude_from_cloud {
                set = set.exclude_from_cloud();
            }
            if self.exclude_from_history {
                set = set.exclude_from_history();
            }
            set
        }
    }
}

/// The `arboard::Error` variant `name`, with `description` for `Unknown`.
/// Ruby's error classes send only their own names.
fn arboard_error(
    ruby: &Ruby,
    name: Symbol,
    description: Option<RString>,
) -> Result<arboard::Error, Error> {
    let description = description
        .map(|text| memory::owned_text(ruby, text))
        .transpose()?;
    match name.name()?.as_ref() {
        "ContentNotAvailable" => Ok(arboard::Error::ContentNotAvailable),
        "ClipboardNotSupported" => Ok(arboard::Error::ClipboardNotSupported),
        "ClipboardOccupied" => Ok(arboard::Error::ClipboardOccupied),
        "ConversionFailure" => Ok(arboard::Error::ConversionFailure),
        "Unknown" => Ok(arboard::Error::Unknown {
            description: description.unwrap_or_default(),
        }),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("unknown arboard::Error variant {other}"),
        )),
    }
}

/// `Error#debug` for the variant `name`: arboard's hand-written `Debug`
/// (`src/common.rs:69-90`), formatted by Rust.
fn error_debug(ruby: &Ruby, name: Symbol, description: Option<RString>) -> Result<RString, Error> {
    memory::debug_str(ruby, &arboard_error(ruby, name, description)?)
}

/// What the three methods of std's `Error` answer for `error`, each error
/// as its `Display` text. `description` and `cause` are deprecated, and
/// bound all the same, as the translation table's row for std's `Error`
/// has it.
#[allow(deprecated)]
fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

/// What std's `Error` answers for the variant `name`: `description`, then
/// `source` and `cause`, which are `nil` where arboard's impl keeps the
/// trait's defaults, as its empty `impl Error for Error {}` does
/// (`src/common.rs:67`). A `name` of `nil` stands for no variant, and the
/// impl is the same for every one. An answer that is an error is raised
/// as `ArgumentError`, since the gem has no Ruby value for one.
fn error_std(
    ruby: &Ruby,
    name: Option<Symbol>,
    description: Option<RString>,
) -> Result<RArray, Error> {
    let error = match name {
        None => arboard::Error::ContentNotAvailable,
        Some(name) => arboard_error(ruby, name, description)?,
    };
    let (description, source, cause) =
        panic::catch_unwind(AssertUnwindSafe(|| std_answers(&error)))
            .map_err(|payload| raise(ruby, &Failure::Panic(panic_message(payload.as_ref()))))?;
    if let Some(held) = source.or(cause) {
        return Err(Error::new(
            base_error(ruby)?,
            format!("arboard's Error answered an error the gem has no Ruby value for: {held}"),
        ));
    }
    let description = memory::utf8_str(ruby, &description)?;
    memory::array(
        ruby,
        &[
            description.as_value(),
            ruby.qnil().as_value(),
            ruby.qnil().as_value(),
        ],
    )
}

/// `ImageData#debug`: the `Debug` arboard derives for `ImageData`
/// (`src/common.rs:126`), formatted by Rust over the same fields, as Ruby
/// grows the text (`memory::debug_str`).
fn image_data_debug(
    ruby: &Ruby,
    width: usize,
    height: usize,
    bytes: RString,
) -> Result<RString, Error> {
    let raw = bytes.as_raw();
    // SAFETY: magnus asks that Ruby neither free nor change `bytes` while
    // the slice lives (`RString::as_slice`, magnus 0.9.4
    // `src/r_string.rs:714-742`). While Rust formats, Ruby only appends to
    // the text, which doesn't run Ruby code, and a GC an append starts neither
    // frees nor moves `bytes`, whose VALUE `raw` keeps on this frame's stack
    // until the guard below (`memory::binary_copy` cites Ruby's source).
    #[allow(unsafe_code)]
    let pixels = unsafe { bytes.as_slice() };
    let text = memory::debug_str(
        ruby,
        &arboard::ImageData {
            width,
            height,
            bytes: Cow::Borrowed(pixels),
        },
    );
    rb_sys::rb_gc_guard!(raw);
    text
}

/// `ImageData`'s bytes: a new binary String with the bytes of `bytes`, for
/// Ruby to freeze. Ruby's own copies of a whole String (`String.new` with
/// an encoding on Ruby's master since 14285dee21, `String#b`,
/// `String#byteslice`, `String#replace`, and `dup` of a String subclass)
/// reach `str_replace_shared_without_enc`, which adds `len + termlen` in
/// `rb_len_t` to compare it with the embedded capacity
/// (`string.c:1537-1548` at fa7fcd4952, `:1470-1481` at v4.0.10). Where
/// `rb_len_t` is a 32-bit `long`, as on
/// Windows built with MinGW, the sum overflows for a String of `2**31 - 1`
/// bytes, and Ruby copies it into an embedded slot and crashes.
/// `rb_str_new` sizes its buffer with `rb_xmalloc_mul_add_mul` in `size_t`
/// (`str_enc_new`, `string.c:1099-1143` at fa7fcd4952, `:1071-1115` at
/// v4.0.10), so it copies any length.
fn binary_copy(ruby: &Ruby, bytes: RString) -> Result<RString, Error> {
    memory::binary_copy(ruby, bytes)
}

/// A path from Ruby, byte for byte, as Unix allows.
#[cfg(unix)]
fn path_from_ruby(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    use std::os::unix::ffi::OsStringExt;
    let bytes = memory::owned_bytes(ruby, RString::try_convert(path)?)?;
    Ok(PathBuf::from(std::ffi::OsString::from_vec(bytes)))
}

/// A path from Ruby, which Windows takes as UTF-8.
#[cfg(not(unix))]
fn path_from_ruby(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    memory::owned_text(ruby, RString::try_convert(path)?).map(PathBuf::from)
}

/// What Ruby calls to wake a thread opening a clipboard without the GVL:
/// nothing, since arboard's constructor cannot be cut short. An interrupt
/// takes effect once it returns.
struct Unstoppable;

impl gvl::Unblock for Unstoppable {
    fn unblock(&self) {}
}

/// The gate a clipboard's lock shares with every other, if any.
///
/// On macOS and Windows, two threads that each call arboard through a
/// clipboard of their own crash the process, though arboard asserts its
/// `Clipboard` is `Sync` (`gems/arboard/docs/contributors/design.md`, "The
/// system's lock"). So there every lock takes its turns from one gate in
/// the process, and one call at a time reaches the system's clipboard.
/// Elsewhere a clipboard's turns are its own, and calls on two clipboards
/// run at once: threads that each called through a clipboard of their own
/// ran clean under X11 and Wayland, and a gate there would let one write
/// that waits stall every other clipboard in the process for as long as it
/// serves the selection.
///
/// `Clipboard::new` and dropping a clipboard do not take a turn. Threads
/// that made and dropped their clipboards outside a shared mutex, while
/// others called, ran clean, and on Windows arboard's clipboard holds nothing
/// (`src/platform/windows.rs:535-537`). `Clipboard.new` keeps the GVL on
/// macOS and Windows, so a wait for a turn there would stall every Ruby
/// thread.
#[cfg(any(target_os = "macos", windows))]
const SYSTEM_GATE: Option<&lock::Gate> = {
    static SYSTEM: lock::Gate = lock::Gate::new();
    Some(&SYSTEM)
};

/// See `SYSTEM_GATE` above: elsewhere no gate is shared.
#[cfg(not(any(target_os = "macos", windows)))]
const SYSTEM_GATE: Option<&lock::Gate> = None;

impl Clipboard {
    /// `Clipboard.new`: arboard's `Clipboard::new` (`src/lib.rs:75-83`),
    /// with the GVL released where opening can wait (`BLOCKS_ON_NEW`). The
    /// clipboard is an instance of the receiver, as `Class#new` makes one
    /// (`Ruby::obj_wrap_as`), so a subclass gets an instance of itself.
    fn new(ruby: &Ruby, class: RClass) -> Result<Obj<Self>, Error> {
        let outcome = if platform::BLOCKS_ON_NEW {
            gvl::without_gvl(
                ruby,
                &Unstoppable,
                || Some(()),
                |()| capture(arboard::Clipboard::new),
            )?
        } else {
            Ok(capture(arboard::Clipboard::new))
        };
        settle(ruby, outcome).map(|clipboard| {
            ruby.obj_wrap_as(
                Self(Arc::new(lock::Lock::new(
                    platform::own(clipboard),
                    SYSTEM_GATE,
                ))),
                class,
            )
        })
    }

    /// Runs `operation` on the clipboard, under its lock and `capture`,
    /// with the GVL released (`gvl::without_gvl`).
    ///
    /// Every read, write, and clear can block: a read waits for the program
    /// that owns the clipboard, and a write that waits serves it until
    /// another program takes it. On X11 every write and clear sends the X
    /// server a request and flushes the connection (arboard
    /// `src/platform/linux/x11.rs:233-241`, `:258-268`), on Windows each
    /// opens the clipboard, retrying five times five milliseconds apart
    /// (`src/platform/windows.rs:536-561`), and on macOS each goes through
    /// the pasteboard server, a process of its own. The call takes the lock
    /// only once the GVL is released, so a thread waiting for it never holds up the rest of Ruby,
    /// and the wait ends early for `Thread#raise`, `Thread#kill`, or a
    /// signal, through the lock's `Waiter`.
    ///
    /// The panic is caught inside the lock, so it never poisons it. A lock
    /// poisoned anyway is still used: arboard's clipboard holds no
    /// invariant a panic could break. `operation` sees only Rust values;
    /// callers convert Ruby arguments before and results after, once the
    /// lock is released.
    fn with<T>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut arboard::Clipboard) -> Result<T, arboard::Error>,
    ) -> Result<T, Error> {
        let waiter = self.0.waiter();
        let outcome = gvl::without_gvl(
            ruby,
            &waiter,
            || waiter.lock(),
            |mut clipboard| capture(|| operation(&mut clipboard)),
        )?;
        settle(ruby, outcome)
    }

    /// Runs the `Set` that `options` build, completed by `finish`, as `with`
    /// runs any call, unless it waits: a write with `wait`, `wait_until`, or
    /// `wait_once` runs on a thread of its own, so an interrupt or the
    /// process's exit ends the Ruby call while arboard serves the clipboard
    /// (`wait_thread.rs`).
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    fn write(
        &self,
        ruby: &Ruby,
        options: platform::SetOptions,
        finish: impl FnOnce(arboard::Set<'_>) -> Result<(), arboard::Error> + Send + 'static,
    ) -> Result<(), Error> {
        if !options.waits() {
            return self.with(ruby, |clipboard| finish(options.set(clipboard)));
        }
        let outcome = wait_thread::run(ruby, &self.0.waiter(), move |clipboard| {
            capture(|| finish(options.set(clipboard)))
        })?;
        settle(ruby, outcome)
    }

    /// Runs the `Set` that `options` build, completed by `finish`, as `with`
    /// runs any call: no write waits here.
    #[cfg(not(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    )))]
    fn write(
        &self,
        ruby: &Ruby,
        options: platform::SetOptions,
        finish: impl FnOnce(arboard::Set<'_>) -> Result<(), arboard::Error> + Send + 'static,
    ) -> Result<(), Error> {
        self.with(ruby, |clipboard| finish(options.set(clipboard)))
    }

    /// `Get#text`: arboard's `Get::text` (`src/lib.rs:188-191`).
    fn native_get_text(
        ruby: &Ruby,
        rb_self: &Self,
        selection: Option<Symbol>,
    ) -> Result<RString, Error> {
        let options = platform::get_options(ruby, selection)?;
        let text = rb_self.with(ruby, |clipboard| options.get(clipboard).text())?;
        memory::utf8_str(ruby, &text)
    }

    /// `Get#html`: arboard's `Get::html` (`src/lib.rs:204-207`).
    fn native_get_html(
        ruby: &Ruby,
        rb_self: &Self,
        selection: Option<Symbol>,
    ) -> Result<RString, Error> {
        let options = platform::get_options(ruby, selection)?;
        let html = rb_self.with(ruby, |clipboard| options.get(clipboard).html())?;
        memory::utf8_str(ruby, &html)
    }

    /// `Get#image`: arboard's `Get::image` (`src/lib.rs:193-202`), as
    /// `[width, height, bytes]` for Ruby to wrap in `ImageData`.
    fn native_get_image(
        ruby: &Ruby,
        rb_self: &Self,
        selection: Option<Symbol>,
    ) -> Result<(usize, usize, RString), Error> {
        let options = platform::get_options(ruby, selection)?;
        let image = rb_self.with(ruby, |clipboard| options.get(clipboard).image())?;
        let bytes = memory::binary_str(ruby, &image.bytes)?;
        Ok((image.width, image.height, bytes))
    }

    /// `Get#file_list`: arboard's `Get::file_list` (`src/lib.rs:209-212`). The
    /// paths arboard returns come from UTF-8 on macOS and Linux, so the
    /// conversion is exact there. On Windows they come from UTF-16
    /// (clipboard-win 5.4.3 `src/raw.rs:603-638`), and a lone surrogate
    /// becomes U+FFFD, as Ruby's `Dir` converts such a name (Ruby v4.0.9
    /// `win32/win32.c:2193-2235`; `gems/arboard/docs/contributors/design.md`,
    /// "Text and paths").
    fn native_get_file_list(
        ruby: &Ruby,
        rb_self: &Self,
        selection: Option<Symbol>,
    ) -> Result<RArray, Error> {
        let options = platform::get_options(ruby, selection)?;
        let paths = rb_self.with(ruby, |clipboard| options.get(clipboard).file_list())?;
        let texts: Vec<Cow<'_, str>> = paths.iter().map(|path| path.to_string_lossy()).collect();
        memory::utf8_array(ruby, &texts)
    }

    /// `Clear#default`, or `ClearExtLinux#clipboard` with a selection
    /// (`src/lib.rs:272-277`, `src/platform/linux/mod.rs:432-459`).
    fn native_clear(ruby: &Ruby, rb_self: &Self, selection: Option<Symbol>) -> Result<(), Error> {
        let options = platform::get_options(ruby, selection)?;
        rb_self.with(ruby, |clipboard| options.clear(clipboard))
    }

    /// `Set#text`: arboard's `Set::text` (`src/lib.rs:227-232`).
    fn native_set_text(
        ruby: &Ruby,
        rb_self: &Self,
        text: RString,
        args: SetArgs,
    ) -> Result<(), Error> {
        let options = platform::set_options(ruby, args)?;
        let text = memory::owned_text(ruby, text)?;
        rb_self.write(ruby, options, move |set| set.text(text))
    }

    /// `Set#html`: arboard's `Set::html` (`src/lib.rs:234-246`).
    fn native_set_html(
        ruby: &Ruby,
        rb_self: &Self,
        html: RString,
        alt_text: Option<RString>,
        args: SetArgs,
    ) -> Result<(), Error> {
        let options = platform::set_options(ruby, args)?;
        let html = memory::owned_text(ruby, html)?;
        let alt_text = alt_text
            .map(|text| memory::owned_text(ruby, text))
            .transpose()?;
        rb_self.write(ruby, options, move |set| set.html(html, alt_text))
    }

    /// `Set#image`: arboard's `Set::image` (`src/lib.rs:248-258`), after
    /// refusing a shape this platform's arboard would panic on
    /// (`arboard_can_draw`), before it copies the bytes.
    fn native_set_image(
        ruby: &Ruby,
        rb_self: &Self,
        width: usize,
        height: usize,
        bytes: RString,
        args: SetArgs,
    ) -> Result<(), Error> {
        let options = platform::set_options(ruby, args)?;
        if !arboard_can_draw(bytes.len(), width, height) {
            return Err(raise(
                ruby,
                &Failure::Arboard(arboard::Error::ConversionFailure),
            ));
        }
        let bytes = memory::owned_bytes(ruby, bytes)?;
        rb_self.write(ruby, options, move |set| {
            set.image(arboard::ImageData {
                width,
                height,
                bytes: Cow::Borrowed(&bytes),
            })
        })
    }

    /// `Set#file_list`: arboard's `Set::file_list` (`src/lib.rs:260-263`).
    fn native_set_file_list(
        ruby: &Ruby,
        rb_self: &Self,
        paths: RArray,
        args: SetArgs,
    ) -> Result<(), Error> {
        let options = platform::set_options(ruby, args)?;
        let paths = paths
            .into_iter()
            .map(|path| path_from_ruby(ruby, path))
            .collect::<Result<Vec<_>, _>>()?;
        rb_self.write(ruby, options, move |set| set.file_list(&paths))
    }
}

/// How many calls have run with the GVL released (`gvl::RELEASES`), for
/// the tests that check which calls release it. A hook: only a build with
/// the `test-hooks` feature has it (`Cargo.toml`).
#[cfg(feature = "test-hooks")]
fn native_gvl_releases(_clipboard: &Clipboard) -> usize {
    gvl::RELEASES.load(std::sync::atomic::Ordering::Relaxed)
}

/// The test hooks, private methods of `Clipboard` that only a build with
/// the `test-hooks` feature has (`Cargo.toml`), so a gem built without the
/// option has none, and `rbs:parity` needs no signature for them.
/// `Native::TEST_HOOKS` marks such a build, so the packaging check refuses
/// any package that has it.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(class: magnus::RClass, native: magnus::RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    class.define_private_method("native_gvl_releases", method!(native_gvl_releases, 0))?;
    Ok(())
}

/// The features of the gem's `[features]` table (`Cargo.toml`), `test-hooks`
/// aside since no installer chooses it, each with whether this extension was
/// built with it, for `Ferro::Arboard::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design
/// accepts"). A test checks the names against the table.
const FEATURES: [(&str, bool); 1] = [(
    "wayland-data-control",
    cfg!(feature = "wayland-data-control"),
)];

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order, which Ruby freezes as
/// `Ferro::Arboard::FEATURES`.
fn features(ruby: &Ruby) -> Result<RArray, Error> {
    let built: Vec<&str> = FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect();
    memory::utf8_array(ruby, &built)
}

/// Has Ruby wait, as its VM is destroyed, for every clipboard still
/// dropping on a thread of its own (`background_drop.rs`), so the contents
/// reach a clipboard manager at exit, as they did when a clipboard dropped
/// in the free function.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
fn finish_background_drops_at_exit() {
    /// What Ruby calls once its VM is gone: it touches nothing of Ruby's,
    /// and catches a panic, which cannot unwind out of an `extern "C"`
    /// function.
    extern "C" fn finish(_vm: *mut rb_sys::ruby_vm_t) {
        if background_drop::in_loading_process() {
            let _ = panic::catch_unwind(|| background_drop::DROPS.finish());
        }
    }

    background_drop::loaded();
    let hook: unsafe extern "C" fn(*mut rb_sys::ruby_vm_t) = finish;
    // SAFETY: `ruby_vm_at_exit` is Ruby's public API for a function to run
    // when the VM is destroyed (`include/ruby/vm.h:34-50` at Ruby v4.0.9).
    // It allocates a list node with Ruby's allocator (`vm.c:1006-1014`), so
    // it needs the GVL, which `Init_` holds, on the main Ractor. Ruby runs
    // the function from `ruby_vm_destruct` (`vm.c:3417`), which
    // `rb_ec_cleanup` calls after `rb_ec_finalize` has freed every object,
    // and so dropped every clipboard (`eval.c:268-276`), with no execution
    // context left. `finish` reads no Ruby value, touches only std's `Mutex`
    // and `Condvar`, and never unwinds. A process that exits with `exit!`,
    // or crashes, runs neither the frees nor this.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::ruby_vm_at_exit(Some(hook));
    }
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). Its one wrapped
    // type is `lock::Lock` around arboard's clipboard, built of std's `Mutex`
    // and `Condvar`, and arboard asserts its `Clipboard` is `Send + Sync`
    // (arboard src/lib.rs:510-516). On Linux the clipboard drops on a thread
    // of its own, which counts the drop under another `Mutex`. extension.rdoc:2278-2280 says a
    // frozen-shareable object's wrapped data must not be mutated. This
    // crate reads that rule as a guard against unsynchronized mutation and
    // deliberately mutates a frozen clipboard under its lock, which
    // `Send + Sync` makes sound; that is a reading of the rule, not what it
    // literally says. `NoClone` holds nothing. The unblocking function `gvl.rs` gives Ruby may run
    // on another Ractor's thread, and touches only that lock. Every other
    // value a method touches is an argument or the receiver, which Ruby
    // guarantees are the calling Ractor's own or shareable
    // (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a plain flag,
    // called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    finish_background_drops_at_exit();

    let arboard = ruby.define_module("Ferro")?.define_module("Arboard")?;
    arboard.const_set("PLATFORM", ruby.to_symbol(platform::NAME))?;

    let class = arboard.define_class("Clipboard", ruby.class_object())?;
    class.undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, for each
    // wrapped type. It is a OnceLock: two Ractors wrapping their first
    // object at once would race to fill it, and the loser would block in
    // the lock, holding its Ractor's GVL, while the winner looks the class
    // up, which allocates and may wait at a GC barrier for that same
    // Ractor. Filled here, it never blocks again. `NoClone` is resolved
    // below, once its class exists.
    let _ = <Clipboard as magnus::TypedData>::class(ruby);
    class.define_singleton_method("new", method!(Clipboard::new, 0))?;
    class.define_private_method("native_get_text", method!(Clipboard::native_get_text, 1))?;
    class.define_private_method("native_get_html", method!(Clipboard::native_get_html, 1))?;
    class.define_private_method("native_get_image", method!(Clipboard::native_get_image, 1))?;
    class.define_private_method(
        "native_get_file_list",
        method!(Clipboard::native_get_file_list, 1),
    )?;
    class.define_private_method("native_clear", method!(Clipboard::native_clear, 1))?;
    class.define_private_method("native_set_text", method!(Clipboard::native_set_text, 2))?;
    class.define_private_method("native_set_html", method!(Clipboard::native_set_html, 3))?;
    class.define_private_method("native_set_image", method!(Clipboard::native_set_image, 4))?;
    class.define_private_method(
        "native_set_file_list",
        method!(Clipboard::native_set_file_list, 2),
    )?;

    let native = arboard.define_module("Native")?;
    // Ruby allocates none of these: `no_clone` makes the one object.
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    native.define_singleton_method("no_clone", function!(no_clone, 0))?;
    #[cfg(feature = "test-hooks")]
    define_test_hooks(class, native)?;
    native.define_singleton_method("features", function!(features, 0))?;
    native.define_singleton_method("error_debug", function!(error_debug, 2))?;
    native.define_singleton_method("error_std", function!(error_std, 2))?;
    native.define_singleton_method("image_data_debug", function!(image_data_debug, 3))?;
    native.define_singleton_method("binary_copy", function!(binary_copy, 1))?;
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    native.define_singleton_method(
        "linux_clipboard_kind_debug",
        function!(platform::linux_clipboard_kind_debug, 1),
    )?;
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    native.define_singleton_method(
        "linux_clipboard_kind_to_i",
        function!(platform::linux_clipboard_kind_to_i, 1),
    )?;
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    native.define_singleton_method(
        "linux_check_deadline",
        function!(platform::check_deadline, 1),
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        capture, class_and_message, deadline, dibv5_takes, is_drawable_by_core_graphics,
        panic_message, png_encoder_takes, std_answers, Failure,
    };
    use std::borrow::Cow;
    use std::panic::{self, AssertUnwindSafe};
    use std::time::{Duration, Instant};

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the crate's `Cargo.toml`, `test-hooks` aside, so a feature added
    /// there cannot be missing from `Ferro::Arboard::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter(|line| !line.starts_with('#'))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| *name != "test-hooks")
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }

    /// The message `operation` panics with, or `None` if it returns.
    fn panic_text<T>(operation: impl FnOnce() -> T) -> Option<String> {
        panic::catch_unwind(AssertUnwindSafe(operation))
            .err()
            .map(|payload| panic_message(payload.as_ref()))
    }

    // The three png_encoder_takes tests come from Tokra, with the function
    // they test.
    #[test]
    fn accepts_four_bytes_per_pixel() {
        assert!(png_encoder_takes(8, 2, 1));
        assert!(png_encoder_takes(8, 1, 2));
        assert!(png_encoder_takes(24, 3, 2));
    }

    #[test]
    fn accepts_no_bytes_for_a_zero_dimension_and_rejects_any_other_count() {
        assert!(png_encoder_takes(0, 0, 0));
        assert!(png_encoder_takes(0, 0, 5));
        assert!(png_encoder_takes(0, 5, 0));
        assert!(!png_encoder_takes(4, 0, 1));
        assert!(!png_encoder_takes(4, 1, 0));
        assert!(!png_encoder_takes(0, 1, 1));
    }

    #[test]
    fn rejects_mismatched_byte_counts() {
        assert!(!png_encoder_takes(7, 2, 1));
        assert!(!png_encoder_takes(9, 2, 1));
        assert!(!png_encoder_takes(4, usize::MAX, 2));
    }

    /// Below 2**32 arboard writes the image it is given, and at or above it
    /// writes another image, panics, or may abort (runs of arboard 3.7.0
    /// alone on Windows, release and debug builds).
    #[test]
    fn dibv5_takes_the_exact_byte_count_of_sizes_below_2_pow_32() {
        assert!(dibv5_takes(8, 2, 1));
        assert!(dibv5_takes(16, 2, 2));
        assert!(dibv5_takes(0, 0, 5));
        assert!(!dibv5_takes(4, 2, 1));
        assert!(!dibv5_takes(12, 2, 1));
        assert!(!dibv5_takes(8, 2, 2));
        assert!(!dibv5_takes(4, usize::MAX, 2));
        #[cfg(target_pointer_width = "64")]
        {
            let below = (1 << 32) - 1;
            assert!(dibv5_takes(below * 4, below, 1));
            assert!(dibv5_takes(below * 4, 1, below));
            // The PNG step takes each of these, and arboard then writes the
            // 2 by 1 image, panics, or aborts.
            assert!(png_encoder_takes(8, (1 << 32) + 2, 1));
            assert!(!dibv5_takes(8, (1 << 32) + 2, 1));
            assert!(!dibv5_takes(8, (1 << 33) + 2, 1));
            assert!(!dibv5_takes(0, 1 << 32, 1));
            assert!(!dibv5_takes(0, 1, 1 << 32));
            assert!(!dibv5_takes(0, (1 << 32) + 2, 1 << 32));
            assert!(!dibv5_takes(16, (1 << 32) + 2, 2));
            assert!(!dibv5_takes(8, 2, (1 << 32) + 1));
            assert!(!dibv5_takes(4, (1 << 32) + 1, (1 << 32) + 1));
            assert!(!dibv5_takes(8, (1 << 46) + 2, 1));
            assert!(!dibv5_takes(8, (1 << 62) + 2, 1));
        }
    }

    // No test drives arboard's real macOS panic, as
    // `refused_images_are_ones_arboards_png_encoder_panics_on` does the PNG
    // encoder's: driving it through a real clipboard in the test process
    // crashed CI's macOS runner with SIGSEGV, for a reason not established.
    // Both panics come from `image_from_pixels` (`src/platform/osx.rs:58-69`,
    // `:86`), outside any autorelease pool.
    #[test]
    fn core_graphics_takes_any_non_empty_buffer_whose_size_fits() {
        assert!(is_drawable_by_core_graphics(8, 2, 1));
        assert!(is_drawable_by_core_graphics(12, 2, 1));
        assert!(is_drawable_by_core_graphics(5, 1, 1));
        assert!(is_drawable_by_core_graphics(4, 2, 1));
        assert!(is_drawable_by_core_graphics(4, 0, 1));
        assert!(is_drawable_by_core_graphics(4, 1, 0));
    }

    #[test]
    fn core_graphics_rejects_empty_bytes_and_overflowing_sizes() {
        assert!(!is_drawable_by_core_graphics(0, 0, 0));
        assert!(!is_drawable_by_core_graphics(0, 1, 1));
        assert!(!is_drawable_by_core_graphics(4, usize::MAX / 4 + 1, 1));
        assert!(!is_drawable_by_core_graphics(4, usize::MAX / 4, 2));
        assert!(is_drawable_by_core_graphics(4, usize::MAX / 4, 1));
    }

    #[test]
    fn capture_passes_values_and_errors_through() {
        assert!(matches!(capture(|| Ok(7)), Ok(7)));
        assert!(matches!(
            capture::<()>(|| Err(arboard::Error::ClipboardOccupied)),
            Err(Failure::Arboard(arboard::Error::ClipboardOccupied))
        ));
    }

    #[test]
    fn capture_turns_panics_into_failures() {
        let literal = capture::<()>(|| panic!("boom"));
        assert!(matches!(literal, Err(Failure::Panic(message)) if message == "boom"));

        // A message built at run time is a String payload; literal arguments
        // would be folded into a &'static str.
        let built = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        });
        assert!(matches!(built, Err(Failure::Panic(message)) if message == "bad 7"));

        let other = capture::<()>(|| std::panic::panic_any(7_u8));
        assert!(matches!(other, Err(Failure::Panic(message)) if message == "Box<dyn Any>"));
    }

    #[test]
    fn each_variant_raises_its_own_class_with_the_display_text() {
        for (error, name) in [
            (arboard::Error::ContentNotAvailable, "ContentNotAvailable"),
            (
                arboard::Error::ClipboardNotSupported,
                "ClipboardNotSupported",
            ),
            (arboard::Error::ClipboardOccupied, "ClipboardOccupied"),
            (arboard::Error::ConversionFailure, "ConversionFailure"),
        ] {
            let message = error.to_string();
            assert_eq!(
                class_and_message(&Failure::Arboard(error)),
                (Some(name), message)
            );
        }
    }

    #[test]
    fn unknown_raises_its_class_with_the_description() {
        let failure = Failure::Arboard(arboard::Error::Unknown {
            description: "pasteboard unavailable".to_owned(),
        });
        assert_eq!(
            class_and_message(&failure),
            (Some("Unknown"), "pasteboard unavailable".to_owned())
        );
    }

    #[test]
    fn a_panic_raises_the_base_class_with_its_message() {
        assert_eq!(
            class_and_message(&Failure::Panic("boom".to_owned())),
            (None, "arboard panicked: boom".to_owned())
        );
    }

    #[test]
    fn deadline_adds_the_remaining_seconds() {
        let now = Instant::now();
        assert_eq!(deadline(now, 1.5), Ok(now + Duration::from_millis(1500)));
        assert_eq!(deadline(now, 0.0), Ok(now));
    }

    /// A past deadline is the `Instant` that many seconds before now, as
    /// `Instant::now() - Duration` gives a Rust caller.
    #[test]
    fn deadline_in_the_past_is_that_far_before_now() {
        let now = Instant::now();
        let expected = now
            .checked_sub(Duration::from_secs(3))
            .ok_or_else(|| "overflow when subtracting duration from instant".to_owned());
        assert_eq!(deadline(now, -3.0), expected);
        assert_eq!(deadline(now, -0.0), Ok(now));
    }

    #[test]
    fn deadline_refuses_what_an_instant_cannot_hold() {
        let now = Instant::now();
        let too_big = "cannot convert float seconds to Duration: value is either too big or NaN";
        assert_eq!(deadline(now, f64::NAN), Err(too_big.to_owned()));
        assert_eq!(deadline(now, f64::INFINITY), Err(too_big.to_owned()));
        // How far an Instant reaches is the platform's: Unix keeps signed
        // seconds, so 1e19 overflows there, while Windows keeps a Duration,
        // which holds it. Either way the deadline is what Instant itself
        // gives, with std's own overflow message.
        let huge = 1.0e19;
        let expected = now
            .checked_add(Duration::from_secs_f64(huge))
            .ok_or_else(|| "overflow when adding duration to instant".to_owned());
        assert_eq!(deadline(now, huge), expected);
        #[cfg(unix)]
        assert_eq!(
            deadline(now, huge),
            Err("overflow when adding duration to instant".to_owned())
        );
    }

    /// arboard's `impl std::error::Error for Error {}` is empty
    /// (`src/common.rs:67`), so each variant answers the trait's defaults:
    /// std's `description` text, and no source or cause.
    #[test]
    fn every_error_answers_the_defaults_of_stds_error() {
        for error in [
            arboard::Error::ContentNotAvailable,
            arboard::Error::ClipboardNotSupported,
            arboard::Error::ClipboardOccupied,
            arboard::Error::ConversionFailure,
            arboard::Error::Unknown {
                description: "pasteboard unavailable".to_owned(),
            },
        ] {
            assert_eq!(
                std_answers(&error),
                (
                    "description() is deprecated; use Display".to_owned(),
                    None,
                    None
                ),
                "{error:?}"
            );
        }
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer;
        impl std::fmt::Display for Outer {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&arboard::Error::ClipboardOccupied)
            }
        }
        let (_, source, cause) = std_answers(&Outer);
        assert_eq!(
            source.as_deref(),
            Some("The native clipboard is not accessible due to being held by another party.")
        );
        assert_eq!(cause, source);
    }

    #[test]
    fn error_debug_is_arboards_debug_text() {
        // arboard's hand-written Debug: the variant, then the Display text
        // in quotes, and `Unknown { .. }` for the struct variant
        // (`src/common.rs:69-90`).
        let cases = [
            (
                arboard::Error::ContentNotAvailable,
                "ContentNotAvailable - \"The clipboard contents were not available in the requested format or the clipboard is empty.\"",
            ),
            (
                arboard::Error::ClipboardNotSupported,
                "ClipboardNotSupported - \"The selected clipboard is not supported with the current system configuration.\"",
            ),
            (
                arboard::Error::ClipboardOccupied,
                "ClipboardOccupied - \"The native clipboard is not accessible due to being held by another party.\"",
            ),
            (
                arboard::Error::ConversionFailure,
                "ConversionFailure - \"The image or the text that was about the be transferred to/from the clipboard could not be converted to the appropriate format.\"",
            ),
            (
                arboard::Error::Unknown {
                    description: "x".to_owned(),
                },
                "Unknown { .. } - \"Unknown error while interacting with the clipboard: x\"",
            ),
        ];
        for (error, text) in cases {
            assert_eq!(format!("{error:?}"), text);
        }
    }

    #[test]
    fn image_data_debug_is_arboards_derived_debug() {
        let bytes = [255, 0, 0, 255, 0, 255, 0, 255];
        let image = arboard::ImageData {
            width: 2,
            height: 1,
            bytes: Cow::Borrowed(&bytes),
        };
        assert_eq!(
            format!("{image:?}"),
            "ImageData { width: 2, height: 1, bytes: [255, 0, 0, 255, 0, 255, 0, 255] }"
        );
    }

    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    #[test]
    fn linux_clipboard_kind_debug_is_arboards_derived_debug() {
        use arboard::LinuxClipboardKind;
        assert_eq!(format!("{:?}", LinuxClipboardKind::Clipboard), "Clipboard");
        assert_eq!(format!("{:?}", LinuxClipboardKind::Primary), "Primary");
        assert_eq!(format!("{:?}", LinuxClipboardKind::Secondary), "Secondary");
    }

    /// `LinuxClipboardKind#to_i` answers what `as u8` gives for each
    /// variant, in the order arboard declares them
    /// (`src/platform/linux/mod.rs:104-122`), so an arboard release that
    /// reorders them fails here.
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    #[test]
    fn linux_clipboard_kind_as_u8_counts_the_variants_from_zero() {
        use arboard::LinuxClipboardKind;
        assert_eq!(
            [
                LinuxClipboardKind::Clipboard as u8,
                LinuxClipboardKind::Primary as u8,
                LinuxClipboardKind::Secondary as u8,
            ],
            [0, 1, 2]
        );
    }

    /// The shapes the guard refuses on Linux and Windows are the ones the
    /// PNG encoder arboard calls there panics on (image 0.25.10
    /// `src/codecs/png.rs:740-746`, from arboard
    /// `src/platform/linux/mod.rs:38-46` and `src/platform/windows.rs:132-144`),
    /// and a shape it takes without panicking, such as an empty zero-size
    /// image, which it refuses with an error, reaches arboard. arboard hands
    /// the encoder each dimension as `as u32`, so the encoder counts in the
    /// truncated size, and so does this predicate.
    #[cfg(not(target_os = "macos"))]
    #[test]
    fn refused_images_are_ones_arboards_png_encoder_panics_on() {
        use image::ImageEncoder as _;
        let low32 = |size: usize| u32::try_from(size & 0xFFFF_FFFF).expect("masked to 32 bits");
        let encode = |len: usize, width: usize, height: usize| {
            panic_text(|| {
                let mut png = Vec::new();
                image::codecs::png::PngEncoder::new(&mut png).write_image(
                    &vec![0; len],
                    low32(width),
                    low32(height),
                    image::ExtendedColorType::Rgba8,
                )
            })
        };
        let mut refused = vec![(4, 2, 1), (12, 2, 1), (5, 1, 1), (4, 0, 1), (4, 1, 0)];
        let mut taken = vec![(0, 0, 0), (0, 0, 1), (0, 1, 0), (8, 2, 1)];
        #[cfg(target_pointer_width = "64")]
        {
            // A dimension past u32::MAX counts as its low 32 bits.
            let wide = (1_usize << 32) + 2;
            refused.extend([(4, wide, 1), (8, wide, 2), (4, 1 << 32, 1), (4, 1, 1 << 32)]);
            taken.extend([(8, wide, 1), (8, 1, wide), (0, 1 << 32, 1)]);
        }
        for (len, width, height) in refused {
            assert!(!png_encoder_takes(len, width, height));
            let (width, height) = (low32(width), low32(height));
            let expected = u64::from(width) * u64::from(height) * 4;
            assert_eq!(
                encode(len, width as usize, height as usize),
                Some(format!(
                    "assertion `left == right` failed: Invalid buffer length: expected {expected} got {len} for {width}x{height} image\n  left: {expected}\n right: {len}"
                ))
            );
        }
        for (len, width, height) in taken {
            assert!(png_encoder_takes(len, width, height));
            assert_eq!(encode(len, width, height), None);
        }
    }

    /// `deadline` refuses what `Instant + Duration::from_secs_f64` would
    /// panic on, with the panic's own text (core `Duration::from_secs_f64`,
    /// std `Instant`'s `Add`), which Ruby raises as `RangeError`.
    #[test]
    fn deadline_refusals_carry_the_panics_text() {
        let now = Instant::now();
        for seconds in [f64::NAN, f64::INFINITY] {
            let panicked = panic_text(|| now + Duration::from_secs_f64(seconds));
            assert!(panicked.is_some());
            assert_eq!(deadline(now, seconds).err(), panicked);
        }
        #[cfg(unix)]
        {
            let panicked = panic_text(|| now + Duration::from_secs_f64(1.0e19));
            assert!(panicked.is_some());
            assert_eq!(deadline(now, 1.0e19).err(), panicked);
        }
        // A deadline in the past: Rust code reaches it by subtracting, which
        // panics for an infinite Duration, and for one that reaches back
        // further than an Instant holds, which 1e19 seconds, past 2**63, does
        // on every platform: Unix and macOS keep signed 64-bit seconds, and
        // Windows a Duration from its counter's start. `Sub::sub` is the `-`
        // operator, spelled so that Clippy lets the test drive its panic.
        for seconds in [f64::INFINITY, 1.0e19] {
            let panicked = panic_text(|| std::ops::Sub::sub(now, Duration::from_secs_f64(seconds)));
            assert!(panicked.is_some());
            assert_eq!(deadline(now, -seconds).err(), panicked);
        }
    }

    /// The Ruby error classes copy these messages (`lib/ferro/arboard/error.rb`);
    /// this pins them to the crate, so an arboard upgrade that rewords one
    /// fails here.
    #[test]
    fn display_text_matches_the_ruby_defaults() {
        assert_eq!(
            arboard::Error::ContentNotAvailable.to_string(),
            "The clipboard contents were not available in the requested format or the clipboard is empty."
        );
        assert_eq!(
            arboard::Error::ClipboardNotSupported.to_string(),
            "The selected clipboard is not supported with the current system configuration."
        );
        assert_eq!(
            arboard::Error::ClipboardOccupied.to_string(),
            "The native clipboard is not accessible due to being held by another party."
        );
        assert_eq!(
            arboard::Error::ConversionFailure.to_string(),
            "The image or the text that was about the be transferred to/from the clipboard could not be converted to the appropriate format."
        );
        assert_eq!(
            arboard::Error::Unknown {
                description: "x".to_owned()
            }
            .to_string(),
            "Unknown error while interacting with the clipboard: x"
        );
    }
}
