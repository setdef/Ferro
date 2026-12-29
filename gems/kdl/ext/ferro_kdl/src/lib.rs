// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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
mod std_error;
mod value;

use ferro_kdl_core::{
    capture, digest, install_quiet_hook, loudly, quietly, seed, set_span, span, stack, Panic,
    FEATURES,
};
// rustc takes a crate from its shared library only where the code refers to
// the library's crate, and would otherwise build it into the extension.
use ferro_magnus_dylib as _;
#[cfg(feature = "v1")]
use ferro_memchr_dylib as _;
use ferro_miette_dylib as _;
use ferro_num_traits_dylib as _;
#[cfg(feature = "v1")]
use ferro_once_cell_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_serde_dylib as _;
use magnus::{prelude::*, Error, ExceptionClass, RModule, Ruby};

use crate::span::Span;

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order.
fn features() -> Vec<&'static str> {
    FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect()
}

/// The span Ruby's two numbers and `shape` stand for. An inclusive range
/// over every `usize` is refused with `RangeError` and the text miette
/// panics with.
pub(crate) fn span_of(
    ruby: &Ruby,
    first: usize,
    second: usize,
    shape: usize,
) -> Result<Span, Error> {
    Span::new(first, second, shape)
        .ok_or_else(|| Error::new(ruby.exception_range_error(), span::INCLUSIVE_RANGE_OVERFLOW))
}

/// Raises what the core answers for a fault as the Ruby exception for it,
/// which only the extension can make.
pub(crate) trait Raise {
    /// The Ruby exception.
    fn into_error(self, ruby: &Ruby) -> Error;
}

impl Raise for Panic {
    /// The gem's base `Error`, with this panic's message.
    fn into_error(self, ruby: &Ruby) -> Error {
        match base_error(ruby) {
            Ok(class) => Error::new(class, self.message()),
            Err(error) => error,
        }
    }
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
