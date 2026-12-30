// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's `DeviceId`, which Ruby holds wrapped.
//!
//! Its field is private to tao (tao 0.38.0 `src/event.rs:704`). Its type record is this library's,
//! so that every Ferro gem's extension takes the ids another makes
//! (`docs/contributors/adr/010.md`). Its Ruby methods are the extension's.

use tao::event::DeviceId;

/// A tao `DeviceId`.
#[magnus::wrap(class = "Ferro::Tao::Native::DeviceId", free_immediately, size)]
pub struct NativeDeviceId(pub DeviceId);
