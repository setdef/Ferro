// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The shared library every Ferro gem's native layer links: magnus and
//! rb-sys, built once, so that one copy of each serves the whole process
//! (docs/contributors/adr/007.md).

pub use magnus;
pub use rb_sys;

/// What `rustc -V` printed for the compiler that built this library. A
/// crate built by another rustc can't link it, so a gem that links it
/// compares its own rustc with this before it builds.
pub const RUSTC: &str = env!("FERRO_RUNTIME_RUSTC");
