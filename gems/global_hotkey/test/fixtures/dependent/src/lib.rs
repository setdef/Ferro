// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroGlobalHotkeyDependent` with
//! magnus's code. Its functions use global-hotkey as a gem whose crate uses
//! it would, and take the manager ferro-global_hotkey's library wraps, so
//! the extension imports both from the shared library by name.

use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_global_hotkey_dylib::ferro_global_hotkey_core::error::classify;
use ferro_global_hotkey_dylib::NativeManager;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use global_hotkey::hotkey::HotKey;
use global_hotkey::GlobalHotKeyEvent;
use magnus::{function, prelude::*, Error, Ruby};

/// The id of the last event `handle`'s handler got.
static HANDLED: AtomicU32 = AtomicU32::new(0);

fn argument_error(ruby: &Ruby, reason: impl ToString) -> Error {
    Error::new(ruby.exception_arg_error(), reason.to_string())
}

/// The hotkey `text` describes, as global-hotkey writes it.
fn written(ruby: &Ruby, text: String) -> Result<String, Error> {
    text.parse()
        .map(HotKey::into_string)
        .map_err(|error| argument_error(ruby, error))
}

/// Registers the hotkey `text` describes with `manager`, which
/// ferro-global_hotkey made, and answers its id.
fn register(ruby: &Ruby, manager: &NativeManager, text: String) -> Result<u32, Error> {
    let hotkey: HotKey = text.parse().map_err(|error| argument_error(ruby, error))?;
    manager
        .with(ruby, move |inner| {
            inner.register(hotkey).map_err(|error| classify(&error))
        })?
        .map(|()| hotkey.id())
        .map_err(|failure| argument_error(ruby, failure.message))
}

/// The id of the next event in the process's channel, or `nil`.
fn next_id() -> Option<u32> {
    GlobalHotKeyEvent::receiver()
        .try_recv()
        .ok()
        .map(|event| event.id())
}

/// Sets an event handler of this extension's, and answers whether
/// global-hotkey kept it: the crate drops a handler it ignores, and with it
/// the handler's half of `kept`.
fn handle() -> bool {
    let kept = Arc::new(());
    let held = Arc::clone(&kept);
    GlobalHotKeyEvent::set_event_handler(Some(move |event: GlobalHotKeyEvent| {
        let _ = &held;
        HANDLED.store(event.id(), Ordering::SeqCst);
    }));
    Arc::strong_count(&kept) == 2
}

/// The id of the last event `handle`'s handler got, or 0.
fn handled() -> u32 {
    HANDLED.load(Ordering::SeqCst)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroGlobalHotkeyDependent")?;
    module.define_singleton_method("written", function!(written, 1))?;
    module.define_singleton_method("register", function!(register, 2))?;
    module.define_singleton_method("next_id", function!(next_id, 0))?;
    module.define_singleton_method("handle", function!(handle, 0))?;
    module.define_singleton_method("handled", function!(handled, 0))?;
    Ok(())
}
