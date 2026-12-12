// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's `DeviceId`, which Ruby holds wrapped, since its field is private
//! to tao (tao 0.38.0 `src/event.rs:704`): the gem compares, hashes, and
//! formats it through tao's own derives, and hands it to no tao function.

use std::cmp::Ordering;
use std::hash::{DefaultHasher, Hash, Hasher};

use magnus::{prelude::*, Error, RModule, Ruby};
use tao::event::DeviceId;

/// A tao `DeviceId`.
#[magnus::wrap(class = "Ferro::Tao::Native::DeviceId", free_immediately, size)]
pub struct NativeDeviceId(pub DeviceId);

impl NativeDeviceId {
    /// `Native::DeviceId#eql`: tao's derived `PartialEq`.
    fn eql(&self, other: &Self) -> bool {
        self.0 == other.0
    }

    /// `Native::DeviceId#cmp`: tao's derived `Ord`, as `<=>` answers it.
    fn cmp(&self, other: &Self) -> i8 {
        match self.0.cmp(&other.0) {
            Ordering::Less => -1,
            Ordering::Equal => 0,
            Ordering::Greater => 1,
        }
    }

    /// `Native::DeviceId#hash`: tao's derived `Hash`, fed to std's
    /// `DefaultHasher`, whose keys are fixed, so equal ids hash alike.
    fn hash(&self) -> u64 {
        let mut hasher = DefaultHasher::new();
        self.0.hash(&mut hasher);
        hasher.finish()
    }

    /// `Native::DeviceId#debug`: tao's derived `Debug` text.
    fn debug(&self) -> String {
        format!("{:?}", self.0)
    }
}

/// `Native.device_id_dummy`: `DeviceId::dummy` (tao 0.38.0
/// `src/event.rs:706-716`).
fn device_id_dummy() -> NativeDeviceId {
    // SAFETY: tao marks `dummy` unsafe only because "Passing this into a tao
    // function will result in undefined behavior" (tao 0.38.0
    // `src/event.rs:707-713`); each platform's `dummy` builds a plain value
    // (`src/platform_impl/windows/mod.rs:68-72`, `linux/mod.rs:86-90`,
    // `macos/mod.rs:44-48`). The gem passes a `DeviceId` to no tao function:
    // `NativeDeviceId` only compares, hashes, and formats it.
    // test_values.rb's test_a_dummy_device_id_equals_itself calls it.
    #[allow(unsafe_code)]
    let id = unsafe { DeviceId::dummy() };
    NativeDeviceId(id)
}

/// Defines `Native::DeviceId` and `Native.device_id_dummy`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("device_id_dummy", magnus::function!(device_id_dummy, 0))?;
    let class = native.define_class("DeviceId", ruby.class_object())?;
    class.undef_default_alloc_func();
    class.define_method("eql", magnus::method!(NativeDeviceId::eql, 1))?;
    class.define_method("cmp", magnus::method!(NativeDeviceId::cmp, 1))?;
    class.define_method("hash", magnus::method!(NativeDeviceId::hash, 0))?;
    class.define_method("debug", magnus::method!(NativeDeviceId::debug, 0))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor, as
    // tasks/class_lookups.rb asks.
    let _ = <NativeDeviceId as magnus::TypedData>::class(ruby);
    Ok(())
}
