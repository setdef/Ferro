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
//!   uncatchable `fatal` (magnus 0.10.0 `src/error.rs:259-263`). Every call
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
mod go;
mod gvl;
mod help_template;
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
mod std_error;

// rustc takes a crate from its shared library only where the code refers to
// the library's crate, and would otherwise build it into the extension.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_usage_lib_core::{capture, include_cycle, stack, FEATURES};
use ferro_usage_lib_dylib::native::{resolve_classes, NativeUsageErr};
use ferro_usage_lib_dylib::raise::{base_error, on, over, panic_error};

use magnus::{prelude::*, Error, RArray, RString, Ruby, Value};

use crate::failure::{Failure, Tagged};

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
fn define_test_hooks(native: magnus::RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    let hooks = native.singleton_class()?;
    hooks.define_private_method("gvl_releases", magnus::function!(gvl_releases, 0))?;
    hooks.define_private_method("gvl_hold", magnus::function!(gvl_hold, 1))?;
    Ok(())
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

/// `Native::UsageErr#_dump_data`, which `Marshal.dump` calls: nothing.
const fn dump_error(_native: &NativeUsageErr) {}

/// `Native::UsageErr#_load_data`, which `Marshal.load` calls on the object it
/// allocated, and which leaves it empty.
const fn load_error(_native: &NativeUsageErr, _data: Value) {}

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
    // Marshal makes an empty one, since a `KdlError` or a `TeraError` has no
    // serialized form: the copy of an exception keeps what Ruby reads of it.
    let error = native.define_class("UsageErr", ruby.class_object())?;
    error.define_alloc_func::<NativeUsageErr>();
    error.define_private_method("_dump_data", magnus::method!(dump_error, 0))?;
    error.define_private_method("_load_data", magnus::method!(load_error, 1))?;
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
    // The extension's own wrapped type, which the library doesn't hold.
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    Ok(())
}
