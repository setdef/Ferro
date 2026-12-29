// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The native half of ferro-global_hotkey: Ruby bindings for
//! global-hotkey 0.11.0.
//!
//! Ruby owns the public API (`lib/ferro/global_hotkey`). The functions here
//! live on `Ferro::GlobalHotkey::Native`, a private module, beside
//! `Native::Manager`, which owns global-hotkey's manager. A hotkey crosses
//! as its three public fields (`hotkey.rs`), and a call that can fail
//! returns `[:ok, value]` or `[:error, path, message, field]` for the Ruby
//! side to raise (`error.rs`). `ferro_global_hotkey_dylib` holds
//! global-hotkey, the manager's wrapped type, and the waits. The test hooks exist only in a build with the
//! `test-hooks` feature, which the repository's own compiles turn on
//! (`Cargo.toml`).
//!
//! Two rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call
//!   into global-hotkey runs under `catch_unwind` and fails with
//!   `Ferro::GlobalHotkey::Error` instead
//!   (`gems/global_hotkey/docs/contributors/design.md`, "Panics").
//! - A wait for an event runs with the GVL released and can be
//!   interrupted (`gvl.rs` in `ferro_global_hotkey_dylib`).

mod error;
mod events;
mod hotkey;
mod manager;
#[cfg(all(feature = "test-hooks", target_os = "macos"))]
mod probe;

use ferro_global_hotkey_core::capture;
use ferro_global_hotkey_dylib::NativeManager;
// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take global-hotkey, rb-sys, bytes, and magnus
// from the shared libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, Error, ExceptionClass, RModule, Ruby};

use ferro_global_hotkey_core::error::{panicked, Failure};

/// Runs `operation` under `catch_unwind`, raising
/// `Ferro::GlobalHotkey::Error` for a panic, as `guarded` fails, for a
/// function that answers its value itself.
pub(crate) fn shielded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(raised(ruby, &panicked(&panic))))
}

/// The exception for `failure`, a panic's: the base
/// `Ferro::GlobalHotkey::Error` with its message, or the error that looking
/// the class up raised.
fn raised(ruby: &Ruby, failure: &Failure) -> Error {
    match base_error(ruby) {
        Ok(class) => Error::new(class, failure.message.clone()),
        Err(error) => error,
    }
}

/// `Ferro::GlobalHotkey::Error`.
fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get::<_, RModule>("GlobalHotkey")?
        .const_get("Error")
}

/// The platform global-hotkey's `platform_impl` was built for
/// (`src/platform_impl/mod.rs:5-33`). On a target with none of its three
/// backends, global-hotkey builds a no-op one whose every call answers `Ok`
/// (`src/platform_impl/no-op.rs`), and this is `linux` there.
#[cfg(target_os = "macos")]
const PLATFORM: &str = "macos";

#[cfg(windows)]
const PLATFORM: &str = "windows";

