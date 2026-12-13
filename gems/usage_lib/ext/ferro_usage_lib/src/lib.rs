// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The native half of ferro-usage_lib: Ruby bindings for usage-lib 7.6.0,
//! which Rust code imports as `usage`.
//!
//! Ruby owns the public API (`lib/ferro/usage_lib`). The functions here live on
//! `Ferro::UsageLib::Native`, a private module. The spec model's classes
//! (`Ferro::UsageLib::Spec` and the rest) hold usage's values, and each defines a
//! reader per public field here.
//!
//! Three rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call
//!   into usage runs under `catch_unwind`, and a panic raises
//!   `Ferro::UsageLib::Error` as `usage panicked: ...`.
//! - A call that can fail answers `[:ok, value]` or
//!   `[:error, path, message, debug, fields]`, and Ruby raises the class
//!   at `path` (`failure.rs`), so every exception is built in Ruby, where
//!   its class is defined.
//! - A call that may run a command or read a file runs without Ruby's
//!   global VM lock, converting its arguments before and its answer after
//!   (`gvl.rs`).

mod builder;
mod complete;
mod config;
mod diagnostic;
// usage builds docs::cli with cli-help, docs::markdown with markdown, and
// docs::manpage with manpage (src/docs/mod.rs:5-15), and the gem binds
// each only where usage has it (gems/usage_lib/docs/contributors/design.md,
// "Cargo features").
#[cfg(feature = "cli-help")]
mod docs;
mod failure;
mod from_ruby;
mod go;
mod gvl;
mod held;
mod help_template;
mod include_cycle;
mod macros;
#[cfg(feature = "manpage")]
mod manpage;
#[cfg(feature = "markdown")]
mod markdown;
mod miette;
mod model;
mod parse;
mod read;
mod sdk;
mod sh;
mod source_code;
mod spec;
mod stack;
mod std_error;

// The unit tests of cli-help builds make a tera error; others have no use
// for the crate.
#[cfg(all(test, not(feature = "cli-help")))]
use tera as _;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

use magnus::{prelude::*, Error, ExceptionClass, RArray, RModule, RString, Ruby, Value};

use crate::failure::Failure;

/// A panic inside usage, with its message.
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

/// Runs `work` under `catch_unwind`, raising the gem's base `Error`,
/// `usage panicked: ...`, for a panic: for a call that usage cannot fail.
pub(crate) fn on<T>(ruby: &Ruby, work: impl FnOnce() -> T) -> Result<T, Error> {
    capture(work).map_err(|panic| panic_error(ruby, &panic))
}

/// Runs `work`, which recurses once for each of `levels` levels, as
/// `stack::over` does, raising the gem's base `Error`, `usage panicked: ...`,
/// for a panic. The work touches no Ruby API.
pub(crate) fn over<T: Send>(
    ruby: &Ruby,
    levels: usize,
    work: impl FnOnce() -> T + Send,
) -> Result<T, Error> {
    stack::over(levels, work).map_err(|panic| panic_error(ruby, &panic))
}

/// The gem's base `Error` for a caught panic, `usage panicked: ...`.
pub(crate) fn panic_error(ruby: &Ruby, panic: &Panic) -> Error {
    let failure = Failure::panicked(panic);
    match base_error(ruby) {
        Ok(class) => Error::new(class, failure.message),
        Err(error) => error,
    }
}

/// The features of the gem's `[features]` table (`Cargo.toml`), each with
/// whether this extension was built with it, for `Ferro::UsageLib::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design
/// accepts"). A test checks the names against the table.
pub(crate) const FEATURES: [(&str, bool); 7] = [
    ("docs", cfg!(feature = "docs")),
    ("markdown", cfg!(feature = "markdown")),
    ("manpage", cfg!(feature = "manpage")),
    ("roff", cfg!(feature = "roff")),
    ("cli-help", cfg!(feature = "cli-help")),
    ("validation", cfg!(feature = "validation")),
    (
        "unstable_choices_env",
        cfg!(feature = "unstable_choices_env"),
    ),
];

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
fn binary_copy(ruby: &Ruby, bytes: RString) -> RString {
    ruby.str_from_slice(&bytes.to_bytes())
}

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order.
fn features() -> Vec<&'static str> {
    FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect()
}

/// `Native.gvl_releases`: how many pieces of work have started with the
/// GVL released, for the tests. A hook.
#[cfg(feature = "test-hooks")]
fn gvl_releases() -> usize {
    gvl::RELEASES.load(std::sync::atomic::Ordering::SeqCst)
}

/// `Native.gvl_hold`: whether work that starts waits until the tests let
/// it go on, so a test decides when a call ends with no clock. A hook.
#[cfg(feature = "test-hooks")]
fn gvl_hold(held: bool) -> bool {
    gvl::HOLD.store(held, std::sync::atomic::Ordering::SeqCst);
    held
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
    hooks.define_private_method("gvl_releases", magnus::function!(gvl_releases, 0))?;
    hooks.define_private_method("gvl_hold", magnus::function!(gvl_hold, 1))?;
    Ok(())
}

/// `Ferro::UsageLib::Error`, the class a caught panic raises.
fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get::<_, RModule>("UsageLib")?
        .const_get("Error")
}

/// `[:ok, value]`.
pub(crate) fn ok(ruby: &Ruby, value: Value) -> RArray {
    ruby.ary_new_from_values(&[ruby.to_symbol("ok").as_value(), value])
}

