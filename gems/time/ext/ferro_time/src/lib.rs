// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-time: Ruby bindings for time 0.3.55.
//!
//! Ruby owns the public API (`lib/ferro/time`). Each of time's value types
//! is a wrapped Rust value whose class is the public Ruby class itself
//! (`Ferro::Time::Date` holds a `time::Date`), made only here and always
//! frozen. The functions that reach the crate live on `Ferro::Time::Native`,
//! a private module; the Ruby methods call them.
//!
//! Four rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). The panics
//!   time documents are refused first with `RangeError` and time's own
//!   message, and every call runs under `catch_unwind` as a net, raising
//!   `Ferro::Time::Error` (`gems/time/docs/contributors/design.md`, "Panics").
//! - The value types are never changed after they are made, so they need
//!   no lock. The two mutable kinds, `Parsed` and the iterators, hold their
//!   value behind a `Mutex` that is held only to copy the value out or write
//!   it back, so nothing of Ruby's, and no crate code, runs while it is held
//!   (`gems/url/docs/contributors/design.md`,
//!   "Nothing of Ruby's under a Url's lock").
//! - Every call keeps the GVL: each is short CPU work or one system call,
//!   too short for releasing and retaking the lock to pay off.
//! - Running out of memory raises `NoMemoryError`, as Ruby's own copies do:
//!   every copy between a Ruby String or Array and Rust goes through
//!   `memory.rs` (`gems/time/docs/contributors/design.md`, "Running out of
//!   memory").

mod calendar;
mod clock;
mod copy;
mod date;
mod datetime;
mod debug;
mod duration;
mod error_debug;
mod error_description;
mod extension;
mod failure;
mod format;
mod integer;
mod iso8601;
mod items;
mod iter;
mod macros;
mod memory;
mod offset;
mod parsed;
mod std_duration;
mod system_time;
mod timestamp;
mod unit;
mod values;

use std::any::Any;
use std::cell::Cell;
use std::panic::{self, AssertUnwindSafe};

use magnus::{
    prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RString, Ruby, TypedData, Value,
};

pub(crate) use failure::Failure;

/// A panic inside time, with its message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// The panic a caught payload carries.
fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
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

thread_local! {
    /// Whether a panic on this thread is expected and caught, so the hook
    /// stays silent (`quietly`).
    static QUIET: Cell<bool> = const { Cell::new(false) };
}

/// Runs `operation`, catching a panic without printing it: the one panic
/// the gem cannot refuse beforehand (`parsed.rs`, `utc_refusing`), which it turns into
/// the refusal time's message names. The hook `init` installs prints every
/// other panic as Rust's default hook would. Each extension links its own
/// copy of std, so the hook governs this gem's panics only.
pub(crate) fn quietly<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    QUIET.with(|quiet| quiet.set(true));
    let result = capture(operation);
    QUIET.with(|quiet| quiet.set(false));
    result
}

/// Installs a panic hook that defers to the previous one unless the
/// panic happens inside `quietly`.
fn install_quiet_hook() {
    let previous = panic::take_hook();
    panic::set_hook(Box::new(move |info| {
        if !QUIET.with(Cell::get) {
            previous(info);
        }
    }));
}

/// Runs `operation` under `catch_unwind` and turns its failure, or a
/// panic, into a Ruby exception once it has returned.
pub(crate) fn guarded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Failure>,
) -> Result<T, Error> {
    capture(operation)
        .unwrap_or_else(|panic| Err(Failure::Panic(panic.0)))
        .map_err(|failure| failure.into_error(ruby))
}

/// `value` wrapped as its Ruby class and frozen: every value this gem
/// makes is immutable and shareable (the `SAFETY` comment in `init`).
pub(crate) fn frozen<T: TypedData>(ruby: &Ruby, value: T) -> Obj<T> {
    let object = ruby.obj_wrap(value);
    object.freeze();
    object
}

/// `value` wrapped as an instance of `class`, a subclass of its Ruby class
/// (`Ruby::obj_wrap_as`), and frozen: what a class method that makes a value
/// answers when a subclass calls it (`docs/contributors/design/translation.md`,
/// the rows for a class method that makes a value).
pub(crate) fn frozen_as<T: TypedData>(ruby: &Ruby, value: T, class: RClass) -> Obj<T> {
    let object = ruby.obj_wrap_as(value, class);
    object.freeze();
    object
}

/// `value` wrapped and frozen, or `nil`.
pub(crate) fn frozen_option<T: TypedData>(ruby: &Ruby, value: Option<T>) -> Value {
    value.map_or_else(
        || ruby.qnil().as_value(),
        |value| frozen(ruby, value).as_value(),
    )
}

/// The module at `path` under `Ferro::Time`, such as `Native`.
pub(crate) fn namespace(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Time")
}

/// The features of the gem's `[features]` table (`Cargo.toml`), each with
/// whether this extension was built with it, for `Ferro::Time::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design
/// accepts"). A test checks the names against the table.
pub(crate) const FEATURES: [(&str, bool); 1] = [("large-dates", cfg!(feature = "large-dates"))];

