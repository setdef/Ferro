// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! The native half of ferro-kdl: Ruby bindings for kdl 6.7.1.
//!
//! Ruby owns the public API (`lib/ferro/kdl`). The functions here live on
//! `Ferro::Kdl::Native`, a private module, beside the classes that hold the
//! crate's values: `Native::Document` (`document.rs`), `Native::Node`
//! (`node.rs`), and `Native::Entry` (`entry.rs`), each at its place in a
//! tree (`place.rs`), and
//! `Native::Identifier` (`identifier.rs`), and `Native::FormatConfig` and
//! `Native::FormatConfigBuilder` (`format_config.rs`), which hold no place.
//!
//! These rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call
//!   into kdl runs under `catch_unwind` and raises `Ferro::Kdl::Error`
//!   instead (`gems/kdl/docs/contributors/design.md`, "Panics").
//! - A call that parses or prints a document runs without Ruby's global VM
//!   lock, on Rust values only, so another Ruby thread runs meanwhile
//!   (`gvl.rs`; `gems/kdl/docs/contributors/design.md`, "The GVL").
//! - A call that recurses over a document runs on a thread with a large
//!   stack, and a document drops without recursion, so nesting a Ruby
//!   thread's stack could not hold ends no process (`stack.rs`;
//!   `gems/kdl/docs/contributors/design.md`, "Stack overflow").
//! - A change runs on a tree no other object holds, copying the value at
//!   its place first when another does, so a reader, a copy, or a print
//!   without the GVL never sees a value change under it (`place.rs`;
//!   `gems/kdl/docs/contributors/design.md`, "Changes").

mod borrow;
mod de;
mod diagnostic;
mod document;
mod edit;
mod entry;
mod error;
mod format_config;
mod gvl;
mod identifier;
mod model;
mod node;
mod node_key;
mod place;
mod print;
mod se;
mod seed;
mod span;
mod stack;
mod std_error;
mod value;

use std::any::Any;
use std::cell::Cell;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::panic::{self, AssertUnwindSafe};

use magnus::{prelude::*, Error, ExceptionClass, RModule, Ruby};

/// The features of the gem's `[features]` table (`Cargo.toml`), each with
/// whether this extension was built with it, for `Ferro::Kdl::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "The extension says how
/// it was built"). A test checks the names against the table.
pub(crate) const FEATURES: [(&str, bool); 2] = [
    ("v1", cfg!(feature = "v1")),
    ("v1-fallback", cfg!(feature = "v1-fallback")),
];

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order.
fn features() -> Vec<&'static str> {
    FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect()
}

/// A panic inside kdl, with its message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

impl Panic {
    /// The message of the `Error` this panic raises, as
    /// "kdl panicked: <message>".
    pub(crate) fn message(&self) -> String {
        format!("kdl panicked: {}", self.0)
    }

    /// The gem's base `Error`, with this panic's message.
    pub(crate) fn into_error(self, ruby: &Ruby) -> Error {
        match base_error(ruby) {
            Ok(class) => Error::new(class, self.message()),
            Err(error) => error,
        }
    }
}

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

thread_local! {
    /// Whether a panic on this thread is expected and caught, so the hook
    /// stays silent (`quietly`).
    static QUIET: Cell<bool> = const { Cell::new(false) };
}

/// Runs `operation`, catching a panic without printing it: for the one
/// panic the gem cannot refuse beforehand, std's sort's for a comparison
/// that is not a total order, which it raises as `ArgumentError`
/// (`edit.rs`). The hook `init` installs prints every other panic as
/// Rust's default hook would, as ferro-time's does. Each extension links
/// its own copy of std, so the hook governs this gem's panics only.
/// It puts back what it found, so a sort called from inside another's
/// comparison leaves the outer one quiet.
pub(crate) fn quietly<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    let outer = QUIET.with(|quiet| quiet.replace(true));
    let result = capture(operation);
    QUIET.with(|quiet| quiet.set(outer));
    result
}

