// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The functions for `GlobalHotKeyManager` (global-hotkey 0.11.0
//! `src/lib.rs:135-163`), on the wrapped manager that
//! `ferro_global_hotkey_dylib` holds.

use ferro_global_hotkey_core::error::{classify, Failure};
use ferro_global_hotkey_dylib::global_hotkey::hotkey::HotKey;
use ferro_global_hotkey_dylib::global_hotkey::{Error as CrateError, GlobalHotKeyManager};
use ferro_global_hotkey_dylib::NativeManager;
use magnus::{Error, RArray, Ruby};

use crate::error::settle;
use crate::hotkey::{hotkey, Parts};

/// `GlobalHotKeyManager::new` (`src/lib.rs:141-144`).
pub fn manager_new(ruby: &Ruby) -> Result<RArray, Error> {
    Ok(settle(ruby, NativeManager::new(ruby)?))
}

/// `GlobalHotKeyManager::register` (`src/lib.rs:146-148`).
pub fn manager_register(
    ruby: &Ruby,
    manager: &NativeManager,
    parts: Parts,
) -> Result<RArray, Error> {
    one(ruby, manager, parts, GlobalHotKeyManager::register)
}

/// `GlobalHotKeyManager::unregister` (`src/lib.rs:150-152`).
pub fn manager_unregister(
    ruby: &Ruby,
    manager: &NativeManager,
    parts: Parts,
) -> Result<RArray, Error> {
    one(ruby, manager, parts, GlobalHotKeyManager::unregister)
}

/// `GlobalHotKeyManager::register_all` (`src/lib.rs:154-157`).
pub fn manager_register_all(
    ruby: &Ruby,
    manager: &NativeManager,
    list: Vec<Parts>,
) -> Result<RArray, Error> {
    several(ruby, manager, list, GlobalHotKeyManager::register_all)
}

/// `GlobalHotKeyManager::unregister_all` (`src/lib.rs:159-162`).
pub fn manager_unregister_all(
    ruby: &Ruby,
    manager: &NativeManager,
    list: Vec<Parts>,
) -> Result<RArray, Error> {
    several(ruby, manager, list, GlobalHotKeyManager::unregister_all)
}

/// The answer of `method` for the hotkey `parts` describes.
fn one(
    ruby: &Ruby,
    manager: &NativeManager,
    parts: Parts,
    method: fn(&GlobalHotKeyManager, HotKey) -> Result<(), CrateError>,
) -> Result<RArray, Error> {
    call(ruby, manager, move |inner| {
        method(inner, hotkey(parts)?).map_err(|error| classify(&error))
    })
}

/// The answer of `method` for the hotkeys `list` describes.
fn several(
    ruby: &Ruby,
    manager: &NativeManager,
    list: Vec<Parts>,
    method: fn(&GlobalHotKeyManager, &[HotKey]) -> Result<(), CrateError>,
) -> Result<RArray, Error> {
    call(ruby, manager, move |inner| {
        let hotkeys: Vec<HotKey> = list.into_iter().map(hotkey).collect::<Result<_, _>>()?;
        method(inner, &hotkeys).map_err(|error| classify(&error))
    })
}

/// `[:ok, nil]` or `[:error, ...]` for `operation` on `manager`.
fn call(
    ruby: &Ruby,
    manager: &NativeManager,
    operation: impl FnOnce(&GlobalHotKeyManager) -> Result<(), Failure> + Send + 'static,
) -> Result<RArray, Error> {
    let done = manager.with(ruby, move |inner| {
        // Inside Carbon's lock, which `with` holds around the operation.
        #[cfg(all(feature = "test-hooks", target_os = "macos"))]
        let _entry = crate::probe::enter();
        operation(inner)
    })?;
    Ok(settle(ruby, done))
}