#[cfg(not(any(target_os = "macos", windows)))]
const PLATFORM: &str = "linux";

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). Its statics are
    // global-hotkey's and its own crossbeam channels and an atomic flag,
    // all `Sync`. The one wrapped type, the library's `NativeManager`,
    // is shareable only where the crate's is `Sync`, and global-hotkey's manager takes `&self` with its own
    // locks (macOS), a channel (Linux), or Win32 calls that fail off the
    // window's thread (Windows; see `manager.rs`). The unblocking function
    // the library's `gvl.rs` gives Ruby may run on another Ractor's thread, and touches
    // only the wait's own cancel channel, a crossbeam `Sender`, or on Linux
    // the wait's flag and the mutex and condition variable that hold its
    // outcome (`wait_thread.rs`), each `Sync`. Every other value a function touches is an argument, which
    // Ruby guarantees is the calling Ractor's own or shareable
    // (extension.rdoc:2260-2261).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let global_hotkey = ruby.define_module("Ferro")?.define_module("GlobalHotkey")?;
    global_hotkey.const_set("PLATFORM", ruby.to_symbol(PLATFORM))?;

    let native = global_hotkey.define_module("Native")?;
    // Ruby never allocates a manager: `manager_new` makes one, so a panic
    // in global-hotkey's `new` is caught.
    native
        .define_class("Manager", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor. It is a
    // OnceLock: two Ractors making their first manager at once would race to
    // fill it, and the loser would block in the lock, holding its Ractor's
    // GVL, while the winner looks the class up, which allocates and may wait
    // at a GC barrier for that same Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <NativeManager as magnus::TypedData>::class(ruby);
    native.define_singleton_method("manager_new", function!(manager::manager_new, 0))?;
    native.define_singleton_method("manager_register", function!(manager::manager_register, 2))?;
    native.define_singleton_method(
        "manager_unregister",
        function!(manager::manager_unregister, 2),
    )?;
    native.define_singleton_method(
        "manager_register_all",
        function!(manager::manager_register_all, 2),
    )?;
    native.define_singleton_method(
        "manager_unregister_all",
        function!(manager::manager_unregister_all, 2),
    )?;

    native.define_singleton_method("hotkey_new", function!(hotkey::hotkey_new, 3))?;
    native.define_singleton_method("hotkey_parse", function!(hotkey::hotkey_parse, 1))?;
    native.define_singleton_method("hotkey_matches", function!(hotkey::hotkey_matches, 3))?;
    native.define_singleton_method(
        "hotkey_into_string",
        function!(hotkey::hotkey_into_string, 1),
    )?;
    native.define_singleton_method("cmd_or_ctrl", function!(hotkey::cmd_or_ctrl, 0))?;
    native.define_singleton_method("code_from_str", function!(hotkey::code_from_str, 1))?;
    native.define_singleton_method("code_count", function!(hotkey::code_count, 0))?;
    native.define_singleton_method("modifier_flags", function!(hotkey::modifier_flags, 0))?;
    native.define_singleton_method("u32", function!(hotkey::u32, 1))?;
    native.define_singleton_method("modifiers_debug", function!(hotkey::modifiers_debug, 1))?;
    native.define_singleton_method(
        "modifiers_from_name",
        function!(hotkey::modifiers_from_name, 1),
    )?;

    native.define_singleton_method("receiver_try_recv", function!(events::receiver_try_recv, 0))?;
    native.define_singleton_method("receiver_recv", function!(events::receiver_recv, 1))?;
    native.define_singleton_method(
        "receiver_recv_deadline",
        function!(events::receiver_recv_deadline, 1),
    )?;
    native.define_singleton_method(
        "receive_error_text",
        function!(events::receive_error_text, 1),
    )?;
    native.define_singleton_method("recv_error_into", function!(events::recv_error_into, 1))?;
    native.define_singleton_method("receiver_len", function!(events::receiver_len, 0))?;
    native.define_singleton_method("receiver_is_empty", function!(events::receiver_is_empty, 0))?;
    native.define_singleton_method("receiver_is_full", function!(events::receiver_is_full, 0))?;
    native.define_singleton_method("receiver_capacity", function!(events::receiver_capacity, 0))?;
    native.define_singleton_method("set_event_handler", function!(events::set_event_handler, 1))?;
    native.define_singleton_method("handler_recv", function!(events::handler_recv, 0))?;
    native.define_singleton_method("handler_close", function!(events::handler_close, 0))?;

    native.define_singleton_method("code_debug", function!(hotkey::code_debug, 1))?;
    native.define_singleton_method("hotkey_debug", function!(hotkey::hotkey_debug, 1))?;
    native.define_singleton_method("flag_debug", function!(hotkey::flag_debug, 2))?;
    native.define_singleton_method("state_debug", function!(events::state_debug, 1))?;
    native.define_singleton_method("event_debug", function!(events::event_debug, 2))?;
    native.define_singleton_method("receiver_debug", function!(events::receiver_debug, 0))?;
    native.define_singleton_method(
        "receiver_iter_debug",
        function!(events::receiver_iter_debug, 1),
    )?;
    native.define_singleton_method("error_debug", function!(error::error_debug, 2))?;
    native.define_singleton_method("error_display", function!(error::error_display, 2))?;
    native.define_singleton_method("error_std", function!(error::error_std, 2))?;

    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;
    Ok(())
}

/// The test hooks, private singleton methods of `Native` that only a
/// build with the `test-hooks` feature has (`Cargo.toml`), so a gem built
/// without the option has none, and `rbs:parity`, which checks public methods, needs no
/// signature for them. `Native::TEST_HOOKS` marks such a build, so the
/// packaging check refuses any package that has it without listing hooks.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(native: magnus::RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    let hooks = native.singleton_class()?;
    hooks.define_private_method(
        "handler_forward",
        function!(events::hooks::handler_forward, 2),
    )?;
    hooks.define_private_method(
        "handler_panic_on",
        function!(events::hooks::handler_panic_on, 1),
    )?;
    hooks.define_private_method(
        "handler_pending",
        function!(events::hooks::handler_pending, 0),
    )?;
    #[cfg(target_os = "macos")]
    {
        hooks.define_private_method("carbon_probe", function!(probe::read, 0))?;
        hooks.define_private_method("carbon_probe_reset", function!(probe::reset, 0))?;
        hooks.define_private_method("carbon_hold", function!(probe::hold, 1))?;
    }
    Ok(())
}
