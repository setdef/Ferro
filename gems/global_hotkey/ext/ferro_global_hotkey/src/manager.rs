// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The functions for `GlobalHotKeyManager` (global-hotkey 0.11.0
//! `src/lib.rs:135-163`), on the wrapped manager that
//! `ferro_global_hotkey_dylib` holds.

use ferro_global_hotkey_dylib::global_hotkey::hotkey::HotKey;
use ferro_global_hotkey_dylib::global_hotkey::{Error as CrateError, GlobalHotKeyManager};
use ferro_global_hotkey_dylib::{NativeManager, RubyValue};
use magnus::{typed_data::Obj, Error, RArray, Ruby, Value};

/// `GlobalHotKeyManager::new` (`src/lib.rs:141-144`).
pub fn manager_new(ruby: &Ruby) -> Result<Obj<NativeManager>, Error> {
    Ok(ruby.obj_wrap(NativeManager::new(ruby)?))
}

/// `GlobalHotKeyManager::register` (`src/lib.rs:146-148`).
pub fn manager_register(ruby: &Ruby, manager: &NativeManager, hotkey: Value) -> Result<(), Error> {
    one(ruby, manager, hotkey, GlobalHotKeyManager::register)
}

/// `GlobalHotKeyManager::unregister` (`src/lib.rs:150-152`).
pub fn manager_unregister(
    ruby: &Ruby,
    manager: &NativeManager,
    hotkey: Value,
) -> Result<(), Error> {
    one(ruby, manager, hotkey, GlobalHotKeyManager::unregister)
}

/// `GlobalHotKeyManager::register_all` (`src/lib.rs:154-157`).
pub fn manager_register_all(
    ruby: &Ruby,
    manager: &NativeManager,
    list: RArray,
) -> Result<(), Error> {
    several(ruby, manager, list, GlobalHotKeyManager::register_all)
}

/// `GlobalHotKeyManager::unregister_all` (`src/lib.rs:159-162`).
pub fn manager_unregister_all(
    ruby: &Ruby,
    manager: &NativeManager,
    list: RArray,
) -> Result<(), Error> {
    several(ruby, manager, list, GlobalHotKeyManager::unregister_all)
}

/// Calls `method` with `hotkey`.
fn one(
    ruby: &Ruby,
    manager: &NativeManager,
    hotkey: Value,
    method: fn(&GlobalHotKeyManager, HotKey) -> Result<(), CrateError>,
) -> Result<(), Error> {
    let hotkey = HotKey::from_ruby(hotkey)?;
    call(ruby, manager, move |inner| method(inner, hotkey))
}

/// Calls `method` with the hotkeys in `list`.
fn several(
    ruby: &Ruby,
    manager: &NativeManager,
    list: RArray,
    method: fn(&GlobalHotKeyManager, &[HotKey]) -> Result<(), CrateError>,
) -> Result<(), Error> {
    let hotkeys: Vec<HotKey> = list
        .into_iter()
        .map(HotKey::from_ruby)
        .collect::<Result<_, _>>()?;
    call(ruby, manager, move |inner| method(inner, &hotkeys))
}

/// Runs `operation` on `manager`.
fn call(
    ruby: &Ruby,
    manager: &NativeManager,
    operation: impl FnOnce(&GlobalHotKeyManager) -> Result<(), CrateError> + Send + 'static,
) -> Result<(), Error> {
    manager.with(ruby, move |inner| {
        // Inside Carbon's lock, which `with` holds around the operation.
        #[cfg(all(feature = "test-hooks", target_os = "macos"))]
        let _entry = crate::probe::enter();
        operation(inner)
    })
}