/// Runs `operation`, a call into Ruby from inside `quietly`, with the hook
/// printing again, then puts back what it found. The Ruby code may run
/// anything on this thread, another Fiber's code included, and a panic
/// there is not the one `quietly` expects.
pub(crate) fn loudly<T>(operation: impl FnOnce() -> T) -> T {
    let outer = QUIET.with(|quiet| quiet.replace(false));
    let result = operation();
    QUIET.with(|quiet| quiet.set(outer));
    result
}

/// Installs a panic hook that defers to the previous one unless the panic
/// happens inside `quietly`.
fn install_quiet_hook() {
    let previous = panic::take_hook();
    panic::set_hook(Box::new(move |info| {
        if !QUIET.with(Cell::get) {
            previous(info);
        }
    }));
}

/// The hash of `value` by its own `Hash` impl, through std's default
/// hasher, whose keys are fixed so that equal values hash alike. The number
/// has 62 bits, so a Ruby Integer holds it without a Bignum.
pub(crate) fn digest<T: Hash>(value: &T) -> i64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    i64::from_ne_bytes((hasher.finish() >> 2).to_ne_bytes())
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

/// `Ferro::Kdl::Error`, the class a caught panic raises.
pub(crate) fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get::<_, RModule>("Kdl")?
        .const_get("Error")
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

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the
    // libraries it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1).
    // This crate keeps no Ruby value in a static except magnus's class
    // lookups, and classes are shareable (extension.rdoc:2239-2240). kdl
    // keeps no state of its own between calls, and each wrapped type is
    // `Send` and `Sync` (asserted where it is defined). A frozen one
    // refuses every change (`check_frozen`), and a change copies a tree
    // that any other object holds before it writes (`place.rs`), so sharing
    // one frozen is sound. Every other value a function touches is an
    // argument, which Ruby guarantees is the calling Ractor's own or
    // shareable (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a
    // plain flag, called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    install_quiet_hook();
    let native = ruby
        .define_module("Ferro")?
        .define_module("Kdl")?
        .define_module("Native")?;
    native.define_singleton_method("features", magnus::function!(features, 0))?;
    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;
    place::define(ruby, native)?;
    borrow::define(native)?;
    error::define(native)?;
    de::define(native)?;
    diagnostic::define(native)?;
    se::define(native)?;
    std_error::define(native)?;
    edit::define(native)?;
    document::define(ruby, native)?;
    value::define(ruby, native)?;
    identifier::define(ruby, native)?;
    node_key::define(ruby, native)?;
    node::define(ruby, native)?;
    entry::define(ruby, native)?;
    format_config::define(ruby, native)
}

#[cfg(test)]
mod tests {
    use std::cell::Cell;

    use super::{capture, loudly, quietly, Panic, QUIET};

    fn quiet() -> bool {
        QUIET.with(Cell::get)
    }

    /// The hook is quiet only inside `quietly`, which puts back what it
    /// found: a sort inside another's comparison leaves the outer one
    /// quiet, and the hook prints again once the outer one ends.
    #[test]
    fn quietly_puts_back_what_it_found() {
        assert!(!quiet());
        let inside = quietly(|| {
            let nested = quietly(quiet);
            (nested, quiet())
        });
        assert_eq!(inside, Ok((Ok(true), true)));
        assert!(!quiet());
        assert!(quietly::<()>(|| std::panic::resume_unwind(Box::new(()))).is_err());
        assert!(!quiet());
    }

    /// Ruby code that a comparison calls runs with the hook printing, and
    /// the comparison is quiet again once it returns.
    #[test]
    fn loudly_prints_inside_quietly_and_puts_back_what_it_found() {
        let inside = quietly(|| (loudly(quiet), quiet()));
        assert_eq!(inside, Ok((false, true)));
        assert!(!loudly(quiet));
        assert!(!quiet());
    }

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the crate's `Cargo.toml`, so a feature added there cannot be
    /// missing from `Ferro::Kdl::FEATURES`.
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

    /// A panic raises the gem's base `Error` with this message, as the
    /// error rule has it (`docs/contributors/design/translation.md`).
    #[test]
    fn a_caught_panic_raises_the_base_error_worded_kdl_panicked() {
        let panic = capture::<()>(|| panic!("boom")).unwrap_err();
        assert_eq!(panic.message(), "kdl panicked: boom");
    }
}
