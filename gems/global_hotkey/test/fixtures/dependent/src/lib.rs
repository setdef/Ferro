// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroGlobalHotkeyDependent` with
//! magnus's code. Its functions use global-hotkey as a gem whose crate uses
//! it would, take the manager ferro-global_hotkey's library wraps, and
//! convert values by that library's conversions, so the extension imports all
//! three from the shared library by name.

use std::fmt::Debug;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_global_hotkey_dylib::error::raised;
use ferro_global_hotkey_dylib::{NativeManager, RubyValue};
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use global_hotkey::hotkey::{Code, HotKey, HotKeyParseError, Modifiers};
use global_hotkey::{Error, GlobalHotKeyEvent, HotKeyState};
use magnus::{function, prelude::*, Error as RubyError, Ruby, Value};

/// The id of the last event `handle`'s handler got.
static HANDLED: AtomicU32 = AtomicU32::new(0);

/// The hotkey `text` describes, as global-hotkey writes it.
fn written(ruby: &Ruby, text: String) -> Result<String, RubyError> {
    text.parse()
        .map(HotKey::into_string)
        .map_err(|error: HotKeyParseError| raised(ruby, error))
}

/// What global-hotkey writes for the value a Ruby object stands for, and
/// the Ruby object this extension makes for that value.
fn cross<T: RubyValue + Debug>(ruby: &Ruby, value: Value) -> Result<(String, Value), RubyError> {
    let crossed = T::from_ruby(value)?;
    Ok((format!("{crossed:?}"), crossed.into_ruby(ruby)?))
}

/// A `HotKey` this extension made, whose id and `repeat` are not the ones
/// global-hotkey's constructor would give it.
fn hotkey(ruby: &Ruby) -> Result<Value, RubyError> {
    HotKey {
        mods: Modifiers::SHIFT | Modifiers::from_bits_retain(1 << 20),
        key: Code::KeyD,
        repeat: true,
        id: 7,
    }
    .into_ruby(ruby)
}

/// Registers `hotkey` with `manager`, a `GlobalHotKeyManager` that
/// ferro-global_hotkey made.
fn register(ruby: &Ruby, manager: Value, hotkey: Value) -> Result<(), RubyError> {
    let hotkey = HotKey::from_ruby(hotkey)?;
    NativeManager::held_by(manager)?.with(ruby, move |inner| inner.register(hotkey))
}

/// A `GlobalHotKeyManager` this extension made.
fn manager(ruby: &Ruby) -> Result<Value, RubyError> {
    NativeManager::new(ruby)?.into_ruby(ruby)
}

/// The next event in the process's channel, or `nil`.
fn next_event(ruby: &Ruby) -> Result<Option<Value>, RubyError> {
    GlobalHotKeyEvent::receiver()
        .try_recv()
        .ok()
        .map(|event| event.into_ruby(ruby))
        .transpose()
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
fn init(ruby: &Ruby) -> Result<(), RubyError> {
    let module = ruby.define_module("FerroGlobalHotkeyDependent")?;
    module.define_singleton_method("written", function!(written, 1))?;
    module.define_singleton_method("register", function!(register, 2))?;
    module.define_singleton_method("manager", function!(manager, 0))?;
    module.define_singleton_method("next_event", function!(next_event, 0))?;
    module.define_singleton_method("hotkey", function!(hotkey, 0))?;
    module.define_singleton_method("cross_hotkey", function!(cross::<HotKey>, 1))?;
    module.define_singleton_method("cross_modifiers", function!(cross::<Modifiers>, 1))?;
    module.define_singleton_method("cross_code", function!(cross::<Code>, 1))?;
    module.define_singleton_method("cross_state", function!(cross::<HotKeyState>, 1))?;
    module.define_singleton_method("cross_event", function!(cross::<GlobalHotKeyEvent>, 1))?;
    module.define_singleton_method("handle", function!(handle, 0))?;
    module.define_singleton_method("handled", function!(handled, 0))?;
    module.define_singleton_method("cross_error", function!(cross::<Error>, 1))?;
    module.define_singleton_method("cross_parse_error", function!(cross::<HotKeyParseError>, 1))?;
    Ok(())
}
