// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-notify_rust: Ruby bindings for notify-rust
//! 4.19.0.
//!
//! Ruby owns the public API (`lib/ferro/notify_rust`). This crate defines the
//! wrapped types, `Notification`, `NotificationHandle`, and on Linux `Image`,
//! with private methods that run notify-rust's own calls, and the conversions
//! on `Ferro::NotifyRust::Native`, a private module
//! (`gems/notify_rust/docs/contributors/design.md`, "How the halves divide the
//! work").
//!
//! Two rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call into
//!   notify-rust runs under `catch_unwind` and raises
//!   `Ferro::NotifyRust::Error` instead
//!   (`gems/notify_rust/docs/contributors/design.md`, "Panics").
//! - A call that talks to the notification server or waits for the user
//!   runs with the GVL released, and never with it held (`gvl.rs`;
//!   `gems/notify_rust/docs/contributors/design.md`, "The GVL").

#[cfg(all(unix, not(target_os = "macos")))]
mod descriptors;
mod error;
mod gvl;
#[cfg(all(
    feature = "test-hooks",
    not(all(target_os = "macos", feature = "preview-macos-un"))
))]
mod held_wait;
#[cfg(any(test, all(unix, not(target_os = "macos"))))]
mod lock;
#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
mod main_run_loop;
mod notification;
mod slot;
mod values;
#[cfg(not(all(target_os = "macos", feature = "preview-macos-un")))]
mod wait_thread;

#[cfg(all(unix, not(target_os = "macos")))]
#[path = "linux.rs"]
mod platform;

#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
#[path = "macos.rs"]
mod platform;

#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
#[path = "macos_un.rs"]
mod platform;

#[cfg(windows)]
#[path = "windows.rs"]
mod platform;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

use magnus::{function, prelude::*, Error, Ruby};

#[cfg(all(unix, not(target_os = "macos")))]
use magnus::Value;
#[cfg(all(unix, not(target_os = "macos")))]
use std::path::PathBuf;

/// The features an app chooses at install, each with whether this
/// extension was built with it.
///
/// They are the gem's `[features]` table (`Cargo.toml`), `test-hooks`
/// and `default` aside, for `Ferro::NotifyRust::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "The extension says how
/// it was built"). A test checks the names against the table.
pub const FEATURES: [(&str, bool); 4] = [
    ("z", cfg!(feature = "z")),
    ("preview-macos-un", cfg!(feature = "preview-macos-un")),
    ("d", cfg!(feature = "d")),
    ("d_vendored", cfg!(feature = "d_vendored")),
];

/// `Native.features`: the names of the features this extension was built
/// with.
fn features() -> Vec<&'static str> {
    FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect()
}

/// A panic inside notify-rust, with its message.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// The panic a caught payload carries.
pub(crate) fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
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

/// The value of `outcome`, or `Ferro::NotifyRust::Error` for the panic it
/// caught.
pub(crate) fn settle<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| error::panicked(ruby, &panic))
}

/// Raises `TypeError` unless `class` is `T`'s Ruby class or a subclass of
/// it. A native helper that wraps a value in a class the caller gives
/// (`Ruby::obj_wrap_as`) calls this first, since `obj_wrap_as` does not
/// check, `Native` is reachable by `const_get`, and a native object of
/// `Integer` or `String` would crash the VM.
pub(crate) fn require_class<T: magnus::TypedData>(
    ruby: &Ruby,
    class: magnus::RClass,
) -> Result<(), Error> {
    let own = <T as magnus::TypedData>::class(ruby);
    if class.is_inherited(own) {
        Ok(())
    } else {
        Err(Error::new(
            ruby.exception_type_error(),
            format!("wrong argument type {class} (expected a subclass of {own})"),
        ))
    }
}

/// A path from Ruby, byte for byte, as Unix allows. Ruby passes it through
/// `File.path`, which has refused a NUL byte already.
#[cfg(all(unix, not(target_os = "macos")))]
pub(crate) fn path_from_ruby(path: Value) -> Result<PathBuf, Error> {
    use magnus::{RString, TryConvert};
    use std::os::unix::ffi::OsStringExt;
    let bytes = RString::try_convert(path)?.to_bytes().to_vec();
    Ok(PathBuf::from(std::ffi::OsString::from_vec(bytes)))
}

/// `Native.gvl_releases`: how many calls have run with the GVL released
/// (`gvl::RELEASES`), for the tests that check which calls release it. A
/// hook: only a build with the `test-hooks` feature has it (`Cargo.toml`).
#[cfg(feature = "test-hooks")]
fn gvl_releases() -> usize {
    gvl::RELEASES.load(std::sync::atomic::Ordering::Relaxed)
}