/// `[:ok, value]` for a success, or the tagged failure.
pub(crate) fn settle<T>(
    ruby: &Ruby,
    result: Result<T, Failure>,
    value: impl FnOnce(&Ruby, T) -> Result<Value, Error>,
) -> Result<RArray, Error> {
    match result {
        Ok(found) => Ok(ok(ruby, value(ruby, found)?)),
        Err(failure) => failure.to_ruby(ruby),
    }
}

/// The Ruby `Ferro::UsageLib::Native::NoClone`, which a Ruby `Parser` holds
/// because usage's `Parser` has no `Clone`. It holds nothing and has no
/// Marshal hook, so Ruby 4.1, which copies a plain object for another Ractor
/// field by field, refuses the parser that holds it, as the translation
/// table's Ractor row has it, and Marshal refuses it too.
#[magnus::wrap(class = "Ferro::UsageLib::Native::NoClone", free_immediately, size)]
struct NoClone;

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the
    // libraries it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1).
    // This crate keeps no Ruby value in a static except magnus's class
    // lookups, and classes are shareable (extension.rdoc:2239-2240).
    // usage's types are Send and Sync, and the state usage keeps is
    // thread-local or behind a once-initialized static (its `RunScope`,
    // `NoRunScope`, and compiled regexes and templates). Each wrapped
    // object holds its value behind a `Mutex` (`Held`, `Builder`,
    // `RMarkdown`, `RManpage`, and `ROutput`), which every reader and
    // writer takes, so threads of different Ractors that reach one object
    // cannot race on its value. Ruby shares a wrapped object with another
    // Ractor only when it is frozen, since its type has
    // `RUBY_TYPED_FROZEN_SHAREABLE` (`frozen_shareable` in the `wrap`
    // attribute; extension.rdoc:2271-2276). Each method that changes a
    // value first refuses a frozen object with `FrozenError`, in native
    // code (`check_frozen`) or in the Ruby method that calls it, so a
    // shared object is read and never changed. An unfrozen object is its
    // own Ractor's, and another Ractor receives a copy of it. `NoClone`
    // holds nothing. Every other
    // value a function touches is an argument, which Ruby guarantees is the
    // calling Ractor's own or shareable (extension.rdoc:2260-2261).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let usage = ruby.define_module("Ferro")?.define_module("UsageLib")?;
    let native = usage.define_module("Native")?;
    native.define_singleton_method("features", magnus::function!(features, 0))?;
    native.define_singleton_method("binary_copy", magnus::function!(binary_copy, 1))?;
    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;
    // Ruby allocates none of these: `no_clone` makes the one object.
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("no_clone", magnus::function!(no_clone, 0))?;
    failure::init(ruby, native)?;
    diagnostic::init(native)?;
    source_code::init(native)?;
    spec::init(ruby, usage, native)?;
    model::init(ruby, usage, native)?;
    builder::init(ruby, usage)?;
    config::init(usage, native)?;
    parse::init(ruby, usage, native)?;
    #[cfg(feature = "cli-help")]
    docs::init(native)?;
    help_template::init(native)?;
    sh::init(native)?;
    miette::init(native)?;
    std_error::init(native)?;
    #[cfg(feature = "markdown")]
    markdown::init(ruby, usage, native)?;
    #[cfg(feature = "manpage")]
    manpage::init(ruby, usage, native)?;
    complete::init(native)?;
    sdk::init(native)?;
    go::init(native)?;
    macros::init(native)?;
    resolve_classes(ruby);
    Ok(())
}

/// Resolves magnus's lazy class lookup for each wrapped type, on the main
/// Ractor. It is a `OnceLock`: two Ractors wrapping their first object at once
/// would race to fill it, and the loser would block in the lock, holding its
/// Ractor's GVL, while the winner looks the class up, which allocates and may
/// wait at a GC barrier for that same Ractor. Filled here, it never blocks
/// again. A wrapped type that is not listed here fails the test that first
/// wraps one (`tasks/class_lookups.rb`).
fn resolve_classes(ruby: &Ruby) {
    use magnus::TypedData;
    let _ = <NoClone as TypedData>::class(ruby);
    let _ = <spec::RSpec as TypedData>::class(ruby);
    let _ = <model::RFlag as TypedData>::class(ruby);
    let _ = <model::RArg as TypedData>::class(ruby);
    model::resolve_wrapped_classes(ruby);
    let _ = <builder::RFlagBuilder as TypedData>::class(ruby);
    let _ = <builder::RArgBuilder as TypedData>::class(ruby);
    let _ = <builder::RCommandBuilder as TypedData>::class(ruby);
    let _ = <parse::ROutput as TypedData>::class(ruby);
    #[cfg(feature = "markdown")]
    let _ = <markdown::RMarkdown as TypedData>::class(ruby);
    #[cfg(feature = "manpage")]
    let _ = <manpage::RManpage as TypedData>::class(ruby);
}

#[cfg(test)]
mod tests {
    use super::{capture, Failure, Panic};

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
    /// missing from `Ferro::UsageLib::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| !name.starts_with('#') && !["default", "test-hooks"].contains(name))
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }

    #[test]
    fn a_panic_raises_the_gems_base_error() {
        let panic = capture::<()>(|| panic!("boom")).unwrap_err();
        let failure = Failure::panicked(&panic);
        assert_eq!(failure.path, "Error");
        assert_eq!(failure.message, "usage panicked: boom");
    }
}
