// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! pin-project-lite as a Rust shared library, the one copy that every Ferro
//! gem's Rust is compiled against
//! (`gems/pin_project_lite/docs/contributors/design.md`).
//!
//! rustc puts pin-project-lite's metadata, its macro among it, in this
//! library. The crate is one macro, which rustc expands where it is called,
//! so the library holds none of its machine code.

pub use pin_project_lite;