/// The test hooks, private singleton methods of `Native` that only a build
/// with the `test-hooks` feature has (`Cargo.toml`), so a gem built without
/// the option has none, and `rbs:parity` needs no signature for them.
/// `Native::TEST_HOOKS` marks such a build, so the packaging check refuses
/// any package that has it.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(native: magnus::RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    let hooks = native.singleton_class()?;
    hooks.define_private_method("gvl_releases", function!(gvl_releases, 0))?;
    #[cfg(not(all(target_os = "macos", feature = "preview-macos-un")))]
    {
        hooks.define_private_method("hold_wait", function!(held_wait::hold, 0))?;
        hooks.define_private_method("release_waits", function!(held_wait::release, 0))?;
    }
    Ok(())
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240); its other
    // statics are `gvl::RELEASES`, an atomic counter, and, with
    // `preview-macos-un`, `macos_un.rs`'s `OnceLock<bool>`, set once. `Notification` and
    // `Image` hold `Send` and `Sync` values behind a `Mutex` or none, and
    // are the only types marked frozen-shareable; a handle stays with its
    // Ractor. The Linux handle's lock (`lock.rs`) is std's `Mutex` and
    // `Condvar` and records Ruby threads by `object_id`, an Integer, never
    // a `VALUE`. The unblocking functions `gvl.rs` gives Ruby may run on
    // another Ractor's thread, and touch only that lock or a waiter's own
    // `Mutex` and atomic flag. notify-rust's calls may come from any
    // thread: zbus connects per call, and mac-notification-sys checks which
    // thread it is on (objc/notify.m:168, :192). Its process-wide state,
    // the bundle hook and the delegate, is set once under a `Once` and
    // `dispatch_once` (src/lib.rs:53, :146-158; objc/notify.m:303-311);
    // with `preview-macos-un`, mac-usernotifications runs every
    // Objective-C call on a worker thread of its own, started once under
    // a `OnceLock` (mac-usernotifications 0.3.1 `src/worker.rs:12-39`),
    // and its handle holds only `Send` and `Sync` channels.
    // Every other value a function touches is an argument, which Ruby
    // guarantees is the calling Ractor's own or shareable
    // (extension.rdoc:2260-2261).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let notify_rust = ruby.define_module("Ferro")?.define_module("NotifyRust")?;
    notify_rust.const_set("PLATFORM", ruby.to_symbol(platform::NAME))?;

    let native = notify_rust.define_module("Native")?;
    native.define_singleton_method("features", function!(features, 0))?;
    native.define_singleton_method("urgency_try_from", function!(values::urgency_try_from, 1))?;
    native.define_singleton_method("urgency_from", function!(values::urgency_from, 1))?;
    native.define_singleton_method("timeout_from_i32", function!(values::timeout_from_i32, 1))?;
    native.define_singleton_method(
        "timeout_from_duration",
        function!(values::timeout_from_duration, 1),
    )?;
    native.define_singleton_method("timeout_from_str", function!(values::timeout_from_str, 1))?;
    native.define_singleton_method("timeout_to_i32", function!(values::timeout_to_i32, 1))?;
    native.define_singleton_method("i32", function!(values::i32, 1))?;
    native.define_singleton_method("u32", function!(values::u32, 1))?;
    native.define_singleton_method("close_reason_from", function!(values::close_reason_from, 1))?;
    native.define_singleton_method(
        "notification_response_from",
        function!(values::notification_response_from, 1),
    )?;
    native.define_singleton_method(
        "action_response_from",
        function!(values::action_response_from, 1),
    )?;
    native.define_singleton_method(
        "notification_id_from",
        function!(values::notification_id_from, 1),
    )?;
    native.define_singleton_method("hint_from_key_val", function!(values::hint_from_key_val, 2))?;
    native.define_singleton_method("hint_as_bool", function!(values::hint_as_bool, 1))?;
    native.define_singleton_method("hint_as_i32", function!(values::hint_as_i32, 1))?;
    native.define_singleton_method("hint_as_str", function!(values::hint_as_str, 1))?;
    native.define_singleton_method("urgency_debug", function!(values::urgency_debug, 1))?;
    native.define_singleton_method("urgency_to_i", function!(values::urgency_to_i, 1))?;
    native.define_singleton_method("timeout_debug", function!(values::timeout_debug, 1))?;
    native.define_singleton_method(
        "close_reason_debug",
        function!(values::close_reason_debug, 1),
    )?;
    native.define_singleton_method(
        "notification_response_debug",
        function!(values::notification_response_debug, 1),
    )?;
    native.define_singleton_method(
        "action_response_debug",
        function!(values::action_response_debug, 1),
    )?;
    native.define_singleton_method("hint_debug", function!(values::hint_debug, 1))?;
    native.define_singleton_method(
        "notification_id_debug",
        function!(values::notification_id_debug, 1),
    )?;
    native.define_singleton_method(
        "server_information_debug",
        function!(values::server_information_debug, 4),
    )?;
    native.define_singleton_method("error_debug", function!(error::error_debug, 2))?;
    native.define_singleton_method("error_std", function!(error::error_std, 0))?;
    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;

    notification::define(ruby, notify_rust)?;
    platform::define(ruby, notify_rust, native)
}

#[cfg(test)]
mod tests {
    use super::{capture, error::panic_text, Panic};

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

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the crate's `Cargo.toml`, `test-hooks` and `default` aside, so a
    /// feature added there cannot be missing from
    /// `Ferro::NotifyRust::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| !name.starts_with('#') && !["test-hooks", "default"].contains(name))
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }

    #[test]
    fn a_panic_reads_as_notify_rusts() {
        assert_eq!(
            panic_text(&Panic("boom".to_owned())),
            "notify-rust panicked: boom"
        );
    }
}