/// `Native.binary_copy`: a new binary String with the bytes of `bytes`,
/// for Ruby to freeze. Ruby's own copies of a whole String (`String.new`
/// with an encoding on Ruby's master since 14285dee21, `String#b`,
/// `String#byteslice`, `String#replace`, and `dup` of a String subclass)
/// reach `str_replace_shared_without_enc`, which adds `len + termlen` in
/// `rb_len_t` to compare it with the embedded capacity (`string.c:1537-1548`
/// at fa7fcd4952, `:1470-1481` at v4.0.10). Where `rb_len_t` is a 32-bit
/// `long`, as on Windows built with MinGW, the sum overflows for a String of
/// `2**31 - 1` bytes, and Ruby copies it into an embedded slot and crashes.
/// `rb_str_new` sizes its buffer with `rb_xmalloc_mul_add_mul` in `size_t`
/// (`str_enc_new`, `string.c:1099-1143` at fa7fcd4952, `:1071-1115` at
/// v4.0.10), so it copies any length.
fn binary_copy(ruby: &Ruby, bytes: RString) -> Result<RString, Error> {
    memory::binary_copy(ruby, bytes)
}

/// `Native.slice_bytes`: a new binary String with the `length` bytes of
/// `bytes` from `start`, which `String#byteslice` cannot make of a String of
/// `2**31 - 1` bytes where Ruby's lengths are 32 bits, for the reason
/// `binary_copy` gives: it shares the whole String (`string.c:3295-3330` at
/// fa7fcd4952). A range past the end of `bytes` is a `RangeError`, not a
/// panic.
fn slice_bytes(ruby: &Ruby, bytes: RString, start: usize, length: usize) -> Result<RString, Error> {
    memory::binary_slice(ruby, bytes, start, length)?.ok_or_else(|| {
        Error::new(
            ruby.exception_range_error(),
            "slice is past the end of the String",
        )
    })
}

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order, which Ruby freezes as
/// `Ferro::Time::FEATURES`.
fn features(ruby: &Ruby) -> Result<RArray, Error> {
    let built: Vec<&str> = FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect();
    memory::utf8_array(ruby, &built)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). time keeps no
    // mutable state of its own; its system calls, `localtime_r` and
    // `SystemTimeToTzSpecificLocalTime`, are thread-safe (time 0.3.55
    // src/sys/local_offset_at/unix.rs:18-20, windows.rs:95), and `tzset`
    // runs only where time proves it sound (src/sys/refresh_tz/unix.rs).
    // Every value type holds a `Copy` value no method changes, made
    // frozen, so sharing it is sound. The mutable types, `Parsed` and the
    // native objects the iterators hold, are wrapped without
    // `frozen_shareable`, so `Ractor.make_shareable` refuses them even
    // frozen and moving one between Ractors is refused too; handing one to
    // `Ractor.new` copies it into a new object the other Ractor owns,
    // through `initialize_copy` on Ruby 4.0 and through `_dump_data` and
    // `_load_data` on Ruby 4.1, or refuses it (an iterator, an Enumerator,
    // on Ruby 4.0).
    // The `Snapshot` those two pass between Ractors is shared, and sound to
    // share: it holds a clone of `Send` and `Sync` Rust data that nothing
    // changes after it is made, frozen (copy.rs).
    // Each object is therefore reached from one Ractor only, and its
    // `Mutex` is never held across Ruby code, so the lock cannot be taken
    // by a second Ractor or re-entered by a block (test_ractor.rb,
    // test_iter.rb). Every other value a function touches
    // is an argument, which Ruby guarantees is the calling Ractor's own or
    // shareable (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a
    // plain flag, called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    install_quiet_hook();
    let time = ruby.define_module("Ferro")?.define_module("Time")?;
    let native = time.define_module("Native")?;
    native.define_singleton_method("features", magnus::function!(features, 0))?;
    native.define_singleton_method("binary_copy", magnus::function!(binary_copy, 1))?;
    native.define_singleton_method("slice_bytes", magnus::function!(slice_bytes, 3))?;
    copy::define(ruby, native)?;
    values::define(ruby, time)?;
    calendar::define(native)?;
    duration::define(native)?;
    offset::define(native)?;
    date::define(native)?;
    clock::define(native)?;
    datetime::define(native)?;
    format::define(ruby, time, native)?;
    items::define(native)?;
    parsed::define(ruby, time, native)?;
    system_time::define(native)?;
    std_duration::define(native)?;
    extension::define(native)?;
    debug::define(native)?;
    error_debug::define(native)?;
    error_description::define(native)?;
    timestamp::define(native)?;
    iter::define(ruby, native)?;
    unit::define(native)?;
    macros::define(native)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{capture, Panic};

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

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the crate's `Cargo.toml`, so a feature added there cannot be
    /// missing from `Ferro::Time::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| !name.starts_with('#') && *name != "default")
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }
}
